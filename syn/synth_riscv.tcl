# ====================================================================
# Synopsys Design Compiler Synthesis & PPA Script
# 5-stage RV32I Processor Core
# PDK: SED 14nm FinFET EDK (UM Lab Setup)
# Corner: ss0p72v125c (0.72V, 125C, Worst-Case SS)
# ====================================================================

# --------------------------------------------------------------------
# 1. Setup Standard Cell Libraries
# --------------------------------------------------------------------
### Adjust path to match your VM desktop directory
set PDK_PATH "/home/guest/Desktop/DC/SAED14_EDK"

set HVT_LIB "${PDK_PATH}/SAED14nm_EDK_STD_HVT/liberty/nldm/base/saed14hvt_base_ss0p72v125c.db"
set RVT_LIB "${PDK_PATH}/SAED14nm_EDK_STD_RVT/liberty/nldm/base/saed14rvt_base_ss0p72v125c.db"
set LVT_LIB "${PDK_PATH}/SAED14nm_EDK_STD_LVT/liberty/nldm/base/saed14lvt_base_ss0p72v125c.db"
set CG_LIB  "${PDK_PATH}/SAED14nm_EDK_STD_HVT/liberty/nldm/cg/saed14hvt_cg_ss0p72v125c.db"

### Target worst-case Slow-Slow (SS) corner for setup timing closure
set target_library [list $HVT_LIB $RVT_LIB $LVT_LIB $CG_LIB]
set link_library   [list * $target_library]
set symbol_library ""

# ------------------------------------------------------------------------------
# 2. Design Hierarchy & RTL Ingestion
# ------------------------------------------------------------------------------
set TOP_MODULE "RISCV_Core"
set RTL_DIR "../rtl"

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
    ${RTL_DIR}/RISCV_Core.v \
]

# Create output and report folders
file mkdir reports
file mkdir output

# Analyze all Verilog sources
analyze -format verilog $RTL_FILES

# Elaborate top-level architecture
elaborate $TOP_MODULE -library WORK
current_design $TOP_MODULE

# Resolve all design hierarchies
link

# Check for unconnected pins, floating nets or unintended latches prior to synthesis
check_design > ./reports/pre_check_design.rpt

# ------------------------------------------------------------------------------
# 3. Timing and Operating Constraints (SDC)
# ------------------------------------------------------------------------------
# Define clock: 2ns period --> 500MHz target
create_clock -name "clk" -period 2.0 [get_ports clk]

# Clock Uncertainty & Slew
set_clock_uncertainty 0.15 [get_clocks clk]
set_clock_transition  0.05 [get_clocks clk]

# 14nm FinFET DRC Limits
set_max_transition  0.15 [current_design]
set_max_capacitance 0.10 [current_design]
set_max_fanout      30   [current_design]

# Input Driver: Standard RVT buffer
set SYNC_INPUTS [remove_from_collection [all_inputs] [get_ports {clk rst_n}]]
set_driving_cell -lib_cell SAEDRVT14_BUF_4 -pin X $SYNC_INPUTS

# Output Load: Capacitance equivalent to 2 standard NAND2 gates
set BUS_OUTPUTS [remove_from_collection [all_outputs] [get_ports {o_debug_x4 o_mispredict_flag}]]
set_load [expr {[load_of saed14rvt_base_ss0p72v125c/SAEDRVT14_ND2_1/A1] * 2}] $BUS_OUTPUTS

# Bus Delays: Budget 0.5 ns (25% cycle time) for external memory setup/access
set_input_delay     -clock clk 0.5 [get_ports {i_rdata d_rdata d_ready}]
set_output_delay    -clock clk 0.5 [get_ports {i_addr i_req d_addr d_wdata d_we d_req}]

# Cut Asynchronouc and Observability Paths
set_false_path -from [get_ports rst_n]
set_false_path -to [get_ports {o_debug_x4 o_mispredict_flag}]

# Optimization Directives
set_max_area 0
catch {set_max_leakage_power 0}

check_timing > ./reports/pre_check_timing.rpt

# ------------------------------------------------------------------------------
# 4. Synthesize & Optimize Logic
# ------------------------------------------------------------------------------
set_dynamic_optimization true
set_leakage_optimization true

if {[catch {compile_ultra -retime -gate_clock} err]} {
    puts "compile_ultra license unavailable; using compile with high mapping effort."
    compile -map_effort high -area_effort high -gate_clock
}

# ------------------------------------------------------------------------------
# 5. Enhanced Power Analysis Configuration
# ------------------------------------------------------------------------------
catch {set_operating_conditions -analysis_type single [get_operating_conditions]}

# Asynchronous Reset: Held at logic 1(inactive), zero toggles during runtime
set_switching_activity -static_probability 1.0 -toggle_rate 0.0 [get_ports rst_n]

# Clock: 50% duty cycle, 2 transitions per clock cycle
set_switching_activity -static_probability 0.5 -toggle_rate 2.0 -base_clock clk [get_ports clk]

# Bus Inputs (i_rdata, d_rdata, d_ready):
# Typical RISC-V instruction and data stream toggle rates average 15%-20%
set_switching_activity -static_probability 0.5 -toggle_rate 0.2 -base_clock clk [get_ports {i_rdata d_rdata d_ready}]

# Enable logic switching propagation through all internal pipeline stages
catch {set_power_prediction true}

# ------------------------------------------------------------------------------
# 6. Extract PPA Reports
# ------------------------------------------------------------------------------
# A) Performance (Timing): Setup slack, critical path latency, and data arrivals
report_timing -delay max -max_paths 10 -significant_digits 3 > ./reports/timing_setup.rpt
report_timing -delay min -max_paths 10 -significant_digits 3 > ./reports/timing_hold.rpt

# B) Area: Hierarchical gate count, combinational, and sequential cell breakdown
report_area -hierarchy > ./reports/area.rpt

# C) Enhanced Power Reports:
# Hierarchical breakdown: Module-by-module breakdown (ALU, RegFile, Hazard, etc.)
report_power -analysis_effort high -hierarchy > ./reports/power_hierarchy.rpt

# Categorized summary: Sequential cells vs. Combinational logic vs. Clock network
report_power -analysis_effort high -verbose > ./reports/power_detailed.rpt

# D) QoR: High-level Quality of Results metric summary
report_qor > ./reports/qor.rpt

# E) Violations: Lists any setup, max capacitance, transition, or fanout violations
report_constraint -all_violators > ./reports/violators.rpt

# F) Multi-Vth Standard Cell Distribution (HVT, RVT, LVT %)
report_threshold_voltage_group > ./reports/vth_distribution.rpt

# ------------------------------------------------------------------------------
# 7. Export Gate-Level Netlist & Constraints
# ------------------------------------------------------------------------------
write_file -format verilog -hierarchy -output ./output/${TOP_MODULE}_synth.v
write_sdc -nosplit -version 2.0 ./output/${TOP_MODULE}.sdc

puts "=========================================================================="
puts "  Synthesis & Enhanced Power Analysis Complete for ${TOP_MODULE}!        "
puts "  Reports written to ./reports/                                           "
puts "=========================================================================="