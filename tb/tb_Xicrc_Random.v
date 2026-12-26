`timescale 1ns / 1ps

module tb_Xicrc_Random();
    reg        crc_en;
    reg [1:0]  crc_ctrl;
    reg [31:0] src_a;
    reg [31:0] src_b;
    wire [31:0] crc_res;

    CRC dut (
        .CRC_En      (crc_en),
        .CRC_Control (crc_ctrl),
        .SrcA        (src_a),
        .SrcB        (src_b),
        .CRC_Result  (crc_res)
    );

    integer fd, rc, n_pass, n_fail, n_iso_fail, expect_iso;
    reg [1:0]  op;
    reg [31:0] d, s, exp;
    reg [1023:0] vec_file;

    initial begin
        n_pass = 0; n_fail = 0; n_iso_fail = 0;
        if (!$value$plusargs("VEC=%s", vec_file)) vec_file = "step4/xicrc_vectors.txt";
        if (!$value$plusargs("EXPECT_ISO=%d", expect_iso)) expect_iso = 1;
        fd = $fopen(vec_file, "r");
        if (fd == 0) begin $display("ERROR: Cannot open %0s", vec_file); $finish; end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%d %h %h %h\n", op, d, s, exp);
            if (rc == 4) begin
                crc_en = 1'b1; crc_ctrl = op; src_a = d; src_b = s;
                #1;
                if (crc_res === exp) n_pass = n_pass + 1;
                else begin
                    if (n_fail < 5)
                        $display("FAIL op=%0d data=%08x seed=%08x got=%08x exp=%08x", op, d, s, crc_res, exp);
                    n_fail = n_fail + 1;
                end
                if (expect_iso) begin
                    crc_en = 1'b0; #1;
                    if (crc_res !== 32'h00000000) n_iso_fail = n_iso_fail + 1;
                end
            end
        end
        $fclose(fd);
        $display("[XICRC_RAND] expect_iso=%0d PASS=%0d FAIL=%0d ISO_FAIL=%0d",
                 expect_iso, n_pass, n_fail, n_iso_fail);
        $finish;
    end
endmodule
