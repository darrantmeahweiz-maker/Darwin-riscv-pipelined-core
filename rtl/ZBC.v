module ZBC (
    input  wire        ZBC_En,
    input  wire [1:0]  ZBC_Control, // funct3[1:0]: 01=clmul, 10=clmulr, 11=clmulh
    input  wire [31:0] SrcA,
    input  wire [31:0] SrcB,
    output reg  [31:0] ZBC_Result
);

    wire [31:0] op_a = ZBC_En ? SrcA : 32'h00000000;
    wire [31:0] op_b = ZBC_En ? SrcB : 32'h00000000;

    reg [63:0] clmul_prod;

    always @(*) begin : proc_zbc
        integer i;
        clmul_prod = 64'h00000000_00000000;
        for (i = 0; i < 32; i = i + 1) begin
            if (op_b[i]) begin
                clmul_prod = clmul_prod ^ ({32'h00000000, op_a} << i);
            end
        end

        if (!ZBC_En) begin
            ZBC_Result = 32'h00000000;
        end else begin
            case (ZBC_Control)
                2'b01:   ZBC_Result = clmul_prod[31:0];  // clmul
                2'b10:   ZBC_Result = clmul_prod[62:31]; // clmulr
                2'b11:   ZBC_Result = clmul_prod[63:32]; // clmulh
                default: ZBC_Result = 32'h00000000;
            endcase
        end
    end

endmodule