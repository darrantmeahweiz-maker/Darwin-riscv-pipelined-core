`timescale 1ns / 1ps

module tb_Bench();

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

    // -------------------------------------------------------------------------
    // Behavioral 64 KB Harvard IMEM & DMEM (exact 1-cycle BRAM read handshake)
    // -------------------------------------------------------------------------
    reg [31:0] imem [0:16383];
    reg [31:0] dmem [0:16383];
    reg [31:0] dmem_rd;
    reg        dmem_read_ready;

    wire sel_dmem = d_req && (d_addr[31:16] == 16'h1001);
    wire sel_mmio = d_req && (d_addr[31:8]  == 24'h300000);
    wire dmem_we  = sel_dmem && (|d_we);
    wire dmem_oe  = sel_dmem && (d_we == 4'b0000);
    wire mmio_we  = sel_mmio && (|d_we);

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

    // -------------------------------------------------------------------------
    // Clock & Plusarg Initialization
    // -------------------------------------------------------------------------
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    reg [1023:0] imem_file;
    reg [1023:0] dmem_file;
    integer max_cycles;
    integer quiet;
    integer k;

    initial begin
        for (k = 0; k < 16384; k = k + 1) begin
            imem[k] = 32'h00000013;
            dmem[k] = 32'h00000000;
        end
        dmem_rd = 32'h0;

        if (!$value$plusargs("IMEM=%s", imem_file)) begin
            $display("ERROR: Missing +IMEM=<path>");
            $finish;
        end
        $readmemh(imem_file, imem);

        if ($value$plusargs("DMEM=%s", dmem_file)) begin
            $readmemh(dmem_file, dmem);
        end

        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 2000000;
        quiet = $test$plusargs("QUIET") ? 1 : 0;

        rst_n = 1'b0;
        #20;
        rst_n = 1'b1;
    end

    // -------------------------------------------------------------------------
    // ROI Performance Counters & MMIO Monitor
    // -------------------------------------------------------------------------
    reg        roi_active;
    reg [31:0] roi_tag;
    reg [63:0] total_cycles;
    reg [63:0] roi_cycles, roi_retired, roi_stalls_d, roi_stalls_lw, roi_flushes, roi_ifetches;

`ifndef GATE_LEVEL
    reg validD, validE, validM;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            validD <= 1'b0;
            validE <= 1'b0;
            validM <= 1'b0;
        end else begin
            if (dut.FlushD)
                validD <= 1'b0;
            else if (!dut.StallD)
                validD <= 1'b1;

            if (!dut.StallE) begin
                if (dut.FlushE)
                    validE <= 1'b0;
                else
                    validE <= validD;
            end

            if (!dut.StallM)
                validM <= validE;
        end
    end
`endif

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            roi_active    <= 1'b0;
            roi_tag       <= 32'd0;
            total_cycles  <= 64'd0;
            roi_cycles    <= 64'd0;
            roi_retired   <= 64'd0;
            roi_stalls_d  <= 64'd0;
            roi_stalls_lw <= 64'd0;
            roi_flushes   <= 64'd0;
            roi_ifetches  <= 64'd0;
        end else begin
            total_cycles <= total_cycles + 64'd1;

            if (mmio_we && d_addr == 32'h30000000 && !quiet) begin
                $write("%c", d_wdata[7:0]);
            end

            if (mmio_we && d_addr == 32'h30000020) begin
                roi_active    <= 1'b1;
                roi_tag       <= d_wdata;
                roi_cycles    <= 64'd0;
                roi_retired   <= 64'd0;
                roi_stalls_d  <= 64'd0;
                roi_stalls_lw <= 64'd0;
                roi_flushes   <= 64'd0;
                roi_ifetches  <= 64'd0;
            end else if (mmio_we && d_addr == 32'h30000024) begin
                roi_active <= 1'b0;
            end else if (roi_active) begin
                roi_cycles <= roi_cycles + 64'd1;
                if (i_req) roi_ifetches <= roi_ifetches + 64'd1;
`ifndef GATE_LEVEL
                if (validM && !dut.StallM) roi_retired <= roi_retired + 64'd1;
                if (dut.hazard_unit.d_stall) roi_stalls_d <= roi_stalls_d + 64'd1;
                else if (dut.hazard_unit.lwStall) roi_stalls_lw <= roi_stalls_lw + 64'd1;
                if ((dut.FlushD || dut.FlushE) && !dut.hazard_unit.d_stall) roi_flushes <= roi_flushes + 64'd1;
`else
                if (d_req && !d_ready) roi_stalls_d <= roi_stalls_d + 64'd1;
`endif
            end

            if (mmio_we && d_addr == 32'h30000028) begin
                $display("ROI,%0d,%0d,%0d,%0d,%0d,%0d,%0d,0x%08h",
                         roi_tag, roi_cycles, roi_retired, roi_stalls_d, roi_stalls_lw, roi_flushes, roi_ifetches, d_wdata);
            end

            if (mmio_we && d_addr == 32'h30000010) begin
                if (d_wdata == 32'hCAFE0001) begin
                    $display("[BENCH PASS] Total cycles: %0d", total_cycles);
                end else begin
                    $display("[BENCH FAIL] TOHOST = 0x%08h at cycle %0d", d_wdata, total_cycles);
                end
                $finish;
            end

            if (total_cycles >= max_cycles) begin
                $display("[BENCH TIMEOUT] Hit MAX_CYCLES=%0d", max_cycles);
                $finish;
            end
        end
    end

endmodule