#ifndef XICRC_H
#define XICRC_H

#include <stdint.h>
#include "crc_lut.h"

/* =========================================================================
 * MMIO Map (matches tb/tb_Bench.v & rtl/UART_TX.v)
 * ========================================================================= */
#define MMIO_UART_TX    ((volatile uint32_t *)0x30000000u)
#define MMIO_TOHOST     ((volatile uint32_t *)0x30000010u)
#define MMIO_ROI_START  ((volatile uint32_t *)0x30000020u)
#define MMIO_ROI_END    ((volatile uint32_t *)0x30000024u)
#define MMIO_ROI_VAL    ((volatile uint32_t *)0x30000028u)

static inline void mmio_putc(char c) {
    *MMIO_UART_TX = (uint32_t)(uint8_t)c;
}

static inline void mmio_puts(const char *s) {
    while (*s) mmio_putc(*s++);
}

static inline void mmio_roi_start(uint32_t tag) {
    asm volatile("" ::: "memory");
    *MMIO_ROI_START = tag;
    asm volatile("" ::: "memory");
}

static inline void mmio_roi_end(uint32_t tag, uint32_t val) {
    /* Force 'val' to complete before ROI_END freezes cycle/instruction counters */
    asm volatile("" : "+r"(val) :: "memory");
    *MMIO_ROI_END = tag;
    *MMIO_ROI_VAL = val;
    asm volatile("" ::: "memory");
}

/* =========================================================================
 * Custom & Standard Extension Intrinsics (.insn matches Control_Unit.v)
 * ========================================================================= */
/* Xicrc: op=0x33, funct7=0x40, funct3=0/1/2 (MSB-first, 32-bit word + seed) */
static inline uint32_t rv_crc8(uint32_t data, uint32_t seed) {
    uint32_t res;
    asm volatile(".insn r 0x33, 0, 0x40, %0, %1, %2" : "=r"(res) : "r"(data), "r"(seed));
    return res;
}
static inline uint32_t rv_crc16(uint32_t data, uint32_t seed) {
    uint32_t res;
    asm volatile(".insn r 0x33, 1, 0x40, %0, %1, %2" : "=r"(res) : "r"(data), "r"(seed));
    return res;
}
static inline uint32_t rv_crc32(uint32_t data, uint32_t seed) {
    uint32_t res;
    asm volatile(".insn r 0x33, 2, 0x40, %0, %1, %2" : "=r"(res) : "r"(data), "r"(seed));
    return res;
}

