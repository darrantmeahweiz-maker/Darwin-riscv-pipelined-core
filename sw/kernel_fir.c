#include <stdint.h>
#include "xicrc.h"
#include "ecg_data.h"

#ifdef ENABLE_ZMMUL
#define K_MUL(a, b) rv_mul((a), (b))
#else
#define K_MUL(a, b) sw_mul32((a), (b))
#endif

static int32_t s_in[ECG_FIR_TAPS - 1 + ECG_NUM_SAMPLES];
static int32_t s_out[ECG_NUM_SAMPLES];

__attribute__((noinline)) static uint32_t run_fir(void) {
    int32_t sum = 0;
    for (uint32_t n = 0; n < ECG_NUM_SAMPLES; ++n) {
        int32_t acc = 0;
        for (uint32_t k = 0; k < ECG_FIR_TAPS; ++k) {
            acc += K_MUL(s_in[n + (ECG_FIR_TAPS - 1u) - k], ECG_FIR_COEFF[k]);
        }
        int32_t y = acc >> 7;
        s_out[n] = y;
        sum += y;
    }
    return (uint32_t)sum;
}

int main(void) {
    /* Load unpacked MIT-BIH / ECG samples (shift-only indexing, zero mul in setup) */
    for (uint32_t i = 0; i < ECG_NUM_WORDS; ++i) {
        uint32_t w = sw_rev8(ECG_PKT_BE[i]);
        s_in[ECG_FIR_TAPS - 1u + (i << 1)]      = (int32_t)(w & 0xFFFFu);
        s_in[ECG_FIR_TAPS - 1u + (i << 1) + 1u] = (int32_t)((w >> 16) & 0xFFFFu);
    }
    int32_t first = s_in[ECG_FIR_TAPS - 1u];
    for (uint32_t p = 0; p < ECG_FIR_TAPS - 1u; ++p) s_in[p] = first;

    mmio_roi_start(20);
    uint32_t chk = run_fir();
    mmio_roi_end(20, chk);

    mmio_puts("FIR_OK\n");
    return 0;
}