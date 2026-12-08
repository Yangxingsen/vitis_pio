#include "w25q64_demo.h"

#ifdef PIO_DEMO_W25Q64
#include "board_spi.h"
#include "pio_program.h"
#include "xil_printf.h"
#include "xtime_l.h"

#include <spi_flash_mode0_generated.h>
#include <string.h>

enum {
    FLASH_SIZE = 8u * 1024u * 1024u,
    FLASH_PAGE_SIZE = 256u,
    FLASH_SECTOR_SIZE = 4096u,
    FLASH_TEST_ADDRESS = FLASH_SIZE - FLASH_SECTOR_SIZE,
    SPI_TIMEOUT_US = 10000u,
    SPI_DIVIDER = 25u, /* 50 MHz / 25 / 4 = 500 kHz within a byte. */

    CMD_READ_ID = 0x9f,
    CMD_READ_STATUS1 = 0x05,
    CMD_READ = 0x03,
    CMD_WRITE_ENABLE = 0x06,
    CMD_PAGE_PROGRAM = 0x02,
    CMD_SECTOR_ERASE = 0x20,
    STATUS_BUSY = 1u << 0,
    STATUS_WEL = 1u << 1,

    FLASH_ID_UNSUPPORTED = 1,
    FLASH_SECTOR_USED = 2,
    FLASH_WRITE_DISABLED = 3,
    FLASH_VERIFY_FAILED = 4
};

struct flash_spi {
    PIO pio;
    uint sm;
};

static XTime timeout_ticks(uint32_t timeout_us)
{
    return ((XTime)COUNTS_PER_SECOND * timeout_us + 999999u) / 1000000u;
}

/* The first FIFO word is the number of bytes minus one. All bytes then run
 * under the same CSn assertion, including the clocks for any received data. */
static int spi_frame(const struct flash_spi *spi, const uint8_t *header, uint header_len,
                     const uint8_t *tx, uint8_t *rx, uint data_len)
{
    uint length = header_len + data_len;
    int status = pio_sm_put_timeout_us(spi->pio, spi->sm, length - 1u, SPI_TIMEOUT_US);
    if (status != PIO_OK) {
        return status;
    }

    for (uint i = 0; i < length; ++i) {
        uint32_t outgoing = 0xff;
        if (i < header_len) {
            outgoing = header[i];
        } else if (tx) {
            outgoing = tx[i - header_len];
        }
        status = pio_sm_put_timeout_us(spi->pio, spi->sm, outgoing << 24, SPI_TIMEOUT_US);
        if (status != PIO_OK) {
            return status;
        }
        uint32_t incoming;
        status = pio_sm_get_timeout_us(spi->pio, spi->sm, &incoming, SPI_TIMEOUT_US);
        if (status != PIO_OK) {
            return status;
        }
        if (rx && i >= header_len) {
            rx[i - header_len] = (uint8_t)incoming;
        }
    }

    /* Autopush precedes the final falling SCK edge and rising CSn edge. */
    const uint32_t idle_mask = (1u << SPI_SCK) | (1u << SPI_CSN);
    XTime start, now;
    XTime_GetTime(&start);
    do {
        if ((pio_get_gpio_out(spi->pio) & idle_mask) == (1u << SPI_CSN)) {
            return PIO_OK;
        }
        XTime_GetTime(&now);
    } while (now - start < timeout_ticks(SPI_TIMEOUT_US));
    return PIO_ETIMEOUT;
}

static int flash_addressed_frame(const struct flash_spi *spi, uint8_t command, uint32_t address,
                                 const uint8_t *tx, uint8_t *rx, uint length)
{
    const uint8_t header[] = {command, (uint8_t)(address >> 16),
                              (uint8_t)(address >> 8), (uint8_t)address};
    return spi_frame(spi, header, sizeof header, tx, rx, length);
}

static int flash_read(const struct flash_spi *spi, uint32_t address, uint8_t *data, uint length)
{
    if (address >= FLASH_SIZE || length > FLASH_SIZE - address) {
        return PIO_EINVAL;
    }
    return flash_addressed_frame(spi, CMD_READ, address, NULL, data, length);
}

