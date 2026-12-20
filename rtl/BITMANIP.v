module BITMANIP (
    input  wire        BIT_En,
    input  wire [31:0] SrcAE,
    input  wire [31:0] SrcBE,
    input  wire [2:0]  BIT_Control,
    output reg  [31:0] BIT_Result
);

    wire [31:0] op_a = BIT_En ? SrcAE : 32'h00000000;
    wire [31:0] op_b = BIT_En ? SrcBE : 32'h00000000;

    always @(*) begin : proc_bitmanip
        integer i;

        BIT_Result = 32'h00000000;

        if (!BIT_En) begin
            BIT_Result = 32'h00000000;
        end else begin
            case (BIT_Control)
                3'b000: begin // clz (count leading zeros)
                    BIT_Result = 32'd32;
                    for (i = 0; i < 32; i = i + 1) begin
                        if (op_a[i]) begin
                            BIT_Result = 31 - i;
                        end
                    end
                end

                3'b001: begin // cpop (population count)
                    BIT_Result = 32'd0;
                    for (i = 0; i < 32; i = i + 1) begin
                        BIT_Result = BIT_Result + {31'd0, op_a[i]};
                    end
                end

                3'b010: begin // rev8 (byte reverse / RV32 endian swap)
                    BIT_Result = {op_a[7:0], op_a[15:8], op_a[23:16], op_a[31:24]};
                end

                3'b011: begin // rol (rotate left)
                    if (op_b[4:0] == 5'd0) begin
                        BIT_Result = op_a;
                    end else begin
                        BIT_Result = (op_a << op_b[4:0]) | (op_a >> (6'd32 - {1'b0, op_b[4:0]}));
                    end
                end

                3'b100: begin // ror (rotate right)
                    if (op_b[4:0] == 5'd0) begin
                        BIT_Result = op_a;
                    end else begin
                        BIT_Result = (op_a >> op_b[4:0]) | (op_a << (6'd32 - {1'b0, op_b[4:0]}));
                    end
                end

                3'b101: begin // ctz (count trailing zeros)
                    BIT_Result = 32'd32;
                    for (i = 31; i >= 0; i = i - 1) begin
                        if (op_a[i]) begin
                            BIT_Result = i;
                        end
                    end
                end

                3'b110: begin // min (signed minimum)
                    BIT_Result = ($signed(op_a) < $signed(op_b)) ? op_a : op_b;
                end

                3'b111: begin // max (signed maximum)
                    BIT_Result = ($signed(op_a) > $signed(op_b)) ? op_a : op_b;
                end

                default: begin
                    BIT_Result = 32'h00000000;
                end
            endcase
        end
    end

endmodule