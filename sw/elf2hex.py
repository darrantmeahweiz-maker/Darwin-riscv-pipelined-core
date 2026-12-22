#!/usr/bin/env python3
"""Extract ELF32 PT_LOAD segments into Harvard IMEM/DMEM $readmemh hex files."""
import struct
import sys
from pathlib import Path

IMEM_BASE, IMEM_SIZE = 0x00000000, 0x00010000  # 64 KB
DMEM_BASE, DMEM_SIZE = 0x10010000, 0x00010000  # 64 KB
IMEM_WORDS = IMEM_SIZE // 4
DMEM_WORDS = DMEM_SIZE // 4


def main() -> None:
    if len(sys.argv) != 4:
        sys.exit("Usage: elf2hex.py <input.elf> <out_imem.hex> <out_dmem.hex>")

    blob = Path(sys.argv[1]).read_bytes()
    if blob[:4] != b"\x7fELF" or blob[4] != 1 or blob[5] != 1:
        sys.exit("ERROR: Input must be a 32-bit little-endian ELF file.")

    (e_phoff,) = struct.unpack_from("<I", blob, 28)
    e_phentsize, e_phnum = struct.unpack_from("<HH", blob, 42)

    imem = [0x00000013] * IMEM_WORDS  # NOP-filled
    dmem = [0x00000000] * DMEM_WORDS  # Zero-filled

    imem_used = 0
    dmem_used = 0

    for i in range(e_phnum):
        p_type, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align = (
            struct.unpack_from("<IIIIIIII", blob, e_phoff + i * e_phentsize)
        )
        if p_type != 1 or p_filesz == 0:
            continue
        chunk = blob[p_offset : p_offset + p_filesz]
        for off in range(0, len(chunk), 4):
            word_bytes = chunk[off : off + 4].ljust(4, b"\x00")
            (word,) = struct.unpack("<I", word_bytes)
            addr = p_paddr + off
            if IMEM_BASE <= addr < IMEM_BASE + IMEM_SIZE:
                imem[(addr - IMEM_BASE) >> 2] = word
                imem_used = max(imem_used, (addr - IMEM_BASE) + 4)
            elif DMEM_BASE <= addr < DMEM_BASE + DMEM_SIZE:
                dmem[(addr - DMEM_BASE) >> 2] = word
                dmem_used = max(dmem_used, (addr - DMEM_BASE) + 4)
            else:
                sys.exit(f"ERROR: Segment address 0x{addr:08X} outside IMEM/DMEM!")

    Path(sys.argv[2]).write_text("\n".join(f"{w:08X}" for w in imem) + "\n")
    Path(sys.argv[3]).write_text("\n".join(f"{w:08X}" for w in dmem) + "\n")
    print(f"[elf2hex] {sys.argv[1]} -> IMEM {imem_used} B, DMEM init {dmem_used} B")


if __name__ == "__main__":
    main()