static int flash_read_status(const struct flash_spi *spi, uint8_t *status1)
{
    const uint8_t command = CMD_READ_STATUS1;
    return spi_frame(spi, &command, 1, NULL, status1, 1);
}

static int flash_wait_ready(const struct flash_spi *spi, uint32_t timeout_us)
{
    const XTime limit = timeout_ticks(timeout_us);
    XTime start, now;
    XTime_GetTime(&start);
    do {
        uint8_t status1;
        int status = flash_read_status(spi, &status1);
        if (status != PIO_OK || !(status1 & STATUS_BUSY)) {
            return status;
        }
        XTime_GetTime(&now);
    } while (now - start < limit);
    return PIO_ETIMEOUT;
}

static int flash_write_command(const struct flash_spi *spi, uint8_t command, uint32_t address,
                               const uint8_t *data, uint length, uint32_t timeout_us)
{
    const uint8_t write_enable = CMD_WRITE_ENABLE;
    int status = spi_frame(spi, &write_enable, 1, NULL, NULL, 0);
    if (status != PIO_OK) {
        return status;
    }
    uint8_t status1;
    status = flash_read_status(spi, &status1);
    if (status != PIO_OK) {
        return status;
    }
    if (!(status1 & STATUS_WEL) || (status1 & STATUS_BUSY)) {
        xil_printf("WREN failed, SR1=%02x\r\n", (uint)status1);
        return FLASH_WRITE_DISABLED;
    }

    status = flash_addressed_frame(spi, command, address, data, NULL, length);
    return status == PIO_OK ? flash_wait_ready(spi, timeout_us) : status;
}

static int flash_program_page(const struct flash_spi *spi, uint32_t address,
                              const uint8_t *data, uint length)
{
    if (address >= FLASH_SIZE || !length || length > FLASH_PAGE_SIZE - address % FLASH_PAGE_SIZE) {
        return PIO_EINVAL;
    }
    return flash_write_command(spi, CMD_PAGE_PROGRAM, address, data, length, 100000u);
}

static int flash_erase_sector(const struct flash_spi *spi, uint32_t address)
{
    if (address >= FLASH_SIZE || address % FLASH_SECTOR_SIZE) {
        return PIO_EINVAL;
    }
    return flash_write_command(spi, CMD_SECTOR_ERASE, address, NULL, 0, 1000000u);
}

static void print_bytes(const uint8_t *data, uint length)
{
    for (uint i = 0; i < length; ++i) {
        xil_printf(" %02x", (uint)data[i]);
    }
    xil_printf("\r\n");
}

static int read_test_address(const struct flash_spi *spi)
{
    uint8_t data[16];
    int status = flash_read(spi, FLASH_TEST_ADDRESS, data, sizeof data);
    if (status == PIO_OK) {
        xil_printf("Read 0x%06x", (uint)FLASH_TEST_ADDRESS);
        print_bytes(data, sizeof data);
    }
    return status;
}

static int check_test_sector_blank(const struct flash_spi *spi)
{
    uint8_t data[64];
    for (uint offset = 0; offset < FLASH_SECTOR_SIZE; offset += sizeof data) {
        uint32_t address = FLASH_TEST_ADDRESS + offset;
        int status = flash_read(spi, address, data, sizeof data);
        if (status != PIO_OK) {
            return status;
        }
        for (uint i = 0; i < sizeof data; ++i) {
            if (data[i] != 0xff) {
                xil_printf("0x%06x contains %02x\r\n", (uint)(address + i), (uint)data[i]);
                return FLASH_SECTOR_USED;
            }
        }
    }
    return PIO_OK;
}

