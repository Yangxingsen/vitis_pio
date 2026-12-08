connect -url tcp:127.0.0.1:3121
targets -set -nocase -filter {name =~"APU*"}
rst -system
after 3000
targets -set -filter {jtag_cable_name =~ "Digilent JTAG-HS1 210512180081" && level==0} -index 1
fpga -file E:/soc_pio-apb_soc_pio/build/vitis_w25q64/pio_w25q64/_ide/bitstream/pio_zynq.bit
targets -set -nocase -filter {name =~"APU*"}
loadhw -hw E:/soc_pio-apb_soc_pio/build/vitis_w25q64/ax7020_pio/export/ax7020_pio/hw/pio_zynq.xsa -mem-ranges [list {0x40000000 0xbfffffff}]
configparams force-mem-access 1
targets -set -nocase -filter {name =~"APU*"}
source E:/soc_pio-apb_soc_pio/build/vitis_w25q64/pio_w25q64/_ide/psinit/ps7_init.tcl
ps7_init
ps7_post_config
targets -set -nocase -filter {name =~ "*A9*#0"}
dow E:/soc_pio-apb_soc_pio/build/vitis_w25q64/pio_w25q64/Debug/pio_w25q64.elf
configparams force-mem-access 0
targets -set -nocase -filter {name =~ "*A9*#0"}
con
