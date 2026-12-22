#include <stdint.h>
#include "xicrc.h"
#include "ecg_data.h"

#ifndef CRC_MODE
#define CRC_MODE 1  /* 0=SW bit, 1=SW LUT, 2=Zbc, 3=Xicrc */
#endif

#ifdef ENABLE_ZMMUL
#define ECG_MUL(a, b) rv_mul((a), (b))
#else
#define ECG_MUL(a, b) sw_mul32((a), (b))
#endif

#ifdef ENABLE_ZBB
#define ECG_REV8(x)   rv_rev8((x))
#define ECG_MIN(a, b) rv_min((a), (b))
#define ECG_MAX(a, b) rv_max((a), (b))
#else
#define ECG_REV8(x)   sw_rev8((x))
#define ECG_MIN(a, b) sw_min((a), (b))
#define ECG_MAX(a, b) sw_max((a), (b))
#endif

#define ECG_FS_HZ 360u
#define ECG_NUMER_BPM (60u * ECG_FS_HZ) /* 21600 */

static int32_t  s_raw_pad[ECG_FIR_TAPS - 1 + ECG_NUM_SAMPLES]; /* 12-sample prefix */
static int32_t  s_bp[ECG_NUM_SAMPLES];
static int32_t  s_sq[ECG_NUM_SAMPLES];
static int32_t  s_mwi[ECG_NUM_SAMPLES];
static uint32_t s_tx_pkt[ECG_NUM_WORDS + 2];
static uint32_t s_peaks[32];

/* Restoring 32-bit unsigned software divider (zero libgcc dependency) */
static inline uint32_t sw_udiv32(uint32_t num, uint32_t den) {
    if (den == 0u) return 0u;
    uint32_t q = 0u;
    uint32_t rem = 0u;
    for (int i = 31; i >= 0; --i) {
        rem = (rem << 1) | ((num >> i) & 1u);
        if (rem >= den) {
            rem -= den;
            q |= (1u << i);
        }
    }
    return q;
}

__attribute__((noinline)) static uint32_t stage1_unpack(void) {
    uint32_t out_i = ECG_FIR_TAPS - 1;
    uint32_t sum = 0;
    for (uint32_t i = 0; i < ECG_NUM_WORDS; ++i) {
        uint32_t w = ECG_REV8(ECG_PKT_BE[i]);
        int32_t s0 = (int32_t)(w & 0xFFFFu);
        int32_t s1 = (int32_t)((w >> 16) & 0xFFFFu);
        s_raw_pad[out_i++] = s0;
        s_raw_pad[out_i++] = s1;
        sum += (uint32_t)(s0 + s1);
    }
    int32_t first = s_raw_pad[ECG_FIR_TAPS - 1];
    for (uint32_t p = 0; p < ECG_FIR_TAPS - 1; ++p) {
        s_raw_pad[p] = first;
    }
    return sum;
}

__attribute__((noinline)) static uint32_t stage2_fir(void) {
    int32_t sum = 0;
    for (uint32_t n = 0; n < ECG_NUM_SAMPLES; ++n) {
        int32_t acc = 0;
        for (uint32_t k = 0; k < ECG_FIR_TAPS; ++k) {
            int32_t x = s_raw_pad[n + (ECG_FIR_TAPS - 1) - k];
            acc += ECG_MUL(x, ECG_FIR_COEFF[k]);
        }
        int32_t y = acc >> 7;
        s_bp[n] = y;
        sum += y;
    }
    return (uint32_t)sum;
}

__attribute__((noinline)) static uint32_t stage3_deriv_sq(void) {
    int32_t bp0 = s_bp[0];
    uint32_t sum = 0;
    for (uint32_t n = 0; n < ECG_NUM_SAMPLES; ++n) {
        int32_t x0 = s_bp[n];
        int32_t x1 = (n >= 1u) ? s_bp[n - 1u] : bp0;
        int32_t x3 = (n >= 3u) ? s_bp[n - 3u] : bp0;
        int32_t x4 = (n >= 4u) ? s_bp[n - 4u] : bp0;
        int32_t d  = ((x0 << 1) + x1 - x3 - (x4 << 1)) >> 2;
        int32_t sq = ECG_MUL(d, d);
        s_sq[n] = sq;
        sum += (uint32_t)sq;
    }
    return sum;
}

