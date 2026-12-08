#include "pio_program.h"
#include "pio_regs.h"

#include "xil_io.h"
#include "xparameters.h"
#include "xtime_l.h"

#if defined(XPAR_PIO_AXI_0_S_AXI_BASEADDR)
#define PIO_BASEADDR XPAR_PIO_AXI_0_S_AXI_BASEADDR
#elif defined(XPAR_PIO_AXI_0_BASEADDR)
#define PIO_BASEADDR XPAR_PIO_AXI_0_BASEADDR
#else
/* Module references can be absent from xparameters.h in Vitis 2019.2. */
#define PIO_BASEADDR 0x43c00000u
#endif

struct zynq_pio {
    UINTPTR base;
    uint32_t used_imem;
};

static struct zynq_pio pio_device = {.base = PIO_BASEADDR};
PIO const pio0 = &pio_device;

static uint32_t read_reg(PIO pio, uint offset)
{
    uint32_t value = Xil_In32(pio->base + offset);
    SYNCHRONIZE_IO;
    return value;
}

static void write_reg(PIO pio, uint offset, uint32_t value)
{
    Xil_Out32(pio->base + offset, value);
    SYNCHRONIZE_IO;
}

static bool valid_program(const pio_program_t *program)
{
    return program && program->instructions && program->pio_version == PICO_PIO_VERSION &&
           program->origin >= -1 && program->length > 0 && program->length <= PIO_INSTR_COUNT;
}

static uint32_t instruction_mask(uint length, uint offset)
{
    return (UINT32_MAX >> (PIO_INSTR_COUNT - length)) << offset;
}

static int write_program(PIO pio, const pio_program_t *program, uint offset, bool relocate)
{
    if (!valid_program(program) || offset > PIO_INSTR_COUNT - program->length ||
        (program->origin >= 0 && offset != (uint)program->origin)) {
        return PIO_EINVAL;
    }

    uint32_t mask = instruction_mask(program->length, offset);
    if (pio->used_imem & mask) {
        return PIO_ENOSPC;
    }

    for (uint i = 0; i < program->length; ++i) {
        uint32_t instruction = program->instructions[i];
        if (relocate && (instruction & 0xe000u) == 0) {
            /* JMP [4:0] is a word address. Preserve the condition and delay/side-set. */
            instruction = (instruction & ~0x1fu) | ((instruction + offset) & 0x1fu);
        }
        write_reg(pio, PIO_IMEM(offset + i), instruction);
    }
    pio->used_imem |= mask;
    return (int)offset;
}

int pio_add_program_at_offset(PIO pio, const pio_program_t *program, uint offset)
{
    return write_program(pio, program, offset, true);
}

int pio_add_program(PIO pio, const pio_program_t *program)
{
    if (!valid_program(program)) {
        return PIO_EINVAL;
    }
    if (program->origin >= 0) {
        return pio_add_program_at_offset(pio, program, (uint)program->origin);
    }

    /* Locate the highest available contiguous block, as in the Pico SDK. */
    for (int offset = (int)(PIO_INSTR_COUNT - program->length); offset >= 0; --offset) {
        if (!(pio->used_imem & instruction_mask(program->length, (uint)offset))) {
            return pio_add_program_at_offset(pio, program, (uint)offset);
        }
    }
    return PIO_ENOSPC;
}

int pio_program_load(PIO pio, const pio_program_t *program)
{
    if (!program || program->origin < 0) {
        return PIO_EINVAL;
    }
    int offset = write_program(pio, program, (uint)program->origin, false);
    return offset < 0 ? offset : PIO_OK;
}

void pio_clear_instruction_memory(PIO pio)
{
    for (uint i = 0; i < PIO_INSTR_COUNT; ++i) {
        write_reg(pio, PIO_IMEM(i), i); /* JMP to self. */
    }
    pio->used_imem = 0;
}

pio_sm_config pio_get_default_sm_config(void)
{
    const pio_sm_config config = {0x00010000u, 0x0001f000u, 0x000c0000u, 0x14000000u};
    return config;
}

static void set_field(uint32_t *word, uint32_t value, uint32_t mask, uint shift)
{
    *word = (*word & ~(mask << shift)) | ((value & mask) << shift);
}

