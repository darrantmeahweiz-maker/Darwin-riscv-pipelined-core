`ifndef CORE_CONFIG_VH
`define CORE_CONFIG_VH

// Default interactive simulation: full Phase 1 core (RV32I + Zmmul + Zbb + Xicrc + CRC isolation).
// For ablation sweeps, define CUSTOM_ISA_CONFIG plus only the desired ENABLE_* macros.
`ifndef CUSTOM_ISA_CONFIG
    `define ENABLE_ZMMUL
    `define ENABLE_ZBB
    `define ENABLE_XICRC
    `define ENABLE_CRC_ISO
`endif

`endif