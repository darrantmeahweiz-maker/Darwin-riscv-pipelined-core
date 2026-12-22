#!/usr/bin/env python3
"""Fetch raw 11-bit digital MLII segments from PhysioNet MIT-BIH (mitdb)."""
import argparse
import csv
from pathlib import Path
import wfdb

BEAT_SYMBOLS = set("NLRBAaJSVrFejnE/fQ?")


def fetch_record(rec: str, sampfrom: int, length: int, out_dir: Path) -> None:
    sampto = sampfrom + length
    record = wfdb.rdrecord(
        rec,
        sampfrom=sampfrom,
        sampto=sampto,
        channels=[0],
        physical=False,
        pn_dir="mitdb",
    )
    ann = wfdb.rdann(
        rec,
        "atr",
        sampfrom=sampfrom,
        sampto=sampto,
        shift_samps=True,
        pn_dir="mitdb",
    )
    vals = [int(v) for v in record.d_signal[:, 0]]

    csv_path = out_dir / f"mitdb_{rec}_{sampfrom}_{length}.csv"
    with csv_path.open("w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["sample_idx", f"{record.sig_name[0]}_adu"])
        for i, v in enumerate(vals):
            w.writerow([i, v])

    beats = [(int(s), sym) for s, sym in zip(ann.sample, ann.symbol) if sym in BEAT_SYMBOLS]
    print(f"[fetch_mitbih] Saved {csv_path} ({len(vals)} samples, fs={record.fs} Hz, min={min(vals)}, max={max(vals)})")
    print(f"               Reference beats ({len(beats)}): {beats}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--records", nargs="+", default=["100", "119"])
    ap.add_argument("--sampfrom", type=int, default=0)
    ap.add_argument("--len", type=int, default=1080, help="Even sample count (1080 = 3.0 s @ 360 Hz)")
    ap.add_argument("--out-dir", default="data")
    args = ap.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    for rec in args.records:
        fetch_record(rec, args.sampfrom, args.len, out_dir)


if __name__ == "__main__":
    main()