__attribute__((noinline)) static uint32_t stage4_mwi_peaks(uint32_t *out_npeaks, int32_t *out_thresh) {
    int32_t win[16];
    for (uint32_t i = 0; i < 16u; ++i) win[i] = 0;

    int32_t wsum = 0;
    uint32_t widx = 0;
    int32_t wmin = 0x7FFFFFFF;
    int32_t wmax = -0x7FFFFFFF - 1;

    for (uint32_t n = 0; n < ECG_NUM_SAMPLES; ++n) {
        wsum -= win[widx];
        win[widx] = s_sq[n];
        wsum += s_sq[n];
        widx = (widx + 1u) & 15u;
        int32_t m = wsum >> 4;
        s_mwi[n] = m;
        wmin = ECG_MIN(wmin, m);
        wmax = ECG_MAX(wmax, m);
    }

    int32_t thresh = wmin + ((wmax - wmin) >> 1);
    uint32_t npeaks = 0;
    int32_t last_peak = -100;
    for (uint32_t n = 1u; n < ECG_NUM_SAMPLES - 1u; ++n) {
        if (s_mwi[n] > thresh && s_mwi[n] >= s_mwi[n - 1u] && s_mwi[n] >= s_mwi[n + 1u]) {
            if ((int32_t)n - last_peak >= 72) { /* 200 ms refractory period @ 360 Hz */
                if (npeaks < 32u) s_peaks[npeaks] = n;
                npeaks++;
                last_peak = (int32_t)n;
            }
        }
    }
    *out_npeaks = npeaks;
    *out_thresh = thresh;
    return (npeaks << 16) | (uint32_t)(thresh & 0xFFFF);
}

/* Measure exact software-division cost for rare beat-rate BPM estimation */
__attribute__((noinline)) static uint32_t stage_bpm(uint32_t npeaks) {
    uint32_t stored = (npeaks > 32u) ? 32u : npeaks;
    if (stored < 2u) return 0u;

    uint32_t bpm_sum = 0u;
    uint32_t pairs = stored - 1u;
    for (uint32_t i = 1u; i < stored; ++i) {
        uint32_t rr = s_peaks[i] - s_peaks[i - 1u];
        bpm_sum += sw_udiv32(ECG_NUMER_BPM, rr);
    }
    return sw_udiv32(bpm_sum, pairs);
}

__attribute__((noinline)) static uint32_t stage5_packet_crc(uint32_t npeaks, int32_t thresh) {
    for (uint32_t i = 0; i < ECG_NUM_WORDS; ++i) {
        uint32_t lo = (uint32_t)(s_bp[i << 1] & 0xFFFF);
        uint32_t hi = (uint32_t)(s_bp[(i << 1) + 1u] & 0xFFFF);
        s_tx_pkt[i] = (hi << 16) | lo;
    }
    s_tx_pkt[ECG_NUM_WORDS]      = (npeaks << 16) | (uint32_t)(thresh & 0xFFFF);
    s_tx_pkt[ECG_NUM_WORDS + 1u] = ((npeaks > 1u ? s_peaks[1] : 0u) << 16) | (npeaks > 0u ? s_peaks[0] : 0u);

    uint32_t c16 = 0u;
    for (uint32_t i = 0; i < ECG_NUM_WORDS + 2u; ++i) {
#if CRC_MODE == 0
        c16 = crc16_sw_bit(s_tx_pkt[i], c16);
#elif CRC_MODE == 1
        c16 = crc16_sw_lut(s_tx_pkt[i], c16);
#elif CRC_MODE == 2
        c16 = crc16_zbc(s_tx_pkt[i], c16);
#elif CRC_MODE == 3
        c16 = rv_crc16(s_tx_pkt[i], c16);
#endif
    }
    return c16;
}

int main(void) {
    uint32_t npeaks = 0;
    int32_t  thresh = 0;
    uint32_t r1, r2, r3, r4, r5, r6;

    /* Per-stage profiling ROIs */
    mmio_roi_start(1); r1 = stage1_unpack();                    mmio_roi_end(1, r1);
    mmio_roi_start(2); r2 = stage2_fir();                       mmio_roi_end(2, r2);
    mmio_roi_start(3); r3 = stage3_deriv_sq();                  mmio_roi_end(3, r3);
    mmio_roi_start(4); r4 = stage4_mwi_peaks(&npeaks, &thresh); mmio_roi_end(4, r4);
    mmio_roi_start(6); r6 = stage_bpm(npeaks);                  mmio_roi_end(6, r6);
    mmio_roi_start(5); r5 = stage5_packet_crc(npeaks, thresh);  mmio_roi_end(5, r5);

    /* End-to-end full pipeline ROI (Tag 10, including SW-div BPM) */
    mmio_roi_start(10);
    stage1_unpack();
    stage2_fir();
    stage3_deriv_sq();
    stage4_mwi_peaks(&npeaks, &thresh);
    uint32_t e2e_bpm = stage_bpm(npeaks);
    uint32_t e2e_crc = stage5_packet_crc(npeaks, thresh);
    asm volatile("" :: "r"(e2e_bpm));
    mmio_roi_end(10, e2e_crc);

    uint32_t ref_c16 = 0u;
    for (uint32_t i = 0; i < ECG_NUM_WORDS + 2u; ++i) {
        ref_c16 = crc16_sw_bit(s_tx_pkt[i], ref_c16);
    }

    uint32_t err = 0;
    if (r5 != ref_c16 || e2e_crc != ref_c16) err |= 0x01u;
    if (npeaks == 0u)                        err |= 0x02u;
    if (npeaks >= 2u && (r6 == 0u || e2e_bpm == 0u)) err |= 0x04u;

    mmio_puts(err == 0 ? "ECG_OK\n" : "ECG_FAIL\n");
    return (int)err;
}