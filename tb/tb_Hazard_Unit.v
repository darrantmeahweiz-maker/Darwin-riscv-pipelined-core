`timescale 1ns / 1ps

module tb_Hazard_Unit();

    // 1. Declare inputs as regs
    reg [4:0] rs1e, rs2e;
    reg [4:0] rdm, rdw;
    reg       regwritem, regwritew;
    reg [4:0] rs1d, rs2d;
    reg [4:0] rde;
    reg [1:0] resultsrce;
    reg [1:0] pcscrce;
    reg       mispredict_flag;
    reg       d_req;
    reg       d_ready;

    // 2. Declare outputs as wires
    wire [1:0] forwardae, forwardbe;
    wire       stallf, stalld, stalle, stallm;
    wire       flushd, flushe;

    // Error tracking counter
    integer error_count = 0;

    // 3. Instantiate the Device Under Test (DUT)
    Hazard_Unit dut (
        .Rs1E(rs1e),
        .Rs2E(rs2e),
        .RdM(rdm),
        .RdW(rdw),
        .RegWriteM(regwritem),
        .RegWriteW(regwritew),
        .Mispredict_Flag(mispredict_flag),
        .Rs1D(rs1d),
        .Rs2D(rs2d),
        .RdE(rde),
        .ResultSrcE(resultsrce),
        .PCSrcE(pcscrce),
        .d_req(d_req),
        .d_ready(d_ready),
        .ForwardAE(forwardae),
        .ForwardBE(forwardbe),
        .StallF(stallf),
        .StallD(stalld),
        .StallE(stalle),
        .StallM(stallm),
        .FlushD(flushd),
        .FlushE(flushe)
    );

    // 4. Automated Testing Task
    task test_hazard;
        input [207:0] test_name;
        // Inputs
        input [4:0] in_rs1e, in_rs2e;
        input [4:0] in_rdm, in_rdw;
        input       in_regwritem, in_regwritew;
        input       in_mispredict;
        input [4:0] in_rs1d, in_rs2d;
        input [4:0] in_rde;
        input [1:0] in_resultsrce;
        input [1:0] in_pcscrce;
        input       in_d_req, in_d_ready;
        // Expected outputs
        input [1:0] exp_forwardae, exp_forwardbe;
        input       exp_stallf, exp_stalld, exp_stalle, exp_stallm;
        input       exp_flushd, exp_flushe;
        begin
            rs1e            = in_rs1e;
            rs2e            = in_rs2e;
            rdm             = in_rdm;
            rdw             = in_rdw;
            regwritem       = in_regwritem;
            regwritew       = in_regwritew;
            mispredict_flag = in_mispredict;
            rs1d            = in_rs1d;
            rs2d            = in_rs2d;
            rde             = in_rde;
            resultsrce      = in_resultsrce;
            pcscrce         = in_pcscrce;
            d_req           = in_d_req;
            d_ready         = in_d_ready;

            #10;

            if (forwardae === exp_forwardae &&
                forwardbe === exp_forwardbe &&
                stallf    === exp_stallf    &&
                stalld    === exp_stalld    &&
                stalle    === exp_stalle    &&
                stallm    === exp_stallm    &&
                flushd    === exp_flushd    &&
                flushe    === exp_flushe) begin
                $display("%-26s | [PASS]", test_name);
            end else begin
                $display("%-26s | [FAIL] MISMATCH DETECTED!", test_name);
                $display("  Actual   : FwdAE=%b FwdBE=%b Stall[F,D,E,M]=%b%b%b%b Flush[D,E]=%b%b",
                         forwardae, forwardbe, stallf, stalld, stalle, stallm, flushd, flushe);
                $display("  Expected : FwdAE=%b FwdBE=%b Stall[F,D,E,M]=%b%b%b%b Flush[D,E]=%b%b",
                         exp_forwardae, exp_forwardbe, exp_stallf, exp_stalld, exp_stalle, exp_stallm, exp_flushd, exp_flushe);
                error_count = error_count + 1;
            end
        end
    endtask

    // 5. Run the Test Sequence
    initial begin
        $dumpfile("build/hazard_waveform.vcd");
        $dumpvars(0, tb_Hazard_Unit);

        // --- SECTION 1: Default / No Hazards ---
        test_hazard("NO_HAZARD",
                    5'd1, 5'd2, 5'd0, 5'd0, 1'b0, 1'b0, 1'b0,
                    5'd3, 5'd4, 5'd0, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);

        // --- SECTION 2: Data Forwarding A & B Tests ---
        test_hazard("FWD_A_MEM",
                    5'd5, 5'd2, 5'd5, 5'd0, 1'b1, 1'b0, 1'b0,
                    5'd0, 5'd0, 5'd0, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b10, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);

        test_hazard("FWD_A_WB",
                    5'd7, 5'd2, 5'd0, 5'd7, 1'b0, 1'b1, 1'b0,
                    5'd0, 5'd0, 5'd0, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b01, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);

        test_hazard("FWD_B_MEM",
                    5'd1, 5'd8, 5'd8, 5'd0, 1'b1, 1'b0, 1'b0,
                    5'd0, 5'd0, 5'd0, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b10, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);

        test_hazard("FWD_MEM_PRIORITY",
                    5'd9, 5'd2, 5'd9, 5'd9, 1'b1, 1'b1, 1'b0,
                    5'd0, 5'd0, 5'd0, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b10, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);

        test_hazard("IGNORE_X0_FWD",
                    5'd0, 5'd2, 5'd0, 5'd0, 1'b1, 1'b1, 1'b0,
                    5'd0, 5'd0, 5'd0, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);

        // --- SECTION 3: Load-Use Stall Tests ---
        test_hazard("LOAD_USE_STALL_Rs1",
                    5'd0, 5'd0, 5'd0, 5'd0, 1'b0, 1'b0, 1'b0,
                    5'd5, 5'd2, 5'd5, 2'b01, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0, 1'b1);

        test_hazard("LOAD_USE_STALL_Rs2",
                    5'd0, 5'd0, 5'd0, 5'd0, 1'b0, 1'b0, 1'b0,
                    5'd2, 5'd6, 5'd6, 2'b01, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0, 1'b1);

        test_hazard("NO_STALL_ALU_MATCH",
                    5'd0, 5'd0, 5'd0, 5'd0, 1'b0, 1'b0, 1'b0,
                    5'd5, 5'd2, 5'd5, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);

        // --- SECTION 4: Control Hazard & RAS Tests ---
        test_hazard("BRANCH_TAKEN_FLUSH",
                    5'd0, 5'd0, 5'd0, 5'd0, 1'b0, 1'b0, 1'b0,
                    5'd0, 5'd0, 5'd0, 2'b00, 2'b01, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b1);

        test_hazard("RAS_MISPREDICT_FLUSH",
                    5'd0, 5'd0, 5'd0, 5'd0, 1'b0, 1'b0, 1'b1,
                    5'd0, 5'd0, 5'd0, 2'b00, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1, 1'b1);

        test_hazard("RAS_MISPREDICT_WITH_STALL",
                    5'd0, 5'd0, 5'd0, 5'd0, 1'b0, 1'b0, 1'b1,
                    5'd5, 5'd2, 5'd5, 2'b01, 2'b00, 1'b0, 1'b1,
                    2'b00, 2'b00, 1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b1);

        // --- SECTION 5: D-Bus Wait-State Stall (Freezes all stages, suppresses flushes) ---
        test_hazard("DBUS_STALL_NO_FLUSH",
                    5'd0, 5'd0, 5'd0, 5'd0, 1'b0, 1'b0, 1'b1,
                    5'd5, 5'd2, 5'd5, 2'b01, 2'b01, 1'b1, 1'b0,
                    2'b00, 2'b00, 1'b1, 1'b1, 1'b1, 1'b1, 1'b0, 1'b0);

        if (error_count == 0)
            $display("ALL HAZARD UNIT TESTS PASSED!");
        else
            $display("HAZARD UNIT SIMULATION FAILED: %0d mismatches", error_count);
        $finish;
    end

endmodule