#!/usr/bin/env python3
import bisect
import os
import re
import subprocess
from collections import Counter, defaultdict

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SW_DIR = os.path.join(ROOT, "sw")
OUT_DIR = os.path.join(ROOT, "step4")
SPIKE_BUILD = os.path.join(OUT_DIR, "spike_build")
os.makedirs(SPIKE_BUILD, exist_ok=True)

COMMIT_RE = re.compile(
    r"^core\s+\d+:\s+(?:\d\s+)?0x([0-9a-fA-F]+)\s+\(0x([0-9a-fA-F]+)\)(.*)$"
)
STORE_RE = re.compile(r"\bmem\s+0x([0-9a-fA-F]+)\s+0x([0-9a-fA-F]+)")

MMIO_UART_TX   = 0x30000000
MMIO_TOHOST    = 0x30000010
MMIO_ROI_START = 0x30000020
MMIO_ROI_END   = 0x30000024
MMIO_ROI_VAL   = 0x30000028

TARGETS = [
    ("ecg_rv32i",      "bench_ecg.c",       ["-DCRC_MODE=1"]),
    ("fir_rv32i",      "kernel_fir.c",      []),
    ("unpack24_rv32i", "kernel_unpack24.c", []),
    ("crc_rv32i",      "bench_crc.c",       []),
]

CATEGORIES = [
    "ALU-R (add/sub/logic/slt)",
    "ALU-I (addi/logic/slti)",
    "Shift (sll/srl/sra/imm)",
    "Upper Imm (lui/auipc)",
    "Load (lb/lh/lw/lbu/lhu)",
    "Store (sb/sh/sw)",
    "Branch (cond)",
    "Jump (jal/jalr)",
    "NOP (addi x0,x0,0)",
    "Other",
]

def classify_rv32i(insn: int) -> str:
    if insn == 0x00000013:
        return "NOP (addi x0,x0,0)"
    op = insn & 0x7F
    f3 = (insn >> 12) & 0x7
    if op == 0x33:
        return "Shift (sll/srl/sra/imm)" if f3 in (1, 5) else "ALU-R (add/sub/logic/slt)"
    if op == 0x13:
        return "Shift (sll/srl/sra/imm)" if f3 in (1, 5) else "ALU-I (addi/logic/slti)"
    if op in (0x37, 0x17):
        return "Upper Imm (lui/auipc)"
    if op == 0x03:
        return "Load (lb/lh/lw/lbu/lhu)"
    if op == 0x23:
        return "Store (sb/sh/sw)"
    if op == 0x63:
        return "Branch (cond)"
    if op in (0x6F, 0x67):
        return "Jump (jal/jalr)"
    return "Other"

def load_symbols(elf_path: str):
    out = subprocess.check_output(
        ["riscv64-unknown-elf-nm", "-n", elf_path], text=True
    )
    syms = []
    halt_pc = None
    for line in out.splitlines():
        parts = line.strip().split()
        if len(parts) < 3:
            continue
        addr = int(parts[0], 16)
        typ, name = parts[1], parts[2]
        if name == "_halt":
            halt_pc = addr
        if typ in ("T", "t", "W", "w"):
            syms.append((addr, name))
    syms.sort()
    return [a for a, _ in syms], [n for _, n in syms], halt_pc

def pc_to_sym(pc: int, addrs, names) -> str:
    idx = bisect.bisect_right(addrs, pc) - 1
    return "unknown" if idx < 0 else names[idx]

def build_spike_elf(name: str, src: str, extra_defs):
    ld_orig = open(os.path.join(SW_DIR, "link.ld")).read()
    ld_spike = ld_orig.replace(
        "ORIGIN = 0x00000000, LENGTH = 64K",
        "ORIGIN = 0x80000000, LENGTH = 64K",
    )
    assert "0x80000000" in ld_spike, "Failed to relocate IMEM in link_spike.ld"
    ld_path = os.path.join(SPIKE_BUILD, "link_spike.ld")
    with open(ld_path, "w") as f:
        f.write(ld_spike)

    elf_out = os.path.join(SPIKE_BUILD, f"{name}.elf")
    cmd = [
        "riscv64-unknown-elf-gcc",
        "-march=rv32i", "-mabi=ilp32", "-O2", "-Wall", "-Wextra",
        "-ffreestanding", "-nostdlib", "-nostartfiles",
        "-fno-tree-loop-distribute-patterns", "-mno-relax", "-I.",
        *extra_defs,
        "crt0.S", src,
        "-T", ld_path, "-nostdlib", "-nostartfiles", "-mno-relax",
        "-o", elf_out,
    ]
    subprocess.check_call(cmd, cwd=SW_DIR)
    return elf_out

