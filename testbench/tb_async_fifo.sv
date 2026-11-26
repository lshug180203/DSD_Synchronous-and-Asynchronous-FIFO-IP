// =============================================================================
// Testbench: tb_async_fifo
// Description:
//   Self-checking SystemVerilog verification environment for rtl/async_fifo.sv
//   and rtl/synchronizer.sv under Icarus Verilog (-g2012 -Wall).
//
// Test Plan Coverage:
//   ATC01 - Reset defaults, both staggered reset release orders (wr_rst_n first,
//           rd_rst_n first), and mid-operation dual-reset recovery.
//   ATC02 - Full fill & drain, almost_full (>= 14) / almost_empty (<= 2)
//           threshold boundaries, and 1-cycle registered dout latency.
//   ATC03 - Overflow (wr_en && full) and underflow (rd_en && empty) protection
//           (pointer freeze, dout hold, no poison data).
//   ATC04 - Multi-cycle pointer wrap-around (>= 80 continuous transactions).
//   ATC05 - Multi-clock & long-duration constrained-random stress (>= 10,000
//           accepted transactions per profile across 4 clock profiles):
//             Profile 0: 100.0 MHz wr (10.0 ns)  vs 37.037 MHz rd (27.0 ns)
//             Profile 1: 37.037 MHz wr (27.0 ns) vs 100.0 MHz rd (10.0 ns)
//             Profile 2: 100.0 MHz wr (10.0 ns)  vs 97.0 MHz rd (10.31 ns)
//             Profile 3: 100.0 MHz wr (10.0 ns)  vs 100.0 MHz rd (10.0 ns, +3.3 ns phase)
// =============================================================================
`timescale 1ns/1ps

module tb_async_fifo #(
    parameter int DATA_WIDTH             = 8,
    parameter int FIFO_DEPTH             = 16,
    parameter int ALMOST_FULL_THRESHOLD  = 14,
    parameter int ALMOST_EMPTY_THRESHOLD = 2
);

    localparam int ADDR_WIDTH = $clog2(FIFO_DEPTH);
    localparam logic [ADDR_WIDTH:0] AF_THRESH = ALMOST_FULL_THRESHOLD[ADDR_WIDTH:0];
    localparam logic [ADDR_WIDTH:0] AE_THRESH = ALMOST_EMPTY_THRESHOLD[ADDR_WIDTH:0];
    localparam int RANDOM_TXN_TARGET = 10000;

    // -------------------------------------------------------------------------
    // DUT Signals
    // -------------------------------------------------------------------------
    logic                    wr_clk;
    logic                    wr_rst_n;
    logic                    wr_en;
    logic [DATA_WIDTH-1:0]   din;
    logic                    full;
    logic                    almost_full;
    logic [ADDR_WIDTH:0]     wr_occupancy;

    logic                    rd_clk;
    logic                    rd_rst_n;
    logic                    rd_en;
    logic [DATA_WIDTH-1:0]   dout;
    logic                    empty;
    logic                    almost_empty;
    logic [ADDR_WIDTH:0]     rd_occupancy;

    // -------------------------------------------------------------------------
    // DUT Instantiation
    // -------------------------------------------------------------------------
    async_fifo #(
        .DATA_WIDTH             (DATA_WIDTH),
        .FIFO_DEPTH             (FIFO_DEPTH),
        .ALMOST_FULL_THRESHOLD  (ALMOST_FULL_THRESHOLD),
        .ALMOST_EMPTY_THRESHOLD (ALMOST_EMPTY_THRESHOLD)
    ) dut (
        .wr_clk       (wr_clk),
        .wr_rst_n     (wr_rst_n),
        .wr_en        (wr_en),
        .din          (din),
        .full         (full),
        .almost_full  (almost_full),
        .wr_occupancy (wr_occupancy),
        .rd_clk       (rd_clk),
        .rd_rst_n     (rd_rst_n),
        .rd_en        (rd_en),
        .dout         (dout),
        .empty        (empty),
        .almost_empty (almost_empty),
        .rd_occupancy (rd_occupancy)
    );

    // -------------------------------------------------------------------------
    // Dynamic Multi-Clock Generation
    // -------------------------------------------------------------------------
    real wr_half_period_ns  = 5.0;   // 100.0 MHz
    real rd_half_period_ns  = 13.5;  // 37.037 MHz
    real rd_phase_offset_ns = 0.0;
    bit  clk_run            = 1'b1;

    initial begin
        wr_clk = 1'b0;
        forever begin
            if (clk_run) begin
                #(wr_half_period_ns);
                if (clk_run) wr_clk = ~wr_clk;
            end else begin
                wr_clk = 1'b0;
                wait (clk_run == 1'b1);
            end
        end
    end

    initial begin
        rd_clk = 1'b0;
        forever begin
            if (clk_run) begin
                if (rd_phase_offset_ns > 0.0) begin
                    #(rd_phase_offset_ns);
                    rd_phase_offset_ns = 0.0;
                end
                if (clk_run) begin
                    #(rd_half_period_ns);
                    if (clk_run) rd_clk = ~rd_clk;
                end
            end else begin
                rd_clk = 1'b0;
                wait (clk_run == 1'b1);
            end
        end
    end

    // -------------------------------------------------------------------------
    // Scoreboard, Assertion State & Coverage Counters
    // -------------------------------------------------------------------------
    logic [DATA_WIDTH-1:0] expected_q[$];
    logic [DATA_WIDTH-1:0] exp_word;

    longint unsigned total_writes_accepted      = 0;
    longint unsigned total_reads_accepted       = 0;
    longint unsigned cumulative_writes_accepted = 0;
    longint unsigned cumulative_reads_accepted  = 0;
    longint unsigned cumulative_reset_discarded = 0;
    longint unsigned total_dout_checked         = 0;

    logic            rd_valid_d1 = 1'b0;
    int              err_cnt     = 0;

    // Previous-cycle tracking for procedural invariants
    logic                prev_wr_rst_n;
    logic [ADDR_WIDTH:0] prev_wr_bin;
    logic [ADDR_WIDTH:0] prev_wr_gray;
    logic                prev_wr_accept;
    logic                prev_wr_overflow;

    logic                prev_rd_rst_n;
    logic [ADDR_WIDTH:0] prev_rd_bin;
    logic [ADDR_WIDTH:0] prev_rd_gray;
    logic                prev_rd_accept;
    logic                prev_rd_underflow;
    logic [DATA_WIDTH-1:0] prev_dout;

    // Coverage metrics
    int cov_full_hit           = 0;
    int cov_empty_hit          = 0;
    int cov_almost_full_hit    = 0;
    int cov_almost_empty_hit   = 0;
    int cov_overflow_attempts  = 0;
    int cov_underflow_attempts = 0;
    int cov_wr_wrap_around     = 0;
    int cov_rd_wrap_around     = 0;
    int cov_staggered_wr_first = 0;
    int cov_staggered_rd_first = 0;
    int cov_mid_op_reset       = 0;

    longint unsigned prof_wr_txns [0:3];
    longint unsigned prof_rd_txns [0:3];

    function automatic logic [ADDR_WIDTH:0] bin2gray_tb(input logic [ADDR_WIDTH:0] b);
        return b ^ (b >> 1);
    endfunction

    function automatic int popcount(input logic [ADDR_WIDTH:0] val);
        int cnt;
        cnt = 0;
        for (int i = 0; i <= ADDR_WIDTH; i++) begin
            cnt += val[i];
        end
        return cnt;
    endfunction

    // -------------------------------------------------------------------------
    // Write-Domain Scoreboard Push & Procedural Clocked Assertions
    // -------------------------------------------------------------------------
    always @(posedge wr_clk) begin
        if (!wr_rst_n) begin
            prev_wr_rst_n    <= 1'b0;
            prev_wr_bin      <= '0;
            prev_wr_gray     <= '0;
            prev_wr_accept   <= 1'b0;
            prev_wr_overflow <= 1'b0;

            if (full !== 1'b0 || almost_full !== 1'b0 || wr_occupancy !== '0) begin
                $error("[%0t] WR RESET ASSERTION FAIL: full=%b almost_full=%b wr_occ=%0d",
                       $time, full, almost_full, wr_occupancy);
                err_cnt++;
            end
        end else begin
            // Scoreboard capture on write_accepted
            if (wr_en && !full) begin
                expected_q.push_back(din);
                total_writes_accepted      <= total_writes_accepted + 1;
                cumulative_writes_accepted <= cumulative_writes_accepted + 1;
            end

            // Coverage tracking
            if (full)        cov_full_hit++;
            if (almost_full) cov_almost_full_hit++;
            if (wr_en && full) cov_overflow_attempts++;

            // Occupancy bounds & flag consistency
            if (wr_occupancy > FIFO_DEPTH[ADDR_WIDTH:0]) begin
                $error("[%0t] WR_OCC BOUNDS FAIL: wr_occ=%0d > DEPTH=%0d",
                       $time, wr_occupancy, FIFO_DEPTH);
                err_cnt++;
            end
            if (full !== (wr_occupancy == FIFO_DEPTH[ADDR_WIDTH:0])) begin
                $error("[%0t] FULL FLAG CONSISTENCY FAIL: full=%b wr_occ=%0d",
                       $time, full, wr_occupancy);
                err_cnt++;
            end
            if (almost_full !== (wr_occupancy >= AF_THRESH)) begin
                $error("[%0t] ALMOST_FULL CONSISTENCY FAIL: af=%b wr_occ=%0d thresh=%0d",
                       $time, almost_full, wr_occupancy, AF_THRESH);
                err_cnt++;
            end
            if (dut.wr_gray !== bin2gray_tb(dut.wr_bin)) begin
                $error("[%0t] WR_GRAY ENCODING FAIL: bin=%b gray=%b",
                       $time, dut.wr_bin, dut.wr_gray);
                err_cnt++;
            end

            // Cycle-to-cycle pointer & Gray transition checks
            if (prev_wr_rst_n) begin
                if (popcount(dut.wr_gray ^ prev_wr_gray) > 1) begin
                    $error("[%0t] WR_GRAY MULTI-BIT CHANGE FAIL: prev=%b curr=%b",
                           $time, prev_wr_gray, dut.wr_gray);
                    err_cnt++;
                end
                if (prev_wr_overflow && (dut.wr_bin !== prev_wr_bin)) begin
                    $error("[%0t] OVERFLOW POINTER FREEZE FAIL: prev_bin=%0d curr_bin=%0d",
                           $time, prev_wr_bin, dut.wr_bin);
                    err_cnt++;
                end
                if (prev_wr_accept && (dut.wr_bin !== (prev_wr_bin + {{ADDR_WIDTH{1'b0}}, 1'b1}))) begin
                    $error("[%0t] WR_BIN INCREMENT FAIL: prev_bin=%0d curr_bin=%0d",
                           $time, prev_wr_bin, dut.wr_bin);
                    err_cnt++;
                end
                if (dut.wr_bin[ADDR_WIDTH] != prev_wr_bin[ADDR_WIDTH]) begin
                    cov_wr_wrap_around++;
                end
            end

            // CDC skew bound: true occupancy <= wr_occupancy
            if (rd_rst_n) begin
                if (longint'(wr_occupancy) < (total_writes_accepted - total_reads_accepted)) begin
                    $error("[%0t] CDC WR_OCC SKEW BOUND FAIL: wr_occ=%0d < true_occ=%0d",
                           $time, wr_occupancy, (total_writes_accepted - total_reads_accepted));
                    err_cnt++;
                end
            end

            prev_wr_rst_n    <= 1'b1;
            prev_wr_bin      <= dut.wr_bin;
            prev_wr_gray     <= dut.wr_gray;
            prev_wr_accept   <= (wr_en && !full);
            prev_wr_overflow <= (wr_en && full);
        end
    end

    // -------------------------------------------------------------------------
    // Read-Domain Scoreboard Check & Procedural Clocked Assertions
    // -------------------------------------------------------------------------
    always @(posedge rd_clk) begin
        if (!rd_rst_n) begin
            rd_valid_d1       <= 1'b0;
            prev_rd_rst_n     <= 1'b0;
            prev_rd_bin       <= '0;
            prev_rd_gray      <= '0;
            prev_rd_accept    <= 1'b0;
            prev_rd_underflow <= 1'b0;
            prev_dout         <= '0;

            if (empty !== 1'b1 || almost_empty !== 1'b1 || rd_occupancy !== '0 || dout !== '0) begin
                $error("[%0t] RD RESET ASSERTION FAIL: empty=%b almost_empty=%b rd_occ=%0d dout=%h",
                       $time, empty, almost_empty, rd_occupancy, dout);
                err_cnt++;
            end
        end else begin
            // Check 1-cycle registered dout from prior accepted read
            if (rd_valid_d1) begin
                if (expected_q.size() == 0) begin
                    $error("[%0t] SCOREBOARD EMPTY ON READ CHECK: dout=%h", $time, dout);
                    err_cnt++;
                end else begin
                    exp_word = expected_q.pop_front();
                    total_dout_checked <= total_dout_checked + 1;
                    if (dout !== exp_word) begin
                        $error("[%0t] DATA MISMATCH: expected=0x%0h got=0x%0h (q_rem=%0d)",
                               $time, exp_word, dout, expected_q.size());
                        err_cnt++;
                    end
                end
            end

            // Track accepted read for next-cycle dout check
            rd_valid_d1 <= (rd_en && !empty);
            if (rd_en && !empty) begin
                total_reads_accepted      <= total_reads_accepted + 1;
                cumulative_reads_accepted <= cumulative_reads_accepted + 1;
            end

            // Coverage tracking
            if (empty)        cov_empty_hit++;
            if (almost_empty) cov_almost_empty_hit++;
            if (rd_en && empty) cov_underflow_attempts++;

            // Occupancy bounds & flag consistency
            if (rd_occupancy > FIFO_DEPTH[ADDR_WIDTH:0]) begin
                $error("[%0t] RD_OCC BOUNDS FAIL: rd_occ=%0d > DEPTH=%0d",
                       $time, rd_occupancy, FIFO_DEPTH);
                err_cnt++;
            end
            if (empty !== (rd_occupancy == '0)) begin
                $error("[%0t] EMPTY FLAG CONSISTENCY FAIL: empty=%b rd_occ=%0d",
                       $time, empty, rd_occupancy);
                err_cnt++;
            end
            if (almost_empty !== (rd_occupancy <= AE_THRESH)) begin
                $error("[%0t] ALMOST_EMPTY CONSISTENCY FAIL: ae=%b rd_occ=%0d thresh=%0d",
                       $time, almost_empty, rd_occupancy, AE_THRESH);
                err_cnt++;
            end
            if (dut.rd_gray !== bin2gray_tb(dut.rd_bin)) begin
                $error("[%0t] RD_GRAY ENCODING FAIL: bin=%b gray=%b",
                       $time, dut.rd_bin, dut.rd_gray);
                err_cnt++;
            end

            // Cycle-to-cycle pointer, dout-hold & Gray transition checks
            if (prev_rd_rst_n) begin
                if (popcount(dut.rd_gray ^ prev_rd_gray) > 1) begin
                    $error("[%0t] RD_GRAY MULTI-BIT CHANGE FAIL: prev=%b curr=%b",
                           $time, prev_rd_gray, dut.rd_gray);
                    err_cnt++;
                end
                if (prev_rd_underflow) begin
                    if (dut.rd_bin !== prev_rd_bin) begin
                        $error("[%0t] UNDERFLOW POINTER FREEZE FAIL: prev_bin=%0d curr_bin=%0d",
                               $time, prev_rd_bin, dut.rd_bin);
                        err_cnt++;
                    end
                    if (dout !== prev_dout) begin
                        $error("[%0t] UNDERFLOW DOUT HOLD FAIL: prev_dout=%h curr_dout=%h",
                               $time, prev_dout, dout);
                        err_cnt++;
                    end
                end
                if (prev_rd_accept && (dut.rd_bin !== (prev_rd_bin + {{ADDR_WIDTH{1'b0}}, 1'b1}))) begin
                    $error("[%0t] RD_BIN INCREMENT FAIL: prev_bin=%0d curr_bin=%0d",
                           $time, prev_rd_bin, dut.rd_bin);
                    err_cnt++;
                end
                if (dut.rd_bin[ADDR_WIDTH] != prev_rd_bin[ADDR_WIDTH]) begin
                    cov_rd_wrap_around++;
                end
            end

            // CDC skew bound: rd_occupancy <= true occupancy
            if (wr_rst_n) begin
                if (longint'(rd_occupancy) > (total_writes_accepted - total_reads_accepted)) begin
                    $error("[%0t] CDC RD_OCC SKEW BOUND FAIL: rd_occ=%0d > true_occ=%0d",
                           $time, rd_occupancy, (total_writes_accepted - total_reads_accepted));
                    err_cnt++;
                end
            end

            prev_rd_rst_n     <= 1'b1;
            prev_rd_bin       <= dut.rd_bin;
            prev_rd_gray      <= dut.rd_gray;
            prev_rd_accept    <= (rd_en && !empty);
            prev_rd_underflow <= (rd_en && empty);
            prev_dout         <= dout;
        end
    end

    // -------------------------------------------------------------------------
    // Helper Tasks
    // -------------------------------------------------------------------------
    task automatic clear_scoreboard();
        #1;
        expected_q.delete();
        total_writes_accepted = 0;
        total_reads_accepted  = 0;
        rd_valid_d1           = 1'b0;
    endtask

    task automatic apply_dual_reset(input int wr_cycles, input int rd_cycles);
        wr_en    = 1'b0;
        rd_en    = 1'b0;
        din      = '0;
        wr_rst_n = 1'b0;
        rd_rst_n = 1'b0;
        clear_scoreboard();
        repeat (wr_cycles) @(posedge wr_clk);
        repeat (rd_cycles) @(posedge rd_clk);
        @(negedge wr_clk);
        wr_rst_n = 1'b1;
        @(negedge rd_clk);
        rd_rst_n = 1'b1;
        repeat (3) @(posedge wr_clk);
        repeat (3) @(posedge rd_clk);
    endtask

    task automatic configure_clocks(
        input real wr_hp_ns,
        input real rd_hp_ns,
        input real rd_ph_ns
    );
        real wait_ns;
        wr_en    = 1'b0;
        rd_en    = 1'b0;
        din      = '0;
        wr_rst_n = 1'b0;
        rd_rst_n = 1'b0;
        clear_scoreboard();

        clk_run = 1'b0;
        wait_ns = (wr_half_period_ns > rd_half_period_ns ? wr_half_period_ns : rd_half_period_ns) * 2.0 + 5.0;
        #(wait_ns);

        wr_half_period_ns  = wr_hp_ns;
        rd_half_period_ns  = rd_hp_ns;
        rd_phase_offset_ns = rd_ph_ns;
        #1.0;
        clk_run = 1'b1;

        repeat (4) @(posedge wr_clk);
        repeat (4) @(posedge rd_clk);
    endtask

    task automatic write_one(input logic [DATA_WIDTH-1:0] data_val);
        @(negedge wr_clk);
        wr_en = 1'b1;
        din   = data_val;
        @(negedge wr_clk);
        wr_en = 1'b0;
    endtask

    task automatic read_one();
        @(negedge rd_clk);
        rd_en = 1'b1;
        @(negedge rd_clk);
        rd_en = 1'b0;
    endtask

    task automatic wait_cdc_settle();
        repeat (5) @(posedge wr_clk);
        repeat (5) @(posedge rd_clk);
    endtask

    task automatic drain_until_empty();
        int guard;
        guard = 0;
        @(negedge wr_clk);
        wr_en = 1'b0;
        while ((expected_q.size() > 0 || !empty) && guard < (FIFO_DEPTH * 20 + 200)) begin
            @(negedge rd_clk);
            rd_en = !empty;
            guard++;
        end
        @(negedge rd_clk);
        rd_en = 1'b0;
        wait_cdc_settle();
        if (expected_q.size() != 0 || empty !== 1'b1 || wr_occupancy !== '0 || rd_occupancy !== '0) begin
            $error("[%0t] DRAIN SETTLE FAIL: q=%0d empty=%b wr_occ=%0d rd_occ=%0d",
                   $time, expected_q.size(), empty, wr_occupancy, rd_occupancy);
            err_cnt++;
        end
    endtask

    // -------------------------------------------------------------------------
    // ATC01: Reset Defaults, Both Staggered Release Orders & Mid-Op Reset
    // -------------------------------------------------------------------------
    task automatic run_atc01();
        $display("[ATC01] Reset defaults, staggered reset release orders, mid-op dual reset recovery...");
        wr_en = 1'b0;
        rd_en = 1'b0;
        din   = '0;

        // 1A: Simultaneous reset defaults + wr_rst_n released FIRST
        wr_rst_n = 1'b0;
        rd_rst_n = 1'b0;
        clear_scoreboard();
        repeat (4) @(posedge wr_clk);
        repeat (4) @(posedge rd_clk);

        if (full !== 1'b0 || almost_full !== 1'b0 || wr_occupancy !== '0 ||
            empty !== 1'b1 || almost_empty !== 1'b1 || rd_occupancy !== '0 || dout !== '0) begin
            $error("[ATC01] Initial reset default mismatch!");
            err_cnt++;
        end

        @(negedge wr_clk);
        wr_rst_n = 1'b1;
        cov_staggered_wr_first++;
        repeat (2) @(posedge wr_clk);

        // Write 4 words while rd_rst_n is still 0
        for (int i = 0; i < 4; i++) begin
            write_one(DATA_WIDTH'(8'hA0 + i));
        end
        @(posedge wr_clk);
        if (wr_occupancy !== 4 || empty !== 1'b1) begin
            $error("[ATC01-A] Expected wr_occ=4, empty=1 while rd_rst_n=0; got wr_occ=%0d empty=%b",
                   wr_occupancy, empty);
            err_cnt++;
        end

        // Release rd_rst_n and verify clean drain
        @(negedge rd_clk);
        rd_rst_n = 1'b1;
        wait_cdc_settle();
        if (empty !== 1'b0 || rd_occupancy !== 4) begin
            $error("[ATC01-A] After rd_rst_n release expected empty=0, rd_occ=4; got empty=%b rd_occ=%0d",
                   empty, rd_occupancy);
            err_cnt++;
        end
        drain_until_empty();

        // 1B: rd_rst_n released FIRST while wr_rst_n = 0
        wr_rst_n = 1'b0;
        rd_rst_n = 1'b0;
        clear_scoreboard();
        repeat (4) @(posedge wr_clk);
        repeat (4) @(posedge rd_clk);

        @(negedge rd_clk);
        rd_rst_n = 1'b1;
        cov_staggered_rd_first++;
        // Attempt 4 reads while wr_rst_n = 0 -> must stay empty and hold dout=0
        for (int i = 0; i < 4; i++) begin
            read_one();
        end
        if (empty !== 1'b1 || almost_empty !== 1'b1 || rd_occupancy !== '0 || dout !== '0) begin
            $error("[ATC01-B] Expected empty=1, rd_occ=0, dout=0 while wr_rst_n=0");
            err_cnt++;
        end

        @(negedge wr_clk);
        wr_rst_n = 1'b1;
        wait_cdc_settle();
        for (int i = 0; i < 4; i++) begin
            write_one(DATA_WIDTH'(8'hB0 + i));
        end
        wait_cdc_settle();
        drain_until_empty();

        // 1C: Mid-operation dual reset recovery
        for (int i = 0; i < 6; i++) begin
            write_one(DATA_WIDTH'(8'hC0 + i));
        end
        wait_cdc_settle();
        read_one();
        read_one();
        // Wait for 2nd read's 1-cycle registered dout to be checked at posedge rd_clk
        @(posedge rd_clk);
        @(negedge rd_clk);

        // Assert dual reset mid-operation (away from posedges)
        wr_en    = 1'b0;
        rd_en    = 1'b0;
        #1;
        cumulative_reset_discarded += longint'(expected_q.size());
        wr_rst_n = 1'b0;
        rd_rst_n = 1'b0;
        clear_scoreboard();
        cov_mid_op_reset++;
        repeat (4) @(posedge wr_clk);
        repeat (4) @(posedge rd_clk);

        if (full !== 1'b0 || almost_full !== 1'b0 || wr_occupancy !== '0 ||
            empty !== 1'b1 || almost_empty !== 1'b1 || rd_occupancy !== '0 || dout !== '0) begin
            $error("[ATC01-C] Mid-op dual reset defaults mismatch!");
            err_cnt++;
        end

        @(negedge wr_clk);
        wr_rst_n = 1'b1;
        @(negedge rd_clk);
        rd_rst_n = 1'b1;
        wait_cdc_settle();

        for (int i = 0; i < 4; i++) begin
            write_one(DATA_WIDTH'(8'hD0 + i));
        end
        wait_cdc_settle();
        drain_until_empty();
        $display("[ATC01] PASS (err_cnt=%0d)", err_cnt);
    endtask

    // -------------------------------------------------------------------------
    // ATC02: Full Fill & Drain, Almost-Full/Almost-Empty & 1-Cycle Registered dout
    // -------------------------------------------------------------------------
    task automatic run_atc02();
        logic [DATA_WIDTH-1:0] prev_d;
        $display("[ATC02] Fill to full, thresholds, 1-cycle registered dout latency, drain to empty...");
        apply_dual_reset(4, 4);

        // Fill step-by-step from 0 to FIFO_DEPTH
        for (int i = 0; i < FIFO_DEPTH; i++) begin
            write_one(DATA_WIDTH'(i + 1));
            @(posedge wr_clk);
            if (wr_occupancy !== (i + 1)) begin
                $error("[ATC02] Fill step %0d: expected wr_occ=%0d got=%0d", i, i + 1, wr_occupancy);
                err_cnt++;
            end
            if (almost_full !== ((i + 1) >= ALMOST_FULL_THRESHOLD)) begin
                $error("[ATC02] Fill step %0d: almost_full=%b unexpected at wr_occ=%0d",
                       i, almost_full, wr_occupancy);
                err_cnt++;
            end
            if (full !== ((i + 1) == FIFO_DEPTH)) begin
                $error("[ATC02] Fill step %0d: full=%b unexpected at wr_occ=%0d",
                       i, full, wr_occupancy);
                err_cnt++;
            end
        end

        wait_cdc_settle();
        if (rd_occupancy !== FIFO_DEPTH || empty !== 1'b0 || almost_empty !== 1'b0) begin
            $error("[ATC02] After full fill + settle: rd_occ=%0d empty=%b ae=%b",
                   rd_occupancy, empty, almost_empty);
            err_cnt++;
        end

        // Verify 1-cycle registered dout latency on first read (no combinational bypass)
        prev_d = dout;
        @(negedge rd_clk);
        rd_en = 1'b1;
        #1;
        if (dout !== prev_d) begin
            $error("[ATC02] Combinational bypass detected on rd_en! prev=0x%0h curr=0x%0h",
                   prev_d, dout);
            err_cnt++;
        end
        @(posedge rd_clk);
        #1; // Post-NBA after T: rd_en was sampled at T, dout updates via NBA at T so is now valid
        if (dout !== DATA_WIDTH'(1)) begin
            $error("[ATC02] 1-cycle registered dout mismatch: expected 0x01 got 0x%0h (prev=0x%0h)",
                   dout, prev_d);
            err_cnt++;
        end
        @(negedge rd_clk);
        rd_en = 1'b0;
        @(posedge rd_clk);

        // Drain remaining entries step-by-step checking almost_empty and empty
        for (int rem = FIFO_DEPTH - 2; rem >= 0; rem--) begin
            read_one();
            @(posedge rd_clk);
            if (rd_occupancy !== rem) begin
                $error("[ATC02] Drain step: expected rd_occ=%0d got=%0d", rem, rd_occupancy);
                err_cnt++;
            end
            if (almost_empty !== (rem <= ALMOST_EMPTY_THRESHOLD)) begin
                $error("[ATC02] Drain step: almost_empty=%b unexpected at rd_occ=%0d",
                       almost_empty, rd_occupancy);
                err_cnt++;
            end
            if (empty !== (rem == 0)) begin
                $error("[ATC02] Drain step: empty=%b unexpected at rd_occ=%0d",
                       empty, rd_occupancy);
                err_cnt++;
            end
        end

        wait_cdc_settle();
        if (expected_q.size() != 0 || wr_occupancy !== '0 || rd_occupancy !== '0) begin
            $error("[ATC02] Drain final check failed: q=%0d wr_occ=%0d rd_occ=%0d",
                   expected_q.size(), wr_occupancy, rd_occupancy);
            err_cnt++;
        end
        $display("[ATC02] PASS (err_cnt=%0d)", err_cnt);
    endtask

    // -------------------------------------------------------------------------
    // ATC03: Overflow & Underflow Protection
    // -------------------------------------------------------------------------
    task automatic run_atc03();
        logic [ADDR_WIDTH:0]   saved_wr_bin;
        logic [ADDR_WIDTH:0]   saved_rd_bin;
        logic [DATA_WIDTH-1:0] saved_dout;

        $display("[ATC03] Overflow (wr_en && full) and Underflow (rd_en && empty) protection...");
        apply_dual_reset(4, 4);

        // Fill FIFO completely
        for (int i = 0; i < FIFO_DEPTH; i++) begin
            write_one(DATA_WIDTH'(8'h30 + i));
        end
        @(posedge wr_clk);
        saved_wr_bin = dut.wr_bin;

        // Attempt 6 overflow writes with distinct poison data
        for (int i = 0; i < 6; i++) begin
            write_one(DATA_WIDTH'(8'hEE + i));
        end
        @(posedge wr_clk);
        if (full !== 1'b1 || wr_occupancy !== FIFO_DEPTH || dut.wr_bin !== saved_wr_bin) begin
            $error("[ATC03] Overflow corrupted state: full=%b wr_occ=%0d wr_bin=%0d (exp %0d)",
                   full, wr_occupancy, dut.wr_bin, saved_wr_bin);
            err_cnt++;
        end

        // Drain all valid items (scoreboard verifies no poison data entered)
        wait_cdc_settle();
        drain_until_empty();

        // Capture rd_bin and dout when empty, then attempt 6 underflow reads
        @(posedge rd_clk);
        saved_rd_bin = dut.rd_bin;
        saved_dout   = dout;
        for (int i = 0; i < 6; i++) begin
            read_one();
        end
        @(posedge rd_clk);
        if (empty !== 1'b1 || rd_occupancy !== '0 || dut.rd_bin !== saved_rd_bin || dout !== saved_dout) begin
            $error("[ATC03] Underflow corrupted state: empty=%b rd_occ=%0d rd_bin=%0d (exp %0d) dout=%h (exp %h)",
                   empty, rd_occupancy, dut.rd_bin, saved_rd_bin, dout, saved_dout);
            err_cnt++;
        end
        $display("[ATC03] PASS (err_cnt=%0d)", err_cnt);
    endtask

    // -------------------------------------------------------------------------
    // ATC04: Multi-Cycle Pointer Wrap-Around (>= 80 transactions)
    // -------------------------------------------------------------------------
    task automatic run_atc04();
        int wr_cnt;
        bit wr_done;
        $display("[ATC04] Multi-cycle pointer wrap-around (>= 80 transactions)...");
        apply_dual_reset(4, 4);

        wr_cnt  = 0;
        wr_done = 1'b0;

        fork
            begin
                while (wr_cnt < 80) begin
                    @(negedge wr_clk);
                    if (!full) begin
                        wr_en = 1'b1;
                        din   = DATA_WIDTH'((wr_cnt * 7 + 8'h11) & ((1 << DATA_WIDTH) - 1));
                        @(posedge wr_clk);
                        wr_cnt++;
                    end else begin
                        wr_en = 1'b0;
                    end
                end
                @(negedge wr_clk);
                wr_en   = 1'b0;
                wr_done = 1'b1;
            end
            begin
                while (!wr_done || !empty || expected_q.size() > 0) begin
                    @(negedge rd_clk);
                    rd_en = !empty;
                end
                @(negedge rd_clk);
                rd_en = 1'b0;
            end
        join

        wait_cdc_settle();
        if (expected_q.size() != 0 || empty !== 1'b1 || wr_occupancy !== '0 || rd_occupancy !== '0) begin
            $error("[ATC04] Wrap-around drain failed: q=%0d empty=%b wr_occ=%0d rd_occ=%0d",
                   expected_q.size(), empty, wr_occupancy, rd_occupancy);
            err_cnt++;
        end
        $display("[ATC04] PASS (80 wrap-around txns, err_cnt=%0d)", err_cnt);
    endtask

    // -------------------------------------------------------------------------
    // ATC05: Multi-Clock Constrained-Random Stress (>= 10,000 txns per profile)
    // -------------------------------------------------------------------------
    task automatic run_random_profile(
        input int    prof_id,
        input string prof_name,
        input real   wr_hp_ns,
        input real   rd_hp_ns,
        input real   rd_ph_ns,
        input int    target_txns
    );
        longint unsigned start_wr_cnt;
        longint unsigned start_rd_cnt;
        longint unsigned local_wr_accepted;
        bit              wr_done;
        int              wr_prob;
        int              rd_prob;
        int              rng_w;
        int              rng_r;
        int              drain_guard;

        $display("[ATC05-P%0d] Starting %s (target >= %0d accepted txns)...",
                 prof_id, prof_name, target_txns);

        configure_clocks(wr_hp_ns, rd_hp_ns, rd_ph_ns);
        apply_dual_reset(4, 4);

        start_wr_cnt      = total_writes_accepted;
        start_rd_cnt      = total_reads_accepted;
        local_wr_accepted = 0;
        wr_done           = 1'b0;

        fork
            begin
                while (local_wr_accepted < longint'(target_txns)) begin
                    // Vary traffic mix across 3 equal thirds to cover full, balanced, and empty regimes
                    if (local_wr_accepted < longint'(target_txns / 3)) begin
                        wr_prob = 85;
                    end else if (local_wr_accepted < longint'((2 * target_txns) / 3)) begin
                        wr_prob = 60;
                    end else begin
                        wr_prob = 25;
                    end

                    @(negedge wr_clk);
                    rng_w = $urandom_range(99, 0);
                    if (rng_w < wr_prob) begin
                        wr_en = 1'b1;
                        din   = DATA_WIDTH'($urandom());
                    end else begin
                        wr_en = 1'b0;
                    end

                    @(posedge wr_clk);
                    if (wr_en && !full) begin
                        local_wr_accepted++;
                    end
                end
                @(negedge wr_clk);
                wr_en   = 1'b0;
                wr_done = 1'b1;
            end
            begin
                while (!wr_done) begin
                    if (local_wr_accepted < longint'(target_txns / 3)) begin
                        rd_prob = 25;
                    end else if (local_wr_accepted < longint'((2 * target_txns) / 3)) begin
                        rd_prob = 60;
                    end else begin
                        rd_prob = 85;
                    end

                    @(negedge rd_clk);
                    rng_r = $urandom_range(99, 0);
                    rd_en = (rng_r < rd_prob);
                end

                // Drain remaining items cleanly
                drain_guard = 0;
                while ((expected_q.size() > 0 || !empty) && drain_guard < (FIFO_DEPTH * 20 + 200)) begin
                    @(negedge rd_clk);
                    rd_en = !empty;
                    drain_guard++;
                end
                @(negedge rd_clk);
                rd_en = 1'b0;
            end
        join

        wait_cdc_settle();

        // Final drain check in case a write completed just before rd_clk saw wr_done
        if (expected_q.size() > 0 || !empty) begin
            drain_until_empty();
        end

        prof_wr_txns[prof_id] = total_writes_accepted - start_wr_cnt;
        prof_rd_txns[prof_id] = total_reads_accepted  - start_rd_cnt;

        if (prof_wr_txns[prof_id] < longint'(target_txns) ||
            prof_rd_txns[prof_id] != prof_wr_txns[prof_id] ||
            expected_q.size() != 0 ||
            empty !== 1'b1 || full !== 1'b0 ||
            wr_occupancy !== '0 || rd_occupancy !== '0) begin
            $error("[ATC05-P%0d] PROFILE CHECK FAIL: wr=%0d rd=%0d q=%0d empty=%b wr_occ=%0d rd_occ=%0d",
                   prof_id, prof_wr_txns[prof_id], prof_rd_txns[prof_id],
                   expected_q.size(), empty, wr_occupancy, rd_occupancy);
            err_cnt++;
        end

        $display("[ATC05-P%0d] PASS: wr_txns=%0d rd_txns=%0d err_cnt=%0d",
                 prof_id, prof_wr_txns[prof_id], prof_rd_txns[prof_id], err_cnt);
    endtask

    // -------------------------------------------------------------------------
    // Main Test Sequencer & Watchdog
    // -------------------------------------------------------------------------
    initial begin
        $dumpfile("testbench/waves/tb_async_fifo.vcd");
        $dumpvars(0, tb_async_fifo);

        for (int p = 0; p < 4; p++) begin
            prof_wr_txns[p] = 0;
            prof_rd_txns[p] = 0;
        end

        $display("====================================================================");
        $display(" tb_async_fifo START (DATA_WIDTH=%0d, FIFO_DEPTH=%0d, AF=%0d, AE=%0d)",
                 DATA_WIDTH, FIFO_DEPTH, ALMOST_FULL_THRESHOLD, ALMOST_EMPTY_THRESHOLD);
        $display("====================================================================");

        run_atc01();
        run_atc02();
        run_atc03();
        run_atc04();

        run_random_profile(0, "100MHz wr vs 37.037MHz rd (fast wr / slow rd)", 5.0,   13.5,  0.0, RANDOM_TXN_TARGET);
        run_random_profile(1, "37.037MHz wr vs 100MHz rd (slow wr / fast rd)", 13.5,  5.0,   0.0, RANDOM_TXN_TARGET);
        run_random_profile(2, "100MHz wr vs 97MHz rd (near-equal drift)",      5.0,   5.155, 0.0, RANDOM_TXN_TARGET);
        run_random_profile(3, "100MHz wr vs 100MHz rd (+3.3ns phase shift)",   5.0,   5.0,   3.3, RANDOM_TXN_TARGET);

        // Final settle before reporting
        wait_cdc_settle();

        $display("====================================================================");
        $display(" COVERAGE SUMMARY");
        $display("   full asserted cycles         : %0d", cov_full_hit);
        $display("   empty asserted cycles        : %0d", cov_empty_hit);
        $display("   almost_full asserted cycles  : %0d", cov_almost_full_hit);
        $display("   almost_empty asserted cycles : %0d", cov_almost_empty_hit);
        $display("   overflow attempts blocked    : %0d", cov_overflow_attempts);
        $display("   underflow attempts blocked   : %0d", cov_underflow_attempts);
        $display("   wr_bin MSB wrap-arounds      : %0d", cov_wr_wrap_around);
        $display("   rd_bin MSB wrap-arounds      : %0d", cov_rd_wrap_around);
        $display("   staggered wr_rst_n first     : %0d", cov_staggered_wr_first);
        $display("   staggered rd_rst_n first     : %0d", cov_staggered_rd_first);
        $display("   mid-op dual reset recoveries : %0d", cov_mid_op_reset);
        $display("   ATC05 Profile 0 (100/37MHz)  : %0d wr / %0d rd", prof_wr_txns[0], prof_rd_txns[0]);
        $display("   ATC05 Profile 1 (37/100MHz)  : %0d wr / %0d rd", prof_wr_txns[1], prof_rd_txns[1]);
        $display("   ATC05 Profile 2 (100/97MHz)  : %0d wr / %0d rd", prof_wr_txns[2], prof_rd_txns[2]);
        $display("   ATC05 Profile 3 (100/100+ph) : %0d wr / %0d rd", prof_wr_txns[3], prof_rd_txns[3]);
        $display("   Total accepted writes/reads  : %0d / %0d (reset_discarded=%0d, dout_checked=%0d)",
                 cumulative_writes_accepted, cumulative_reads_accepted,
                 cumulative_reset_discarded, total_dout_checked);
        $display("   Remaining scoreboard queue   : %0d", expected_q.size());
        $display("   Total error count            : %0d", err_cnt);
        $display("====================================================================");

        if (err_cnt == 0 &&
            expected_q.size() == 0 &&
            cumulative_writes_accepted == (cumulative_reads_accepted + cumulative_reset_discarded) &&
            total_dout_checked == cumulative_reads_accepted &&
            cov_full_hit > 0 && cov_empty_hit > 0 &&
            cov_almost_full_hit > 0 && cov_almost_empty_hit > 0 &&
            cov_overflow_attempts > 0 && cov_underflow_attempts > 0 &&
            cov_wr_wrap_around > 0 && cov_rd_wrap_around > 0) begin
            $display("TEST PASSED");
            $finish;
        end else begin
            $display("TEST FAILED");
            $fatal(1, "TEST FAILED with err_cnt=%0d", err_cnt);
        end
    end

    // Global watchdog timeout (50 ms simulation time)
    initial begin
        #50_000_000;
        $display("TEST FAILED (WATCHDOG TIMEOUT at %0t)", $time);
        $fatal(1, "WATCHDOG TIMEOUT");
    end

endmodule
