# ====================================================================
# Synopsys Design Compiler Synthesis & PPA Script (Phase 1 Sweeps)
# Usage:
#   ISA_CFG=xicrc SYN_STRAT=both dc_shell -f synth_riscv.tcl
#   ISA_CFG  : rv32i | zmmul | zbb | xicrc_noiso | xicrc | zbc
#   SYN_STRAT: default | retime | gate_clock | both
# ====================================================================

set ISA_CFG   [expr {[info exists ::env(ISA_CFG)]   ? $::env(ISA_CFG)   : "xicrc"}]
set SYN_STRAT [expr {[info exists ::env(SYN_STRAT)] ? $::env(SYN_STRAT) : "both"}]

switch -- $ISA_CFG {
    "rv32i"       { set VERILOG_DEFINES [list CUSTOM_ISA_CONFIG] }
    "zmmul"       { set VERILOG_DEFINES [list CUSTOM_ISA_CONFIG ENABLE_ZMMUL] }
    "zbb"         { set VERILOG_DEFINES [list CUSTOM_ISA_CONFIG ENABLE_ZMMUL ENABLE_ZBB] }
    "xicrc_noiso" { set VERILOG_DEFINES [list CUSTOM_ISA_CONFIG ENABLE_ZMMUL ENABLE_ZBB ENABLE_XICRC] }
    "xicrc"       { set VERILOG_DEFINES [list CUSTOM_ISA_CONFIG ENABLE_ZMMUL ENABLE_ZBB ENABLE_XICRC ENABLE_CRC_ISO] }
    "zbc"         { set VERILOG_DEFINES [list CUSTOM_ISA_CONFIG ENABLE_ZMMUL ENABLE_ZBB ENABLE_ZBC] }
    default       { error "Unknown ISA_CFG: $ISA_CFG" }
}

# --------------------------------------------------------------------
# 1. Setup Standard Cell Libraries
# --------------------------------------------------------------------
set PDK_PATH "/home/guest/Desktop/DC/SAED14_EDK"

set HVT_LIB "${PDK_PATH}/SAED14nm_EDK_STD_HVT/liberty/nldm/base/saed14hvt_base_ss0p72v125c.db"
set RVT_LIB "${PDK_PATH}/SAED14nm_EDK_STD_RVT/liberty/nldm/base/saed14rvt_base_ss0p72v125c.db"
set LVT_LIB "${PDK_PATH}/SAED14nm_EDK_STD_LVT/liberty/nldm/base/saed14lvt_base_ss0p72v125c.db"
set CG_LIB  "${PDK_PATH}/SAED14nm_EDK_STD_HVT/liberty/nldm/cg/saed14hvt_cg_ss0p72v125c.db"

set target_library [list $HVT_LIB $RVT_LIB $LVT_LIB $CG_LIB]
set link_library   [list * $target_library]
set symbol_library ""

# ------------------------------------------------------------------------------
# 2. Design Hierarchy & RTL Ingestion
# ------------------------------------------------------------------------------
set TOP_MODULE "RISCV_Core"
set RTL_DIR "../rtl"
lappend search_path $RTL_DIR

set RTL_FILES [list \
    ${RTL_DIR}/Adder_PCPlus4.v \
    ${RTL_DIR}/Adder_PC_Target.v \
    ${RTL_DIR}/ALU.v \
    ${RTL_DIR}/BITMANIP.v \
    ${RTL_DIR}/Branch_Monitor.v \
    ${RTL_DIR}/Control_Unit.v \
    ${RTL_DIR}/CRC.v \
    ${RTL_DIR}/Extend.v \
    ${RTL_DIR}/Hazard_Unit.v \
    ${RTL_DIR}/Instruction_Splitter.v \
    ${RTL_DIR}/LSU.v \
    ${RTL_DIR}/MULT.v \
    ${RTL_DIR}/MUX_Fetch_Control.v \
    ${RTL_DIR}/Mux_ALUSrcAE.v \
    ${RTL_DIR}/Mux_ALUSrcBE.v \
    ${RTL_DIR}/Mux_ExecSelE.v \
    ${RTL_DIR}/Mux_ForwardAE.v \
    ${RTL_DIR}/Mux_ForwardBE.v \
    ${RTL_DIR}/Mux_PC.v \
    ${RTL_DIR}/Mux_ResultSrcW.v \
    ${RTL_DIR}/Next_PC_Logic.v \
    ${RTL_DIR}/Pre_Decoder.v \
    ${RTL_DIR}/RAS.v \
    ${RTL_DIR}/Register_EX_MEM.v \
    ${RTL_DIR}/Register_File.v \
    ${RTL_DIR}/Register_ID_EX.v \
    ${RTL_DIR}/Register_IF_ID.v \
    ${RTL_DIR}/Register_MEM_WB.v \
    ${RTL_DIR}/Register_PC.v \
    ${RTL_DIR}/ZBC.v \
    ${RTL_DIR}/RISCV_Core.v \
]

set RUN_DIR "./runs/${ISA_CFG}_${SYN_STRAT}"
set RPT_DIR "${RUN_DIR}/reports"
set OUT_DIR "${RUN_DIR}/output"
file mkdir $RPT_DIR
file mkdir $OUT_DIR

