#!/usr/bin/env python3
import glob
import os
import random
import re
import struct
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT_DIR = os.path.join(ROOT, "step4")
WORK_DIR = os.path.join(OUT_DIR, "lockstep_tmp")
os.makedirs(WORK_DIR, exist_ok=True)

IMEM_BASE_SPIKE = 0x80000000
DMEM_BASE = 0x10010000
STACK_TOP = 0x1001F000
MMIO_TOHOST = 0x30000010
IMEM_WORDS = 16384
DMEM_WORDS = 16384

COMMIT_RE = re.compile(
    r"^core\s+\d+:\s+(?:\d\s+)?0x([0-9a-fA-F]+)\s+\(0x([0-9a-fA-F]+)\)(.*)$"
)
STORE_RE = re.compile(r"\bmem\s+0x([0-9a-fA-F]+)\s+0x([0-9a-fA-F]+)")
RD_RE = re.compile(r"\bx\s*(\d+)\s+0x([0-9a-fA-F]+)")

def enc_r(op, f3, f7, rd, rs1, rs2):
    return ((f7 & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((f3 & 0x7) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)
def enc_i(op, f3, rd, rs1, imm12):
    return ((imm12 & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((f3 & 0x7) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)
def enc_s(op, f3, rs1, rs2, imm12):
    imm = imm12 & 0xFFF
    return (((imm >> 5) & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((f3 & 0x7) << 12) | ((imm & 0x1F) << 7) | (op & 0x7F)
def enc_b(op, f3, rs1, rs2, off):
    assert (off & 1) == 0 and -4096 <= off <= 4094
    imm = off & 0x1FFF
    return (((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((f3 & 0x7) << 12) | (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 1) << 7) | (op & 0x7F)
def enc_u(op, rd, imm20):
    return ((imm20 & 0xFFFFF) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)
def enc_j(op, rd, off):
    assert (off & 1) == 0 and -1048576 <= off <= 1048574
    imm = off & 0x1FFFFF
    return (((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3FF) << 21) | (((imm >> 11) & 1) << 20) | (((imm >> 12) & 0xFF) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)
def enc_li(rd, val):
    val &= 0xFFFFFFFF
    lo = val & 0xFFF
    hi = (val >> 12) & 0xFFFFF
    if lo >= 0x800:
        hi = (hi + 1) & 0xFFFFF
        lo_s = lo - 0x1000
    else:
        lo_s = lo
    return [enc_u(0x37, rd, hi), enc_i(0x13, 0, rd, rd, lo_s & 0xFFF)]

def make_elf32(imem_words, dmem_words, imem_base=IMEM_BASE_SPIKE, dmem_base=DMEM_BASE):
    ehdr_size, phdr_size, phnum = 52, 32, 2
    shent_size, shnum, shstrndx = 40, 2, 1
    imem_bytes = b"".join(struct.pack("<I", w & 0xFFFFFFFF) for w in imem_words)
    dmem_bytes = b"".join(struct.pack("<I", w & 0xFFFFFFFF) for w in dmem_words)
    shstrtab = b"\x00.shstrtab\x00"
    off_imem = ehdr_size + phnum * phdr_size
    pad1 = (16 - (off_imem % 16)) % 16
    off_imem += pad1
    off_dmem = off_imem + len(imem_bytes)
    pad2 = (16 - (off_dmem % 16)) % 16
    off_dmem += pad2
    off_shstr = off_dmem + len(dmem_bytes)
    pad3 = (4 - ((off_shstr + len(shstrtab)) % 4)) % 4
    off_shdr = off_shstr + len(shstrtab) + pad3
    ehdr = struct.pack(
        "<16sHHIIIIIHHHHHH",
        b"\x7fELF\x01\x01\x01" + b"\x00" * 9,
        2, 243, 1, imem_base, ehdr_size, off_shdr, 0,
        ehdr_size, phdr_size, phnum, shent_size, shnum, shstrndx,
    )
    ph_imem = struct.pack("<IIIIIIII", 1, off_imem, imem_base, imem_base, len(imem_bytes), len(imem_bytes), 5, 4)
    ph_dmem = struct.pack("<IIIIIIII", 1, off_dmem, dmem_base, dmem_base, len(dmem_bytes), len(dmem_bytes), 6, 4)
    sh_null = struct.pack("<IIIIIIIIII", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    sh_str  = struct.pack("<IIIIIIIIII", 1, 3, 0, 0, off_shstr, len(shstrtab), 0, 0, 1, 0)
    return ehdr + ph_imem + ph_dmem + (b"\x00" * pad1) + imem_bytes + (b"\x00" * pad2) + dmem_bytes + shstrtab + (b"\x00" * pad3) + sh_null + sh_str

def probe_spike_isa():
    candidates = [
        ("rv32i_zmmul_zbb_zbc", True, True, True),
        ("rv32i_zmmul_zbb",     True, True, False),
        ("rv32i_zmmul",         True, False, False),
        ("rv32i",               False, False, False),
    ]
    imem = [enc_u(0x37, 5, 0x30000), enc_i(0x13, 0, 6, 0, 1), enc_s(0x23, 2, 5, 6, 0x10), enc_j(0x6F, 0, 0)]
    elf_p = os.path.join(WORK_DIR, "probe.elf")
    open(elf_p, "wb").write(make_elf32(imem, [0]*4))
    for isa, zm, zb, zc in candidates:
        p = subprocess.run(
            ["spike", f"--isa={isa}", "--priv=m", "--disable-dtb",
             f"-m0x{IMEM_BASE_SPIKE:x}:0x10000,0x10010000:0x10000,0x30000000:0x1000",
             f"--pc=0x{IMEM_BASE_SPIKE:x}", elf_p],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, timeout=5
        )
        # Note Spike exits non-zero only if ISA string invalid or illegal; use quick timeout wrapper instead
        if "invalid" not in p.stderr.lower() and "bad isa" not in p.stderr.lower() and "unsupported" not in p.stderr.lower():
            return isa, zm, zb, zc
    return "rv32i", False, False, False

def detect_spike_isa():
    candidates = [
        ("rv32i_zmmul_zbb_zbc", True, True, True),
        ("rv32i_zmmul_zbb",     True, True, False),
        ("rv32i_zmmul",         True, False, False),
        ("rv32i",               False, False, False),
    ]
    imem = [enc_j(0x6F, 0, 0)]
    elf_p = os.path.join(WORK_DIR, "probe.elf")
    open(elf_p, "wb").write(make_elf32(imem, [0]*4))
    for isa, zm, zb, zc in candidates:
        proc = subprocess.Popen(
            ["spike", f"--isa={isa}", "--priv=m", "--disable-dtb",
             f"-m0x{IMEM_BASE_SPIKE:x}:0x10000,0x10010000:0x10000,0x30000000:0x1000",
             f"--pc=0x{IMEM_BASE_SPIKE:x}", "--log-commits", elf_p],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True
        )
        try:
            first_lines = [proc.stderr.readline() for _ in range(3)]
        finally:
            proc.terminate()
            try: proc.wait(timeout=2)
            except subprocess.TimeoutExpired: proc.kill()
        joined = "".join(first_lines)
        if "core   0:" in joined:
            return isa, zm, zb, zc
        print(f"[INFO] Spike rejected --isa={isa}: {joined.strip()}")
    raise RuntimeError("No working Spike ISA found")

def gen_program(seed, use_zmmul, use_zbb, use_zbc, loop_iters=25, body_len=210):
    rng = random.Random(seed)
    code = []
    def pc(): return len(code) * 4

    code += enc_li(2, STACK_TOP)
    code += enc_li(3, DMEM_BASE)
    edge_vals = [0, 1, 0xFFFFFFFF, 0x80000000, 0x7FFFFFFF, 0x55AA55AA, 0x000000FF, 0x00008000, 0x12345678, 0xDEADBEEF]
    for r in range(4, 30):
        v = rng.choice(edge_vals) if r < 14 else rng.getrandbits(32)
        code += enc_li(r, v)
    code += enc_li(30, 0)
    code += enc_li(31, loop_iters)

    data_regs = list(range(4, 30))
    hot_regs = [4, 5, 6, 7, 8, 9]

    def pick_rd(allow_x0=True):
        if allow_x0 and rng.random() < 0.04: return 0
        return rng.choice(hot_regs) if rng.random() < 0.55 else rng.choice(data_regs)
    def pick_rs(allow_x0=True):
        if allow_x0 and rng.random() < 0.06: return 0
        return rng.choice(hot_regs) if rng.random() < 0.60 else rng.choice(data_regs)

    def emit_op(prev_rd=None):
        weights = [("rv32i_r", 26), ("rv32i_i", 20), ("mem_ld", 14), ("mem_st", 10), ("lui", 4), ("auipc", 3)]
        if use_zmmul: weights.append(("zmmul", 10))
        if use_zbb:   weights.append(("zbb", 10))
        if use_zbc:   weights.append(("zbc", 8))
        kind = rng.choice([k for k, w in weights for _ in range(w)])
        rd = pick_rd()
        rs1 = prev_rd if (prev_rd and prev_rd >= 4 and rng.random() < 0.60) else pick_rs()
        rs2 = pick_rs()

        if kind == "rv32i_r":
            f3, f7 = rng.choice([(0,0x00),(0,0x20),(1,0x00),(2,0x00),(3,0x00),(4,0x00),(5,0x00),(5,0x20),(6,0x00),(7,0x00)])
            code.append(enc_r(0x33, f3, f7, rd, rs1, rs2))
        elif kind == "rv32i_i":
            sub = rng.choice([0,1,2,3,4,5,6,7])
            if sub == 1:
                code.append(enc_i(0x13, 1, rd, rs1, rng.randint(0, 31)))
            elif sub == 5:
                code.append(enc_i(0x13, 5, rd, rs1, rng.choice([0x000, 0x400]) | rng.randint(0, 31)))
            else:
                code.append(enc_i(0x13, sub, rd, rs1, rng.randint(-2048, 2047)))
        elif kind == "lui":
            code.append(enc_u(0x37, rd, rng.getrandbits(20)))
        elif kind == "auipc":
            code.append(enc_u(0x17, 30, rng.getrandbits(20)))
            code.append(enc_i(0x13, 0, 30, 0, rng.randint(-100, 100)))
            return None
        elif kind == "zmmul":
            code.append(enc_r(0x33, rng.choice([0,1,2,3]), 0x01, rd, rs1, rs2))
        elif kind == "zbb":
            opn = rng.choice(["clz","ctz","cpop","rev8","rol","ror","min","max"])
            if opn == "clz":    code.append(enc_i(0x13, 1, rd, rs1, 0x600))
            elif opn == "ctz":  code.append(enc_i(0x13, 1, rd, rs1, 0x601))
            elif opn == "cpop": code.append(enc_i(0x13, 1, rd, rs1, 0x602))
            elif opn == "rev8": code.append(enc_i(0x13, 5, rd, rs1, 0x698))
            elif opn == "rol":  code.append(enc_r(0x33, 1, 0x30, rd, rs1, rs2))
            elif opn == "ror":  code.append(enc_r(0x33, 5, 0x30, rd, rs1, rs2))
            elif opn == "min":  code.append(enc_r(0x33, 4, 0x05, rd, rs1, rs2))
            elif opn == "max":  code.append(enc_r(0x33, 6, 0x05, rd, rs1, rs2))
        elif kind == "zbc":
            code.append(enc_r(0x33, rng.choice([1,2,3]), 0x05, rd, rs1, rs2))
        elif kind == "mem_ld":
            f3 = rng.choice([0,1,2,4,5])
            off = rng.randrange(0, 1024, 4) if f3 == 2 else (rng.randrange(0, 1024, 2) if f3 in (1,5) else rng.randrange(0, 1024, 1))
            code.append(enc_i(0x03, f3, rd, 3, off))
            return rd
        elif kind == "mem_st":
            f3 = rng.choice([0,1,2])
            off = rng.randrange(0, 1024, 4) if f3 == 2 else (rng.randrange(0, 1024, 2) if f3 == 1 else rng.randrange(0, 1024, 1))
            code.append(enc_s(0x23, f3, 3, rs2, off))
            return None
        return rd if rd >= 4 else None

    loop_pc = pc()
    prev = None
    call_sites = []
    for _ in range(body_len):
        roll = rng.random()
        if roll < 0.14:
            skip = rng.randint(1, 3)
            f3 = rng.choice([0,1,4,5,6,7])
            rs1 = prev if (prev and prev >= 4 and rng.random() < 0.7) else pick_rs()
            rs2 = pick_rs()
            code.append(enc_b(0x63, f3, rs1, rs2, (skip + 1) * 4))
            for _s in range(skip):
                prev = emit_op(prev)
        elif roll < 0.17:
            call_sites.append(len(code))
            code.append(0)
            prev = None
        else:
            prev = emit_op(prev)

    code.append(enc_i(0x13, 0, 31, 31, (-1) & 0xFFF))
    code.append(enc_b(0x63, 1, 31, 0, loop_pc - pc()))
    code += enc_li(30, MMIO_TOHOST)
    code += enc_li(29, 0xCAFE0001)
    code.append(enc_s(0x23, 2, 30, 29, 0))
    code.append(enc_j(0x6F, 0, 0))

    sub_a_pc = pc()
    code.append(enc_i(0x13, 0, 2, 2, (-4) & 0xFFF))
    code.append(enc_s(0x23, 2, 2, 1, 0))
    code.append(enc_r(0x33, 0, 0x00, 4, 4, 5))
    call_b_idx = len(code)
    code.append(0)
    code.append(enc_i(0x03, 2, 1, 2, 0))
    code.append(enc_i(0x13, 0, 2, 2, 4))
    code.append(enc_i(0x67, 0, 0, 1, 0))

    sub_b_pc = pc()
    code.append(enc_r(0x33, 4, 0x00, 5, 4, 6))
    code.append(enc_i(0x13, 0, 6, 5, 7))
    code.append(enc_i(0x67, 0, 0, 1, 0))

    code[call_b_idx] = enc_j(0x6F, 1, sub_b_pc - call_b_idx * 4)
    for idx in call_sites:
        code[idx] = enc_j(0x6F, 1, sub_a_pc - idx * 4)

    dmem = [rng.getrandbits(32) for _ in range(256)] + [0] * (DMEM_WORDS - 256)
    imem = code + [0x00000013] * (IMEM_WORDS - len(code))
    return imem, dmem, len(code)

def parse_spike_stream(isa, elf_path, max_insns=100000):
    proc = subprocess.Popen(
        ["spike", f"--isa={isa}", "--priv=m", "--disable-dtb",
         f"-m0x{IMEM_BASE_SPIKE:x}:0x10000,0x10010000:0x10000,0x30000000:0x1000",
         f"--pc=0x{IMEM_BASE_SPIKE:x}", "--log-commits", elf_path],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, bufsize=1
    )
    try:
        cnt = 0
        for line in proc.stderr:
            m = COMMIT_RE.match(line)
            if not m: continue
            pc = int(m.group(1), 16)
            insn = int(m.group(2), 16)
            tail = m.group(3)
            sm = STORE_RE.search(tail)
            st = (int(sm.group(1), 16), int(sm.group(2), 16)) if sm else None
            rm = RD_RE.search(tail)
            rd = (int(rm.group(1)), int(rm.group(2), 16)) if (rm and int(rm.group(1)) != 0) else None
            yield (pc, insn, rd, st)
            cnt += 1
            if (st and st[0] == MMIO_TOHOST) or cnt >= max_insns:
                break
    finally:
        proc.terminate()
        try: proc.wait(timeout=2)
        except subprocess.TimeoutExpired: proc.kill()

def main():
    isa, zm, zb, zc = detect_spike_isa()
    print(f"[LOCKSTEP] Using Spike ISA: {isa} (Zmmul={zm}, Zbb={zb}, Zbc={zc})")

    # Compile tb_Lockstep once
    rtl_srcs = sorted(glob.glob(os.path.join(ROOT, "rtl", "*.v")))
    sim_bin = os.path.join(WORK_DIR, "sim_lockstep")
    subprocess.check_call(
        ["iverilog", "-g2012", "-I" + os.path.join(ROOT, "rtl"),
         "-s", "tb_Lockstep", "-o", sim_bin, *rtl_srcs,
         os.path.join(ROOT, "tb", "tb_Lockstep.v")]
    )

    total_retired = 0
    total_cycles = 0
    total_mismatches = 0
    summary = [
        "=== EXP. 4: RETIREMENT-LEVEL RANDOMIZED LOCKSTEP VERIFICATION (VS SPIKE) ===",
        f"Spike ISA verified: {isa} (Zmmul={zm}, Zbb={zb}, Zbc={zc})",
        "Note: Custom Xicrc (funct7=0x40) verified separately via 10,000 random vectors in tb_Xicrc_Random.v",
        "Note: CSR/exception/trap state is out-of-scope (not implemented in RISCV_Core).",
        "",
    ]

    num_seeds = 10
    for s in range(num_seeds):
        seed = 202600 + s
        imem, dmem, code_words = gen_program(seed, zm, zb, zc, loop_iters=25, body_len=210)
        imem_hex = os.path.join(WORK_DIR, f"s{s}_imem.hex")
        dmem_hex = os.path.join(WORK_DIR, f"s{s}_dmem.hex")
        elf_path = os.path.join(WORK_DIR, f"s{s}.elf")
        rtl_log  = os.path.join(WORK_DIR, f"s{s}_rtl.log")
        open(imem_hex, "w").write("\n".join(f"{w:08X}" for w in imem) + "\n")
        open(dmem_hex, "w").write("\n".join(f"{w:08X}" for w in dmem) + "\n")
        open(elf_path, "wb").write(make_elf32(imem, dmem))

        res = subprocess.run(
            ["vvp", sim_bin, f"+IMEM={imem_hex}", f"+DMEM={dmem_hex}",
             f"+OUT={rtl_log}", "+MAX_CYCLES=50000"],
            capture_output=True, text=True, check=True
        )
        tb_line = [ln for ln in res.stdout.splitlines() if "[LOCKSTEP_TB]" in ln][-1]
        m_cyc = re.search(r"cycles=(\d+)", tb_line)
        cycles = int(m_cyc.group(1)) if m_cyc else 0
        total_cycles += cycles

        spk_gen = parse_spike_stream(isa, elf_path)
        seed_ret = 0
        mismatch = None
        with open(rtl_log) as f:
            for idx, rline in enumerate(f):
                parts = rline.strip().split()
                rpc = int(parts[0], 16)
                rinsn = int(parts[1], 16)
                rw = int(parts[2])
                rrd = int(parts[3])
                rval = int(parts[4], 16)
                rst_en = int(parts[5])
                rst_addr = int(parts[6], 16)
                rst_wd = int(parts[7], 16)
                rst_we = int(parts[8], 16)
                rst_sz = int(parts[9])

                try:
                    spc, sinsn, srd, sst = next(spk_gen)
                except StopIteration:
                    mismatch = f"insn#{idx}: Spike ended early before RTL pc=0x{rpc:08x}"
                    break

                seed_ret += 1
                if ((rpc + IMEM_BASE_SPIKE) & 0xFFFFFFFF) != spc or rinsn != sinsn:
                    mismatch = f"insn#{idx}: PC/INSN mismatch RTL=(0x{rpc:08x},0x{rinsn:08x}) SPK=(0x{spc:08x},0x{sinsn:08x})"
                    break

                op = rinsn & 0x7F
                r_wr = (rw == 1 and rrd != 0)
                if r_wr != (srd is not None):
                    mismatch = f"insn#{idx} pc=0x{rpc:08x} insn=0x{rinsn:08x}: RD_EN mismatch RTL=({r_wr},x{rrd},0x{rval:08x}) SPK={srd}"
                    break
                if r_wr:
                    srd_i, srd_v = srd
                    if rrd != srd_i:
                        mismatch = f"insn#{idx} pc=0x{rpc:08x}: RD idx mismatch RTL=x{rrd} SPK=x{srd_i}"
                        break
                    allow_off = (op in (0x17, 0x6F, 0x67)) or (rrd == 1 and op == 0x03)
                    ok_val = (rval == srd_v) or (allow_off and ((rval + IMEM_BASE_SPIKE) & 0xFFFFFFFF) == srd_v)
                    if not ok_val:
                        mismatch = f"insn#{idx} pc=0x{rpc:08x} insn=0x{rinsn:08x}: RD val mismatch x{rrd} RTL=0x{rval:08x} SPK=0x{srd_v:08x}"
                        break

                if bool(rst_en) != (sst is not None):
                    mismatch = f"insn#{idx} pc=0x{rpc:08x}: STORE_EN mismatch RTL={rst_en} SPK={sst}"
                    break
                if rst_en:
                    exp_we = {0: 1 << (rst_addr & 3), 1: 0x3 << (rst_addr & 2), 2: 0xF}[rst_sz]
                    r_sval = {0: rst_wd & 0xFF, 1: rst_wd & 0xFFFF, 2: rst_wd}[rst_sz]
                    s_addr, s_val = sst
                    allow_st_off = (rst_sz == 2 and 0x1001E000 <= rst_addr < 0x1001FFFF)
                    ok_st = (rst_addr == s_addr and rst_we == exp_we and
                             (r_sval == s_val or (allow_st_off and ((r_sval + IMEM_BASE_SPIKE) & 0xFFFFFFFF) == s_val)))
                    if not ok_st:
                        mismatch = f"insn#{idx} pc=0x{rpc:08x}: STORE mismatch RTL=(0x{rst_addr:08x},we={rst_we:x},0x{r_sval:08x}) SPK=(0x{s_addr:08x},0x{s_val:08x})"
                        break

        total_retired += seed_ret
        if mismatch:
            total_mismatches += 1
            msg = f"[FAIL] seed={seed} retired={seed_ret:,} cyc={cycles:,} -> {mismatch}"
        else:
            msg = f"[PASS] seed={seed} code={code_words}w retired={seed_ret:,} cyc={cycles:,} CPI={cycles/seed_ret:.3f}"
        print(msg)
        summary.append(msg)
        if mismatch:
            break

    summary.extend([
        "",
        f"TOTAL RETIRED INSTRUCTIONS CHECKED: {total_retired:,}",
        f"TOTAL CYCLES: {total_cycles:,} (avg CPI={total_cycles/max(1,total_retired):.3f})",
        f"TOTAL MISMATCHES: {total_mismatches}",
    ])
    out_rpt = os.path.join(OUT_DIR, "exp4_lockstep_report.txt")
    open(out_rpt, "w").write("\n".join(summary) + "\n")
    print(f"\nSaved -> {out_rpt}")
    sys.exit(1 if total_mismatches else 0)

if __name__ == "__main__":
    main()
