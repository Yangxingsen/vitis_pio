#include "hardware/pio.h"
#include "xil_printf.h"

#define DEMO_SM 0u

#ifdef PIO_DEMO_SPI
#include "spi_mode0.pio.h"

enum { SCK = 0, MOSI = 1, MISO = 2, CS = 3 };

static int run_demo(PIO pio, uint sm)
{
    const uint32_t outputs = (1u << SCK) | (1u << MOSI) | (1u << CS);
    int offset = pio_add_program(pio, &spi_mode0_program);
    if (offset < 0) {
        return offset;
    }

    pio_sm_config config = spi_mode0_program_get_default_config((uint)offset);
    sm_config_set_sideset_pins(&config, SCK);
    sm_config_set_out_pins(&config, MOSI, 1);
    sm_config_set_in_pins(&config, MISO);
    sm_config_set_set_pins(&config, CS, 1);
    sm_config_set_out_shift(&config, false, false, 8); /* Explicit PULL, MSB first. */
    sm_config_set_in_shift(&config, false, true, 8);   /* Autopush after 8 bits. */
    sm_config_set_clkdiv_int_frac(&config, 250, 0);     /* 50 MHz / 250 / 4 = 50 kHz SCK. */

    int status = pio_sm_init(pio, sm, (uint)offset, &config);
    if (status != PIO_OK) {
        return status;
    }
    status = pio_sm_set_consecutive_pindirs(pio, sm, MISO, 1, false);
    if (status != PIO_OK) {
        return status;
    }
    status = pio_sm_set_pins_with_mask(pio, sm, 1u << CS, outputs);
    if (status != PIO_OK) {
        return status;
    }
    status = pio_sm_set_consecutive_pindirs(pio, sm, SCK, 2, true);
    if (status != PIO_OK) {
        return status;
    }
    status = pio_sm_set_consecutive_pindirs(pio, sm, CS, 1, true);
    if (status != PIO_OK) {
        return status;
    }
    pio_sm_set_enabled(pio, sm, true);

    xil_printf("SPI Mode 0 at 50 kHz. Loopback J10-4 to J10-6.\r\n");
    static const uint8_t test_data[] = {0xa5, 0x3c, 0x00, 0xff, 0x81, 0x7e};
    for (uint i = 0; i < sizeof test_data; ++i) {
        uint32_t tx = test_data[i];
        uint32_t rx;
        status = pio_sm_put_timeout_us(pio, sm, tx << 24, 100000u);
        if (status != PIO_OK) {
            return status;
        }
        status = pio_sm_get_timeout_us(pio, sm, &rx, 100000u);
        if (status != PIO_OK) {
            return status;
        }
        xil_printf("TX %02x  RX %02x\r\n", (uint)tx, (uint)rx);
        if (rx != tx) {
            return PIO_ESTATE;
        }
    }
    xil_printf("PIO SPI loopback PASS\r\n");
    /* Leave the SM waiting at PULL with CS high and SCK low. */
    return PIO_OK;
}

#else
#include "gpio_demo.pio.h"
#include "xtime_l.h"

static int run_demo(PIO pio, uint sm)
{
    const uint pin = 0; /* J10-8, Y16. */
    const uint32_t mask = 1u << pin;
    int offset = pio_add_program(pio, &gpio_demo_program);
    if (offset < 0) {
        return offset;
    }

    pio_sm_config config = gpio_demo_program_get_default_config((uint)offset);
    sm_config_set_set_pins(&config, pin, 1);
    sm_config_set_clkdiv_int_frac(&config, 12500, 0); /* 50 MHz / 12500 / 4 = 1 kHz. */
    int status = pio_sm_init(pio, sm, (uint)offset, &config);
    if (status != PIO_OK) {
        return status;
    }
    status = pio_sm_set_pins_with_mask(pio, sm, 0, mask);
    if (status != PIO_OK) {
        return status;
    }
    status = pio_sm_set_consecutive_pindirs(pio, sm, pin, 1, true);
    if (status != PIO_OK || (pio_get_gpio_oe(pio) & mask) == 0) {
        return PIO_ESTATE;
    }
    pio_sm_set_enabled(pio, sm, true);

    /* Read back both levels from PL while the state machine runs autonomously. */
    uint seen = 0;
    XTime start, now;
    XTime_GetTime(&start);
    do {
        seen |= (pio_get_gpio_out(pio) & mask) ? 2u : 1u;
        if (seen == 3u) {
            xil_printf("PIO GPIO PASS. SM%u IMEM %d, J10-8 at 1 kHz.\r\n", sm, offset);
            return PIO_OK;
        }
        XTime_GetTime(&now);
    } while (now - start < COUNTS_PER_SECOND / 100u);
    return PIO_ETIMEOUT;
}
#endif

int main(void)
{
    xil_printf("\r\nAX7020 PIO demo\r\n");
    for (uint sm = 0; sm < 4; ++sm) {
        pio_sm_set_enabled(pio0, sm, false);
        pio_sm_restart(pio0, sm);
    }
    pio_clear_instruction_memory(pio0);

    int status = run_demo(pio0, DEMO_SM);
    if (status != PIO_OK) {
        pio_sm_set_enabled(pio0, DEMO_SM, false);
#ifdef PIO_DEMO_SPI
        /* Finish with CS released even if the transfer stopped mid-frame. */
        (void)pio_sm_set_pins_with_mask(pio0, DEMO_SM, 1u << CS, (1u << SCK) | (1u << CS));
#endif
        xil_printf("PIO demo FAIL (%d)\r\n", status);
        return 1;
    }

    for (;;) {
        __asm__ volatile ("wfi");
    }
}
