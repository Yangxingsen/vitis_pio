#include "board_spi.h"

int board_spi_start(PIO pio, uint sm, uint entry, pio_sm_config config, uint16_t divider)
{
    const uint32_t outputs = (1u << SPI_SCK) | (1u << SPI_MOSI) | (1u << SPI_CSN);
    sm_config_set_sideset_pins(&config, SPI_SCK);
    sm_config_set_out_pins(&config, SPI_MOSI, 1);
    sm_config_set_in_pins(&config, SPI_MISO);
    sm_config_set_set_pins(&config, SPI_CSN, 1);
    sm_config_set_out_shift(&config, false, false, 8); /* Explicit PULL, MSB first. */
    sm_config_set_in_shift(&config, false, true, 8);
    sm_config_set_clkdiv_int_frac(&config, divider, 0);

    int status = pio_sm_init(pio, sm, entry, &config);
    if (status == PIO_OK) {
        status = pio_sm_set_consecutive_pindirs(pio, sm, SPI_MISO, 1, false);
    }
    if (status == PIO_OK) {
        status = pio_sm_set_pins_with_mask(pio, sm, 1u << SPI_CSN, outputs);
    }
    if (status == PIO_OK) {
        status = pio_sm_set_consecutive_pindirs(pio, sm, SPI_SCK, 2, true);
    }
    if (status == PIO_OK) {
        status = pio_sm_set_consecutive_pindirs(pio, sm, SPI_CSN, 1, true);
    }
    if (status == PIO_OK) {
        pio_sm_set_enabled(pio, sm, true);
    }
    return status;
}

void board_spi_stop(PIO pio, uint sm)
{
    pio_sm_set_enabled(pio, sm, false);
    (void)pio_sm_set_pins_with_mask(pio, sm, 1u << SPI_CSN,
                                   (1u << SPI_SCK) | (1u << SPI_CSN));
}
