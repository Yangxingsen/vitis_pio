# AX7020 Zynq PIO

`pio_core` 提供四个并行状态机。每台状态机有独立的分频器和 TX/RX FIFO，四机共享 32×16 位指令存储器、32 位 GPIO 和 8 位 IRQ 标志。`pio_axi_lite` 实例化核心并提供 PS 可读写的 32 位寄存器。

## Vivado 工程

用 Vivado 2019.2 打开 `build/pio_zynq/pio_zynq.xpr`。器件为 `xc7z020clg400-2`，Block Design 为 `pio_system`。PS 沿用 AX7020 的 DDR3 和 MIO 配置，`FCLK_CLK0` 以 50 MHz 为 AXI 和 PIO 提供同域时钟。`M_AXI_GP0` 经 AXI Interconnect 连接到 `pio_axi_0/S_AXI`，PIO 中断接到 PS 的 `IRQ_F2P[0]`。

从工程根目录执行以下命令可生成工程、比特流和 Vitis 硬件平台。`build/pio_zynq/pio_zynq.xsa` 包含比特流，可用于在 Vitis 中创建平台。 [工程脚本](vivado/create_project.tcl)

```sh
vivado -mode batch -source vivado/create_project.tcl -tclargs build
```

### J10 引脚

四个引脚通过 `IOBUF` 保持双向可编程，以下 SPI 用途沿用原 SPI 工程的接线。J10-1 为地，四个信号使用 Bank 34 的 3.3 V 电平。 [XDC](constraints/ax7020_pio.xdc) · [AX7020 手册](https://github.com/alinxalinx/AX7020_2023.1/blob/master/RSTdocxs/AX7020UserManual_CN/AX7020UserManual.rst)

| 端口 | SPI 用途 | J10 针脚 | FPGA 封装引脚 |
|---|---|---|---|
| `pio_gpio[0]` | SCK | 8 | Y16 |
| `pio_gpio[1]` | MOSI | 4 | W18 |
| `pio_gpio[2]` | MISO | 6 | P14 |
| `pio_gpio[3]` | CSn | 10 | V15 |

### Vitis 寄存器

PIO 基地址为 `0x43C00000`，范围为 4 KiB。裸机程序可用 `Xil_Out32` 和 `Xil_In32` 访问下表偏移。`s` 表示 SM 编号 0～3，`n` 表示指令地址 0～31。

| 字节偏移 | 访问 | 内容 |
|---|---|---|
| `0x000` | 读写 | `[3:0]` SM 使能，写 `[7:4]` 重启 SM、`[11:8]` 重置分频相位、`[15:12]` 清空 FIFO |
| `0x004` | 只读 | `[3:0]` TX 满、`[7:4]` TX 空、`[11:8]` RX 满、`[15:12]` RX 空 |
| `0x008` | 只读 | 每台 SM 占一个字节，高四位是 RX 数量，低四位是 TX 数量 |
| `0x00C` | 读写 | 8 位 IRQ 标志，写 1 清除对应位 |
| `0x010` | 只写 | 向 8 位 IRQ 标志置位 |
| `0x014` | 读写 | 8 位 IRQ 输出掩码 |
| `0x018` | 读写 | GPIO 输入同步旁路掩码 |
| `0x01C` / `0x020` | 只读 | GPIO 输出值 / 输出使能 |
| `0x040 + 4*s` | 只写 | TX FIFO，写入一个 32 位字 |
| `0x050 + 4*s` | 只读 | RX FIFO，读出并弹出一个 32 位字 |
| `0x100 + 4*n` | 只写 | 指令存储器，使用写数据低 16 位 |
| `0x200 + 0x20*s + {0,4,8,12}` | 读写 | `CLKDIV`、`EXECCTRL`、`SHIFTCTRL`、`PINCTRL` |
| `0x214 + 0x20*s` | 只写 | 注入一条 16 位指令，包括用于设置初始 PC 的 JMP |

访问按四字节对齐。TX 写入需要四个字节使能，指令写入需要低两个字节使能。访问 RX 前先查 RX 空标志，写 TX 前先查 TX 满标志。这两种越界访问及无效地址返回 `SLVERR`。

## 核心内部接口

`clk` 与外层寄存器和 FIFO 访问使用同一时钟。同步高有效的 `reset` 在 `clk` 上升沿采样，清除状态机、FIFO、GPIO 和 IRQ 状态。指令存储器保留已写入的内容。

每个状态机的编号为 `s`，SM0 对应总线最低位切片。

| 端口 | 用途 |
|---|---|
| `cfg[128*s +: 128]` | 由外层寄存器持续驱动，依次拼接四个 32 位字 `{CLKDIV, EXECCTRL, SHIFTCTRL, PINCTRL}` |
| `sm_enable[s]` | 持续高有效的运行使能 |
| `sm_restart[s]`、`clkdiv_restart[s]`、`fifo_clear[s]` | 单周期脉冲，分别重启执行状态、重置分频相位、清空 FIFO |
| `imem_we`、`imem_addr[4:0]`、`imem_data[15:0]` | 同步程序写口，地址为 0～31 的指令字索引 |
| `force_valid[s]`、`force_instr[16*s +: 16]` | 单周期指令注入，可在 SM 停机时执行 JMP 设置起始 PC |
| `tx_push[s]`、`tx_data[32*s +: 32]` | 在 `tx_full[s]` 为低时向 TX FIFO 写入一个 32 位字 |
| `rx_pop[s]`、`rx_data[32*s +: 32]` | 在 `rx_empty[s]` 为低时采样 RX 队首，并于同一上升沿弹出队首 |
| `tx_level[4*s +: 4]`、`rx_level[4*s +: 4]` | 各 FIFO 中的数据字数，可配合各自的 `full` 和 `empty` 标志读回 |
| `gpio_in`、`gpio_out`、`gpio_oe` | 32 位 GPIO 数据及方向，`gpio_oe` 对应位为高时由外层驱动引脚 |
| `input_sync_bypass` | 按位选择旁路两级 GPIO 输入同步器，旁路后仍经一级采样寄存器 |
| `irq_force`、`irq_ack`、`irq_flags` | 8 位置位脉冲、清除脉冲和共享 IRQ 标志，同一周期同位冲突时置位优先 |

## 软件加载顺序

1. 保持目标 SM 停机，通过四个 SM 配置寄存器写入分频、执行、移位和引脚配置。它们的复位值依次为 `0x00010000`、`0x0001F000`、`0x000C0000`、`0x14000000`。
2. 将每条 16 位机器指令写入对应的 `0x100 + 4*n` 地址。
3. 通过 `0x214 + 0x20*s` 注入绝对地址 JMP 设置 PC，按需重启分频器，再使能目标 SM。
4. 通过 FIFO 状态和收发寄存器进行数据传输。

## Vitis 裸机示例

`vitis/src` 包含 Cortex-A9 应用、AXI-Lite 驱动以及预置的 RP2040 格式程序头文件。Vitis 编译 C 代码后，PS 把头文件中的 16 位指令通过 AXI-Lite 写入 PL 的指令 RAM。状态机根据 wrap、分频、引脚和移位配置执行指令，PS 通过 FIFO 交换数据。 [应用](vitis/src/main.c) · [PIO 接口](vitis/src/hardware/pio.h) · [AXI-Lite 驱动](vitis/src/pio.c)

从工程根目录运行 Vitis 2019.2 的 `xsct`。脚本使用 `build/pio_zynq/pio_zynq.xsa`，创建 `ps7_cortexa9_0` 的 standalone 平台和应用，从 `vitis/src` 同步源码并编译 ELF。后续修改保存在 `vitis/src`，重新运行脚本即可更新应用。[构建脚本](vitis/build_app.tcl)

```powershell
& 'D:\Xilinx\Vitis\2019.2\bin\xsct.bat' vitis/build_app.tcl gpio
& 'D:\Xilinx\Vitis\2019.2\bin\xsct.bat' vitis/build_app.tcl spi
& 'D:\Xilinx\Vitis\2019.2\bin\xsct.bat' vitis/build_app.tcl w25q64
```

| 应用 | ELF | 板上验证 |
|---|---|---|
| `pio_gpio` | `build/vitis_ws/pio_gpio/Debug/pio_gpio.elf` | SM0 从 IMEM 地址 4 执行三条指令。串口输出 `PIO GPIO PASS`，示波器在 J10-8 对 J10-1 地可测到 1 kHz 方波。 |
| `pio_spi` | `build/vitis_ws/pio_spi/Debug/pio_spi.elf` | 用跳线短接 J10-4 MOSI 和 J10-6 MISO，SCK 在 J10-8，CSn 在 J10-10。应用发送并校验 6 字节，串口输出 `PIO SPI loopback PASS`。SCK 为 50 kHz，每字节一个 CSn 帧。 |
| `pio_w25q64` | `build/vitis_w25q64/pio_w25q64/Debug/pio_w25q64.elf` | 外接 W25Q64，串口读 JEDEC ID，按 `W` 运行空白扇区读、写、擦校验。 |

在 Vitis 中打开 `build/vitis_ws`，用 `Single Application Debug` 启动对应应用。在目标配置中启用 `Program FPGA` 和 `Run ps7_post_config`，使用该平台的 `ps7_init.tcl` 和 bitstream。连接板载 UART，串口设置为 115200、8 数据位、无校验、1 停止位。 [Vitis 2019.2 调试说明](https://docs.amd.com/api/khub/documents/XXNvLyBDuNE7tF36rdKqZA/content#page=73)

### 换成自己的 `.pio` 程序

将 Ubuntu 上的 `pioasm -v 0 -o c-sdk` 输出的 `xxx.pio.h` 原样放进 `vitis/src`。例如从原工程运行以下命令，可生成与 GPIO 示例同名的头文件。

```sh
./build/tools/pioasm/bin/pioasm -v 0 -o c-sdk software/pio/gpio_demo.pio gpio_demo.pio.h
```

在 `main.c` 中包含新头文件。`.program xxx` 对应 `xxx_program` 和 `xxx_program_get_default_config()`。先用 `pio_add_program()` 装载程序并检查返回的 `offset`，再使用生成的默认配置和 `sm_config_set_*()` 补充引脚、移位和分频参数。`pio_sm_init(pio, sm, offset + entry, &config)` 设置入口，通常 `entry` 为 0。配置初始电平和引脚方向后调用 `pio_sm_set_enabled(pio, sm, true)`，然后按协议用 TX/RX FIFO 传输数据。生成头文件中的 JMP 是相对地址，驱动加载时自动加上 `offset`。指定 `.origin` 会固定加载地址，省略 `.origin` 会从共享的 32 字指令 RAM 中分配空闲位置。 [GPIO 程序头文件](vitis/src/gpio_demo.pio.h) · [SPI 程序头文件](vitis/src/spi_mode0.pio.h)

原工程 `make pio` 生成的 `*_generated.h` 已经把 JMP 改成绝对地址。使用这类头文件时调用 `pio_program_load()`，用 `*_WRAP_BOTTOM`、`*_WRAP_TOP` 配置 wrap，用 `*_ORIGIN` 设置入口。

这里对应一个 `pio0` 和四台 SM。板上可用引脚是 `pio_gpio[0..3]`，在 Vivado 中已接到 IOBUF。程序使用 RP2040 的 PIO version 0。示例由单个 Cortex-A9 控制，SPI 的 FIFO 轮询带超时。 [Pico SDK PIO API](https://www.raspberrypi.com/documentation/pico-sdk/hardware.html)

### W25Q64 接线和测试

以下按 **3.3 V 的 W25Q64JV 八脚封装**接线。确认芯片后缀和模块标注，`JW` 等 1.8 V 器件需要相应供电和电平转换。断电后拆掉 J10-4 到 J10-6 的回环跳线。裸芯片的 `/CS`、`/WP` 和 `/HOLD` 可各用约 10 kΩ 上拉到 3.3 V，电源脚附近加去耦电容。 [AX7020 引脚手册](https://www.alinx.com/public/upload/file/AX7020_UG.pdf) · [W25Q64JV 数据手册](https://media.digikey.com/pdf/Data%20Sheets/Winbond%20PDFs/W25Q64JV_RevK_3-10-21.pdf) · [Winbond 上拉说明](https://www.winbond.com/hq/support/faq/technical/index.html) · [器件电压对照](https://www.winbond.com/export/sites/winbond/product-selection-guide/file/2019-PSG.pdf#page=26)

| W25Q64 八脚封装 | AX7020 |
|---|---|
| 1 `/CS` | J10-10 CSn |
| 2 `DO/IO1` | J10-6 MISO |
| 3 `/WP/IO2` | 上拉到 3.3 V |
| 4 `GND` | J10-1 GND |
| 5 `DI/IO0` | J10-4 MOSI |
| 6 `CLK` | J10-8 SCK |
| 7 `/HOLD/IO3` | 上拉到 3.3 V |
| 8 `VCC` | J10-39 或 J10-40 的 3.3 V |

1. 在 Vitis 2019.2 用 **File → Switch Workspace → Other…** 打开 `build/vitis_w25q64`。在 `pio_w25q64` 上启动 **Single Application Debug**，通过 JTAG 加载工程自带的 bitstream 和 ELF。
2. 串口使用 **115200、8N1、无流控**。程序启动先打印 `JEDEC ID EF 40 17` 或 `EF 70 17` 和 `0x7FF000` 的 16 字节数据。按 `R` 可再次读取。
3. 在串口按 `W`，程序先确认 `0x7FF000` 到 `0x7FFFFF` 全部为 `FF`，然后写入 16 字节、打印读回内容并校验，最后擦除该扇区恢复为空白。全部成功时打印 `W25Q64 READ/PROGRAM/ERASE PASS`。扇区存在数据时跳过写入和擦除。

`pio_w25q64` 构建时直接读取 `build/pio_generated/spi_flash_mode0_generated.h`。从汇编环境带回新版本时，把同名导出文件放在这个目录，重新构建 `pio_w25q64` 即可。应用把指令数组和加载地址交给 `pio_program_load()`，将导出的绝对 wrap 地址和 side-set 参数写进 SM 配置。当前导出占用 IMEM 0～11，wrap 为 1～11。启动时串口会打印加载起点和 wrap。 [本次汇编输入](build/pio_generated/spi_flash_mode0.pio) · [本次汇编导出](build/pio_generated/spi_flash_mode0_generated.h) · [Flash 应用](vitis/src/w25q64_demo.c)

Flash 版使用 SPI Mode 0，字节内 SCK 为 500 kHz。PS 每帧先向 TX FIFO 写入总字节数减一，再逐字节发送命令、24 位地址和数据。PIO 在整帧期间保持 CSn 为低，完成后拉高 CSn。
