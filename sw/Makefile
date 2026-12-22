CC      := riscv64-unknown-elf-gcc
OBJDUMP := riscv64-unknown-elf-objdump
PYTHON  := python3

CFLAGS  := -march=rv32i -mabi=ilp32 -O2 -Wall -Wextra \
           -ffreestanding -nostdlib -nostartfiles \
           -fno-tree-loop-distribute-patterns -mno-relax -I.
LDFLAGS := -T link.ld -nostdlib -nostartfiles -mno-relax

OUT := build

.PHONY: all headers clean

all: headers \
     $(OUT)/crc_all_imem.hex \
     $(OUT)/crc_rv32i_imem.hex \
     $(OUT)/crc_zbc_imem.hex \
     $(OUT)/crc_xicrc_imem.hex \
     $(OUT)/ecg_rv32i_imem.hex \
     $(OUT)/ecg_zmmul_imem.hex \
     $(OUT)/ecg_zbb_imem.hex \
     $(OUT)/ecg_zbc_imem.hex \
     $(OUT)/ecg_xicrc_imem.hex \
     $(OUT)/fir_rv32i_imem.hex \
     $(OUT)/fir_zmmul_imem.hex \
     $(OUT)/unpack24_rv32i_imem.hex \
     $(OUT)/unpack24_zbb_imem.hex

headers: crc_lut.h ecg_data.h

crc_lut.h ecg_data.h: gen_headers.py
	$(PYTHON) gen_headers.py --out-dir .

$(OUT):
	mkdir -p $(OUT)

define BUILD_TARGET
$(OUT)/$(1)_imem.hex: $(2) crt0.S link.ld xicrc.h crc_lut.h ecg_data.h | $(OUT)
	$(CC) $(CFLAGS) $(3) crt0.S $(2) $(LDFLAGS) -o $(OUT)/$(1).elf
	$(OBJDUMP) -d $(OUT)/$(1).elf > $(OUT)/$(1).dump
	$(PYTHON) elf2hex.py $(OUT)/$(1).elf $(OUT)/$(1)_imem.hex $(OUT)/$(1)_dmem.hex
endef

# 4-Tier CRC Benchmark variants
$(eval $(call BUILD_TARGET,crc_all,bench_crc.c,-DENABLE_ZBC -DENABLE_XICRC))
$(eval $(call BUILD_TARGET,crc_rv32i,bench_crc.c,))
$(eval $(call BUILD_TARGET,crc_zbc,bench_crc.c,-DENABLE_ZBC))
$(eval $(call BUILD_TARGET,crc_xicrc,bench_crc.c,-DENABLE_XICRC))

# 5-Stage MIT-BIH 360 Hz ECG Pipeline ablation variants
$(eval $(call BUILD_TARGET,ecg_rv32i,bench_ecg.c,-DCRC_MODE=1))
$(eval $(call BUILD_TARGET,ecg_zmmul,bench_ecg.c,-DENABLE_ZMMUL -DCRC_MODE=1))
$(eval $(call BUILD_TARGET,ecg_zbb,bench_ecg.c,-DENABLE_ZMMUL -DENABLE_ZBB -DCRC_MODE=1))
$(eval $(call BUILD_TARGET,ecg_zbc,bench_ecg.c,-DENABLE_ZMMUL -DENABLE_ZBB -DENABLE_ZBC -DCRC_MODE=2))
$(eval $(call BUILD_TARGET,ecg_xicrc,bench_ecg.c,-DENABLE_ZMMUL -DENABLE_ZBB -DENABLE_XICRC -DCRC_MODE=3))

# Isolated C kernels (FIR & 24-bit SPI ADC unpack)
$(eval $(call BUILD_TARGET,fir_rv32i,kernel_fir.c,))
$(eval $(call BUILD_TARGET,fir_zmmul,kernel_fir.c,-DENABLE_ZMMUL))
$(eval $(call BUILD_TARGET,unpack24_rv32i,kernel_unpack24.c,))
$(eval $(call BUILD_TARGET,unpack24_zbb,kernel_unpack24.c,-DENABLE_ZBB))

clean:
	rm -rf $(OUT) crc_lut.h ecg_data.h