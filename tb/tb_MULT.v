//i use an initial block to change values over time
//any variable that i assign values to inside an initial @ always 
//block must be decalred as reg
    //Verilog syntax forces you to use reg for any variable assigned inside an always block
//input --> reg
//output --> wire
//testbench --> top-level container

//module ABC(...);  --> hardware module
    //contain synthesisable logic (assign, always @(*))
//module ABC();     --> testbench
    //contain simulation-only behavioral code (initial, #10, $display, $finish)


//time unit & time precision
`timescale 1ns/1ps

module tb_MULT();
    reg         MULT_En;
    reg  [1:0]  MUL_Control;
    reg  [31:0] SrcA;
    reg  [31:0] SrcB;
    wire [31:0] MUL_Result;

    integer error_count = 0;

    MULT uut (
        .MULT_En(MULT_En),
        .MUL_Control(MUL_Control),
        .SrcA(SrcA),
        .SrcB(SrcB),
        .MUL_Result(MUL_Result)
    );

    task test_MULT;
        input [159:0] test_name;
        input         in_en;
        input [1:0]   in_ctrl;
        input [31:0]  in_a;
        input [31:0]  in_b;
        input [31:0]  exp_result;
        begin
            MULT_En     = in_en;
            MUL_Control = in_ctrl;
            SrcA        = in_a;
            SrcB        = in_b;
            #10;
            if (MUL_Result === exp_result) begin
                $display("%-18s | [PASS] Result = %h", test_name, MUL_Result);
            end else begin
                $display("%-18s | [FAIL] Actual = %h | Expected = %h", test_name, MUL_Result, exp_result);
                error_count = error_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("build/mult_waveform.vcd");
        $dumpvars(0, tb_MULT);

        test_MULT("MUL",              1'b1, 2'b00, 32'd10,       32'd20,       32'h000000C8);
        test_MULT("MULH (pos)",       1'b1, 2'b01, 32'h00020000, 32'h00020000, 32'h00000004);
        test_MULT("MULH (neg*pos)",   1'b1, 2'b01, 32'h80000000, 32'd3,        32'hFFFFFFFE);
        test_MULT("MULHSU",           1'b1, 2'b10, 32'hFFFFFFFF, 32'h00000002, 32'hFFFFFFFF);
        test_MULT("MULHU",            1'b1, 2'b11, 32'h80000000, 32'h00000002, 32'h00000001);
        test_MULT("Isolated (En=0)",  1'b0, 2'b00, 32'hDEADBEEF, 32'h12345678, 32'h00000000);

        if (error_count == 0)
            $display("ALL MULT TESTS PASSED!");
        else
            $display("MULT SIMULATION FAILED: %0d mismatches", error_count);
        $finish;
    end
endmodule

