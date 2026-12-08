#pragma once

/* c-sdk format, from the existing spi_mode0.pio machine code. */
#include "hardware/pio.h"

#define spi_mode0_wrap_target 1
#define spi_mode0_wrap 8
#define spi_mode0_pio_version 0

static const uint16_t spi_mode0_program_instructions[] = {
    0xe001, // 0: set pins, 1       side 0
    // .wrap_target
    0x80a0, // 1: pull block        side 0
    0xe000, // 2: set pins, 0       side 0
    0xe027, // 3: set x, 7          side 0
    0x6101, // 4: out pins, 1       side 0 [1]
    0x5001, // 5: in pins, 1        side 1
    0x1044, // 6: jmp x--, 4        side 1
    0xa142, // 7: mov y, y          side 0 [1]
    0xe101, // 8: set pins, 1       side 0 [1]
    // .wrap
};

static const struct pio_program spi_mode0_program = {
    .instructions = spi_mode0_program_instructions,
    .length = 9,
    .origin = 0,
    .pio_version = spi_mode0_pio_version,
};

static inline pio_sm_config spi_mode0_program_get_default_config(uint offset)
{
    pio_sm_config c = pio_get_default_sm_config();
    sm_config_set_wrap(&c, offset + spi_mode0_wrap_target, offset + spi_mode0_wrap);
    sm_config_set_sideset(&c, 1, false, false);
    return c;
}
