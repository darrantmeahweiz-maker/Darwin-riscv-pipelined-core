#!/usr/bin/env python3
"""Verify fixed-point ECG accuracy (SNR vs float64, bit-growth, R-peak matching)."""
import argparse
import csv
import math


FIR_H = [1, 3, 6, 10, 15, 19, 20, 19, 15, 10, 6, 3, 1]  # sum=128 (>>7)


def sw_udiv32(num: int, den: int) -> int:
    if den == 0:
        return 0
    q = rem = 0
    for i in range(31, -1, -1):
        rem = ((rem << 1) | ((num >> i) & 1)) & 0xFFFFFFFF
        if rem >= den:
            rem -= den
            q |= 1 << i
    return q


def crc16_word(w: int, seed: int) -> int:
    c = seed & 0xFFFF
    for i in range(31, -1, -1):
        inv = ((c >> 15) ^ (w >> i)) & 1
        c = (((c << 1) & 0xFFFF) ^ (0x8005 if inv else 0)) & 0xFFFF
    return c


def load_csv(path: str, col: int, offset: int, length: int) -> list[int]:
    vals = []
    with open(path, newline="") as f:
        for row in csv.reader(f):
            if not row:
                continue
            try:
                vals.append(int(round(float(row[col].strip()))))
            except (ValueError, IndexError):
                continue
    return vals[offset : offset + length]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--csv", required=True)
    ap.add_argument("--col", type=int, default=1)
    ap.add_argument("--offset", type=int, default=0)
    ap.add_argument("--len", type=int, default=1080)
    ap.add_argument("--ref-beats", default="", help="Comma-separated reference beat indices")
    ap.add_argument("--delay", type=int, default=16, help="Causal FIR+deriv+MWI delay (samples)")
    ap.add_argument("--tol", type=int, default=54, help="Beat-match tolerance (54 = +/-150 ms @ 360 Hz)")
    args = ap.parse_args()

    ecg = load_csv(args.csv, args.col, args.offset, args.len)
    n_samp = len(ecg)
    raw_pad = [ecg[0]] * (len(FIR_H) - 1) + ecg

    # Bit-growth check (Le et al. formula)
    l1 = sum(abs(c) for c in FIR_H)
    req_bits = 11 + math.ceil(math.log2(l1))
    print(f"[Bit-Growth] ||K||_1={l1}, 11-bit ECG needs >= {req_bits} bits (fits int32_t)")

    # Stage 2: Fixed-point vs float64 FIR
    bp_fix, bp_flt = [], []
    for n in range(n_samp):
        acc_i = sum(raw_pad[n + len(FIR_H) - 1 - k] * FIR_H[k] for k in range(len(FIR_H)))
        acc_f = sum(raw_pad[n + len(FIR_H) - 1 - k] * (FIR_H[k] / 128.0) for k in range(len(FIR_H)))
        bp_fix.append(acc_i >> 7)
        bp_flt.append(acc_f)

    err_p = sum((xf - xi) ** 2 for xf, xi in zip(bp_flt, bp_fix))
    sig_p = sum(xf * xf for xf in bp_flt)
    mu_f = sum(bp_flt) / n_samp
    ac_p = sum((xf - mu_f) ** 2 for xf in bp_flt)
    print(f"[FIR SNR]    Total={10*math.log10(sig_p/err_p):.2f} dB | AC-only={10*math.log10(ac_p/err_p):.2f} dB")

    # Stage 3-4: Deriv+Sq + MWI + Adaptive R-Peak
    bp0 = bp_fix[0]
    sq = []
    for n in range(n_samp):
        x0 = bp_fix[n]
        x1 = bp_fix[n - 1] if n >= 1 else bp0
        x3 = bp_fix[n - 3] if n >= 3 else bp0
        x4 = bp_fix[n - 4] if n >= 4 else bp0
        d = ((x0 << 1) + x1 - x3 - (x4 << 1)) >> 2
        sq.append(d * d)

    win = [0] * 16
    wsum = widx = 0
    wmin, wmax = 0x7FFFFFFF, -0x80000000
    mwi = []
    for n in range(n_samp):
        wsum -= win[widx]
        win[widx] = sq[n]
        wsum += sq[n]
        widx = (widx + 1) & 15
        m = wsum >> 4
        mwi.append(m)
        wmin = min(wmin, m)
        wmax = max(wmax, m)

    thresh = wmin + ((wmax - wmin) >> 1)
    peaks, last_p = [], -100
    for n in range(1, n_samp - 1):
        if mwi[n] > thresh and mwi[n] >= mwi[n - 1] and mwi[n] >= mwi[n + 1]:
            if n - last_p >= 72:
                peaks.append(n)
                last_p = n

    bpm = 0
    if len(peaks) >= 2:
        bpm_sum = sum(sw_udiv32(21600, peaks[i] - peaks[i - 1]) for i in range(1, len(peaks)))
        bpm = sw_udiv32(bpm_sum, len(peaks) - 1)

    c16 = 0
    for i in range(0, n_samp, 2):
        w = ((bp_fix[i + 1] & 0xFFFF) << 16) | (bp_fix[i] & 0xFFFF)
        c16 = crc16_word(w, c16)
    c16 = crc16_word((len(peaks) << 16) | (thresh & 0xFFFF), c16)
    c16 = crc16_word(((peaks[1] if len(peaks) > 1 else 0) << 16) | (peaks[0] if peaks else 0), c16)

    print(f"[Checksums]  S1=0x{sum(ecg)&0xFFFFFFFF:08x} S2=0x{sum(bp_fix)&0xFFFFFFFF:08x} "
          f"S3=0x{sum(sq)&0xFFFFFFFF:08x} S4=0x{((len(peaks)<<16)|(thresh&0xFFFF)):08x} "
          f"S6(BPM)={bpm} (0x{bpm:x}) S5(CRC16)=0x{c16:08x}")
    print(f"[Det Peaks]  raw={peaks} | delay-comp(-{args.delay})={[p - args.delay for p in peaks]}")

    if args.ref_beats.strip():
        refs = [int(x) for x in args.ref_beats.split(",") if x.strip()]
        used = set()
        tp = 0
        matches = []
        for r in refs:
            best = None
            for idx, p in enumerate(peaks):
                if idx in used:
                    continue
                err = (p - args.delay) - r
                if abs(err) <= args.tol and (best is None or abs(err) < abs(best[2])):
                    best = (idx, p, err)
            if best:
                used.add(best[0])
                tp += 1
                matches.append((r, best[1], best[2]))
        fn = len(refs) - tp
        fp = len(peaks) - tp
        sens = (tp / len(refs) * 100.0) if refs else 0.0
        ppv = (tp / len(peaks) * 100.0) if peaks else 0.0
        print(f"[Beat Match] TP={tp} FP={fp} FN={fn} | Sens={sens:.1f}% PPV={ppv:.1f}% | pairs(ref,det,err)={matches}")


if __name__ == "__main__":
    main()