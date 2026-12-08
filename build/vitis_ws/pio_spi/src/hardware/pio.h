#ifndef ZYNQ_HARDWARE_PIO_H
#define ZYNQ_HARDWARE_PIO_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PICO_PIO_VERSION 0
#define ZYNQ_PIO_GPIO_COUNT 4u

typedef unsigned int uint;
typedef struct zynq_pio *PIO;
extern PIO const pio0;

/* Data types used by pioasm's c-sdk output for RP2040. */
typedef struct pio_program {
    const uint16_t *instructions;
    uint8_t length;
    int8_t origin;
    uint8_t pio_version;
} pio_program_t;

typedef struct {
    uint32_t clkdiv;
    uint32_t execctrl;
    uint32_t shiftctrl;
    uint32_t pinctrl;
} pio_sm_config;

enum pio_fifo_join { PIO_FIFO_JOIN_NONE, PIO_FIFO_JOIN_TX, PIO_FIFO_JOIN_RX };
enum pio_mov_status_type { STATUS_TX_LESSTHAN, STATUS_RX_LESSTHAN };

enum {
    PIO_OK = 0,
    PIO_EINVAL = -1,
    PIO_ENOSPC = -2,
    PIO_ETIMEOUT = -3,
    PIO_ESTATE = -4
};

/* Each add returns the loaded offset or a negative error. Shared IMEM has 32 words. */
int pio_add_program(PIO pio, const pio_program_t *program);
int pio_add_program_at_offset(PIO pio, const pio_program_t *program, uint offset);
/* Stop all state machines before clearing IMEM. */
void pio_clear_instruction_memory(PIO pio);

pio_sm_config pio_get_default_sm_config(void);
void sm_config_set_wrap(pio_sm_config *c, uint bottom, uint top);
void sm_config_set_clkdiv(pio_sm_config *c, float divider);
void sm_config_set_clkdiv_int_frac(pio_sm_config *c, uint16_t integer, uint8_t fraction);
void sm_config_set_in_shift(pio_sm_config *c, bool right, bool autopush, uint threshold);
void sm_config_set_out_shift(pio_sm_config *c, bool right, bool autopull, uint threshold);
void sm_config_set_in_pins(pio_sm_config *c, uint base);
void sm_config_set_in_pin_count(pio_sm_config *c, uint count);
void sm_config_set_out_pins(pio_sm_config *c, uint base, uint count);
void sm_config_set_out_pin_count(pio_sm_config *c, uint count);
void sm_config_set_set_pins(pio_sm_config *c, uint base, uint count);
void sm_config_set_set_pin_count(pio_sm_config *c, uint count);
void sm_config_set_sideset(pio_sm_config *c, uint bits, bool optional, bool pindirs);
void sm_config_set_sideset_pins(pio_sm_config *c, uint base);
void sm_config_set_jmp_pin(pio_sm_config *c, uint pin);
void sm_config_set_fifo_join(pio_sm_config *c, enum pio_fifo_join join);
void sm_config_set_mov_status(pio_sm_config *c, enum pio_mov_status_type type, uint n);

int pio_sm_init(PIO pio, uint sm, uint initial_pc, const pio_sm_config *c);
void pio_sm_set_enabled(PIO pio, uint sm, bool enabled);
void pio_sm_restart(PIO pio, uint sm);
void pio_sm_clkdiv_restart(PIO pio, uint sm);
void pio_sm_clear_fifos(PIO pio, uint sm);
void pio_sm_exec(PIO pio, uint sm, uint instruction);

/* The AX7020 PL pins are already connected to the PIO IOBUFs in Vivado. */
static inline void pio_gpio_init(PIO pio, uint pin)
{
    (void)pio;
    (void)pin;
}

/* Use a stopped SM for forced SET during pin initialization. */
int pio_sm_set_consecutive_pindirs(PIO pio, uint sm, uint base, uint count, bool out);
int pio_sm_set_pins_with_mask(PIO pio, uint sm, uint32_t values, uint32_t mask);

bool pio_sm_is_tx_fifo_full(PIO pio, uint sm);
bool pio_sm_is_rx_fifo_empty(PIO pio, uint sm);
void pio_sm_put(PIO pio, uint sm, uint32_t data);
uint32_t pio_sm_get(PIO pio, uint sm);
void pio_sm_put_blocking(PIO pio, uint sm, uint32_t data);
uint32_t pio_sm_get_blocking(PIO pio, uint sm);
int pio_sm_put_timeout_us(PIO pio, uint sm, uint32_t data, uint32_t timeout_us);
int pio_sm_get_timeout_us(PIO pio, uint sm, uint32_t *data, uint32_t timeout_us);

uint32_t pio_get_gpio_out(PIO pio);
uint32_t pio_get_gpio_oe(PIO pio);

#ifdef __cplusplus
}
#endif
#endif
