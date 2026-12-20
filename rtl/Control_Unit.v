`include "core_config.vh"

module Control_Unit (
    input       [6:0]   op,
    input       [2:0]   funct3,
    input       [6:0]   funct7,  
    input       [4:0]   rs2D, 

    output reg          RegWriteD,
    output reg  [1:0]   ResultSrcD,
    output reg          MemWriteD,
    output reg  [1:0]   JumpD,
    output reg          BranchD,

    output reg  [2:0]   ExecSelD,
    output reg  [2:0]   BITControlD,
    output reg  [1:0]   MultControlD,
    output reg  [1:0]   CRCControlD,
    output reg  [3:0]   ALUControlD,
    output reg          ALUSrcBD,
    output reg  [1:0]   ALUSrcAD,  
    output reg  [2:0]   ImmSrcD     
);

    always @(*) begin
        // Complete default assignments (Prevents inferred latches in Synopsys DC)
        RegWriteD    = 1'b0;
        ResultSrcD   = 2'b00;
        MemWriteD    = 1'b0;
        JumpD        = 2'b00;
        BranchD      = 1'b0;

        ExecSelD     = 3'b000;
        BITControlD  = 3'b000;   // <--- Fixed: prevents 3-bit latch inference
        MultControlD = 2'b00;
        CRCControlD  = 2'b00;

        ALUControlD  = 4'b0000;
        ALUSrcBD     = 1'b0;
        ALUSrcAD     = 2'b00; 
        ImmSrcD      = 3'b000;

        case (op)
            7'b0110011, 7'b0010011: begin   
                RegWriteD   = 1'b1;
                ResultSrcD  = 2'b00;
                ALUSrcBD    = (op == 7'b0010011);
                ImmSrcD     = 3'b000;

               if (op == 7'b0010011) begin
`ifdef ENABLE_ZBB
                    case ({funct7, funct3, rs2D})
                        {7'b0110000, 3'b001, 5'b00000}: begin // clz
                            ExecSelD    = 3'b011;
                            BITControlD = 3'b000;
                        end
                        {7'b0110000, 3'b001, 5'b00001}: begin // ctz
                            ExecSelD    = 3'b011;
                            BITControlD = 3'b101;
                        end
                        {7'b0110000, 3'b001, 5'b00010}: begin // cpop
                            ExecSelD    = 3'b011;
                            BITControlD = 3'b001;
                        end
                        {7'b0110100, 3'b101, 5'b11000}: begin // rev8
                            ExecSelD    = 3'b011;
                            BITControlD = 3'b010;
                        end
                        default: ; // Preserves standard slli, srli, srai
                    endcase
`endif
                end else begin
                    case (funct7)
`ifdef ENABLE_ZBB
                        7'b0110000: begin
                            if (funct3 == 3'b001 || funct3 == 3'b101) begin
                                ExecSelD     = 3'b011;
                                BITControlD  = (funct3 == 3'b001) ? 3'b011 : 3'b100;
                            end
                        end
`endif
`ifdef ENABLE_ZMMUL      
                        7'b0000001: begin
                            if (funct3[2] == 1'b0) begin //MUL/MLH/MULHSU/MULHU only
                                ExecSelD     = 3'b001;
                                MultControlD = funct3[1:0];
                            end
                        end
`endif
`ifdef ENABLE_XICRC
                        7'b1000000: begin
                            ExecSelD     = 3'b010;
                            CRCControlD  = funct3[1:0];
                        end
`endif
                        7'b0000101: begin
                            case (funct3)
`ifdef ENABLE_ZBC
                                3'b001, 3'b010, 3'b011: begin
                                    ExecSelD = 3'b100;  // clmul / clmulr / clmulh
                                end
`endif
`ifdef ENABLE_ZBB
                                3'b100: begin // min (signed)
                                    ExecSelD    = 3'b011;
                                    BITControlD = 3'b110;
                                end
                                3'b110: begin // max (signed)
                                    ExecSelD    = 3'b011;
                                    BITControlD = 3'b111;
                                end
`endif
                                default: ;
                            endcase
                        end
                        default: ;
                    endcase
                end

                case (funct3)
                    3'b000: ALUControlD = (funct7[5] == 1'b1 && op == 7'b0110011) ? 4'h2 : 4'h1;
                    3'b001: ALUControlD = 4'h6;
                    3'b010: ALUControlD = 4'h9;
                    3'b011: ALUControlD = 4'hA;
                    3'b100: ALUControlD = 4'h5;
                    3'b101: ALUControlD = (funct7[5] == 1'b1) ? 4'h8 : 4'h7;
                    3'b110: ALUControlD = 4'h4;
                    3'b111: ALUControlD = 4'h3;
                    default: ALUControlD = 4'h0;
                endcase
            end

            7'b0000011: begin               
                RegWriteD   = 1'b1;
                ResultSrcD  = 2'b01;
                ALUSrcBD    = 1'b1;
                ImmSrcD     = 3'b000;
                ALUControlD = 4'h1;
            end

            7'b0100011: begin               
                MemWriteD   = 1'b1;
                ALUSrcBD    = 1'b1;
                ImmSrcD     = 3'b001;
                ALUControlD = 4'h1;
            end

            7'b1100011: begin               
                ALUSrcBD    = 1'b0;
                ImmSrcD     = 3'b010;   
                BranchD     = 1'b1;
                case(funct3)
                    3'b000: ALUControlD = 4'h2;
                    3'b001: ALUControlD = 4'hB;
                    3'b100: ALUControlD = 4'hC;
                    3'b101: ALUControlD = 4'hD;
                    3'b110: ALUControlD = 4'hE;
                    3'b111: ALUControlD = 4'hF;
                    default: ALUControlD = 4'h0;
                endcase
            end

            7'b1101111: begin               
                RegWriteD   = 1'b1;
                JumpD       = 2'b01;
                ResultSrcD  = 2'b10;
                ImmSrcD     = 3'b011;
            end

            7'b1100111: begin               
                RegWriteD   = 1'b1;
                JumpD       = 2'b10;
                ResultSrcD  = 2'b10;
                ALUSrcBD    = 1'b1;
                ImmSrcD     = 3'b000;
                ALUControlD = 4'h1;
            end

            7'b0110111: begin   
                RegWriteD   = 1'b1;
                ResultSrcD  = 2'b00;
                ALUSrcAD    = 2'b10;  
                ALUSrcBD    = 1'b1;
                ImmSrcD     = 3'b100;
                ALUControlD = 4'h0;
            end

            7'b0010111: begin 
                RegWriteD   = 1'b1;
                ResultSrcD  = 2'b00;
                ALUSrcAD    = 2'b01;
                ALUSrcBD    = 1'b1;
                ImmSrcD     = 3'b100;
                ALUControlD = 4'h1;
            end

            7'b1110011, 7'b0001111: begin               
            end

            default: begin
            end
        endcase
    end
endmodule