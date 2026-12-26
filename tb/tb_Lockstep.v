`timescale 1ns / 1ps

module tb_Lockstep();
    reg clk;
    reg rst_n;

    wire [31:0] i_addr;
    wire        i_req;
    wire [31:0] i_rdata;

    wire [31:0] d_addr;
    wire [31:0] d_wdata;
    wire [3:0]  d_we;
    wire        d_req;
    reg  [31:0] d_rdata;
    reg         d_ready;

    wire        core_mispredict;
    wire [31:0] core_x4;

    RISCV_Core dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .i_addr            (i_addr),
        .i_req             (i_req),
        .i_rdata           (i_rdata),
        .d_addr            (d_addr),
        .d_wdata           (d_wdata),
        .d_we              (d_we),
        .d_req             (d_req),
        .d_rdata           (d_rdata),
        .d_ready           (d_ready),
        .o_mispredict_flag (core_mispredict),
        .o_debug_x4        (core_x4)
    );

    // Behavioral 64 KB Harvard IMEM & DMEM (matches tb_Bench.v)
    reg [31:0] imem [0:16383];
    reg [31:0] dmem [0:16383];
    reg [31:0] dmem_rd;
    reg        dmem_read_ready;

    wire sel_dmem = d_req && (d_addr[31:16] == 16'h1001);
    wire sel_mmio = d_req && (d_addr[31:8]  == 24'h300000);
    wire dmem_we  = sel_dmem && (|d_we);
    wire dmem_oe  = sel_dmem && (d_we == 4'b0000);

    assign i_rdata = i_req ? imem[i_addr[15:2]] : 32'h00000013;

    always @(posedge clk) begin
        if (dmem_we) begin
            if (d_we[0]) dmem[d_addr[15:2]][7:0]   <= d_wdata[7:0];
            if (d_we[1]) dmem[d_addr[15:2]][15:8]  <= d_wdata[15:8];
            if (d_we[2]) dmem[d_addr[15:2]][23:16] <= d_wdata[23:16];
            if (d_we[3]) dmem[d_addr[15:2]][31:24] <= d_wdata[31:24];
        end
        if (dmem_oe) begin
            dmem_rd <= dmem[d_addr[15:2]];
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dmem_read_ready <= 1'b0;
        end else if (dmem_oe && !dmem_read_ready) begin
            dmem_read_ready <= 1'b1;
        end else begin
            dmem_read_ready <= 1'b0;
        end
    end

    always @(*) begin
        if (sel_mmio) begin
            d_rdata = 32'h00000000;
            d_ready = 1'b1;
        end else if (sel_dmem) begin
            d_rdata = dmem_rd;
            d_ready = dmem_oe ? dmem_read_ready : 1'b1;
        end else begin
            d_rdata = 32'h00000000;
            d_ready = 1'b1;
        end
    end

    // Clock & Init
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    reg [1023:0] imem_file;
    reg [1023:0] dmem_file;
    reg [1023:0] out_file;
    integer max_cycles;
    integer fd;
    integer k;

    initial begin
        for (k = 0; k < 16384; k = k + 1) begin
            imem[k] = 32'h00000013;
            dmem[k] = 32'h00000000;
        end
        dmem_rd = 32'h0;

        if (!$value$plusargs("IMEM=%s", imem_file)) begin
            $display("ERROR: Missing +IMEM"); $finish;
        end
        $readmemh(imem_file, imem);

        if ($value$plusargs("DMEM=%s", dmem_file)) begin
            $readmemh(dmem_file, dmem);
        end
        if (!$value$plusargs("OUT=%s", out_file)) begin
            out_file = "step4/rtl_commits.log";
        end
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 200000;

        fd = $fopen(out_file, "w");
        if (fd == 0) begin
            $display("ERROR: Cannot open %0s", out_file); $finish;
        end

        rst_n = 1'b0;
        #20;
        rst_n = 1'b1;
    end

    // Shadow pipeline commit tracker (zero RTL edits)
    reg        s_valid_D, s_valid_E, s_valid_M, s_valid_W;
    reg [31:0] s_pc_E, s_pc_M, s_pc_W;
    reg [31:0] s_insn_E, s_insn_M, s_insn_W;
    reg        s_st_en_W;
    reg [31:0] s_st_addr_W, s_st_wdata_W;
    reg [3:0]  s_st_we_W;
    reg [1:0]  s_st_size_W;
    integer    cyc, retired;

    always @(posedge clk) begin
        if (!rst_n) begin
            s_valid_D <= 1'b0; s_valid_E <= 1'b0; s_valid_M <= 1'b0; s_valid_W <= 1'b0;
            s_pc_E <= 32'h0; s_pc_M <= 32'h0; s_pc_W <= 32'h0;
            s_insn_E <= 32'h0; s_insn_M <= 32'h0; s_insn_W <= 32'h0;
            s_st_en_W <= 1'b0; s_st_addr_W <= 32'h0; s_st_wdata_W <= 32'h0;
            s_st_we_W <= 4'h0; s_st_size_W <= 2'h0;
            cyc <= 0; retired <= 0;
        end else begin
            cyc <= cyc + 1;

            if (!dut.StallM && s_valid_W) begin
                retired <= retired + 1;
                if (s_st_en_W) begin
                    $fwrite(fd, "%08x %08x %0d %02d %08x 1 %08x %08x %x %0d\n",
                            s_pc_W, s_insn_W, dut.RegWriteW, dut.RdW, dut.ResultW,
                            s_st_addr_W, s_st_wdata_W, s_st_we_W, s_st_size_W);
                end else begin
                    $fwrite(fd, "%08x %08x %0d %02d %08x 0 00000000 00000000 0 0\n",
                            s_pc_W, s_insn_W, dut.RegWriteW, dut.RdW, dut.ResultW);
                end
                if (s_st_en_W && (s_st_addr_W == 32'h30000010)) begin
                    $fclose(fd);
                    $display("[LOCKSTEP_TB] TOHOST=%08x retired=%0d cycles=%0d",
                             s_st_wdata_W, retired + 1, cyc + 1);
                    $finish;
                end
            end

            // Match Register_IF_ID priority: FlushD overrides StallD
            if (dut.FlushD) begin
                s_valid_D <= 1'b0;
            end else if (!dut.StallD) begin
                s_valid_D <= 1'b1;
            end

            // Match Register_ID_EX priority: !StallE then FlushE
            if (!dut.StallE) begin
                if (dut.FlushE) begin
                    s_valid_E <= 1'b0;
                end else begin
                    s_valid_E <= s_valid_D;
                    s_pc_E    <= dut.PCD;
                    s_insn_E  <= dut.InstrD;
                end
            end

            // Match Register_EX_MEM & Register_MEM_WB (.StallW(StallM))
            if (!dut.StallM) begin
                s_valid_M <= s_valid_E;
                s_pc_M    <= s_pc_E;
                s_insn_M  <= s_insn_E;

                s_valid_W    <= s_valid_M;
                s_pc_W       <= s_pc_M;
                s_insn_W     <= s_insn_M;
                s_st_en_W    <= s_valid_M && dut.MemWriteM && (|dut.d_we);
                s_st_addr_W  <= dut.d_addr;
                s_st_wdata_W <= dut.d_wdata;
                s_st_we_W    <= dut.d_we;
                s_st_size_W  <= dut.funct3M[1:0];
            end

            if (cyc >= max_cycles) begin
                $fclose(fd);
                $display("[LOCKSTEP_TB] TIMEOUT cycles=%0d retired=%0d", cyc, retired);
                $finish;
            end
        end
    end
endmodule