void sm_config_set_wrap(pio_sm_config *c, uint bottom, uint top)
{
    set_field(&c->execctrl, bottom, 31u, PIO_EXEC_WRAP_BOTTOM_LSB);
    set_field(&c->execctrl, top, 31u, PIO_EXEC_WRAP_TOP_LSB);
}

void sm_config_set_clkdiv_int_frac(pio_sm_config *c, uint16_t integer, uint8_t fraction)
{
    c->clkdiv = ((uint32_t)integer << 16) | ((uint32_t)fraction << 8);
}

void sm_config_set_clkdiv(pio_sm_config *c, float divider)
{
    if (divider >= 1.0f && divider <= 65536.0f) {
        uint32_t units = (uint32_t)(divider * 256.0f);
        sm_config_set_clkdiv_int_frac(c, (uint16_t)(units >> 8), (uint8_t)units);
    }
}

void sm_config_set_in_shift(pio_sm_config *c, bool right, bool autopush, uint threshold)
{
    set_field(&c->shiftctrl, threshold, 31u, PIO_SHIFT_PUSH_LSB);
    c->shiftctrl = (c->shiftctrl & ~(PIO_SHIFT_IN_RIGHT | PIO_SHIFT_AUTOPUSH)) |
                   (right ? PIO_SHIFT_IN_RIGHT : 0u) | (autopush ? PIO_SHIFT_AUTOPUSH : 0u);
}

void sm_config_set_out_shift(pio_sm_config *c, bool right, bool autopull, uint threshold)
{
    set_field(&c->shiftctrl, threshold, 31u, PIO_SHIFT_PULL_LSB);
    c->shiftctrl = (c->shiftctrl & ~(PIO_SHIFT_OUT_RIGHT | PIO_SHIFT_AUTOPULL)) |
                   (right ? PIO_SHIFT_OUT_RIGHT : 0u) | (autopull ? PIO_SHIFT_AUTOPULL : 0u);
}

void sm_config_set_in_pins(pio_sm_config *c, uint base)
{
    set_field(&c->pinctrl, base, 31u, PIO_PIN_IN_BASE_LSB);
}

void sm_config_set_in_pin_count(pio_sm_config *c, uint count)
{
    /* PIO version 0 always maps all 32 inputs. The assembler requires count=32. */
    (void)c;
    (void)count;
}

void sm_config_set_out_pin_count(pio_sm_config *c, uint count)
{
    set_field(&c->pinctrl, count, 63u, PIO_PIN_OUT_COUNT_LSB);
}

void sm_config_set_out_pins(pio_sm_config *c, uint base, uint count)
{
    set_field(&c->pinctrl, base, 31u, PIO_PIN_OUT_BASE_LSB);
    sm_config_set_out_pin_count(c, count);
}

void sm_config_set_set_pin_count(pio_sm_config *c, uint count)
{
    set_field(&c->pinctrl, count, 7u, PIO_PIN_SET_COUNT_LSB);
}

void sm_config_set_set_pins(pio_sm_config *c, uint base, uint count)
{
    set_field(&c->pinctrl, base, 31u, PIO_PIN_SET_BASE_LSB);
    sm_config_set_set_pin_count(c, count);
}

void sm_config_set_sideset(pio_sm_config *c, uint bits, bool optional, bool pindirs)
{
    set_field(&c->pinctrl, bits, 7u, PIO_PIN_SIDE_COUNT_LSB);
    c->execctrl = (c->execctrl & ~(PIO_EXEC_SIDE_EN | PIO_EXEC_SIDE_PINDIR)) |
                  (optional ? PIO_EXEC_SIDE_EN : 0u) | (pindirs ? PIO_EXEC_SIDE_PINDIR : 0u);
}

void sm_config_set_sideset_pins(pio_sm_config *c, uint base)
{
    set_field(&c->pinctrl, base, 31u, PIO_PIN_SIDE_BASE_LSB);
}

void sm_config_set_jmp_pin(pio_sm_config *c, uint pin)
{
    set_field(&c->execctrl, pin, 31u, PIO_EXEC_JMP_PIN_LSB);
}

void sm_config_set_fifo_join(pio_sm_config *c, enum pio_fifo_join join)
{
    set_field(&c->shiftctrl, (uint)join, 3u, PIO_SHIFT_JOIN_LSB);
}

