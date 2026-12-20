module Mux_ExecSelE (
    input       [2:0]   ExecSelE,
    input       [31:0]  ALU,
    input       [31:0]  MULT,
    input       [31:0]  CRC,
    input       [31:0]  BITMANIP,
    input       [31:0]  ZBC,
    output reg  [31:0]  ALUResultE
);

    always @(*) begin
        case (ExecSelE) 
            3'b000:     ALUResultE = ALU;
            3'b001:     ALUResultE = MULT;
            3'b010:     ALUResultE = CRC;
            3'b011:     ALUResultE = BITMANIP;
            3'b100:     ALUResultE = ZBC;
            default:    ALUResultE = ALU;
        endcase
    end
endmodule