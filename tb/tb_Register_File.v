`timescale 1ns / 1ps

module tb_Register_File();

    // 1. Declare Testbench Signals
    reg  [4:0]  A1;
    reg  [4:0]  A2;
    reg  [4:0]  A3;
    reg  [31:0] ResultW;
    reg         RegWriteW;
    reg         i_Clk;
    reg         rst_n;

    wire [31:0] RD1D;
    wire [31:0] RD2D;
    wire [31:0] o_debug_x4;

    integer error_count = 0;

    // 2. Instantiate the Register File
    Register_File #(
        .p_DATA_DMEM_SIZE(4096)
    ) uut (
        .A1(A1),
        .A2(A2),
        .A3(A3),
        .ResultW(ResultW),
        .RegWriteW(RegWriteW),
        .i_Clk(i_Clk),
        .rst_n(rst_n),
        .RD1D(RD1D),
        .RD2D(RD2D),
        .o_debug_x4(o_debug_x4)
    );

    // 3. Generate a 100MHz Clock (Toggles every 5ns)
    always #5 i_Clk = ~i_Clk;

    // 4. Test Sequence
    initial begin
        $dumpfile("build/rf_waveform.vcd");
        $dumpvars(0, tb_Register_File);

        i_Clk     = 1'b0;
        rst_n     = 1'b0; // Assert active-low reset
        A1        = 5'd0;
        A2        = 5'd0;
        A3        = 5'd0;
        ResultW   = 32'h0;
        RegWriteW = 1'b0;

        // ---------------------------------------------------------
        // TEST 1: Active-Low Reset & Bare-Metal SP/GP Initialization
        // ---------------------------------------------------------
        #12;
        rst_n = 1'b1; // Release reset cleanly between clock edges
        #2;
        A1 = 5'd2;    // Read sp (x2)
        A2 = 5'd3;    // Read gp (x3)
        #1;

        if (RD1D === 32'h10010FFC && RD2D === 32'h10010000) begin
            $display("RESET_CHECK   | [PASS] SP=%h GP=%h", RD1D, RD2D);
        end else begin
            $display("RESET_CHECK   | [FAIL] Actual SP=%h GP=%h | Expected 10010ffc 10010000", RD1D, RD2D);
            error_count = error_count + 1;
        end

        // ---------------------------------------------------------
        // TEST 2: Normal Write & Read + WB-to-ID Bypass Check
        // ---------------------------------------------------------
        @(negedge i_Clk);
        A1        = 5'd5;
        A3        = 5'd5;
        ResultW   = 32'hDEADBEEF;
        RegWriteW = 1'b1;
        #1;
        if (RD1D === 32'hDEADBEEF) begin
            $display("WB_ID_BYPASS  | [PASS] Bypassed x5=%h", RD1D);
        end else begin
            $display("WB_ID_BYPASS  | [FAIL] Actual=%h | Expected=deadbeef", RD1D);
            error_count = error_count + 1;
        end

        @(posedge i_Clk);
        #1;
        RegWriteW = 1'b0;
        #1;
        if (RD1D === 32'hDEADBEEF) begin
            $display("NORMAL_WRITE  | [PASS] Stored x5=%h", RD1D);
        end else begin
            $display("NORMAL_WRITE  | [FAIL] Actual=%h | Expected=deadbeef", RD1D);
            error_count = error_count + 1;
        end

        // ---------------------------------------------------------
        // TEST 3: x0 Hardwired Protection
        // ---------------------------------------------------------
        @(negedge i_Clk);
        A3        = 5'd0;
        ResultW   = 32'hFFFFFFFF;
        RegWriteW = 1'b1;

        @(posedge i_Clk);
        #1;
        RegWriteW = 1'b0;
        A1        = 5'd0;
        #1;

        if (RD1D === 32'h00000000) begin
            $display("X0_PROTECT    | [PASS] x0=%h", RD1D);
        end else begin
            $display("X0_PROTECT    | [FAIL] Actual=%h | Expected=00000000", RD1D);
            error_count = error_count + 1;
        end

        // ---------------------------------------------------------
        // TEST 4: RegWrite Enable Signal Check
        // ---------------------------------------------------------
        @(negedge i_Clk);
        A3        = 5'd10;
        ResultW   = 32'h12345678;
        RegWriteW = 1'b0;

        @(posedge i_Clk);
        #1;
        A1 = 5'd10;
        #1;

        if (RD1D === 32'h00000000) begin
            $display("WRITE_DISABLE | [PASS] x10=%h", RD1D);
        end else begin
            $display("WRITE_DISABLE | [FAIL] Actual=%h | Expected=00000000", RD1D);
            error_count = error_count + 1;
        end

        // ---------------------------------------------------------
        // TEST 5: Debug Port o_debug_x4 Check
        // ---------------------------------------------------------
        @(negedge i_Clk);
        A3        = 5'd4;
        ResultW   = 32'h00000001;
        RegWriteW = 1'b1;

        @(posedge i_Clk);
        #1;
        RegWriteW = 1'b0;
        #1;

        if (o_debug_x4 === 32'h00000001) begin
            $display("DEBUG_X4_PORT | [PASS] o_debug_x4=%h", o_debug_x4);
        end else begin
            $display("DEBUG_X4_PORT | [FAIL] Actual=%h | Expected=00000001", o_debug_x4);
            error_count = error_count + 1;
        end

        if (error_count == 0)
            $display("ALL REGISTER FILE TESTS PASSED!");
        else
            $display("REGISTER FILE SIMULATION FAILED: %0d mismatches", error_count);
        $finish;
    end

endmodule