/* Zmmul: op=0x33, funct7=0x01, funct3=0/1/2/3 */
static inline int32_t rv_mul(int32_t a, int32_t b) {
    int32_t res;
    asm volatile(".insn r 0x33, 0, 0x01, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline int32_t rv_mulh(int32_t a, int32_t b) {
    int32_t res;
    asm volatile(".insn r 0x33, 1, 0x01, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline int32_t rv_mulhsu(int32_t a, uint32_t b) {
    int32_t res;
    asm volatile(".insn r 0x33, 2, 0x01, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline uint32_t rv_mulhu(uint32_t a, uint32_t b) {
    uint32_t res;
    asm volatile(".insn r 0x33, 3, 0x01, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}

/* Zbc: op=0x33, funct7=0x05, funct3=1/2/3 */
static inline uint32_t rv_clmul(uint32_t a, uint32_t b) {
    uint32_t res;
    asm volatile(".insn r 0x33, 1, 0x05, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline uint32_t rv_clmulr(uint32_t a, uint32_t b) {
    uint32_t res;
    asm volatile(".insn r 0x33, 2, 0x05, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline uint32_t rv_clmulh(uint32_t a, uint32_t b) {
    uint32_t res;
    asm volatile(".insn r 0x33, 3, 0x05, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}

/* Zbb (all 8 implemented ops in rtl/BITMANIP.v) */
static inline uint32_t rv_clz(uint32_t a) {
    uint32_t res;
    asm volatile(".insn i 0x13, 1, %0, %1, 0x600" : "=r"(res) : "r"(a));
    return res;
}
static inline uint32_t rv_ctz(uint32_t a) {
    uint32_t res;
    asm volatile(".insn i 0x13, 1, %0, %1, 0x601" : "=r"(res) : "r"(a));
    return res;
}
static inline uint32_t rv_cpop(uint32_t a) {
    uint32_t res;
    asm volatile(".insn i 0x13, 1, %0, %1, 0x602" : "=r"(res) : "r"(a));
    return res;
}
static inline uint32_t rv_rev8(uint32_t a) {
    uint32_t res;
    asm volatile(".insn i 0x13, 5, %0, %1, 0x698" : "=r"(res) : "r"(a));
    return res;
}
static inline uint32_t rv_rol(uint32_t a, uint32_t b) {
    uint32_t res;
    asm volatile(".insn r 0x33, 1, 0x30, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline uint32_t rv_ror(uint32_t a, uint32_t b) {
    uint32_t res;
    asm volatile(".insn r 0x33, 5, 0x30, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline int32_t rv_min(int32_t a, int32_t b) {
    int32_t res;
    asm volatile(".insn r 0x33, 4, 0x05, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}
static inline int32_t rv_max(int32_t a, int32_t b) {
    int32_t res;
    asm volatile(".insn r 0x33, 6, 0x05, %0, %1, %2" : "=r"(res) : "r"(a), "r"(b));
    return res;
}

/* =========================================================================
 * Pure RV32I Software Fallbacks (zero libgcc dependency)
 * ========================================================================= */
static inline int32_t sw_mul32(int32_t a, int32_t b) {
    uint32_t ua = (uint32_t)a;
    uint32_t ub = (uint32_t)b;
    uint32_t acc = 0u;
    while (ub) {
        if (ub & 1u) acc += ua;
        ua <<= 1;
        ub >>= 1;
    }
    return (int32_t)acc;
}

static inline uint32_t sw_rev8(uint32_t a) {
    return ((a & 0x000000FFu) << 24) |
           ((a & 0x0000FF00u) <<  8) |
           ((a & 0x00FF0000u) >>  8) |
           ((a & 0xFF000000u) >> 24);
}

static inline int32_t sw_min(int32_t a, int32_t b) { return (a < b) ? a : b; }
static inline int32_t sw_max(int32_t a, int32_t b) { return (a > b) ? a : b; }

/* =========================================================================
 * 4-Tier MSB-First Word CRC Primitives (bit-exact across all 4 tiers!)
 * ========================================================================= */
/* Tier 1: Bit-by-bit SW */
static inline uint32_t crc8_sw_bit(uint32_t data, uint32_t seed) {
    uint32_t c = seed & 0xFFu;
    for (int i = 31; i >= 0; --i) {
        uint32_t inv = ((c >> 7) ^ (data >> i)) & 1u;
        c = ((c << 1) & 0xFFu) ^ (inv ? 0x07u : 0u);
    }
    return c;
}
static inline uint32_t crc16_sw_bit(uint32_t data, uint32_t seed) {
    uint32_t c = seed & 0xFFFFu;
    for (int i = 31; i >= 0; --i) {
        uint32_t inv = ((c >> 15) ^ (data >> i)) & 1u;
        c = ((c << 1) & 0xFFFFu) ^ (inv ? 0x8005u : 0u);
    }
    return c;
}
static inline uint32_t crc32_sw_bit(uint32_t data, uint32_t seed) {
    uint32_t c = seed;
    for (int i = 31; i >= 0; --i) {
        uint32_t inv = ((c >> 31) ^ (data >> i)) & 1u;
        c = (c << 1) ^ (inv ? 0x04C11DB7u : 0u);
    }
    return c;
}

/* Tier 2: 256-entry LUT SW (big-endian byte order, matches MSB-first RTL) */
static inline uint32_t crc8_sw_lut(uint32_t w, uint32_t seed) {
    uint32_t c = seed & 0xFFu;
    c = CRC8_LUT[c ^ ((w >> 24) & 0xFFu)];
    c = CRC8_LUT[c ^ ((w >> 16) & 0xFFu)];
    c = CRC8_LUT[c ^ ((w >>  8) & 0xFFu)];
    c = CRC8_LUT[c ^ ( w        & 0xFFu)];
    return c;
}
static inline uint32_t crc16_sw_lut(uint32_t w, uint32_t seed) {
    uint32_t c = seed & 0xFFFFu;
    c = CRC16_LUT[((c >> 8) ^ ((w >> 24) & 0xFFu)) & 0xFFu] ^ ((c << 8) & 0xFFFFu);
    c = CRC16_LUT[((c >> 8) ^ ((w >> 16) & 0xFFu)) & 0xFFu] ^ ((c << 8) & 0xFFFFu);
    c = CRC16_LUT[((c >> 8) ^ ((w >>  8) & 0xFFu)) & 0xFFu] ^ ((c << 8) & 0xFFFFu);
    c = CRC16_LUT[((c >> 8) ^ ( w        & 0xFFu)) & 0xFFu] ^ ((c << 8) & 0xFFFFu);
    return c & 0xFFFFu;
}
static inline uint32_t crc32_sw_lut(uint32_t w, uint32_t seed) {
    uint32_t c = seed;
    c = CRC32_LUT[((c >> 24) ^ ((w >> 24) & 0xFFu)) & 0xFFu] ^ (c << 8);
    c = CRC32_LUT[((c >> 24) ^ ((w >> 16) & 0xFFu)) & 0xFFu] ^ (c << 8);
    c = CRC32_LUT[((c >> 24) ^ ((w >>  8) & 0xFFu)) & 0xFFu] ^ (c << 8);
    c = CRC32_LUT[((c >> 24) ^ ( w        & 0xFFu)) & 0xFFu] ^ (c << 8);
    return c;
}

/* Tier 3: Optimal Zbc GF(2) Barrett Reduction (low 32 bits of floor(x^(32+W)/P)) */
static inline uint32_t crc8_zbc(uint32_t w, uint32_t seed) {
    uint32_t x = ((seed & 0xFFu) << 24) ^ w;
    uint32_t q = x ^ rv_clmulh(x, 0x07156A16u);
    return rv_clmul(q, 0x07u) & 0xFFu;
}
static inline uint32_t crc16_zbc(uint32_t w, uint32_t seed) {
    uint32_t x = ((seed & 0xFFFFu) << 16) ^ w;
    uint32_t q = x ^ rv_clmulh(x, 0xFFFBFFE7u);
    return rv_clmul(q, 0x8005u) & 0xFFFFu;
}
static inline uint32_t crc32_zbc(uint32_t w, uint32_t seed) {
    uint32_t x = seed ^ w;
    uint32_t q = x ^ rv_clmulh(x, 0x04D101DFu);
    return rv_clmul(q, 0x04C11DB7u);
}

#endif