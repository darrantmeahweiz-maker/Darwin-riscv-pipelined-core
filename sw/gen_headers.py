#!/usr/bin/env python3
"""Generate sw/crc_lut.h and sw/ecg_data.h (synthetic 360 Hz ECG or real MIT-BIH CSV)."""
import argparse
import csv
import math
from pathlib import Path


def make_lut(width: int, poly: int) -> list[int]:
    mask = (1 << width) - 1
    top = 1 << (width - 1)
    tbl = []
    for b in range(256):
        c = b << (width - 8)
        for _ in range(8):
            c = (((c << 1) ^ poly) if (c & top) else (c << 1)) & mask
        tbl.append(c)
    return tbl


def make_synthetic_ecg_360() -> list[int]:
    """Synthetic MIT-BIH-scale 11-bit ADC waveform (baseline=1024, 200 counts/mV, 0.8 Hz + 50 Hz noise)."""
    samples = []
    for n in range(360):
        t = n / 360.0
        val = 1024.0 + 18.0 * math.sin(2.0 * math.pi * 0.8 * t) + 12.0 * math.sin(2.0 * math.pi * 50.0 * t)
        for c in (90, 290):
            dt = (n - c) / 360.0
            val += 30.0 * math.exp(-((dt + 0.14) / 0.025) ** 2)
            val += -35.0 * math.exp(-((dt + 0.022) / 0.008) ** 2)
            val += 280.0 * math.exp(-(dt / 0.010) ** 2)
            val += -65.0 * math.exp(-((dt - 0.024) / 0.009) ** 2)
            val += 70.0 * math.exp(-((dt - 0.20) / 0.045) ** 2)
        samples.append(max(0, min(2047, int(round(val)))))
    return samples


def load_csv_ecg(csv_path: str, col: int, offset: int, length: int) -> list[int]:
    if length % 2 != 0:
        raise ValueError("--len must be even for 2-sample uint32_t packing")
    vals = []
    with open(csv_path, newline="") as f:
        for row in csv.reader(f):
            if not row:
                continue
            try:
                vals.append(int(round(float(row[col].strip()))))
            except (ValueError, IndexError):
                continue
    if len(vals) < offset + length:
        raise ValueError(f"Need >= {offset + length} numeric samples in col {col}, found {len(vals)}")
    return [max(0, min(65535, v)) for v in vals[offset : offset + length]]


def fmt_array(vals: list[int], fmt: str, per_line: int = 8) -> str:
    return ",\n".join(
        "    " + ", ".join(fmt.format(v) for v in vals[i : i + per_line])
        for i in range(0, len(vals), per_line)
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", default=".")
    ap.add_argument("--csv", default=None, help="Optional MIT-BIH CSV file (overrides synthetic placeholder)")
    ap.add_argument("--col", type=int, default=1, help="Column index for MLII sample in CSV")
    ap.add_argument("--offset", type=int, default=0, help="Starting sample offset in CSV")
    ap.add_argument("--len", type=int, default=1080, help="Number of samples to extract from CSV (even)")
    args = ap.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    lut8 = make_lut(8, 0x07)
    lut16 = make_lut(16, 0x8005)
    lut32 = make_lut(32, 0x04C11DB7)

    (out_dir / "crc_lut.h").write_text(
        "#ifndef CRC_LUT_H\n#define CRC_LUT_H\n#include <stdint.h>\n\n"
        "static const uint8_t CRC8_LUT[256] = {\n" + fmt_array(lut8, "0x{:02X}u", 12) + "\n};\n\n"
        "static const uint16_t CRC16_LUT[256] = {\n" + fmt_array(lut16, "0x{:04X}u", 8) + "\n};\n\n"
        "static const uint32_t CRC32_LUT[256] = {\n" + fmt_array(lut32, "0x{:08X}u", 6) + "\n};\n\n"
        "#endif\n"
    )

    if args.csv:
        ecg = load_csv_ecg(args.csv, args.col, args.offset, args.len)
        src_note = f"Loaded from CSV: {args.csv} (col={args.col}, offset={args.offset}, len={args.len})"
    else:
        ecg = make_synthetic_ecg_360()
        src_note = "Synthetic MIT-BIH-scale 360 Hz placeholder (pass --csv for real PhysioNet Record 100/119)"

    num_samples = len(ecg)
    num_words = num_samples // 2
    pkt_be = []
    for i in range(0, num_samples, 2):
        w_le = ((ecg[i + 1] & 0xFFFF) << 16) | (ecg[i] & 0xFFFF)
        w_be = (
            ((w_le & 0xFF) << 24)
            | (((w_le >> 8) & 0xFF) << 16)
            | (((w_le >> 16) & 0xFF) << 8)
            | ((w_le >> 24) & 0xFF)
        )
        pkt_be.append(w_be)

    fir_h = [1, 3, 6, 10, 15, 19, 20, 19, 15, 10, 6, 3, 1]

    (out_dir / "ecg_data.h").write_text(
        f"#ifndef ECG_DATA_H\n#define ECG_DATA_H\n#include <stdint.h>\n\n"
        f"/* Source: {src_note} */\n"
        f"#define ECG_NUM_SAMPLES {num_samples}u\n"
        f"#define ECG_NUM_WORDS   {num_words}u\n"
        f"#define ECG_FIR_TAPS    13u\n\n"
        f"static const int32_t ECG_FIR_COEFF[ECG_FIR_TAPS] = {{\n"
        f"    " + ", ".join(str(c) for c in fir_h) + "\n};\n\n"
        f"static const uint32_t ECG_PKT_BE[ECG_NUM_WORDS] = {{\n"
        + fmt_array(pkt_be, "0x{:08X}u", 6)
        + "\n};\n\n#endif\n"
    )
    print(f"[gen_headers] Generated crc_lut.h and ecg_data.h ({num_samples} samples; {src_note})")


if __name__ == "__main__":
    main()