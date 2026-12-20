`timescale 1ns / 1ps
`include "core_config.vh"

module tb_Control_Unit();

    reg [6:0] op;
    reg [2:0] funct3;
    reg [6:0] funct7;
    reg [4:0] rs2D;

    wire        RegWriteD;
    wire [1:0]  ResultSrcD;
    wire        MemWriteD;
    wire [1:0]  JumpD;
    wire        BranchD;
    wire [2:0]  ExecSelD;
    wire [2:0]  BITControlD;
    wire [1:0]  MultControlD;
    wire [1:0]  CRCControlD;
    wire [3:0]  ALUControlD;
    wire        ALUSrcBD;
    wire [1:0]  ALUSrcAD;
    wire [2:0]  ImmSrcD;

    integer error_count = 0;

    Control_Unit dut (
        .op(op),
        .funct3(funct3),
        .funct7(funct7),
        .rs2D(rs2D),
        .RegWriteD(RegWriteD),
        .ResultSrcD(ResultSrcD),
        .MemWriteD(MemWriteD),
        .JumpD(JumpD),
        .BranchD(BranchD),
        .ExecSelD(ExecSelD),
        .BITControlD(BITControlD),
        .MultControlD(MultControlD),
        .CRCControlD(CRCControlD),
        .ALUControlD(ALUControlD),
        .ALUSrcBD(ALUSrcBD),
        .ALUSrcAD(ALUSrcAD),
        .ImmSrcD(ImmSrcD)
    );

    task test_inst;
        input [79:0] inst_name;
        input [6:0]  in_op;
        input [2:0]  in_f3;
        input [6:0]  in_f7;
        input [4:0]  in_rs2;
        input        exp_RegWriteD;
        input [1:0]  exp_ResultSrcD;
        input        exp_MemWriteD;
        input [1:0]  exp_JumpD;
        input        exp_BranchD;
        input [2:0]  exp_ExecSelD;
        input [2:0]  exp_BITControlD;
        input [1:0]  exp_MultControlD;
        input [1:0]  exp_CRCControlD;
        input [3:0]  exp_ALUControlD;
        input        exp_ALUSrcBD;
        input [1:0]  exp_ALUSrcAD;
        input [2:0]  exp_ImmSrcD;
        begin
            op = in_op; funct3 = in_f3; funct7 = in_f7; rs2D = in_rs2;
            #10;
            if (RegWriteD    === exp_RegWriteD    &&
                ResultSrcD   === exp_ResultSrcD   &&
                MemWriteD    === exp_MemWriteD    &&
                JumpD        === exp_JumpD        &&
                BranchD      === exp_BranchD      &&
                ExecSelD     === exp_ExecSelD     &&
                BITControlD  === exp_BITControlD  &&
                MultControlD === exp_MultControlD &&
                CRCControlD  === exp_CRCControlD  &&
                ALUControlD  === exp_ALUControlD  &&
                ALUSrcBD     === exp_ALUSrcBD     &&
                ALUSrcAD     === exp_ALUSrcAD     &&
                ImmSrcD      === exp_ImmSrcD) begin
                $display("%-8s | [PASS]", inst_name);
            end else begin
                $display("%-8s | [FAIL] MISMATCH!", inst_name);
                $display("  Act: RW=%b Res=%b MW=%b J=%b Br=%b Exec=%b BIT=%b M=%b C=%b ALU=%h SB=%b SA=%b Imm=%b",
                         RegWriteD, ResultSrcD, MemWriteD, JumpD, BranchD, ExecSelD, BITControlD, MultControlD, CRCControlD, ALUControlD, ALUSrcBD, ALUSrcAD, ImmSrcD);
                $display("  Exp: RW=%b Res=%b MW=%b J=%b Br=%b Exec=%b BIT=%b M=%b C=%b ALU=%h SB=%b SA=%b Imm=%b",
                         exp_RegWriteD, exp_ResultSrcD, exp_MemWriteD, exp_JumpD, exp_BranchD, exp_ExecSelD, exp_BITControlD, exp_MultControlD, exp_CRCControlD, exp_ALUControlD, exp_ALUSrcBD, exp_ALUSrcAD, exp_ImmSrcD);
                error_count = error_count + 1;
            end
        end
    endtask

    initial begin
        // RV32I Base
        test_inst("ADD",   7'b0110011, 3'b000, 7'b0000000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h1, 1'b0, 2'b00, 3'b000);
        test_inst("SUB",   7'b0110011, 3'b000, 7'b0100000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h2, 1'b0, 2'b00, 3'b000);
        test_inst("SLLI1", 7'b0010011, 3'b001, 7'b0000000, 5'd1,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h6, 1'b1, 2'b00, 3'b000);
        test_inst("LW",    7'b0000011, 3'b010, 7'b0000000, 5'd0,  1'b1, 2'b01, 1'b0, 2'b00, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h1, 1'b1, 2'b00, 3'b000);
        test_inst("SW",    7'b0100011, 3'b010, 7'b0000000, 5'd0,  1'b0, 2'b00, 1'b1, 2'b00, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h1, 1'b1, 2'b00, 3'b001);
        test_inst("BEQ",   7'b1100011, 3'b000, 7'b0000000, 5'd0,  1'b0, 2'b00, 1'b0, 2'b00, 1'b1, 3'b000, 3'b000, 2'b00, 2'b00, 4'h2, 1'b0, 2'b00, 3'b010);
        test_inst("JAL",   7'b1101111, 3'b000, 7'b0000000, 5'd0,  1'b1, 2'b10, 1'b0, 2'b01, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h0, 1'b0, 2'b00, 3'b011);
        test_inst("JALR",  7'b1100111, 3'b000, 7'b0000000, 5'd0,  1'b1, 2'b10, 1'b0, 2'b10, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h1, 1'b1, 2'b00, 3'b000);
        test_inst("LUI",   7'b0110111, 3'b000, 7'b0000000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h0, 1'b1, 2'b10, 3'b100);
        test_inst("AUIPC", 7'b0010111, 3'b000, 7'b0000000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b000, 3'b000, 2'b00, 2'b00, 4'h1, 1'b1, 2'b01, 3'b100);

        // Zmmul
`ifdef ENABLE_ZMMUL
        test_inst("MUL",   7'b0110011, 3'b000, 7'b0000001, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b001, 3'b000, 2'b00, 2'b00, 4'h1, 1'b0, 2'b00, 3'b000);
        test_inst("MULH",  7'b0110011, 3'b001, 7'b0000001, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b001, 3'b000, 2'b01, 2'b00, 4'h6, 1'b0, 2'b00, 3'b000);
`endif
        // Xicrc
`ifdef ENABLE_XICRC
        test_inst("CRCB",  7'b0110011, 3'b000, 7'b1000000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b010, 3'b000, 2'b00, 2'b00, 4'h1, 1'b0, 2'b00, 3'b000);
        test_inst("CRCW",  7'b0110011, 3'b010, 7'b1000000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b010, 3'b000, 2'b00, 2'b10, 4'h9, 1'b0, 2'b00, 3'b000);
`endif
        // Zbb (all 8 instructions including ctz/min/max)
`ifdef ENABLE_ZBB
        test_inst("CLZ",   7'b0010011, 3'b001, 7'b0110000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b000, 2'b00, 2'b00, 4'h6, 1'b1, 2'b00, 3'b000);
        test_inst("CTZ",   7'b0010011, 3'b001, 7'b0110000, 5'd1,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b101, 2'b00, 2'b00, 4'h6, 1'b1, 2'b00, 3'b000);
        test_inst("CPOP",  7'b0010011, 3'b001, 7'b0110000, 5'd2,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b001, 2'b00, 2'b00, 4'h6, 1'b1, 2'b00, 3'b000);
        test_inst("REV8",  7'b0010011, 3'b101, 7'b0110100, 5'd24, 1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b010, 2'b00, 2'b00, 4'h8, 1'b1, 2'b00, 3'b000);
        test_inst("ROL",   7'b0110011, 3'b001, 7'b0110000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b011, 2'b00, 2'b00, 4'h6, 1'b0, 2'b00, 3'b000);
        test_inst("ROR",   7'b0110011, 3'b101, 7'b0110000, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b100, 2'b00, 2'b00, 4'h8, 1'b0, 2'b00, 3'b000);
        test_inst("MIN",   7'b0110011, 3'b100, 7'b0000101, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b110, 2'b00, 2'b00, 4'h5, 1'b0, 2'b00, 3'b000);
        test_inst("MAX",   7'b0110011, 3'b110, 7'b0000101, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b011, 3'b111, 2'b00, 2'b00, 4'h4, 1'b0, 2'b00, 3'b000);
`endif
        // Zbc
`ifdef ENABLE_ZBC
        test_inst("CLMUL", 7'b0110011, 3'b001, 7'b0000101, 5'd0,  1'b1, 2'b00, 1'b0, 2'b00, 1'b0, 3'b100, 3'b000, 2'b00, 2'b00, 4'h6, 1'b0, 2'b00, 3'b000);
`endif

        if (error_count == 0)
            $display("ALL CONTROL UNIT TESTS PASSED!");
        else
            $display("CONTROL UNIT SIMULATION FAILED: %0d mismatches", error_count);
        $finish;
    end
endmodule