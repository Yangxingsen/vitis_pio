#ifndef ZYNQ_PIO_PROGRAM_H
#define ZYNQ_PIO_PROGRAM_H

#include "hardware/pio.h"

/* The original project's *_generated.h has already relocated its JMPs. */
#ifdef __cplusplus
extern "C" {
#endif
int pio_program_load(PIO pio, const pio_program_t *program);
#ifdef __cplusplus
}
#endif

#endif
