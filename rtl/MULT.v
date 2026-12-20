module MULT(
    input  wire        MULT_En,
    input  wire [1:0]  MUL_Control,
    input  wire [31:0] SrcA,
    input  wire [31:0] SrcB, 
    output reg  [31:0] MUL_Result
);

    wire [31:0] op_a = MULT_En ? SrcA : 32'h00000000;
    wire [31:0] op_b = MULT_En ? SrcB : 32'h00000000;

    // Unified 33x33 signed multiplier:
    // 2'b00 (MUL):    signed x signed (lower 32 bits)
    // 2'b01 (MULH):   signed x signed (upper 32 bits)
    // 2'b10 (MULHSU): signed x unsigned (upper 32 bits)
    // 2'b11 (MULHU):  unsigned x unsigned (upper 32 bits)
    wire a_is_signed = (MUL_Control != 2'b11);
    wire b_is_signed = (MUL_Control == 2'b00) || (MUL_Control == 2'b01);

    wire signed [32:0] ext_a    = {a_is_signed & op_a[31], op_a};
    wire signed [32:0] ext_b    = {b_is_signed & op_b[31], op_b};
    wire signed [65:0] mul_full = $signed(ext_a) * $signed(ext_b);

    always @(*) begin
        if (!MULT_En) begin
            MUL_Result = 32'h00000000;
        end else if (MUL_Control == 2'b00) begin
            MUL_Result = mul_full[31:0];
        end else begin
            MUL_Result = mul_full[63:32];
        end
    end
endmodule

/*
module MULT (
    input  wire        MULT_En,
    input  wire [1:0]  MUL_Control,
    input  wire [31:0] SrcA,
    input  wire [31:0] SrcB,
    output reg  [31:0] MUL_Result
);

    wire [31:0] op_a = MULT_En ? SrcA : 32'h00000000;
    wire [31:0] op_b = MULT_En ? SrcB : 32'h00000000;

    wire signed [63:0] mul_ss = $signed(op_a) * $signed(op_b);
    wire signed [63:0] mul_su = $signed(op_a) * $signed({1'b0, op_b});
    wire        [63:0] mul_uu = op_a * op_b;

    always @(*) begin
        if (!MULT_En) begin
            MUL_Result = 32'h00000000;
        end else begin
            case (MUL_Control)
                2'b00:   MUL_Result = mul_ss[31:0];   // MUL
                2'b01:   MUL_Result = mul_ss[63:32];  // MULH
                2'b10:   MUL_Result = mul_su[63:32];  // MULHSU
                2'b11:   MUL_Result = mul_uu[63:32];  // MULHU
                default: MUL_Result = 32'h00000000;
            endcase
        end
    end
endmodule
*/