/* Generated from software/pio/spi_flash_mode0.pio with official pioasm 2.3.0.
 * Source SHA256: 5611ff4c77625dbed5ed78f5282ed9f1c4f6e662a72cf17af214dfa77c2ecc7a
 * Standalone C export; DO NOT EDIT.
 * The source has no .origin; this export uses load address 0.
 * For another load address, relocate JMP targets and absolute wrap addresses.
 */
#ifndef SPI_FLASH_MODE0_GENERATED_H
#define SPI_FLASH_MODE0_GENERATED_H
#include <stdint.h>

#define SPI_FLASH_MODE0_LENGTH 12u
#define SPI_FLASH_MODE0_ORIGIN 0u
#define SPI_FLASH_MODE0_PIO_VERSION 0u
#define SPI_FLASH_MODE0_WRAP_TARGET 1u
#define SPI_FLASH_MODE0_WRAP 11u
#define SPI_FLASH_MODE0_SIDESET_COUNT 1u
#define SPI_FLASH_MODE0_SIDESET_OPTIONAL 0u
#define SPI_FLASH_MODE0_SIDESET_PINDIRS 0u
#define SPI_FLASH_MODE0_WRAP_BOTTOM (SPI_FLASH_MODE0_ORIGIN + SPI_FLASH_MODE0_WRAP_TARGET)
#define SPI_FLASH_MODE0_WRAP_TOP (SPI_FLASH_MODE0_ORIGIN + SPI_FLASH_MODE0_WRAP)

static const uint16_t spi_flash_mode0_instructions[SPI_FLASH_MODE0_LENGTH] = {
    0xe001, /*  0: set    pins, 1         side 0 */
    0x80a0, /*  1: pull   block           side 0 */
    0xa047, /*  2: mov    y, osr          side 0 */
    0xe100, /*  3: set    pins, 0         side 0 [1] */
    0x80a0, /*  4: pull   block           side 0 */
    0xe027, /*  5: set    x, 7            side 0 */
    0x6101, /*  6: out    pins, 1         side 0 [1] */
    0x5001, /*  7: in     pins, 1         side 1 */
    0x1046, /*  8: jmp    x--, 6          side 1 */
    0xa142, /*  9: nop                    side 0 [1] */
    0x0084, /* 10: jmp    y--, 4          side 0 */
    0xe101, /* 11: set    pins, 1         side 0 [1] */
};

#endif /* SPI_FLASH_MODE0_GENERATED_H */