def run_spike_profile(name: str, elf_path: str, imem_base: int):
    addrs, names, halt_pc = load_symbols(elf_path)
    mem_arg = f"-m0x{imem_base:x}:0x10000,0x10010000:0x10000,0x30000000:0x1000"
    cmd = [
        "spike", "--isa=rv32i", "--priv=m", "--disable-dtb",
        mem_arg, f"--pc=0x{imem_base:x}", "--log-commits", elf_path,
    ]
    proc = subprocess.Popen(
        cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, bufsize=1
    )

    total_cats = Counter()
    total_syms = Counter()
    roi_cats = defaultdict(Counter)
    roi_syms = defaultdict(Counter)
    roi_vals = {}
    roi_order = []
    roi_seen_count = Counter()
    roi_stack = []
    last_closed = None
    uart_bytes = []
    tohost = None
    exceptions = []
    halt_hits = 0
    total_insns = 0
    max_insns = 20_000_000

    try:
        for line in proc.stderr:
            if "exception" in line.lower() and len(exceptions) < 5:
                exceptions.append(line.rstrip())
            m = COMMIT_RE.match(line)
            if not m:
                continue
            pc = int(m.group(1), 16)
            insn = int(m.group(2), 16)
            tail = m.group(3)

            cat = classify_rv32i(insn)
            sym = pc_to_sym(pc, addrs, names)
            total_cats[cat] += 1
            total_syms[sym] += 1
            total_insns += 1

            is_mmio_marker = False
            sm = STORE_RE.search(tail)
            if sm:
                addr = int(sm.group(1), 16)
                val = int(sm.group(2), 16)
                if addr == MMIO_UART_TX:
                    uart_bytes.append(val & 0xFF)
                    is_mmio_marker = True
                elif addr == MMIO_ROI_START:
                    roi_seen_count[val] += 1
                    label = (
                        f"tag_{val}"
                        if roi_seen_count[val] == 1
                        else f"tag_{val}_run{roi_seen_count[val]}"
                    )
                    roi_stack.append(label)
                    roi_order.append(label)
                    is_mmio_marker = True
                elif addr == MMIO_ROI_END:
                    if roi_stack:
                        last_closed = roi_stack.pop()
                    is_mmio_marker = True
                elif addr == MMIO_ROI_VAL:
                    if last_closed is not None:
                        roi_vals[last_closed] = val
                    is_mmio_marker = True
                elif addr == MMIO_TOHOST:
                    tohost = val
                    break

            if roi_stack and not is_mmio_marker:
                for lbl in roi_stack:
                    roi_cats[lbl][cat] += 1
                    roi_syms[lbl][sym] += 1

            if halt_pc is not None and pc == halt_pc:
                halt_hits += 1
                if halt_hits >= 3:
                    break
            if total_insns >= max_insns:
                break
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()

    return {
        "name": name,
        "elf": elf_path,
        "imem_base": imem_base,
        "tohost": tohost,
        "total_insns": total_insns,
        "total_cats": total_cats,
        "total_syms": total_syms,
        "roi_order": roi_order,
        "roi_cats": roi_cats,
        "roi_syms": roi_syms,
        "roi_vals": roi_vals,
        "uart": bytes(uart_bytes).decode("ascii", errors="replace"),
        "exceptions": exceptions,
    }

def fmt_table(cats: Counter, syms: Counter, indent="  "):
    n = sum(cats.values())
    lines = [f"{indent}Total retired: {n:,}"]
    if n == 0:
        return "\n".join(lines)
    for c in CATEGORIES:
        v = cats.get(c, 0)
        if v:
            lines.append(f"{indent}  {c:28s}: {v:10,} ({v/n*100:6.2f}%)")
    lines.append(f"{indent}Top functions (nm):")
    for sym, v in syms.most_common(12):
        lines.append(f"{indent}  {sym:28s}: {v:10,} ({v/n*100:6.2f}%)")
    return "\n".join(lines)

def main():
    probe_elf = os.path.join(SW_DIR, "build", "unpack24_rv32i.elf")
    use_reloc = False
    probe = run_spike_profile("probe", probe_elf, 0x0)
    if probe["tohost"] != 0xCAFE0001 or probe["exceptions"]:
        print(
            f"[INFO] Direct 0x0 Spike run gave tohost={probe['tohost']} "
            f"exceptions={probe['exceptions'][:2]} -> relocating IMEM to 0x80000000 "
            "in step4/spike_build/ (zero changes to sw/)"
        )
        use_reloc = True
    else:
        print("[INFO] Direct 0x0 Spike run PASSED (TOHOST=0xCAFE0001). Using sw/build/*.elf directly.")

    out_path = os.path.join(OUT_DIR, "exp1a_spike_profile.txt")
    report = [
        "=== EXP. 1A: SPIKE DYNAMIC INSTRUCTION PROFILING (RV32I BASELINE) ===",
        f"Relocated IMEM to 0x80000000: {use_reloc}",
    ]

    for name, src, extra_defs in TARGETS:
        elf = (
            build_spike_elf(name, src, extra_defs)
            if use_reloc
            else os.path.join(SW_DIR, "build", f"{name}.elf")
        )
        imem_base = 0x80000000 if use_reloc else 0x0
        res = run_spike_profile(name, elf, imem_base)
        th_str = f"0x{res['tohost']:08x}" if res["tohost"] is not None else "NONE"
        status = "PASS" if res["tohost"] == 0xCAFE0001 else "CHECK"
        print(f"[{status}] {name:16s} | tohost={th_str} | total_insns={res['total_insns']:,} | rois={len(res['roi_order'])}")

        report.extend([
            "",
            "==================================================================",
            f"BENCHMARK: {name}  |  status={status}  |  TOHOST={th_str}",
            f"ELF: {res['elf']}  |  IMEM_BASE=0x{res['imem_base']:08x}",
        ])
        if res["exceptions"]:
            report.append(f"EXCEPTIONS: {res['exceptions']}")
        report.append(f"UART output:\n{res['uart'].strip()}")
        report.append("--- WHOLE PROGRAM (incl. crt0 + UART + ROI markers) ---")
        report.append(fmt_table(res["total_cats"], res["total_syms"]))

        for label in res["roi_order"]:
            val = res["roi_vals"].get(label)
            val_s = f"0x{val:08x}" if val is not None else "N/A"
            report.append(f"--- ROI: {label} (ROI_VAL={val_s}) ---")
            report.append(fmt_table(res["roi_cats"][label], res["roi_syms"][label]))

    with open(out_path, "w") as f:
        f.write("\n".join(report) + "\n")
    print(f"\nSaved full report -> {out_path}")

if __name__ == "__main__":
    main()