void sm_config_set_mov_status(pio_sm_config *c, enum pio_mov_status_type type, uint n)
{
    set_field(&c->execctrl, (type == STATUS_RX_LESSTHAN ? 16u : 0u) | (n & 15u), 31u, 0);
}

static uint32_t enabled_sms(PIO pio)
{
    return read_reg(pio, PIO_CTRL) & PIO_CTRL_ENABLE_MASK;
}

void pio_sm_set_enabled(PIO pio, uint sm, bool enabled)
{
    if (sm < PIO_SM_COUNT) {
        uint32_t bit = 1u << sm;
        uint32_t ctrl = enabled_sms(pio);
        write_reg(pio, PIO_CTRL, enabled ? ctrl | bit : ctrl & ~bit);
    }
}

static void control_pulse(PIO pio, uint sm, uint shift)
{
    if (sm < PIO_SM_COUNT) {
        write_reg(pio, PIO_CTRL, enabled_sms(pio) | (1u << (shift + sm)));
    }
}

void pio_sm_restart(PIO pio, uint sm)
{
    control_pulse(pio, sm, PIO_CTRL_RESTART_LSB);
}

void pio_sm_clkdiv_restart(PIO pio, uint sm)
{
    control_pulse(pio, sm, PIO_CTRL_CLKDIV_LSB);
}

void pio_sm_clear_fifos(PIO pio, uint sm)
{
    control_pulse(pio, sm, PIO_CTRL_FIFO_CLEAR_LSB);
}

void pio_sm_exec(PIO pio, uint sm, uint instruction)
{
    if (sm < PIO_SM_COUNT) {
        write_reg(pio, PIO_SM_INSTR(sm), (uint16_t)instruction);
    }
}

int pio_sm_init(PIO pio, uint sm, uint initial_pc, const pio_sm_config *c)
{
    if (sm >= PIO_SM_COUNT || initial_pc >= PIO_INSTR_COUNT) {
        return PIO_EINVAL;
    }
    const pio_sm_config defaults = pio_get_default_sm_config();
    if (!c) {
        c = &defaults;
    }

    pio_sm_set_enabled(pio, sm, false);
    write_reg(pio, PIO_SM_CLKDIV(sm), c->clkdiv);
    write_reg(pio, PIO_SM_EXECCTRL(sm), c->execctrl);
    write_reg(pio, PIO_SM_SHIFTCTRL(sm), c->shiftctrl);
    pio_sm_clear_fifos(pio, sm);
    pio_sm_restart(pio, sm);

    /* The forced JMP must leave mandatory side-set pins at their current level. */
    write_reg(pio, PIO_SM_PINCTRL(sm), c->pinctrl & ~(7u << PIO_PIN_SIDE_COUNT_LSB));
    pio_sm_exec(pio, sm, initial_pc);
    write_reg(pio, PIO_SM_PINCTRL(sm), c->pinctrl);
    pio_sm_clkdiv_restart(pio, sm);
    return PIO_OK;
}

static int set_gpio(PIO pio, uint sm, uint32_t values, uint32_t mask, uint16_t set_instruction)
{
    if (sm >= PIO_SM_COUNT || (mask >> ZYNQ_PIO_GPIO_COUNT)) {
        return PIO_EINVAL;
    }
    if (enabled_sms(pio) & (1u << sm)) {
        return PIO_ESTATE;
    }

    uint32_t pinctrl = read_reg(pio, PIO_SM_PINCTRL(sm));
    uint32_t execctrl = read_reg(pio, PIO_SM_EXECCTRL(sm));
    write_reg(pio, PIO_SM_EXECCTRL(sm), execctrl & ~(PIO_EXEC_OUT_STICKY | PIO_EXEC_INLINE_OUT_EN));
    for (uint pin = 0; pin < ZYNQ_PIO_GPIO_COUNT; ++pin) {
        if (mask & (1u << pin)) {
            /* Temporary PINCTRL maps SET to a single pin and clears side-set. */
            write_reg(pio, PIO_SM_PINCTRL(sm), (1u << PIO_PIN_SET_COUNT_LSB) |
                                              (pin << PIO_PIN_SET_BASE_LSB));
            pio_sm_exec(pio, sm, set_instruction | ((values >> pin) & 1u));
        }
    }
    write_reg(pio, PIO_SM_PINCTRL(sm), pinctrl);
    write_reg(pio, PIO_SM_EXECCTRL(sm), execctrl);
    return PIO_OK;
}

