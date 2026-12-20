`include "core_config.vh"

module CRC(
    input wire        CRC_En,
    input wire [1:0]  CRC_Control,
    input wire [31:0] SrcA,
    input wire [31:0] SrcB, 
    output reg [31:0] CRC_Result
);

`ifdef ENABLE_CRC_ISO
    wire        iso_en_8    = CRC_En & (CRC_Control == 2'b00);
    wire        iso_en_16   = CRC_En & (CRC_Control == 2'b01);
    wire        iso_en_32   = CRC_En & (CRC_Control == 2'b10);

    wire [31:0] data_8      = iso_en_8  ? SrcA : 32'h00000000;
    wire [31:0] seed_8      = iso_en_8  ? SrcB : 32'h00000000;
    wire [31:0] data_16     = iso_en_16 ? SrcA : 32'h00000000;
    wire [31:0] seed_16     = iso_en_16 ? SrcB : 32'h00000000;
    wire [31:0] data_32     = iso_en_32 ? SrcA : 32'h00000000;
    wire [31:0] seed_32     = iso_en_32 ? SrcB : 32'h00000000;
`else
    wire [31:0] data_8      = SrcA;
    wire [31:0] seed_8      = SrcB;
    wire [31:0] data_16     = SrcA;
    wire [31:0] seed_16     = SrcB;
    wire [31:0] data_32     = SrcA;
    wire [31:0] seed_32     = SrcB;
`endif


    // CRC8/SMBus (0x07), MSB-first
    function [7:0] CRC8 (input [31:0] data, input [31:0] seed); //8'h07
        reg [7:0] crc;
        reg       inv;
        integer   i;
        begin
            crc = seed[7:0];
            for (i=31; i>=0; i = i -1) begin
                inv = crc[7] ^ data[i];
                crc = (crc << 1) ^ ({8{inv}} & 8'h07);
            end
            CRC8 = crc;
        end
    endfunction

    // CRC16/BUYPASS (0x8005), MSB-first
    function [15:0] CRC16 (input [31:0] data, input [31:0] seed); //16'h8005
        reg [15:0] crc;
        reg inv;
        integer i;
        begin
            crc = seed[15:0];
            for (i=31; i>=0; i = i -1) begin
                inv = crc[15] ^ data[i];
                crc = (crc << 1) ^ ({16{inv}} & 16'h8005);
            end
            CRC16 = crc;
        end
    endfunction

    // CRC32/MPEG-2 (0x04C11DB7), MSB-first 
    function [31:0] CRC32 (input [31:0] data, input [31:0] seed); //32'h04C11DB7
        reg [31:0] crc;
        reg inv;
        integer i;
        begin
            crc = seed;
            for (i=31; i>=0; i = i -1) begin
                inv = crc[31] ^ data[i];
                crc = (crc << 1) ^ ({32{inv}} & 32'h04C11DB7);
            end
            CRC32 = crc;
        end
    endfunction

    always @(*) begin 
`ifdef ENABLE_CRC_ISO
    if (!CRC_En) begin
        CRC_Result = 32'h00000000;
    end else begin
        case (CRC_Control)
            2'b00: CRC_Result = {24'h000000, CRC8(data_8, seed_8)};
            2'b01: CRC_Result = {16'h0000, CRC16(data_16, seed_16)};
            2'b10: CRC_Result = CRC32(data_32, seed_32);
            default: CRC_Result = 32'h00000000;
        endcase
    end
`else
        case (CRC_Control)
            2'b00: CRC_Result = {24'h000000, CRC8(data_8, seed_8)};
            2'b01: CRC_Result = {16'h0000, CRC16(data_16, seed_16)};
            2'b10: CRC_Result = CRC32(data_32, seed_32);
            default: CRC_Result = 32'h00000000;
        endcase
`endif
    end
endmodule