`timescale 1ns/1ps

module tb_CRC();
    reg        CRC_En;
    reg [1:0]  CRC_Control;
    reg [31:0] SrcA;
    reg [31:0] SrcB;
    wire [31:0] CRC_Result;

    integer error_count = 0;

    CRC uut (
        .CRC_En(CRC_En),
        .CRC_Control(CRC_Control),
        .SrcA(SrcA),
        .SrcB(SrcB),
        .CRC_Result(CRC_Result)
    );

    task CRCtest;
        input [239:0] test_CRC;
        input         in_en;
        input [1:0]   in_ctrl;
        input [31:0]  in_A;
        input [31:0]  in_B;
        input [31:0]  exp_result;
        begin
            CRC_En      = in_en;
            CRC_Control = in_ctrl;
            SrcA        = in_A;
            SrcB        = in_B;
            #10;
            if (CRC_Result === exp_result) begin
                $display("%-22s | [PASS] Result = %h", test_CRC, CRC_Result);
            end else begin
                $display("%-22s | [FAIL] Actual = %h | Expected = %h", test_CRC, CRC_Result, exp_result);
                error_count = error_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("build/crc_waveform.vcd");
        $dumpvars(0, tb_CRC);

        CRCtest("CRC8 (En=1)",           1'b1, 2'b00, 32'h00000001, 32'h00000000, 32'h00000007);
        CRCtest("CRC16 (En=1)",          1'b1, 2'b01, 32'h00000001, 32'h00000000, 32'h00008005);
        CRCtest("CRC32 (En=1)",          1'b1, 2'b10, 32'h00000001, 32'h00000000, 32'h04C11DB7);
        CRCtest("Default 2'b11 (En=1)",  1'b1, 2'b11, 32'h00000001, 32'h00000000, 32'h00000000);
        CRCtest("CRC32 Isolated (En=0)", 1'b0, 2'b10, 32'hDEADBEEF, 32'h12345678, 32'h00000000);
        CRCtest("CRC16 Isolated (En=0)", 1'b0, 2'b01, 32'hDEADBEEF, 32'h12345678, 32'h00000000);

        if (error_count == 0)
            $display("ALL CRC TESTS PASSED!");
        else
            $display("CRC SIMULATION FAILED: %0d mismatches", error_count);
        $finish;
    end
endmodule