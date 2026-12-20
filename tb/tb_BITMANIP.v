`timescale 1ns/1ps

module tb_BITMANIP ();
    reg         BIT_En;
    reg  [31:0] SrcAE;
    reg  [31:0] SrcBE;
    reg  [2:0]  BIT_Control;
    wire [31:0] BIT_Result;

    integer error_count = 0;

    BITMANIP uut (
        .BIT_En(BIT_En),
        .SrcAE(SrcAE),
        .SrcBE(SrcBE),
        .BIT_Control(BIT_Control),
        .BIT_Result(BIT_Result)
    );

    task test_bit;
        input [159:0] test_name;
        input         in_en;
        input [2:0]   in_ctrl;
        input [31:0]  in_a;
        input [31:0]  in_b;
        input [31:0]  exp_result;
        begin
            BIT_En      = in_en;
            BIT_Control = in_ctrl;
            SrcAE       = in_a;
            SrcBE       = in_b;
            #10;
            if (BIT_Result === exp_result) begin
                $display("%-18s | [PASS] Result = %h", test_name, BIT_Result);
            end else begin
                $display("%-18s | [FAIL] Actual = %h | Expected = %h", test_name, BIT_Result, exp_result);
                error_count = error_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("build/bitmanip_waveform.vcd");
        $dumpvars(0, tb_BITMANIP);

        test_bit("clz (MSB=1)",      1'b1, 3'b000, 32'h80000000, 32'd0,        32'h00000000);
        test_bit("clz (LSB=1)",      1'b1, 3'b000, 32'h00000001, 32'd0,        32'h0000001F);
        test_bit("clz (zero)",       1'b1, 3'b000, 32'h00000000, 32'd0,        32'h00000020);
        test_bit("cpop (0xF)",       1'b1, 3'b001, 32'h0000000F, 32'd0,        32'h00000004);
        test_bit("rev8",             1'b1, 3'b010, 32'h12345678, 32'd0,        32'h78563412);
        test_bit("rol (4)",          1'b1, 3'b011, 32'h000000F0, 32'd4,        32'h00000F00);
        test_bit("ror (4)",          1'b1, 3'b100, 32'h000000FF, 32'd4,        32'hF000000F);
        test_bit("ctz (0x18)",       1'b1, 3'b101, 32'h00000018, 32'd0,        32'h00000003);
        test_bit("ctz (MSB=1)",      1'b1, 3'b101, 32'h80000000, 32'd0,        32'h0000001F);
        test_bit("ctz (zero)",       1'b1, 3'b101, 32'h00000000, 32'd0,        32'h00000020);
        test_bit("min (-5, +3)",     1'b1, 3'b110, 32'hFFFFFFFB, 32'h00000003, 32'hFFFFFFFB);
        test_bit("max (-5, +3)",     1'b1, 3'b111, 32'hFFFFFFFB, 32'h00000003, 32'h00000003);
        test_bit("Isolated (En=0)",  1'b0, 3'b111, 32'hDEADBEEF, 32'h12345678, 32'h00000000);

        if (error_count == 0)
            $display("ALL BITMANIP TESTS PASSED!");
        else
            $display("BITMANIP SIMULATION FAILED: %0d mismatches", error_count);

        $finish;
    end
endmodule