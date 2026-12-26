#!/usr/bin/env python3
import os, random, subprocess

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT_DIR = os.path.join(ROOT, "step4")
VEC_PATH = os.path.join(OUT_DIR, "xicrc_vectors.txt")

def crc_ref(op, data, seed):
    w, poly = {0: (8, 0x07), 1: (16, 0x8005), 2: (32, 0x04C11DB7)}[op]
    mask = (1 << w) - 1
    c = seed & mask
    for i in range(31, -1, -1):
        inv = ((c >> (w - 1)) ^ (data >> i)) & 1
        c = ((c << 1) & mask) ^ (poly if inv else 0)
    return c

rng = random.Random(20261226)
edges = [0x00000000, 0xFFFFFFFF, 0x80000000, 0x00000001, 0x55AA55AA, 0xAA55AA55, 0x04C11DB7, 0x00008005, 0x00000007]
edges += [1 << b for b in range(32)]

rows = []
for op in (0, 1, 2):
    for d in edges[:12]:
        for s in (0x00000000, 0xFFFFFFFF, 0x80000000):
            rows.append((op, d, s, crc_ref(op, d, s)))
while len(rows) < 10000:
    op = rng.randint(0, 2)
    d = rng.getrandbits(32)
    s = rng.getrandbits(32)
    rows.append((op, d, s, crc_ref(op, d, s)))

with open(VEC_PATH, "w") as f:
    for op, d, s, e in rows:
        f.write(f"{op} {d:08x} {s:08x} {e:08x}\n")

for label, defs, iso in [
    ("ENABLE_CRC_ISO=ON",  ["-DCUSTOM_ISA_CONFIG", "-DENABLE_XICRC", "-DENABLE_CRC_ISO"], 1),
    ("ENABLE_CRC_ISO=OFF", ["-DCUSTOM_ISA_CONFIG", "-DENABLE_XICRC"], 0),
]:
    sim = os.path.join(OUT_DIR, f"sim_xicrc_{iso}")
    subprocess.check_call(
        ["iverilog", "-g2012", "-I" + os.path.join(ROOT, "rtl"), *defs,
         "-s", "tb_Xicrc_Random", "-o", sim,
         os.path.join(ROOT, "rtl", "CRC.v"),
         os.path.join(ROOT, "tb", "tb_Xicrc_Random.v")]
    )
    out = subprocess.check_output(
        ["vvp", sim, f"+VEC={VEC_PATH}", f"+EXPECT_ISO={iso}"], text=True
    )
    print(f"{label}: {out.strip()}")