int pio_sm_set_pins_with_mask(PIO pio, uint sm, uint32_t values, uint32_t mask)
{
    return set_gpio(pio, sm, values, mask, 0xe000u); /* SET PINS */
}

int pio_sm_set_consecutive_pindirs(PIO pio, uint sm, uint base, uint count, bool out)
{
    if (base >= ZYNQ_PIO_GPIO_COUNT || count > ZYNQ_PIO_GPIO_COUNT - base) {
        return PIO_EINVAL;
    }
    uint32_t mask = ((1u << count) - 1u) << base;
    return set_gpio(pio, sm, out ? mask : 0u, mask, 0xe080u); /* SET PINDIRS */
}

bool pio_sm_is_tx_fifo_full(PIO pio, uint sm)
{
    return sm >= PIO_SM_COUNT || (read_reg(pio, PIO_FSTAT) & (1u << (PIO_FSTAT_TX_FULL_LSB + sm)));
}

bool pio_sm_is_rx_fifo_empty(PIO pio, uint sm)
{
    return sm >= PIO_SM_COUNT || (read_reg(pio, PIO_FSTAT) & (1u << (PIO_FSTAT_RX_EMPTY_LSB + sm)));
}

void pio_sm_put(PIO pio, uint sm, uint32_t data)
{
    if (!pio_sm_is_tx_fifo_full(pio, sm)) {
        write_reg(pio, PIO_TXF(sm), data);
    }
}

uint32_t pio_sm_get(PIO pio, uint sm)
{
    return pio_sm_is_rx_fifo_empty(pio, sm) ? 0u : read_reg(pio, PIO_RXF(sm));
}

void pio_sm_put_blocking(PIO pio, uint sm, uint32_t data)
{
    if (sm < PIO_SM_COUNT) {
        while (pio_sm_is_tx_fifo_full(pio, sm)) {}
        write_reg(pio, PIO_TXF(sm), data);
    }
}

uint32_t pio_sm_get_blocking(PIO pio, uint sm)
{
    if (sm >= PIO_SM_COUNT) {
        return 0;
    }
    while (pio_sm_is_rx_fifo_empty(pio, sm)) {}
    return read_reg(pio, PIO_RXF(sm));
}

static int wait_fifo(PIO pio, uint32_t mask, uint32_t timeout_us)
{
    XTime start, now;
    XTime ticks = ((XTime)timeout_us * COUNTS_PER_SECOND + 999999u) / 1000000u;
    XTime_GetTime(&start);
    do {
        if (!(read_reg(pio, PIO_FSTAT) & mask)) {
            return PIO_OK;
        }
        XTime_GetTime(&now);
    } while (now - start < ticks);
    return PIO_ETIMEOUT;
}

int pio_sm_put_timeout_us(PIO pio, uint sm, uint32_t data, uint32_t timeout_us)
{
    if (sm >= PIO_SM_COUNT) {
        return PIO_EINVAL;
    }
    int status = wait_fifo(pio, 1u << (PIO_FSTAT_TX_FULL_LSB + sm), timeout_us);
    if (status == PIO_OK) {
        write_reg(pio, PIO_TXF(sm), data);
    }
    return status;
}

int pio_sm_get_timeout_us(PIO pio, uint sm, uint32_t *data, uint32_t timeout_us)
{
    if (sm >= PIO_SM_COUNT || !data) {
        return PIO_EINVAL;
    }
    int status = wait_fifo(pio, 1u << (PIO_FSTAT_RX_EMPTY_LSB + sm), timeout_us);
    if (status == PIO_OK) {
        *data = read_reg(pio, PIO_RXF(sm));
    }
    return status;
}

uint32_t pio_get_gpio_out(PIO pio)
{
    return read_reg(pio, PIO_GPIO_OUT);
}

uint32_t pio_get_gpio_oe(PIO pio)
{
    return read_reg(pio, PIO_GPIO_OE);
}
