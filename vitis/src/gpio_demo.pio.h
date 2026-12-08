#pragma once

/* c-sdk format, from the existing gpio_demo.pio machine code. */
#include "hardware/pio.h"

#define gpio_demo_wrap_target 0
#define gpio_demo_wrap 2
#define gpio_demo_pio_version 0

static const uint16_t gpio_demo_program_instructions[] = {
    // .wrap_target
    0xe101, // 0: set pins, 1 [1]
    0xe000, // 1: set pins, 0
    0x0000, // 2: jmp 0
    // .wrap
};

static const struct pio_program gpio_demo_program = {
    .instructions = gpio_demo_program_instructions,
    .length = 3,
    .origin = 4,
    .pio_version = gpio_demo_pio_version,
};

static inline pio_sm_config gpio_demo_program_get_default_config(uint offset)
{
    pio_sm_config c = pio_get_default_sm_config();
    sm_config_set_wrap(&c, offset + gpio_demo_wrap_target, offset + gpio_demo_wrap);
    return c;
}
