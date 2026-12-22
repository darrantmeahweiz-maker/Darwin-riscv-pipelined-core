#include <stdint.h>
#include "xicrc.h"

#define NUM_ADC_FRAMES 128u
#define GOLD_UNPACK24  0xFFFF7C00u

#ifdef ENABLE_ZBB
#define K_REV8(x) rv_rev8((x))
#else
#define K_REV8(x) sw_rev8((x))
#endif

static uint32_t s_spi_be[NUM_ADC_FRAMES];
static int32_t  s_adc_s24[NUM_ADC_FRAMES];

__attribute__((noinline)) static uint32_t run_unpack24(void) {
    uint32_t sum = 0u;
    for (uint32_t i = 0u; i < NUM_ADC_FRAMES; ++i) {
        int32_t sample = ((int32_t)K_REV8(s_spi_be[i])) >> 8;
        s_adc_s24[i] = sample;
        sum += (uint32_t)sample;
    }
    return sum;
}

int main(void) {
    /* Generate deterministic signed 24-bit big-endian SPI frames (zero mul) */
    for (uint32_t i = 0u; i < NUM_ADC_FRAMES; ++i) {
        int32_t mag = (int32_t)(((i & 0x3Fu) << 9) | ((i & 0x07u) << 4));
        int32_t val = (i & 1u) ? -mag : mag;
        uint32_t u24 = (uint32_t)val & 0x00FFFFFFu;
        s_spi_be[i] = (0xC0u << 24)
                    | ((u24 & 0xFFu) << 16)
                    | (((u24 >> 8) & 0xFFu) << 8)
                    | ((u24 >> 16) & 0xFFu);
    }

    mmio_roi_start(30);
    uint32_t chk = run_unpack24();
    mmio_roi_end(30, chk);

    uint32_t err = (chk == GOLD_UNPACK24) ? 0u : 1u;
    mmio_puts(err == 0u ? "UNPACK24_OK\n" : "UNPACK24_FAIL\n");
    return (int)err;
}