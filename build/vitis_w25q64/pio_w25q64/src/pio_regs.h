#ifndef ZYNQ_PIO_REGS_H
#define ZYNQ_PIO_REGS_H

/* Byte offsets from rtl/pio_axi_lite.v. */
#define PIO_CTRL             0x000u
#define PIO_FSTAT            0x004u
#define PIO_GPIO_OUT         0x01cu
#define PIO_GPIO_OE          0x020u
#define PIO_TXF(sm)          (0x040u + 4u * (sm))
#define PIO_RXF(sm)          (0x050u + 4u * (sm))
#define PIO_IMEM(word)       (0x100u + 4u * (word))
#define PIO_SM_CLKDIV(sm)    (0x200u + 0x20u * (sm))
#define PIO_SM_EXECCTRL(sm)  (0x204u + 0x20u * (sm))
#define PIO_SM_SHIFTCTRL(sm) (0x208u + 0x20u * (sm))
#define PIO_SM_PINCTRL(sm)   (0x20cu + 0x20u * (sm))
#define PIO_SM_INSTR(sm)    (0x214u + 0x20u * (sm))

#define PIO_SM_COUNT              4u
#define PIO_INSTR_COUNT           32u
#define PIO_CTRL_ENABLE_MASK      0x0fu
#define PIO_CTRL_RESTART_LSB      4u
#define PIO_CTRL_CLKDIV_LSB       8u
#define PIO_CTRL_FIFO_CLEAR_LSB   12u
#define PIO_FSTAT_TX_FULL_LSB     0u
#define PIO_FSTAT_RX_EMPTY_LSB    12u

#define PIO_EXEC_WRAP_BOTTOM_LSB  7u
#define PIO_EXEC_WRAP_TOP_LSB     12u
#define PIO_EXEC_OUT_STICKY       (1u << 17)
#define PIO_EXEC_INLINE_OUT_EN   (1u << 18)
#define PIO_EXEC_JMP_PIN_LSB      24u
#define PIO_EXEC_SIDE_PINDIR      (1u << 29)
#define PIO_EXEC_SIDE_EN          (1u << 30)
#define PIO_SHIFT_AUTOPUSH        (1u << 16)
#define PIO_SHIFT_AUTOPULL        (1u << 17)
#define PIO_SHIFT_IN_RIGHT        (1u << 18)
#define PIO_SHIFT_OUT_RIGHT       (1u << 19)
#define PIO_SHIFT_PUSH_LSB        20u
#define PIO_SHIFT_PULL_LSB        25u
#define PIO_SHIFT_JOIN_LSB        30u
#define PIO_PIN_OUT_BASE_LSB      0u
#define PIO_PIN_SET_BASE_LSB      5u
#define PIO_PIN_SIDE_BASE_LSB     10u
#define PIO_PIN_IN_BASE_LSB       15u
#define PIO_PIN_OUT_COUNT_LSB     20u
#define PIO_PIN_SET_COUNT_LSB     26u
#define PIO_PIN_SIDE_COUNT_LSB    29u

#endif