analyze -format verilog -define $VERILOG_DEFINES $RTL_FILES
elaborate $TOP_MODULE -library WORK
current_design $TOP_MODULE
link

check_design > ${RPT_DIR}/pre_check_design.rpt

# ------------------------------------------------------------------------------
# 3. Timing and Operating Constraints (SDC)
# ------------------------------------------------------------------------------
create_clock -name "clk" -period 2.0 [get_ports clk]
set_clock_uncertainty 0.15 [get_clocks clk]
set_clock_transition  0.05 [get_clocks clk]

set_max_transition  0.15 [current_design]
set_max_capacitance 0.10 [current_design]
set_max_fanout      30   [current_design]

set SYNC_INPUTS [remove_from_collection [all_inputs] [get_ports {clk rst_n}]]
set_driving_cell -lib_cell SAEDRVT14_BUF_4 -pin X $SYNC_INPUTS

set BUS_OUTPUTS [remove_from_collection [all_outputs] [get_ports {o_debug_x4 o_mispredict_flag}]]
set_load [expr {[load_of saed14rvt_base_ss0p72v125c/SAEDRVT14_ND2_1/A1] * 2}] $BUS_OUTPUTS

set_input_delay  -clock clk 0.5 [get_ports {i_rdata d_rdata d_ready}]
set_output_delay -clock clk 0.5 [get_ports {i_addr i_req d_addr d_wdata d_we d_req}]

set_false_path -from [get_ports rst_n]
set_false_path -to   [get_ports {o_debug_x4 o_mispredict_flag}]

set_max_area 0
catch {set_max_leakage_power 0}

check_timing > ${RPT_DIR}/pre_check_timing.rpt

# ------------------------------------------------------------------------------
# 4. Synthesize & Optimize Logic (4-Way Decoupled Strategy)
# ------------------------------------------------------------------------------
set_dynamic_optimization true
set_leakage_optimization true

switch -- $SYN_STRAT {
    "default"    { compile_ultra }
    "retime"     { compile_ultra -retime }
    "gate_clock" { compile_ultra -gate_clock }
    "both"       { compile_ultra -retime -gate_clock }
    default      { error "Unknown SYN_STRAT: $SYN_STRAT" }
}

# ------------------------------------------------------------------------------
# 5. Baseline Toggle Power Estimate (Step 5 uses Mapped-Netlist SAIF)
# ------------------------------------------------------------------------------
catch {set_operating_conditions -analysis_type single [get_operating_conditions]}
set_switching_activity -static_probability 1.0 -toggle_rate 0.0 [get_ports rst_n]
set_switching_activity -static_probability 0.5 -toggle_rate 2.0 -base_clock clk [get_ports clk]
set_switching_activity -static_probability 0.5 -toggle_rate 0.2 -base_clock clk [get_ports {i_rdata d_rdata d_ready}]
catch {set_power_prediction true}

# ------------------------------------------------------------------------------
# 6. Extract PPA & Reference Gate Audit Reports
# ------------------------------------------------------------------------------
report_timing -delay max -max_paths 10 -significant_digits 3 > ${RPT_DIR}/timing_setup.rpt
report_timing -delay min -max_paths 10 -significant_digits 3 > ${RPT_DIR}/timing_hold.rpt
report_area -hierarchy > ${RPT_DIR}/area.rpt
report_power -analysis_effort high -hierarchy > ${RPT_DIR}/power_hierarchy.rpt
report_power -analysis_effort high -verbose   > ${RPT_DIR}/power_detailed.rpt
report_qor > ${RPT_DIR}/qor.rpt
report_constraint -all_violators > ${RPT_DIR}/violators.rpt
report_threshold_voltage_group > ${RPT_DIR}/vth_distribution.rpt

set nand2_cell [get_lib_cells saed14rvt_base_ss0p72v125c/SAEDRVT14_ND2_1]
set nand2_area [get_attribute $nand2_cell area]
set fp [open "${RPT_DIR}/kge_audit.rpt" "w"]
puts $fp "ISA_CFG          : $ISA_CFG"
puts $fp "SYN_STRAT        : $SYN_STRAT"
puts $fp "VERILOG_DEFINES  : $VERILOG_DEFINES"
puts $fp "Reference Gate   : saed14rvt_base_ss0p72v125c/SAEDRVT14_ND2_1"
puts $fp "NAND2X1 Area     : $nand2_area um^2"
close $fp

# ------------------------------------------------------------------------------
# 7. Export .ddc (for Step 5 SAIF Power), Gate-Level Netlist & SDC
# ------------------------------------------------------------------------------
write_file -format ddc     -hierarchy -output ${OUT_DIR}/${TOP_MODULE}_synth.ddc
write_file -format verilog -hierarchy -output ${OUT_DIR}/${TOP_MODULE}_synth.v
write_sdc  -nosplit -version 2.0              ${OUT_DIR}/${TOP_MODULE}.sdc

puts "=========================================================================="
puts "  Done: ${ISA_CFG} / ${SYN_STRAT} -> ${RUN_DIR}"
puts "=========================================================================="