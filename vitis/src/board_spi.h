#ifndef AX7020_PIO_BOARD_SPI_H
#define AX7020_PIO_BOARD_SPI_H

#include "hardware/pio.h"

enum { SPI_SCK = 0, SPI_MOSI = 1, SPI_MISO = 2, SPI_CSN = 3 };

int board_spi_start(PIO pio, uint sm, uint entry, pio_sm_config config, uint16_t divider);
void board_spi_stop(PIO pio, uint sm);

#endif
