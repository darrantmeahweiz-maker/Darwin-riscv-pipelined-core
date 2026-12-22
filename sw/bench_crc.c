#include <stdint.h>
#include "xicrc.h"

#define PAYLOAD_WORDS 64u
#define GOLD_CRC8     0xD6u
#define GOLD_CRC16    0xD5EEu
#define GOLD_CRC32    0xD580E7CBu

static uint32_t payload[PAYLOAD_WORDS];

__attribute__((noinline)) static uint32_t run_t1_c8(void)  { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc8_sw_bit(payload[i],c);  return c; }
__attribute__((noinline)) static uint32_t run_t1_c16(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc16_sw_bit(payload[i],c); return c; }
__attribute__((noinline)) static uint32_t run_t1_c32(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc32_sw_bit(payload[i],c); return c; }

__attribute__((noinline)) static uint32_t run_t2_c8(void)  { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc8_sw_lut(payload[i],c);  return c; }
__attribute__((noinline)) static uint32_t run_t2_c16(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc16_sw_lut(payload[i],c); return c; }
__attribute__((noinline)) static uint32_t run_t2_c32(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc32_sw_lut(payload[i],c); return c; }

#ifdef ENABLE_ZBC
__attribute__((noinline)) static uint32_t run_t3_c8(void)  { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc8_zbc(payload[i],c);  return c; }
__attribute__((noinline)) static uint32_t run_t3_c16(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc16_zbc(payload[i],c); return c; }
__attribute__((noinline)) static uint32_t run_t3_c32(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=crc32_zbc(payload[i],c); return c; }
#endif

#ifdef ENABLE_XICRC
__attribute__((noinline)) static uint32_t run_t4_c8(void)  { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=rv_crc8(payload[i],c);  return c; }
__attribute__((noinline)) static uint32_t run_t4_c16(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=rv_crc16(payload[i],c); return c; }
__attribute__((noinline)) static uint32_t run_t4_c32(void) { uint32_t c=0; for (uint32_t i=0;i<PAYLOAD_WORDS;++i) c=rv_crc32(payload[i],c); return c; }
#endif

int main(void) {
    uint32_t err = 0;

    /* Deterministic 64-word (256-byte) biomedical telemetry payload */
    for (uint32_t i = 0; i < PAYLOAD_WORDS; ++i) {
        uint32_t mult_i = (i << 6) + (i << 3) + i; /* i * 73, zero mul dependency */
        payload[i] = (0xA55A0000u ^ (i * 0x01010101u)) + (mult_i & 0xFFFFu);
    }
    /* Avoid GCC calling __mulsi3 on -march=rv32i above by replacing with shift-add helper */
    for (uint32_t i = 0; i < PAYLOAD_WORDS; ++i) {
        uint32_t rep = (i << 24) | (i << 16) | (i << 8) | i;
        uint32_t m73 = (i << 6) + (i << 3) + i;
        payload[i] = (0xA55A0000u ^ rep) + (m73 & 0xFFFFu);
    }

    uint32_t r;

    /* Tier 1: Bit-by-Bit SW */
    mmio_roi_start(101); r = run_t1_c8();  mmio_roi_end(101, r); if (r != GOLD_CRC8)  err |= 0x01u;
    mmio_roi_start(102); r = run_t1_c16(); mmio_roi_end(102, r); if (r != GOLD_CRC16) err |= 0x02u;
    mmio_roi_start(103); r = run_t1_c32(); mmio_roi_end(103, r); if (r != GOLD_CRC32) err |= 0x04u;

    /* Tier 2: 256-Entry LUT SW */
    mmio_roi_start(201); r = run_t2_c8();  mmio_roi_end(201, r); if (r != GOLD_CRC8)  err |= 0x08u;
    mmio_roi_start(202); r = run_t2_c16(); mmio_roi_end(202, r); if (r != GOLD_CRC16) err |= 0x10u;
    mmio_roi_start(203); r = run_t2_c32(); mmio_roi_end(203, r); if (r != GOLD_CRC32) err |= 0x20u;

#ifdef ENABLE_ZBC
    /* Tier 3: Zbc Carry-Less Multiply Barrett */
    mmio_roi_start(301); r = run_t3_c8();  mmio_roi_end(301, r); if (r != GOLD_CRC8)  err |= 0x40u;
    mmio_roi_start(302); r = run_t3_c16(); mmio_roi_end(302, r); if (r != GOLD_CRC16) err |= 0x40u;
    mmio_roi_start(303); r = run_t3_c32(); mmio_roi_end(303, r); if (r != GOLD_CRC32) err |= 0x40u;
#endif

#ifdef ENABLE_XICRC
    /* Tier 4: Custom Single-Cycle Xicrc */
    mmio_roi_start(401); r = run_t4_c8();  mmio_roi_end(401, r); if (r != GOLD_CRC8)  err |= 0x80u;
    mmio_roi_start(402); r = run_t4_c16(); mmio_roi_end(402, r); if (r != GOLD_CRC16) err |= 0x80u;
    mmio_roi_start(403); r = run_t4_c32(); mmio_roi_end(403, r); if (r != GOLD_CRC32) err |= 0x80u;
#endif

    mmio_puts(err == 0 ? "CRC_OK\n" : "CRC_FAIL\n");
    return (int)err;
}