static int test_flash_write(const struct flash_spi *spi)
{
    static const uint8_t expected[] = {0xa5, 0x5a, 0x00, 0xff, 0x12, 0x34, 0x56, 0x78,
                                       0xde, 0xad, 0xbe, 0xef, 0x81, 0x7e, 0xc3, 0x3c};
    uint8_t readback[sizeof expected];

    xil_printf("Checking 4 KiB at 0x%06x\r\n", (uint)FLASH_TEST_ADDRESS);
    int status = check_test_sector_blank(spi);
    if (status != PIO_OK) {
        if (status == FLASH_SECTOR_USED) {
            xil_printf("Write test skipped: test sector contains data.\r\n");
        }
        return status;
    }

    status = flash_program_page(spi, FLASH_TEST_ADDRESS, expected, sizeof expected);
    if (status != PIO_OK) {
        return status;
    }
    status = flash_read(spi, FLASH_TEST_ADDRESS, readback, sizeof readback);
    if (status != PIO_OK) {
        return status;
    }
    xil_printf("Programmed");
    print_bytes(expected, sizeof expected);
    xil_printf("Read back ");
    print_bytes(readback, sizeof readback);
    if (memcmp(expected, readback, sizeof expected) != 0) {
        xil_printf("Page program verification failed.\r\n");
        return FLASH_VERIFY_FAILED;
    }

    /* The full sector was blank before the test. Restore it for the next run. */
    status = flash_erase_sector(spi, FLASH_TEST_ADDRESS);
    if (status != PIO_OK) {
        return status;
    }
    status = check_test_sector_blank(spi);
    if (status == FLASH_SECTOR_USED) {
        xil_printf("Sector erase verification failed.\r\n");
        return FLASH_VERIFY_FAILED;
    }
    if (status == PIO_OK) {
        xil_printf("W25Q64 READ/PROGRAM/ERASE PASS (test sector restored)\r\n");
    }
    return status;
}

int w25q64_demo_run(PIO pio, uint sm)
{
    const pio_program_t program = {
        .instructions = spi_flash_mode0_instructions,
        .length = SPI_FLASH_MODE0_LENGTH,
        .origin = SPI_FLASH_MODE0_ORIGIN,
        .pio_version = SPI_FLASH_MODE0_PIO_VERSION,
    };
    int status = pio_program_load(pio, &program);
    if (status != PIO_OK) {
        return status;
    }
    pio_sm_config config = pio_get_default_sm_config();
    sm_config_set_wrap(&config, SPI_FLASH_MODE0_WRAP_BOTTOM, SPI_FLASH_MODE0_WRAP_TOP);
    sm_config_set_sideset(&config, SPI_FLASH_MODE0_SIDESET_COUNT,
                          SPI_FLASH_MODE0_SIDESET_OPTIONAL, SPI_FLASH_MODE0_SIDESET_PINDIRS);
    status = board_spi_start(pio, sm, (uint)program.origin, config, SPI_DIVIDER);
    if (status != PIO_OK) {
        return status;
    }
    xil_printf("PIO SM%u loaded %u generated instructions at IMEM %u, wrap %u..%u\r\n",
               sm, (uint)program.length, (uint)program.origin,
               SPI_FLASH_MODE0_WRAP_BOTTOM, SPI_FLASH_MODE0_WRAP_TOP);

    const struct flash_spi spi = {pio, sm};
    const uint8_t command = CMD_READ_ID;
    uint8_t id[3];
    xil_printf("W25Q64 via PIO SPI Mode 0, 500 kHz\r\n");
    status = spi_frame(&spi, &command, 1, NULL, id, sizeof id);
    if (status != PIO_OK) {
        return status;
    }
    xil_printf("JEDEC ID");
    print_bytes(id, sizeof id);
    if (id[0] != 0xef || (id[1] != 0x40 && id[1] != 0x70) || id[2] != 0x17) {
        xil_printf("Expected EF 40 17 or EF 70 17 for the 3.3 V flash demo.\r\n");
        return FLASH_ID_UNSUPPORTED;
    }

    status = flash_wait_ready(&spi, 1000000u);
    if (status == PIO_OK) {
        status = read_test_address(&spi);
    }
    if (status != PIO_OK) {
        return status;
    }

    xil_printf("R = read again, W = write, verify and restore a blank test sector\r\n");
    for (;;) {
        char key = inbyte();
        if (key == 'r' || key == 'R') {
            status = read_test_address(&spi);
        } else if (key == 'w' || key == 'W') {
            status = test_flash_write(&spi);
        } else {
            continue;
        }
        if (status < PIO_OK) {
            return status;
        }
        if (status != PIO_OK) {
            xil_printf("W25Q64 operation failed (%d)\r\n", status);
        }
    }
}
#endif
