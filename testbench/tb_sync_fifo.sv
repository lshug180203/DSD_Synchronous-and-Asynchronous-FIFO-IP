// ============================================================================
// Module      : tb_sync_fifo
// Description : Self-checking SystemVerilog unit testbench for rtl/sync_fifo.sv.
//               Instantiates parameterized sync_fifo_tb_runner sequentially
//               across default (8x16), non-power-of-2 (8x6, 8x10), and wide
//               (32x8) configurations. Executes TC01-TC12 directed tests,
//               constrained-random stress (>=10,000 accepted txns on default),
//               1-cycle-aligned queue scoreboard, clocked procedural assertions,
//               optional `ifdef SVA properties, and 16-bin coverage tracking.
// Simulator   : Icarus Verilog 12.0 (-g2012 -Wall) & Questa vlog (-sv +define+SVA)
// ============================================================================

`timescale 1ns/1ps

module sync_fifo_tb_runner #(
    parameter int    DATA_WIDTH      = 8,
    parameter int    FIFO_DEPTH      = 16,
    parameter int    AF_THRESH       = 14,
    parameter int    AE_THRESH       = 2,
    parameter int    RAND_ACC_TARGET = 10000,
    parameter int    RAND_MIN_CYCLES = 12000,
    parameter string CFG_NAME        = "CFG0_DEFAULT_8x16"
) (
    input  logic clk,
    input  logic start,
    input  int   log_fd,
    input  int   seed_in,
    output logic        done,
    output int          err_count,
    output logic [511:0] cov_packed
);

    localparam int ADDR_WIDTH = $clog2(FIFO_DEPTH);

    // DUT interface signals
    logic                        rst_n;
    logic                        wr_en;
    logic                        rd_en;
    logic [DATA_WIDTH-1:0]       din;
    logic [DATA_WIDTH-1:0]       dout;
    logic                        full;
    logic                        empty;
    logic                        almost_full;
    logic                        almost_empty;
    logic [ADDR_WIDTH:0]         occupancy;

    // Instantiate DUT
    sync_fifo #(
        .DATA_WIDTH             (DATA_WIDTH),
        .FIFO_DEPTH             (FIFO_DEPTH),
        .ALMOST_FULL_THRESHOLD  (AF_THRESH),
        .ALMOST_EMPTY_THRESHOLD (AE_THRESH)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .wr_en        (wr_en),
        .rd_en        (rd_en),
        .din          (din),
        .dout         (dout),
        .full         (full),
        .empty        (empty),
        .almost_full  (almost_full),
        .almost_empty (almost_empty),
        .occupancy    (occupancy)
    );

    // Scoreboard & assertion state (driven exclusively by always @(posedge clk or negedge rst_n))
    logic [DATA_WIDTH-1:0] expected_q [$];
    logic [DATA_WIDTH-1:0] exp_dout_d1;
    logic [DATA_WIDTH-1:0] last_dout_d1;
    logic                  rd_valid_d1;
    int                    ref_occ;
    int                    ref_wr_cnt;
    int                    ref_rd_cnt;

    logic                  prev_valid;
    logic                  prev_wr_en;
    logic                  prev_rd_en;
    logic                  prev_full;
    logic                  prev_empty;
    logic                  prev_af;
    logic                  prev_ae;
    logic [ADDR_WIDTH:0]   prev_occ;

    int                    sb_err_cnt;
    int                    task_err_cnt;
    int                    total_acc_wr;
    int                    total_acc_rd;

    // Coverage counters: bins 0..14 updated in always block, bin 15 in TC12
    int                    cov_wr_accepted;
    int                    cov_rd_accepted;
    int                    cov_sim_rw_mid;
    int                    cov_sim_rw_empty;
    int                    cov_sim_rw_full;
    int                    cov_overflow_blocked;
    int                    cov_underflow_blocked;
    int                    cov_full_hit;
    int                    cov_empty_hit;
    int                    cov_af_rise;
    int                    cov_af_fall;
    int                    cov_ae_rise;
    int                    cov_ae_fall;
    int                    cov_wr_wrap;
    int                    cov_rd_wrap;
    int                    cov_mid_reset_rec;

    int                    prng_seed;
    logic                  runner_active;

    assign err_count              = sb_err_cnt + task_err_cnt;
    assign cov_packed[  0 +: 32]  = cov_wr_accepted;
    assign cov_packed[ 32 +: 32]  = cov_rd_accepted;
    assign cov_packed[ 64 +: 32]  = cov_sim_rw_mid;
    assign cov_packed[ 96 +: 32]  = cov_sim_rw_empty;
    assign cov_packed[128 +: 32]  = cov_sim_rw_full;
    assign cov_packed[160 +: 32]  = cov_overflow_blocked;
    assign cov_packed[192 +: 32]  = cov_underflow_blocked;
    assign cov_packed[224 +: 32]  = cov_full_hit;
    assign cov_packed[256 +: 32]  = cov_empty_hit;
    assign cov_packed[288 +: 32]  = cov_af_rise;
    assign cov_packed[320 +: 32]  = cov_af_fall;
    assign cov_packed[352 +: 32]  = cov_ae_rise;
    assign cov_packed[384 +: 32]  = cov_ae_fall;
    assign cov_packed[416 +: 32]  = cov_wr_wrap;
    assign cov_packed[448 +: 32]  = cov_rd_wrap;
    assign cov_packed[480 +: 32]  = cov_mid_reset_rec;

    // ------------------------------------------------------------------------
    // Helper Functions & Tasks
    // ------------------------------------------------------------------------
    task automatic log_msg(input string msg);
        begin
            $display("%s", msg);
            if (log_fd != 0) begin
                $fdisplay(log_fd, "%s", msg);
            end
        end
    endtask

    task automatic report_task_err(input string msg);
        begin
            task_err_cnt++;
            $error("[%s] %s", CFG_NAME, msg);
            if (log_fd != 0) begin
                $fdisplay(log_fd, "ERROR [%s] @%0t: %s", CFG_NAME, $time, msg);
            end
        end
    endtask

    function automatic logic [DATA_WIDTH-1:0] gen_pattern(input int idx);
        logic [DATA_WIDTH-1:0] mask_pat;
        begin
            mask_pat = {(DATA_WIDTH+31)/32{32'hA55A_3C96}};
            return mask_pat ^ DATA_WIDTH'(idx * 32'h0103_0711);
        end
    endfunction

    function automatic logic [DATA_WIDTH-1:0] gen_rand_data();
        int sel;
        int bit_pos;
        logic [DATA_WIDTH-1:0] val;
        begin
            sel = $urandom_range(0, 9);
            if (sel == 0) begin
                case ($urandom_range(0, 4))
                    0: val = '0;
                    1: val = '1;
                    2: val = {(DATA_WIDTH+1)/2{2'b10}};
                    3: val = {(DATA_WIDTH+1)/2{2'b01}};
                    default: begin
                        bit_pos = $urandom_range(0, DATA_WIDTH - 1);
                        val = '0;
                        val[bit_pos] = 1'b1;
                    end
                endcase
            end else begin
                val = DATA_WIDTH'($urandom(prng_seed));
            end
            return val;
        end
    endfunction

    task automatic drive_idle();
        begin
            @(negedge clk);
            wr_en = 1'b0;
            rd_en = 1'b0;
            din   = '0;
        end
    endtask

    task automatic drive_cycle(
        input logic                  w,
        input logic                  r,
        input logic [DATA_WIDTH-1:0] d
    );
        begin
            @(negedge clk);
            wr_en = w;
            rd_en = r;
            din   = d;
            @(posedge clk);
            #1;
        end
    endtask

    task automatic apply_sync_reset();
        begin
            @(negedge clk);
            rst_n = 1'b0;
            wr_en = 1'b0;
            rd_en = 1'b0;
            din   = '0;
            @(posedge clk);
            @(posedge clk);
            @(negedge clk);
            rst_n = 1'b1;
            @(posedge clk);
            #1;
        end
    endtask

    task automatic drain_fifo_all();
        int guard;
        begin
            guard = 0;
            while (!empty && guard < (FIFO_DEPTH + 4)) begin
                drive_cycle(1'b0, 1'b1, '0);
                guard++;
            end
            if (!empty) begin
                report_task_err("drain_fifo_all timed out before empty==1");
            end
            drive_idle();
            @(posedge clk);
            #1;
        end
    endtask

    task automatic check_async_reset_outputs(input string tag);
        begin
            if (empty !== 1'b1 || almost_empty !== 1'b1 ||
                full  !== 1'b0 || almost_full  !== 1'b0 ||
                occupancy !== '0 || dout !== '0) begin
                report_task_err($sformatf(
                    "%s: async reset mismatch empty=%b ae=%b full=%b af=%b occ=%0d dout=0x%0h",
                    tag, empty, almost_empty, full, almost_full, occupancy, dout));
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Race-Free Scoreboard, Procedural Clocked Assertions & Coverage
    // ------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expected_q.delete();
            exp_dout_d1  <= '0;
            last_dout_d1 <= '0;
            rd_valid_d1  <= 1'b0;
            ref_occ      <= 0;
            ref_wr_cnt   <= 0;
            ref_rd_cnt   <= 0;
            prev_valid   <= 1'b0;
            prev_wr_en   <= 1'b0;
            prev_rd_en   <= 1'b0;
            prev_full    <= 1'b0;
            prev_empty   <= 1'b1;
            prev_af      <= 1'b0;
            prev_ae      <= 1'b1;
            prev_occ     <= '0;
        end else if (runner_active) begin
            logic wr_acc;
            logic rd_acc;
            logic [DATA_WIDTH-1:0] popped_word;

            // Step 1: Check 1-cycle registered dout from previous clock edge
            if (rd_valid_d1) begin
                if (dout !== exp_dout_d1) begin
                    sb_err_cnt++;
                    $error("[%s] A6_DOUT_MATCH: expected 0x%0h, got 0x%0h",
                           CFG_NAME, exp_dout_d1, dout);
                    if (log_fd != 0) begin
                        $fdisplay(log_fd,
                            "ERROR [%s] @%0t A6_DOUT_MATCH: exp=0x%0h got=0x%0h",
                            CFG_NAME, $time, exp_dout_d1, dout);
                    end
                end
            end else begin
                if (dout !== last_dout_d1) begin
                    sb_err_cnt++;
                    $error("[%s] A6_DOUT_HOLD: expected hold 0x%0h, got 0x%0h",
                           CFG_NAME, last_dout_d1, dout);
                    if (log_fd != 0) begin
                        $fdisplay(log_fd,
                            "ERROR [%s] @%0t A6_DOUT_HOLD: exp=0x%0h got=0x%0h",
                            CFG_NAME, $time, last_dout_d1, dout);
                    end
                end
            end

            // Step 2: Check A1 (bounds/X), A2 (flags), A7 (queue/occ sync)
            if ((^{full, empty, almost_full, almost_empty, occupancy, dout}) === 1'bx) begin
                sb_err_cnt++;
                $error("[%s] A1_UNKNOWN_OUTPUTS detected", CFG_NAME);
                if (log_fd != 0) begin
                    $fdisplay(log_fd, "ERROR [%s] @%0t A1_UNKNOWN_OUTPUTS", CFG_NAME, $time);
                end
            end
            if (occupancy > (ADDR_WIDTH + 1)'(FIFO_DEPTH)) begin
                sb_err_cnt++;
                $error("[%s] A1_OCC_BOUNDS: occupancy=%0d > %0d", CFG_NAME, occupancy, FIFO_DEPTH);
                if (log_fd != 0) begin
                    $fdisplay(log_fd, "ERROR [%s] @%0t A1_OCC_BOUNDS: %0d",
                              CFG_NAME, $time, occupancy);
                end
            end
            if (full         !== (occupancy == (ADDR_WIDTH + 1)'(FIFO_DEPTH)) ||
                empty        !== (occupancy == '0) ||
                almost_full  !== (occupancy >= (ADDR_WIDTH + 1)'(AF_THRESH)) ||
                almost_empty !== (occupancy <= (ADDR_WIDTH + 1)'(AE_THRESH)) ||
                (full && empty)) begin
                sb_err_cnt++;
                $error("[%s] A2_FLAG_CONSISTENCY: occ=%0d full=%b empty=%b af=%b ae=%b",
                       CFG_NAME, occupancy, full, empty, almost_full, almost_empty);
                if (log_fd != 0) begin
                    $fdisplay(log_fd,
                        "ERROR [%s] @%0t A2_FLAG_CONSISTENCY: occ=%0d f=%b e=%b af=%b ae=%b",
                        CFG_NAME, $time, occupancy, full, empty, almost_full, almost_empty);
                end
            end
            if (expected_q.size() !== ref_occ || occupancy !== (ADDR_WIDTH + 1)'(ref_occ)) begin
                sb_err_cnt++;
                $error("[%s] A7_QUEUE_SYNC: q=%0d ref_occ=%0d dut_occ=%0d",
                       CFG_NAME, expected_q.size(), ref_occ, occupancy);
                if (log_fd != 0) begin
                    $fdisplay(log_fd,
                        "ERROR [%s] @%0t A7_QUEUE_SYNC: q=%0d ref=%0d dut=%0d",
                        CFG_NAME, $time, expected_q.size(), ref_occ, occupancy);
                end
            end

            // Step 3: Check transition assertions A3, A4, A5 against prior edge
            if (prev_valid) begin
                if (prev_wr_en && prev_full && !prev_rd_en && (occupancy !== prev_occ)) begin
                    sb_err_cnt++;
                    $error("[%s] A3_OVERFLOW_PROTECT: occ changed %0d -> %0d",
                           CFG_NAME, prev_occ, occupancy);
                    if (log_fd != 0) begin
                        $fdisplay(log_fd, "ERROR [%s] @%0t A3_OVERFLOW_PROTECT", CFG_NAME, $time);
                    end
                end
                if (prev_rd_en && prev_empty && !prev_wr_en &&
                    ((occupancy !== '0) || (dout !== last_dout_d1))) begin
                    sb_err_cnt++;
                    $error("[%s] A4_UNDERFLOW_PROTECT: occ=%0d dout=0x%0h",
                           CFG_NAME, occupancy, dout);
                    if (log_fd != 0) begin
                        $fdisplay(log_fd, "ERROR [%s] @%0t A4_UNDERFLOW_PROTECT", CFG_NAME, $time);
                    end
                end
                if (prev_wr_en && prev_rd_en && !prev_full && !prev_empty &&
                    (occupancy !== prev_occ)) begin
                    sb_err_cnt++;
                    $error("[%s] A5_SIM_RW_MID: occ %0d -> %0d", CFG_NAME, prev_occ, occupancy);
                    if (log_fd != 0) begin
                        $fdisplay(log_fd, "ERROR [%s] @%0t A5_SIM_RW_MID", CFG_NAME, $time);
                    end
                end
                if (prev_wr_en && prev_rd_en && prev_full &&
                    (occupancy !== (ADDR_WIDTH + 1)'(FIFO_DEPTH - 1))) begin
                    sb_err_cnt++;
                    $error("[%s] A5_SIM_RW_FULL: occ=%0d expected=%0d",
                           CFG_NAME, occupancy, FIFO_DEPTH - 1);
                    if (log_fd != 0) begin
                        $fdisplay(log_fd, "ERROR [%s] @%0t A5_SIM_RW_FULL", CFG_NAME, $time);
                    end
                end
                if (prev_wr_en && prev_rd_en && prev_empty &&
                    ((occupancy !== (ADDR_WIDTH + 1)'(1)) || (dout !== last_dout_d1))) begin
                    sb_err_cnt++;
                    $error("[%s] A5_SIM_RW_EMPTY: occ=%0d dout=0x%0h",
                           CFG_NAME, occupancy, dout);
                    if (log_fd != 0) begin
                        $fdisplay(log_fd, "ERROR [%s] @%0t A5_SIM_RW_EMPTY", CFG_NAME, $time);
                    end
                end
            end

            // Step 4: Capture current edge accepted operations & coverage
            wr_acc = wr_en && !full;
            rd_acc = rd_en && !empty;
            last_dout_d1 <= dout;

            // Pop BEFORE push for simultaneous R/W correctness
            if (rd_acc) begin
                if (expected_q.size() == 0) begin
                    sb_err_cnt++;
                    $error("[%s] Scoreboard underflow: rd_acc=1 with empty queue", CFG_NAME);
                    rd_valid_d1 <= 1'b0;
                end else begin
                    popped_word = expected_q.pop_front();
                    exp_dout_d1 <= popped_word;
                    rd_valid_d1 <= 1'b1;
                end
                total_acc_rd <= total_acc_rd + 1;
                cov_rd_accepted <= cov_rd_accepted + 1;
                if (ref_rd_cnt == FIFO_DEPTH - 1) begin
                    cov_rd_wrap <= cov_rd_wrap + 1;
                    ref_rd_cnt  <= 0;
                end else begin
                    ref_rd_cnt  <= ref_rd_cnt + 1;
                end
            end else begin
                rd_valid_d1 <= 1'b0;
            end

            if (wr_acc) begin
                expected_q.push_back(din);
                total_acc_wr <= total_acc_wr + 1;
                cov_wr_accepted <= cov_wr_accepted + 1;
                if (ref_wr_cnt == FIFO_DEPTH - 1) begin
                    cov_wr_wrap <= cov_wr_wrap + 1;
                    ref_wr_cnt  <= 0;
                end else begin
                    ref_wr_cnt  <= ref_wr_cnt + 1;
                end
            end

            if (wr_acc && !rd_acc) begin
                ref_occ <= ref_occ + 1;
            end else if (!wr_acc && rd_acc) begin
                ref_occ <= ref_occ - 1;
            end

            // Functional coverage bins (0..14)
            if (wr_en && rd_en && !full && !empty) cov_sim_rw_mid        <= cov_sim_rw_mid + 1;
            if (wr_en && rd_en && empty)           cov_sim_rw_empty      <= cov_sim_rw_empty + 1;
            if (wr_en && rd_en && full)            cov_sim_rw_full       <= cov_sim_rw_full + 1;
            if (wr_en && full && !rd_en)           cov_overflow_blocked  <= cov_overflow_blocked + 1;
            if (rd_en && empty && !wr_en)          cov_underflow_blocked <= cov_underflow_blocked + 1;
            if (full)                              cov_full_hit          <= cov_full_hit + 1;
            if (empty)                             cov_empty_hit         <= cov_empty_hit + 1;
            if (prev_valid && !prev_af && almost_full)  cov_af_rise      <= cov_af_rise + 1;
            if (prev_valid && prev_af  && !almost_full) cov_af_fall      <= cov_af_fall + 1;
            if (prev_valid && !prev_ae && almost_empty) cov_ae_rise      <= cov_ae_rise + 1;
            if (prev_valid && prev_ae  && !almost_empty) cov_ae_fall     <= cov_ae_fall + 1;

            prev_valid <= 1'b1;
            prev_wr_en <= wr_en;
            prev_rd_en <= rd_en;
            prev_full  <= full;
            prev_empty <= empty;
            prev_af    <= almost_full;
            prev_ae    <= almost_empty;
            prev_occ   <= occupancy;
        end
    end

    // ------------------------------------------------------------------------
    // Optional Concurrent SVA Properties (Questa vlog -sv +define+SVA)
    // ------------------------------------------------------------------------
`ifdef SVA
    property p_occ_range;
        @(posedge clk) disable iff (!rst_n)
        (occupancy <= (ADDR_WIDTH + 1)'(FIFO_DEPTH));
    endproperty
    a_sva_occ_range: assert property (p_occ_range);

    property p_flags_consistent;
        @(posedge clk) disable iff (!rst_n)
        (full         == (occupancy == (ADDR_WIDTH + 1)'(FIFO_DEPTH))) &&
        (empty        == (occupancy == '0)) &&
        (almost_full  == (occupancy >= (ADDR_WIDTH + 1)'(AF_THRESH))) &&
        (almost_empty == (occupancy <= (ADDR_WIDTH + 1)'(AE_THRESH)));
    endproperty
    a_sva_flags_consistent: assert property (p_flags_consistent);

    property p_overflow_hold;
        @(posedge clk) disable iff (!rst_n)
        (wr_en && full && !rd_en) |=> (occupancy == $past(occupancy));
    endproperty
    a_sva_overflow_hold: assert property (p_overflow_hold);

    property p_underflow_hold;
        @(posedge clk) disable iff (!rst_n)
        (rd_en && empty && !wr_en) |=> (occupancy == '0 && $stable(dout));
    endproperty
    a_sva_underflow_hold: assert property (p_underflow_hold);

    property p_sim_rw_mid;
        @(posedge clk) disable iff (!rst_n)
        (wr_en && rd_en && !full && !empty) |=> (occupancy == $past(occupancy));
    endproperty
    a_sva_sim_rw_mid: assert property (p_sim_rw_mid);

    property p_sim_rw_full;
        @(posedge clk) disable iff (!rst_n)
        (wr_en && rd_en && full) |=> (occupancy == (ADDR_WIDTH + 1)'(FIFO_DEPTH - 1));
    endproperty
    a_sva_sim_rw_full: assert property (p_sim_rw_full);

    property p_sim_rw_empty;
        @(posedge clk) disable iff (!rst_n)
        (wr_en && rd_en && empty) |=> (occupancy == (ADDR_WIDTH + 1)'(1) && $stable(dout));
    endproperty
    a_sva_sim_rw_empty: assert property (p_sim_rw_empty);
`endif

    // ------------------------------------------------------------------------
    // Directed Tests TC01-TC12 & Constrained-Random Stimulus
    // ------------------------------------------------------------------------
    task automatic run_tc01_reset();
        int err_before;
        begin
            err_before = err_count;
            // Force a clean negedge rst_n while idle
            @(negedge clk);
            rst_n = 1'b1;
            wr_en = 1'b0;
            rd_en = 1'b0;
            din   = '0;
            #1;
            rst_n = 1'b0;
            #1;
            check_async_reset_outputs("TC01_ASYNC");
            @(posedge clk);
            // Drive wr_en=1, rd_en=1 during reset to ensure reset immunity
            @(negedge clk);
            wr_en = 1'b1;
            rd_en = 1'b1;
            din   = '1;
            @(posedge clk);
            #1;
            check_async_reset_outputs("TC01_HOLD_UNDER_RW");
            @(negedge clk);
            wr_en = 1'b0;
            rd_en = 1'b0;
            din   = '0;
            rst_n = 1'b1;
            @(posedge clk);
            #1;
            check_async_reset_outputs("TC01_POST_RELEASE");
            log_msg($sformatf("[%s] TC01 (Reset)           : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc02_single_write();
        int err_before;
        begin
            err_before = err_count;
            drive_cycle(1'b1, 1'b0, gen_pattern(0));
            drive_idle();
            @(posedge clk);
            #1;
            if (occupancy !== (ADDR_WIDTH + 1)'(1) || empty !== 1'b0 || full !== 1'b0 ||
                almost_empty !== (1 <= AE_THRESH) || almost_full !== (1 >= AF_THRESH) ||
                dout !== '0) begin
                report_task_err("TC02 post-write state mismatch");
            end
            log_msg($sformatf("[%s] TC02 (Single Write)    : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc03_write_until_full();
        int err_before;
        int i;
        begin
            err_before = err_count;
            for (i = 1; i < FIFO_DEPTH; i++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(i));
                if (occupancy !== (ADDR_WIDTH + 1)'(i + 1)) begin
                    report_task_err($sformatf("TC03 occ=%0d expected=%0d", occupancy, i + 1));
                end
            end
            drive_idle();
            @(posedge clk);
            #1;
            if (full !== 1'b1 || almost_full !== 1'b1 || empty !== 1'b0 ||
                almost_empty !== 1'b0 || occupancy !== (ADDR_WIDTH + 1)'(FIFO_DEPTH)) begin
                report_task_err("TC03 full flags mismatch");
            end
            log_msg($sformatf("[%s] TC03 (Write to Full)   : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc04_single_read();
        int err_before;
        logic [DATA_WIDTH-1:0] exp0;
        begin
            err_before = err_count;
            exp0 = gen_pattern(0);
            if (dout !== '0) begin
                report_task_err("TC04 pre-read dout not zero");
            end
            drive_cycle(1'b0, 1'b1, '0);
            if (dout !== exp0 || occupancy !== (ADDR_WIDTH + 1)'(FIFO_DEPTH - 1) ||
                full !== 1'b0 || empty !== 1'b0) begin
                report_task_err($sformatf("TC04 dout=0x%0h expected=0x%0h occ=%0d",
                                          dout, exp0, occupancy));
            end
            drive_idle();
            @(posedge clk);
            #1;
            if (dout !== exp0) begin
                report_task_err("TC04 dout did not hold value during idle cycle");
            end
            log_msg($sformatf("[%s] TC04 (Single Read)     : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc05_read_until_empty();
        int err_before;
        int i;
        logic [DATA_WIDTH-1:0] exp_w;
        begin
            err_before = err_count;
            for (i = 1; i < FIFO_DEPTH; i++) begin
                drive_cycle(1'b0, 1'b1, '0);
                exp_w = gen_pattern(i);
                if (dout !== exp_w || occupancy !== (ADDR_WIDTH + 1)'(FIFO_DEPTH - 1 - i)) begin
                    report_task_err($sformatf("TC05 idx=%0d dout=0x%0h exp=0x%0h occ=%0d",
                                              i, dout, exp_w, occupancy));
                end
            end
            drive_idle();
            @(posedge clk);
            #1;
            if (empty !== 1'b1 || almost_empty !== 1'b1 || full !== 1'b0 ||
                almost_full !== 1'b0 || occupancy !== '0) begin
                report_task_err("TC05 empty flags mismatch");
            end
            log_msg($sformatf("[%s] TC05 (Read to Empty)   : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc06_overflow_protect();
        int err_before;
        int i;
        logic [DATA_WIDTH-1:0] poison;
        begin
            err_before = err_count;
            apply_sync_reset();
            for (i = 0; i < FIFO_DEPTH; i++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(100 + i));
            end
            poison = {(DATA_WIDTH+7)/8{8'hEE}};
            for (i = 0; i < 3; i++) begin
                drive_cycle(1'b1, 1'b0, poison);
                if (full !== 1'b1 || occupancy !== (ADDR_WIDTH + 1)'(FIFO_DEPTH) || empty !== 1'b0) begin
                    report_task_err("TC06 overflow modified full/occupancy");
                end
            end
            drive_idle();
            for (i = 0; i < FIFO_DEPTH; i++) begin
                drive_cycle(1'b0, 1'b1, '0);
                if (dout !== gen_pattern(100 + i)) begin
                    report_task_err($sformatf("TC06 drain mismatch idx=%0d", i));
                end
            end
            drive_idle();
            @(posedge clk);
            #1;
            log_msg($sformatf("[%s] TC06 (Overflow)        : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc07_underflow_protect();
        int err_before;
        int i;
        logic [DATA_WIDTH-1:0] hold_val;
        logic [DATA_WIDTH-1:0] fresh_val;
        begin
            err_before = err_count;
            hold_val = dout;
            for (i = 0; i < 3; i++) begin
                drive_cycle(1'b0, 1'b1, '0);
                if (empty !== 1'b1 || almost_empty !== 1'b1 || occupancy !== '0 || dout !== hold_val) begin
                    report_task_err("TC07 underflow disturbed empty/dout");
                end
            end
            fresh_val = gen_pattern(777);
            drive_cycle(1'b1, 1'b0, fresh_val);
            drive_idle();
            @(posedge clk);
            #1;
            drive_cycle(1'b0, 1'b1, '0);
            if (dout !== fresh_val) begin
                report_task_err("TC07 post-underflow write/read mismatch");
            end
            drive_idle();
            @(posedge clk);
            #1;
            log_msg($sformatf("[%s] TC07 (Underflow)       : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc08_simultaneous_rw();
        int err_before;
        int i;
        int k;
        logic [DATA_WIDTH-1:0] hold_val;
        logic [DATA_WIDTH-1:0] poison_sim;
        begin
            err_before = err_count;

            // TC08a: Empty boundary simultaneous R/W
            apply_sync_reset();
            hold_val = dout;
            drive_cycle(1'b1, 1'b1, gen_pattern(200));
            if (occupancy !== (ADDR_WIDTH + 1)'(1) || empty !== 1'b0 || dout !== hold_val) begin
                report_task_err("TC08a empty simultaneous R/W mismatch");
            end
            drive_cycle(1'b0, 1'b1, '0);
            if (dout !== gen_pattern(200)) begin
                report_task_err("TC08a readback mismatch");
            end
            drive_idle();
            @(posedge clk);
            #1;

            // TC08b: Mid-fill simultaneous R/W
            apply_sync_reset();
            k = FIFO_DEPTH / 2;
            for (i = 0; i < k; i++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(300 + i));
            end
            for (i = 0; i < 4; i++) begin
                drive_cycle(1'b1, 1'b1, gen_pattern(400 + i));
                if (occupancy !== (ADDR_WIDTH + 1)'(k)) begin
                    report_task_err($sformatf("TC08b mid-fill occ changed to %0d", occupancy));
                end
            end
            drain_fifo_all();

            // TC08c: Full boundary conservative simultaneous R/W
            apply_sync_reset();
            for (i = 0; i < FIFO_DEPTH; i++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(500 + i));
            end
            poison_sim = {(DATA_WIDTH+7)/8{8'hDE}};
            // Cycle 1: full==1 -> write blocked, read drains 1
            drive_cycle(1'b1, 1'b1, poison_sim);
            if (occupancy !== (ADDR_WIDTH + 1)'(FIFO_DEPTH - 1) || full !== 1'b0 ||
                dout !== gen_pattern(500)) begin
                report_task_err("TC08c cycle 1 conservative full R/W mismatch");
            end
            // Cycle 2: full==0 -> both accepted, poison_sim stored once at tail
            drive_cycle(1'b1, 1'b1, poison_sim);
            if (occupancy !== (ADDR_WIDTH + 1)'(FIFO_DEPTH - 1) || full !== 1'b0 ||
                dout !== gen_pattern(501)) begin
                report_task_err("TC08c cycle 2 simultaneous R/W mismatch");
            end
            drive_idle();
            for (i = 2; i < FIFO_DEPTH; i++) begin
                drive_cycle(1'b0, 1'b1, '0);
                if (dout !== gen_pattern(500 + i)) begin
                    report_task_err($sformatf("TC08c drain idx=%0d mismatch", i));
                end
            end
            drive_cycle(1'b0, 1'b1, '0);
            if (dout !== poison_sim) begin
                report_task_err("TC08c final element was not cycle-2 accepted word");
            end
            drive_idle();
            @(posedge clk);
            #1;
            if (!empty) begin
                report_task_err("TC08c FIFO not empty after drain");
            end

            log_msg($sformatf("[%s] TC08 (Simultaneous R/W): %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc09_write_bursts();
        int err_before;
        int b;
        int len;
        int j;
        int idle_c;
        begin
            err_before = err_count;
            apply_sync_reset();
            for (b = 0; b < 4; b++) begin
                len = $urandom_range(FIFO_DEPTH / 2 + 2, FIFO_DEPTH + 3);
                for (j = 0; j < len; j++) begin
                    drive_cycle(1'b1, 1'b0, gen_rand_data());
                end
                idle_c = $urandom_range(0, 2);
                for (j = 0; j < idle_c; j++) begin
                    drive_cycle(1'b0, 1'b0, '0);
                end
                len = $urandom_range(1, FIFO_DEPTH / 2);
                for (j = 0; j < len; j++) begin
                    drive_cycle(1'b0, 1'b1, '0);
                end
            end
            drain_fifo_all();
            log_msg($sformatf("[%s] TC09 (Write Bursts)    : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc10_read_bursts();
        int err_before;
        int b;
        int len;
        int j;
        int idle_c;
        begin
            err_before = err_count;
            apply_sync_reset();
            for (b = 0; b < 4; b++) begin
                for (j = 0; j < FIFO_DEPTH; j++) begin
                    drive_cycle(1'b1, 1'b0, gen_rand_data());
                end
                len = $urandom_range(FIFO_DEPTH / 2 + 1, FIFO_DEPTH + 3);
                for (j = 0; j < len; j++) begin
                    drive_cycle(1'b0, 1'b1, '0);
                end
                idle_c = $urandom_range(0, 3);
                for (j = 0; j < idle_c; j++) begin
                    drive_cycle(1'b0, 1'b0, '0);
                end
            end
            drain_fifo_all();
            log_msg($sformatf("[%s] TC10 (Read Bursts)     : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc11_threshold_sweep();
        int err_before;
        int lvl;
        int k;
        begin
            err_before = err_count;
            apply_sync_reset();

            // Sweep up 0 -> FIFO_DEPTH pausing 1 cycle at every level
            for (lvl = 1; lvl <= FIFO_DEPTH; lvl++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(800 + lvl));
                drive_cycle(1'b0, 1'b0, '0);
                if (occupancy    !== (ADDR_WIDTH + 1)'(lvl) ||
                    empty        !== (lvl == 0) ||
                    full         !== (lvl == FIFO_DEPTH) ||
                    almost_full  !== (lvl >= AF_THRESH) ||
                    almost_empty !== (lvl <= AE_THRESH)) begin
                    report_task_err($sformatf("TC11 up sweep mismatch at occ=%0d", lvl));
                end
            end

            // Sweep down FIFO_DEPTH -> 0 pausing 1 cycle at every level
            for (lvl = FIFO_DEPTH - 1; lvl >= 0; lvl--) begin
                drive_cycle(1'b0, 1'b1, '0);
                drive_cycle(1'b0, 1'b0, '0);
                if (occupancy    !== (ADDR_WIDTH + 1)'(lvl) ||
                    empty        !== (lvl == 0) ||
                    full         !== (lvl == FIFO_DEPTH) ||
                    almost_full  !== (lvl >= AF_THRESH) ||
                    almost_empty !== (lvl <= AE_THRESH)) begin
                    report_task_err($sformatf("TC11 down sweep mismatch at occ=%0d", lvl));
                end
            end

            // Oscillate AE_THRESH <-> AE_THRESH + 1 (3x)
            for (k = 0; k < AE_THRESH; k++) begin
                drive_cycle(1'b1, 1'b0, gen_rand_data());
            end
            for (k = 0; k < 3; k++) begin
                drive_cycle(1'b1, 1'b0, gen_rand_data());
                if (almost_empty !== 1'b0) report_task_err("TC11 AE fall failed");
                drive_cycle(1'b0, 1'b1, '0);
                if (almost_empty !== 1'b1) report_task_err("TC11 AE rise failed");
            end

            // Climb to AF_THRESH - 1 and oscillate AF_THRESH - 1 <-> AF_THRESH (3x)
            for (k = AE_THRESH; k < (AF_THRESH - 1); k++) begin
                drive_cycle(1'b1, 1'b0, gen_rand_data());
            end
            for (k = 0; k < 3; k++) begin
                drive_cycle(1'b1, 1'b0, gen_rand_data());
                if (almost_full !== 1'b1) report_task_err("TC11 AF rise failed");
                drive_cycle(1'b0, 1'b1, '0);
                if (almost_full !== 1'b0) report_task_err("TC11 AF fall failed");
            end

            drain_fifo_all();
            log_msg($sformatf("[%s] TC11 (Thresholds)      : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_tc12_wrap_and_mid_reset();
        int err_before;
        int i;
        begin
            err_before = err_count;

            // Part A: Multi-wrap-around (>= 4 * FIFO_DEPTH simultaneous R/W cycles)
            apply_sync_reset();
            for (i = 0; i < (FIFO_DEPTH - 1); i++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(1000 + i));
            end
            for (i = 0; i < (4 * FIFO_DEPTH); i++) begin
                drive_cycle(1'b1, 1'b1, gen_pattern(1100 + i));
            end
            drain_fifo_all();

            // Part B: Mid-operation async reset recovery with in-flight read
            for (i = 0; i < (FIFO_DEPTH / 2); i++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(1500 + i));
            end
            // Issue a read on Edge T so rd_valid_d1 becomes 1 for Edge T+1
            @(negedge clk);
            wr_en = 1'b0;
            rd_en = 1'b1;
            din   = '0;
            @(posedge clk);
            // Drop rst_n asynchronously at negedge clk BEFORE Edge T+1
            @(negedge clk);
            rst_n = 1'b0;
            wr_en = 1'b1;
            rd_en = 1'b1;
            din   = '1;
            #1;
            check_async_reset_outputs("TC12_MID_OP_ASYNC");
            @(posedge clk);
            @(posedge clk);
            @(negedge clk);
            wr_en = 1'b0;
            rd_en = 1'b0;
            din   = '0;
            rst_n = 1'b1;
            @(posedge clk);
            #1;

            // Refill full FIFO with fresh data and drain completely
            for (i = 0; i < FIFO_DEPTH; i++) begin
                drive_cycle(1'b1, 1'b0, gen_pattern(2000 + i));
            end
            drain_fifo_all();
            cov_mid_reset_rec = cov_mid_reset_rec + 1;

            log_msg($sformatf("[%s] TC12 (Wrap & Mid-Rst)  : %s",
                              CFG_NAME, (err_count == err_before) ? "PASS" : "FAIL"));
        end
    endtask

    task automatic run_constrained_random();
        int err_before;
        int phase_cycles;
        int c;
        int acc_start_wr;
        int acc_start_rd;
        int acc_total;
        int mode_sel;
        int burst_rem;
        logic w_drv;
        logic r_drv;
        begin
            err_before   = err_count;
            acc_start_wr = total_acc_wr;
            acc_start_rd = total_acc_rd;
            phase_cycles = RAND_MIN_CYCLES / 4;
            if (phase_cycles < 625) phase_cycles = 625;

            apply_sync_reset();

            // Phase 1: Write-heavy (80% wr, 20% rd)
            for (c = 0; c < phase_cycles && err_count < 20; c++) begin
                w_drv = ($urandom_range(0, 99) < 80);
                r_drv = ($urandom_range(0, 99) < 20);
                drive_cycle(w_drv, r_drv, w_drv ? gen_rand_data() : '0);
            end

            // Phase 2: Balanced simultaneous R/W (50% wr, 50% rd)
            for (c = 0; c < phase_cycles && err_count < 20; c++) begin
                w_drv = ($urandom_range(0, 99) < 50);
                r_drv = ($urandom_range(0, 99) < 50);
                drive_cycle(w_drv, r_drv, w_drv ? gen_rand_data() : '0);
            end

            // Phase 3: Read-heavy (20% wr, 80% rd)
            for (c = 0; c < phase_cycles && err_count < 20; c++) begin
                w_drv = ($urandom_range(0, 99) < 20);
                r_drv = ($urandom_range(0, 99) < 80);
                drive_cycle(w_drv, r_drv, w_drv ? gen_rand_data() : '0);
            end

            // Phase 4: Bursty mode-switching until BOTH cycle target & accepted txn target met
            c = 0;
            burst_rem = 0;
            mode_sel  = 0;
            acc_total = (total_acc_wr - acc_start_wr) + (total_acc_rd - acc_start_rd);
            while (((c < phase_cycles) || (acc_total < RAND_ACC_TARGET)) && (err_count < 20)) begin
                if (burst_rem == 0) begin
                    mode_sel  = $urandom_range(0, 3);
                    burst_rem = $urandom_range(4, 2 * FIFO_DEPTH);
                end
                case (mode_sel)
                    0: begin w_drv = 1'b1; r_drv = 1'b0; end // Full-rate write burst
                    1: begin w_drv = 1'b0; r_drv = 1'b1; end // Full-rate read burst
                    2: begin w_drv = 1'b1; r_drv = 1'b1; end // Simultaneous R/W burst
                    default: begin w_drv = 1'b0; r_drv = 1'b0; end // Idle stall
                endcase
                drive_cycle(w_drv, r_drv, w_drv ? gen_rand_data() : '0);
                burst_rem--;
                c++;
                acc_total = (total_acc_wr - acc_start_wr) + (total_acc_rd - acc_start_rd);
            end

            drain_fifo_all();
            acc_total = (total_acc_wr - acc_start_wr) + (total_acc_rd - acc_start_rd);

            log_msg($sformatf(
                "[%s] RANDOM STRESS          : %s (acc_wr=%0d, acc_rd=%0d, total_acc=%0d, cycles=%0d)",
                CFG_NAME,
                (err_count == err_before) ? "PASS" : "FAIL",
                (total_acc_wr - acc_start_wr),
                (total_acc_rd - acc_start_rd),
                acc_total,
                (3 * phase_cycles + c)));
        end
    endtask

    // ------------------------------------------------------------------------
    // Runner Control Sequence
    // ------------------------------------------------------------------------
    initial begin
        rst_n             = 1'b0;
        wr_en             = 1'b0;
        rd_en             = 1'b0;
        din               = '0;
        done              = 1'b0;
        runner_active     = 1'b0;
        task_err_cnt      = 0;
        sb_err_cnt        = 0;
        total_acc_wr      = 0;
        total_acc_rd      = 0;
        cov_wr_accepted   = 0;
        cov_rd_accepted   = 0;
        cov_sim_rw_mid    = 0;
        cov_sim_rw_empty  = 0;
        cov_sim_rw_full   = 0;
        cov_overflow_blocked  = 0;
        cov_underflow_blocked = 0;
        cov_full_hit      = 0;
        cov_empty_hit     = 0;
        cov_af_rise       = 0;
        cov_af_fall       = 0;
        cov_ae_rise       = 0;
        cov_ae_fall       = 0;
        cov_wr_wrap       = 0;
        cov_rd_wrap       = 0;
        cov_mid_reset_rec = 0;
        prng_seed         = 32'h1234_5678;

        wait (start === 1'b1);
        prng_seed     = seed_in;
        runner_active = 1'b1;

        log_msg($sformatf(
            "--- Starting %s (DATA_WIDTH=%0d, FIFO_DEPTH=%0d, AF=%0d, AE=%0d, SEED=0x%08h) ---",
            CFG_NAME, DATA_WIDTH, FIFO_DEPTH, AF_THRESH, AE_THRESH, prng_seed));

        run_tc01_reset();
        run_tc02_single_write();
        run_tc03_write_until_full();
        run_tc04_single_read();
        run_tc05_read_until_empty();
        run_tc06_overflow_protect();
        run_tc07_underflow_protect();
        run_tc08_simultaneous_rw();
        run_tc09_write_bursts();
        run_tc10_read_bursts();
        run_tc11_threshold_sweep();
        run_tc12_wrap_and_mid_reset();
        run_constrained_random();

        // Park DUT back in clean reset once finished
        @(negedge clk);
        runner_active = 1'b0;
        rst_n         = 1'b0;
        wr_en         = 1'b0;
        rd_en         = 1'b0;
        din           = '0;
        done          = 1'b1;
    end

endmodule

// ============================================================================
// Top-Level Unit Testbench: tb_sync_fifo
// ============================================================================
module tb_sync_fifo;

    localparam time CLK_PERIOD = 10ns;

    logic clk;
    int   log_fd;
    int   base_seed;

    logic start_cfg0, start_cfg1, start_cfg2, start_cfg3;
    logic done_cfg0,  done_cfg1,  done_cfg2,  done_cfg3;
    int   err_cfg0,   err_cfg1,   err_cfg2,   err_cfg3;
    logic [511:0] cov_cfg0;
    logic [511:0] cov_cfg1;
    logic [511:0] cov_cfg2;
    logic [511:0] cov_cfg3;

    // 100 MHz clock generation
    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD / 2) clk = ~clk;
    end

    // Four sequential parameterized runner instances
    sync_fifo_tb_runner #(
        .DATA_WIDTH      (8),
        .FIFO_DEPTH      (16),
        .AF_THRESH       (14),
        .AE_THRESH       (2),
        .RAND_ACC_TARGET (10000),
        .RAND_MIN_CYCLES (12000),
        .CFG_NAME        ("CFG0_DEFAULT_8x16")
    ) u_cfg_default (
        .clk        (clk),
        .start      (start_cfg0),
        .log_fd     (log_fd),
        .seed_in    (base_seed),
        .done       (done_cfg0),
        .err_count  (err_cfg0),
        .cov_packed (cov_cfg0)
    );

    sync_fifo_tb_runner #(
        .DATA_WIDTH      (8),
        .FIFO_DEPTH      (6),
        .AF_THRESH       (5),
        .AE_THRESH       (1),
        .RAND_ACC_TARGET (2500),
        .RAND_MIN_CYCLES (2500),
        .CFG_NAME        ("CFG1_NPOT_8x6")
    ) u_cfg_npot6 (
        .clk        (clk),
        .start      (start_cfg1),
        .log_fd     (log_fd),
        .seed_in    (base_seed ^ 32'h0001_1111),
        .done       (done_cfg1),
        .err_count  (err_cfg1),
        .cov_packed (cov_cfg1)
    );

    sync_fifo_tb_runner #(
        .DATA_WIDTH      (8),
        .FIFO_DEPTH      (10),
        .AF_THRESH       (8),
        .AE_THRESH       (2),
        .RAND_ACC_TARGET (2500),
        .RAND_MIN_CYCLES (2500),
        .CFG_NAME        ("CFG2_NPOT_8x10")
    ) u_cfg_npot10 (
        .clk        (clk),
        .start      (start_cfg2),
        .log_fd     (log_fd),
        .seed_in    (base_seed ^ 32'h0002_2222),
        .done       (done_cfg2),
        .err_count  (err_cfg2),
        .cov_packed (cov_cfg2)
    );

    sync_fifo_tb_runner #(
        .DATA_WIDTH      (32),
        .FIFO_DEPTH      (8),
        .AF_THRESH       (6),
        .AE_THRESH       (2),
        .RAND_ACC_TARGET (2500),
        .RAND_MIN_CYCLES (2500),
        .CFG_NAME        ("CFG3_WIDE_32x8")
    ) u_cfg_wide32 (
        .clk        (clk),
        .start      (start_cfg3),
        .log_fd     (log_fd),
        .seed_in    (base_seed ^ 32'h0003_3333),
        .done       (done_cfg3),
        .err_count  (err_cfg3),
        .cov_packed (cov_cfg3)
    );

    task automatic write_both(input string s);
        begin
            $display("%s", s);
            if (log_fd != 0) $fdisplay(log_fd, "%s", s);
        end
    endtask

    initial begin
        int total_err;
        int cov_total [0:15];
        int bins_hit;
        int b;
        int c0, c1, c2, c3;
        string bin_names [0:15];

        start_cfg0 = 1'b0;
        start_cfg1 = 1'b0;
        start_cfg2 = 1'b0;
        start_cfg3 = 1'b0;
        base_seed  = 32'h2026_0701;
        if ($value$plusargs("SEED=%d", base_seed)) begin
            // Plusarg override applied
        end

        bin_names[0]  = "wr_accepted";
        bin_names[1]  = "rd_accepted";
        bin_names[2]  = "sim_rw_mid";
        bin_names[3]  = "sim_rw_empty";
        bin_names[4]  = "sim_rw_full";
        bin_names[5]  = "overflow_blocked";
        bin_names[6]  = "underflow_blocked";
        bin_names[7]  = "full_hit";
        bin_names[8]  = "empty_hit";
        bin_names[9]  = "almost_full_rise";
        bin_names[10] = "almost_full_fall";
        bin_names[11] = "almost_empty_rise";
        bin_names[12] = "almost_empty_fall";
        bin_names[13] = "wr_ptr_wrap";
        bin_names[14] = "rd_ptr_wrap";
        bin_names[15] = "mid_op_reset_recovery";

        log_fd = $fopen("testbench/logs/tb_sync_fifo.log", "w");
        if (log_fd == 0) begin
            $fatal(1, "Unable to open testbench/logs/tb_sync_fifo.log");
        end

        $dumpfile("testbench/waves/tb_sync_fifo.vcd");
        $dumpvars(0, tb_sync_fifo);

        write_both("====================================================================");
        write_both("  Topic 7 Synchronous FIFO Unit Verification (tb_sync_fifo)");
        write_both("====================================================================");

        @(negedge clk);
        start_cfg0 = 1'b1;
        wait (done_cfg0 === 1'b1);

        @(negedge clk);
        start_cfg1 = 1'b1;
        wait (done_cfg1 === 1'b1);

        @(negedge clk);
        start_cfg2 = 1'b1;
        wait (done_cfg2 === 1'b1);

        @(negedge clk);
        start_cfg3 = 1'b1;
        wait (done_cfg3 === 1'b1);

        total_err = err_cfg0 + err_cfg1 + err_cfg2 + err_cfg3;
        bins_hit  = 0;

        write_both("====================================================================");
        write_both("  Functional Coverage Summary (Aggregated Across 4 Configurations)");
        write_both("====================================================================");
        for (b = 0; b < 16; b++) begin
            c0 = int'(cov_cfg0[b*32 +: 32]);
            c1 = int'(cov_cfg1[b*32 +: 32]);
            c2 = int'(cov_cfg2[b*32 +: 32]);
            c3 = int'(cov_cfg3[b*32 +: 32]);
            cov_total[b] = c0 + c1 + c2 + c3;
            if (cov_total[b] > 0) bins_hit++;
            write_both($sformatf("  [%02d] %-24s : %8d  (cfg0=%0d, cfg1=%0d, cfg2=%0d, cfg3=%0d)",
                                 b, bin_names[b], cov_total[b], c0, c1, c2, c3));
        end
        write_both($sformatf("  Coverage Bins Hit: %0d / 16 (%.1f%%)",
                             bins_hit, (100.0 * bins_hit) / 16.0));
        write_both("====================================================================");
        write_both($sformatf("  Total Errors: %0d (cfg0=%0d, cfg1=%0d, cfg2=%0d, cfg3=%0d)",
                             total_err, err_cfg0, err_cfg1, err_cfg2, err_cfg3));

        if (total_err == 0 && bins_hit == 16) begin
            write_both("TEST PASSED");
            $fclose(log_fd);
            $finish(0);
        end else begin
            write_both("TEST FAILED");
            $fclose(log_fd);
            $fatal(1, "tb_sync_fifo FAILED: total_err=%0d, bins_hit=%0d/16",
                   total_err, bins_hit);
        end
    end

endmodule
