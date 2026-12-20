`timescale 1ns/1ps

module tb_ZBC();
    reg         ZBC_En;
    reg [1:0]   ZBC_Control;
    reg [31:0]  SrcA;
    reg [31:0]  SrcB;
    wire [31:0] ZBC_Result;

    integer error_count = 0;

    ZBC uut (
        .ZBC_En(ZBC_En),
        .ZBC_Control(ZBC_Control),
        .SrcA(SrcA),
        .SrcB(SrcB),
        .ZBC_Result(ZBC_Result)
    );

    task ZBCtest;
        input [239:0] name;
        input         in_en;
        input [1:0]   in_ctrl;
        input [31:0]  in_A;
        input [31:0]  in_B;
        input [31:0]  exp;
        begin
            ZBC_En      = in_en;
            ZBC_Control = in_ctrl;
            SrcA        = in_A;
            SrcB        = in_B;
            #10;
            if (ZBC_Result === exp) begin
                $display("%-24s | [PASS] Result = %h", name, ZBC_Result);
            end else begin
                $display("%-24s | [FAIL] Actual = %h | Expected = %h", name, ZBC_Result, exp);
                error_count = error_count + 1;
            end
        end
    endtask

    initial begin
        ZBCtest("clmul  3 x 5",          1'b1, 2'b01, 32'h00000003, 32'h00000005, 32'h0000000F);
        ZBCtest("clmul  MSB x MSB",      1'b1, 2'b01, 32'h80000000, 32'h80000000, 32'h00000000);
        ZBCtest("clmulr MSB x MSB",      1'b1, 2'b10, 32'h80000000, 32'h80000000, 32'h80000000);
        ZBCtest("clmulh MSB x MSB",      1'b1, 2'b11, 32'h80000000, 32'h80000000, 32'h40000000);
        ZBCtest("clmulr MSB x 1",        1'b1, 2'b10, 32'h80000000, 32'h00000001, 32'h00000001);
        ZBCtest("clmul  CRC32 poly",     1'b1, 2'b01, 32'hDEADBEEF, 32'h04C11DB7, 32'h1300A71D);
        ZBCtest("clmulr CRC32 poly",     1'b1, 2'b10, 32'hDEADBEEF, 32'h04C11DB7, 32'h06453A4C);
        ZBCtest("clmulh CRC32 poly",     1'b1, 2'b11, 32'hDEADBEEF, 32'h04C11DB7, 32'h03229D26);
        ZBCtest("ZBC Isolated (En=0)",   1'b0, 2'b01, 32'hDEADBEEF, 32'h04C11DB7, 32'h00000000);

        if (error_count == 0)
            $display("ALL ZBC TESTS PASSED!");
        else
            $display("ZBC SIMULATION FAILED: %0d mismatches", error_count);
        $finish;
    end
endmodule