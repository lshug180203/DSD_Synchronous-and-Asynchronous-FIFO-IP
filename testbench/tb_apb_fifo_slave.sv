// ============================================================================
// Module      : tb_apb_fifo_slave
// Description : Self-checking SystemVerilog verification environment for
//               rtl/apb_fifo_slave.sv integrated with live rtl/sync_fifo.sv
//               and rtl/async_fifo.sv (with rtl/synchronizer.sv).
//               Runs dual configurations sequentially:
//                 - CFG0_DEFAULT_8x16 : FIFO_DATA_WIDTH=8,  FIFO_DEPTH=16 (AF=14, AE=2)
//                 - CFG1_PARAM_32x32  : FIFO_DATA_WIDTH=32, FIFO_DEPTH=32 (AF=28, AE=4)
//               Covers APB-TC01..TC08 directed tests, concurrent randomized
//               Sync + Async + APB4 stress (>= 10,000 FIFO txns, >= 2,000 APB
//               txns), independent queue scoreboards, clocked procedural
//               assertions (+ optional `ifdef SVA), 20-bin coverage summary,
//               log file (testbench/logs/tb_apb_fifo_slave.log), and VCD dump
//               (testbench/waves/tb_apb_fifo_slave.vcd).
// Simulator   : Icarus Verilog 12.0 (-g2012 -Wall) & Questa vlog (-sv +define+SVA)
// ============================================================================

`timescale 1ns/1ps

module apb_fifo_tb_runner #(
    parameter int    FIFO_DATA_WIDTH   = 8,
    parameter int    FIFO_DEPTH        = 16,
    parameter int    AF_THRESH         = 14,
    parameter int    AE_THRESH         = 2,
    parameter int    SYNC_RAND_TARGET  = 6000,
    parameter int    ASYNC_RAND_TARGET = 6000,
    parameter int    APB_RAND_TARGET   = 2200,
    parameter bit    RUN_CLK_STOP_TC   = 1'b1,
    parameter string CFG_NAME          = "CFG0_DEFAULT_8x16"
) (
    input  logic         start,
    input  int           log_fd,
    input  int           seed_in,
    output logic         done,
    output int           err_count,
    output int           total_fifo_txns,
    output int           total_apb_txns,
    output logic [639:0] cov_packed
);

    localparam int FIFO_ADDR_WIDTH = $clog2(FIFO_DEPTH);
    localparam logic [7:0]  DEPTH_U8        = FIFO_DEPTH[7:0];
    localparam logic [7:0]  DWIDTH_U8       = FIFO_DATA_WIDTH[7:0];
    localparam logic [31:0] EXP_FIFO_INFO   = {16'h0701, DEPTH_U8, DWIDTH_U8};

    localparam logic [7:0] ADDR_SYNC_STATUS    = 8'h00;
    localparam logic [7:0] ADDR_SYNC_COUNT     = 8'h04;
    localparam logic [7:0] ADDR_ASYNC_STATUS   = 8'h08;
    localparam logic [7:0] ADDR_ASYNC_WR_COUNT = 8'h0C;
    localparam logic [7:0] ADDR_ASYNC_RD_COUNT = 8'h10;
    localparam logic [7:0] ADDR_CONTROL        = 8'h14;
    localparam logic [7:0] ADDR_ERROR_COUNT    = 8'h18;
    localparam logic [7:0] ADDR_FIFO_INFO      = 8'h1C;
    localparam logic [7:0] ADDR_DEMO_STATUS    = 8'h20;

    // -------------------------------------------------------------------------
    // Clocks & Resets
    //   PCLK   = 50.000 MHz (20.0 ns)
    //   wr_clk = 100.00 MHz (10.0 ns)
    //   rd_clk = 37.037 MHz (27.0 ns)
    // -------------------------------------------------------------------------
    logic runner_active;
    logic PCLK;
    logic wr_clk;
    logic rd_clk;
    logic wr_clk_en;
    logic rd_clk_en;

    logic PRESETn;
    logic wr_rst_n;
    logic rd_rst_n;

    initial begin
        PCLK   = 1'b0;
        wr_clk = 1'b0;
        rd_clk = 1'b0;
    end

    always begin
        if (!runner_active) begin
            PCLK = 1'b0;
            @(posedge runner_active);
        end
        #10.0;
        if (runner_active)
            PCLK = ~PCLK;
        else
            PCLK = 1'b0;
    end

    always begin
        if (!runner_active) begin
            wr_clk = 1'b0;
            @(posedge runner_active);
        end
        #5.0;
        if (runner_active) begin
            if (wr_clk)
                wr_clk = 1'b0;
            else if (wr_clk_en)
                wr_clk = 1'b1;
        end else begin
            wr_clk = 1'b0;
        end
    end

    always begin
        if (!runner_active) begin
            rd_clk = 1'b0;
            @(posedge runner_active);
        end
        #13.5;
        if (runner_active) begin
            if (rd_clk)
                rd_clk = 1'b0;
            else if (rd_clk_en)
                rd_clk = 1'b1;
        end else begin
            rd_clk = 1'b0;
        end
    end

    // -------------------------------------------------------------------------
    // DUT & Live FIFO Signals
    // -------------------------------------------------------------------------
    // APB4 Bus
    logic        PSEL;
    logic        PENABLE;
    logic        PREADY;
    logic [7:0]  PADDR;
    logic        PWRITE;
    logic [31:0] PWDATA;
    logic [31:0] PRDATA;
    logic        PSLVERR;

    // Live sync_fifo (PCLK / PRESETn)
    logic                       sf_wr_en;
    logic                       sf_rd_en;
    logic [FIFO_DATA_WIDTH-1:0] sf_din;
    logic [FIFO_DATA_WIDTH-1:0] sf_dout;
    logic                       sf_full;
    logic                       sf_empty;
    logic                       sf_almost_full;
    logic                       sf_almost_empty;
    logic [FIFO_ADDR_WIDTH:0]   sf_occupancy;

    // Live async_fifo (wr_clk / rd_clk)
    logic                       af_wr_en;
    logic [FIFO_DATA_WIDTH-1:0] af_din;
    logic                       af_full;
    logic                       af_almost_full;
    logic [FIFO_ADDR_WIDTH:0]   af_wr_occupancy;

    logic                       af_rd_en;
    logic [FIFO_DATA_WIDTH-1:0] af_dout;
    logic                       af_empty;
    logic                       af_almost_empty;
    logic [FIFO_ADDR_WIDTH:0]   af_rd_occupancy;

    // Demo Control & Checker Inputs
    logic [31:0] ctrl_reg;
    logic [31:0] error_count_in;
    logic        test_running_in;
    logic        test_pass_in;
    logic        test_fail_in;

    // Instantiate Live Sync FIFO
    sync_fifo #(
        .DATA_WIDTH             (FIFO_DATA_WIDTH),
        .FIFO_DEPTH             (FIFO_DEPTH),
        .ALMOST_FULL_THRESHOLD  (AF_THRESH),
        .ALMOST_EMPTY_THRESHOLD (AE_THRESH)
    ) u_sync_fifo (
        .clk          (PCLK),
        .rst_n        (PRESETn),
        .wr_en        (sf_wr_en),
        .rd_en        (sf_rd_en),
        .din          (sf_din),
        .dout         (sf_dout),
        .full         (sf_full),
        .empty        (sf_empty),
        .almost_full  (sf_almost_full),
        .almost_empty (sf_almost_empty),
        .occupancy    (sf_occupancy)
    );

    // Instantiate Live Async FIFO (never override ADDR_WIDTH)
    async_fifo #(
        .DATA_WIDTH             (FIFO_DATA_WIDTH),
        .FIFO_DEPTH             (FIFO_DEPTH),
        .ALMOST_FULL_THRESHOLD  (AF_THRESH),
        .ALMOST_EMPTY_THRESHOLD (AE_THRESH)
    ) u_async_fifo (
        .wr_clk       (wr_clk),
        .wr_rst_n     (wr_rst_n),
        .wr_en        (af_wr_en),
        .din          (af_din),
        .full         (af_full),
        .almost_full  (af_almost_full),
        .wr_occupancy (af_wr_occupancy),
        .rd_clk       (rd_clk),
        .rd_rst_n     (rd_rst_n),
        .rd_en        (af_rd_en),
        .dout         (af_dout),
        .empty        (af_empty),
        .almost_empty (af_almost_empty),
        .rd_occupancy (af_rd_occupancy)
    );

    // Instantiate DUT: apb_fifo_slave (never override internal localparams)
    apb_fifo_slave #(
        .ADDR_WIDTH      (8),
        .DATA_WIDTH      (32),
        .FIFO_DATA_WIDTH (FIFO_DATA_WIDTH),
        .FIFO_DEPTH      (FIFO_DEPTH),
        .IP_ID_VER       (16'h0701)
    ) dut (
        .PCLK               (PCLK),
        .PRESETn            (PRESETn),
        .PSEL               (PSEL),
        .PENABLE            (PENABLE),
        .PREADY             (PREADY),
        .PADDR              (PADDR),
        .PWRITE             (PWRITE),
        .PWDATA             (PWDATA),
        .PRDATA             (PRDATA),
        .PSLVERR            (PSLVERR),
        .sync_full          (sf_full),
        .sync_empty         (sf_empty),
        .sync_almost_full   (sf_almost_full),
        .sync_almost_empty  (sf_almost_empty),
        .sync_occupancy     (sf_occupancy),
        .wr_clk             (wr_clk),
        .wr_rst_n           (wr_rst_n),
        .async_full         (af_full),
        .async_almost_full  (af_almost_full),
        .async_wr_occupancy (af_wr_occupancy),
        .rd_clk             (rd_clk),
        .rd_rst_n           (rd_rst_n),
        .async_empty        (af_empty),
        .async_almost_empty (af_almost_empty),
        .async_rd_occupancy (af_rd_occupancy),
        .ctrl_reg           (ctrl_reg),
        .error_count        (error_count_in),
        .test_running       (test_running_in),
        .test_pass          (test_pass_in),
        .test_fail          (test_fail_in)
    );

    // -------------------------------------------------------------------------
    // Scoreboards, Assertions & Coverage Counters
    // -------------------------------------------------------------------------
    logic [FIFO_DATA_WIDTH-1:0] sync_q [$];
    logic [FIFO_DATA_WIDTH-1:0] sf_exp_dout_d1;
    logic [FIFO_DATA_WIDTH-1:0] sf_last_dout_d1;
    logic                       sf_rd_valid_d1;
    logic                       sf_prev_valid;

    logic [FIFO_DATA_WIDTH-1:0] async_q [$];
    logic [FIFO_DATA_WIDTH-1:0] af_exp_dout_d1;
    logic [FIFO_DATA_WIDTH-1:0] af_last_dout_d1;
    logic                       af_rd_valid_d1;
    logic                       af_prev_valid;

    // Setup-captured sync_fifo snapshot for cycle-accurate APB read verification
    logic                       setup_was_sync_status;
    logic                       setup_was_sync_count;
    logic [3:0]                 setup_exp_sync_status;
    logic [FIFO_ADDR_WIDTH:0]   setup_exp_sync_count;

    int sb_err_cnt;
    int task_err_cnt;
    int sf_acc_wr_cnt;
    int sf_acc_rd_cnt;
    int af_acc_wr_cnt;
    int af_acc_rd_cnt;
    int apb_txn_cnt;

    // 20 Coverage Bins (scalar ints for iverilog 12.0 vvp compatibility)
    int cov_b00, cov_b01, cov_b02, cov_b03, cov_b04;
    int cov_b05, cov_b06, cov_b07, cov_b08, cov_b09;
    int cov_b10, cov_b11, cov_b12, cov_b13, cov_b14;
    int cov_b15, cov_b16, cov_b17, cov_b18, cov_b19;
    logic [8:0] reg_read_mask;
    logic [7:0] ro_write_err_mask;

    int prng_seed;
    int seed_t1, seed_t2, seed_t3, seed_t4;
    logic rand_traffic_enable;

    assign err_count       = sb_err_cnt + task_err_cnt;
    assign total_fifo_txns = sf_acc_wr_cnt + sf_acc_rd_cnt + af_acc_wr_cnt + af_acc_rd_cnt;
    assign total_apb_txns  = apb_txn_cnt;

    assign cov_packed[  0 +: 32] = cov_b00;
    assign cov_packed[ 32 +: 32] = cov_b01;
    assign cov_packed[ 64 +: 32] = cov_b02;
    assign cov_packed[ 96 +: 32] = cov_b03;
    assign cov_packed[128 +: 32] = cov_b04;
    assign cov_packed[160 +: 32] = cov_b05;
    assign cov_packed[192 +: 32] = cov_b06;
    assign cov_packed[224 +: 32] = cov_b07;
    assign cov_packed[256 +: 32] = cov_b08;
    assign cov_packed[288 +: 32] = cov_b09;
    assign cov_packed[320 +: 32] = cov_b10;
    assign cov_packed[352 +: 32] = cov_b11;
    assign cov_packed[384 +: 32] = cov_b12;
    assign cov_packed[416 +: 32] = cov_b13;
    assign cov_packed[448 +: 32] = cov_b14;
    assign cov_packed[480 +: 32] = cov_b15;
    assign cov_packed[512 +: 32] = cov_b16;
    assign cov_packed[544 +: 32] = cov_b17;
    assign cov_packed[576 +: 32] = cov_b18;
    assign cov_packed[608 +: 32] = cov_b19;

    // Helper log task
    task automatic log_msg(input string msg);
        $display("[%s] %s", CFG_NAME, msg);
        if (log_fd != 0) begin
            $fdisplay(log_fd, "[%s] %s", CFG_NAME, msg);
        end
    endtask

    function automatic logic [FIFO_DATA_WIDTH-1:0] next_rand_word();
        logic [63:0] acc;
        int unsigned r0;
        int unsigned r1;
        r0 = $urandom(prng_seed);
        prng_seed = prng_seed + 32'h9E37_79B9;
        r1 = $urandom(prng_seed);
        prng_seed = prng_seed + 32'h85EB_CA6B;
        acc = {r1, r0};
        return acc[FIFO_DATA_WIDTH-1:0];
    endfunction

    // -------------------------------------------------------------------------
    // PCLK Domain: Sync FIFO Scoreboard + APB4 Protocol Assertions
    // -------------------------------------------------------------------------
    always @(posedge PCLK or negedge PRESETn) begin
        logic [FIFO_DATA_WIDTH-1:0] tmp_sf_word;
        logic                       sf_w_acc;
        logic                       sf_r_acc;

        if (!PRESETn) begin
            sync_q.delete();
            sf_exp_dout_d1        <= '0;
            sf_last_dout_d1       <= '0;
            sf_rd_valid_d1        <= 1'b0;
            sf_prev_valid         <= 1'b0;
            setup_was_sync_status <= 1'b0;
            setup_was_sync_count  <= 1'b0;
            setup_exp_sync_status <= 4'h0;
            setup_exp_sync_count  <= '0;
        end else if (runner_active) begin
            // 1. APB4 protocol invariants
            if (PREADY !== 1'b1) begin
                $error("[%s] PCLK ASSERT FAIL: PREADY=%b != 1 at %0t", CFG_NAME, PREADY, $time);
                sb_err_cnt++;
            end

            if ((!PSEL || !PENABLE) && (PSLVERR !== 1'b0)) begin
                $error("[%s] PCLK ASSERT FAIL: PSLVERR=%b during IDLE/SETUP (PSEL=%b PENABLE=%b) at %0t",
                       CFG_NAME, PSLVERR, PSEL, PENABLE, $time);
                sb_err_cnt++;
            end

            if (ctrl_reg[31:3] !== 29'b0) begin
                $error("[%s] PCLK ASSERT FAIL: ctrl_reg[31:3]=0x%0h != 0 at %0t",
                       CFG_NAME, ctrl_reg[31:3], $time);
                sb_err_cnt++;
            end

            // Capture SETUP-phase Sync FIFO values and verify in ACCESS
            if (PSEL && !PENABLE && !PWRITE) begin
                setup_was_sync_status <= (PADDR == ADDR_SYNC_STATUS);
                setup_was_sync_count  <= (PADDR == ADDR_SYNC_COUNT);
                setup_exp_sync_status <= {sf_almost_empty, sf_almost_full, sf_empty, sf_full};
                setup_exp_sync_count  <= sf_occupancy;
            end else begin
                setup_was_sync_status <= 1'b0;
                setup_was_sync_count  <= 1'b0;
            end

            if (PSEL && PENABLE && !PWRITE) begin
                if (setup_was_sync_status && (PRDATA !== {28'b0, setup_exp_sync_status})) begin
                    $error("[%s] PCLK ASSERT FAIL: SYNC_STATUS PRDATA=0x%08h != exp=0x%08h at %0t",
                           CFG_NAME, PRDATA, {28'b0, setup_exp_sync_status}, $time);
                    sb_err_cnt++;
                end
                if (setup_was_sync_count && (PRDATA[FIFO_ADDR_WIDTH:0] !== setup_exp_sync_count)) begin
                    $error("[%s] PCLK ASSERT FAIL: SYNC_COUNT PRDATA=0x%08h != exp=%0d at %0t",
                           CFG_NAME, PRDATA, setup_exp_sync_count, $time);
                    sb_err_cnt++;
                end
            end

            // Intra-domain Async shadow flag consistency on APB readback
            if (PSEL && PENABLE && !PWRITE && (PADDR == ADDR_ASYNC_STATUS) && (PSLVERR === 1'b0)) begin
                if (PRDATA[0] && !PRDATA[2]) begin
                    $error("[%s] PCLK ASSERT FAIL: ASYNC_STATUS full=1 but almost_full=0 (0x%08h)",
                           CFG_NAME, PRDATA);
                    sb_err_cnt++;
                end
                if (PRDATA[1] && !PRDATA[3]) begin
                    $error("[%s] PCLK ASSERT FAIL: ASYNC_STATUS empty=1 but almost_empty=0 (0x%08h)",
                           CFG_NAME, PRDATA);
                    sb_err_cnt++;
                end
            end

            // 2. Live Sync FIFO assertions & queue scoreboard
            if (sf_rd_valid_d1) begin
                if (sf_dout !== sf_exp_dout_d1) begin
                    $error("[%s] SYNC_FIFO DATA MISMATCH: got=0x%0h exp=0x%0h at %0t",
                           CFG_NAME, sf_dout, sf_exp_dout_d1, $time);
                    sb_err_cnt++;
                end
                sf_last_dout_d1 <= sf_exp_dout_d1;
            end else if (sf_prev_valid) begin
                if (sf_dout !== sf_last_dout_d1) begin
                    $error("[%s] SYNC_FIFO DOUT HOLD FAIL: got=0x%0h exp=0x%0h at %0t",
                           CFG_NAME, sf_dout, sf_last_dout_d1, $time);
                    sb_err_cnt++;
                end
            end

            if (sf_full !== (int'(sf_occupancy) == FIFO_DEPTH)) begin
                $error("[%s] SYNC_FIFO full mismatch: full=%b occ=%0d", CFG_NAME, sf_full, sf_occupancy);
                sb_err_cnt++;
            end
            if (sf_empty !== (int'(sf_occupancy) == 0)) begin
                $error("[%s] SYNC_FIFO empty mismatch: empty=%b occ=%0d", CFG_NAME, sf_empty, sf_occupancy);
                sb_err_cnt++;
            end
            if (sf_almost_full !== (int'(sf_occupancy) >= AF_THRESH)) begin
                $error("[%s] SYNC_FIFO af mismatch: af=%b occ=%0d", CFG_NAME, sf_almost_full, sf_occupancy);
                sb_err_cnt++;
            end
            if (sf_almost_empty !== (int'(sf_occupancy) <= AE_THRESH)) begin
                $error("[%s] SYNC_FIFO ae mismatch: ae=%b occ=%0d", CFG_NAME, sf_almost_empty, sf_occupancy);
                sb_err_cnt++;
            end
            if (int'(sf_occupancy) != sync_q.size()) begin
                $error("[%s] SYNC_FIFO occ=%0d != queue=%0d at %0t",
                       CFG_NAME, sf_occupancy, sync_q.size(), $time);
                sb_err_cnt++;
            end

            sf_w_acc = sf_wr_en && !sf_full;
            sf_r_acc = sf_rd_en && !sf_empty;

            if (sf_wr_en && sf_full) cov_b10++;
            if (sf_rd_en && sf_empty) cov_b10++;
            if (sf_w_acc && sf_r_acc) cov_b10++;

            if (sf_r_acc) begin
                tmp_sf_word     = sync_q.pop_front();
                sf_exp_dout_d1 <= tmp_sf_word;
                sf_rd_valid_d1 <= 1'b1;
                sf_acc_rd_cnt++;
            end else begin
                sf_rd_valid_d1 <= 1'b0;
            end

            if (sf_w_acc) begin
                sync_q.push_back(sf_din);
                sf_acc_wr_cnt++;
            end

            sf_prev_valid <= 1'b1;
        end
    end

    // -------------------------------------------------------------------------
    // wr_clk Domain: Async FIFO Write Scoreboard & Assertions
    // -------------------------------------------------------------------------
    always @(posedge wr_clk or negedge wr_rst_n) begin
        logic af_w_acc;
        if (!wr_rst_n) begin
            // Note: async_q is cleared cleanly during co_reset_all()
        end else if (runner_active) begin
            if (af_full !== (int'(af_wr_occupancy) == FIFO_DEPTH)) begin
                $error("[%s] ASYNC_FIFO wr full mismatch: full=%b wr_occ=%0d",
                       CFG_NAME, af_full, af_wr_occupancy);
                sb_err_cnt++;
            end
            if (af_almost_full !== (int'(af_wr_occupancy) >= AF_THRESH)) begin
                $error("[%s] ASYNC_FIFO wr af mismatch: af=%b wr_occ=%0d",
                       CFG_NAME, af_almost_full, af_wr_occupancy);
                sb_err_cnt++;
            end
            if (int'(af_wr_occupancy) > FIFO_DEPTH) begin
                $error("[%s] ASYNC_FIFO wr_occ=%0d > DEPTH=%0d",
                       CFG_NAME, af_wr_occupancy, FIFO_DEPTH);
                sb_err_cnt++;
            end
            if (PRESETn && rd_rst_n && (int'(af_wr_occupancy) < async_q.size())) begin
                $error("[%s] ASYNC_FIFO wr_occ=%0d < true_occ=%0d at %0t",
                       CFG_NAME, af_wr_occupancy, async_q.size(), $time);
                sb_err_cnt++;
            end

            af_w_acc = af_wr_en && !af_full;
            if (af_wr_en && af_full) begin
                cov_b13++;
            end
            if (af_w_acc) begin
                async_q.push_back(af_din);
                af_acc_wr_cnt++;
                if ((af_acc_wr_cnt % FIFO_DEPTH) == 0) begin
                    cov_b13++;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // rd_clk Domain: Async FIFO Read Scoreboard & Assertions
    // -------------------------------------------------------------------------
    always @(posedge rd_clk or negedge rd_rst_n) begin
        logic [FIFO_DATA_WIDTH-1:0] tmp_af_word;
        logic                       af_r_acc;
        if (!rd_rst_n) begin
            af_exp_dout_d1  <= '0;
            af_last_dout_d1 <= '0;
            af_rd_valid_d1  <= 1'b0;
            af_prev_valid   <= 1'b0;
        end else if (runner_active) begin
            if (af_rd_valid_d1) begin
                if (af_dout !== af_exp_dout_d1) begin
                    $error("[%s] ASYNC_FIFO DATA MISMATCH: got=0x%0h exp=0x%0h at %0t",
                           CFG_NAME, af_dout, af_exp_dout_d1, $time);
                    sb_err_cnt++;
                end
                af_last_dout_d1 <= af_exp_dout_d1;
            end else if (af_prev_valid) begin
                if (af_dout !== af_last_dout_d1) begin
                    $error("[%s] ASYNC_FIFO DOUT HOLD FAIL: got=0x%0h exp=0x%0h at %0t",
                           CFG_NAME, af_dout, af_last_dout_d1, $time);
                    sb_err_cnt++;
                end
            end

            if (af_empty !== (int'(af_rd_occupancy) == 0)) begin
                $error("[%s] ASYNC_FIFO rd empty mismatch: empty=%b rd_occ=%0d",
                       CFG_NAME, af_empty, af_rd_occupancy);
                sb_err_cnt++;
            end
            if (af_almost_empty !== (int'(af_rd_occupancy) <= AE_THRESH)) begin
                $error("[%s] ASYNC_FIFO rd ae mismatch: ae=%b rd_occ=%0d",
                       CFG_NAME, af_almost_empty, af_rd_occupancy);
                sb_err_cnt++;
            end
            if (int'(af_rd_occupancy) > FIFO_DEPTH) begin
                $error("[%s] ASYNC_FIFO rd_occ=%0d > DEPTH=%0d",
                       CFG_NAME, af_rd_occupancy, FIFO_DEPTH);
                sb_err_cnt++;
            end
            if (PRESETn && wr_rst_n && (int'(af_rd_occupancy) > async_q.size())) begin
                $error("[%s] ASYNC_FIFO rd_occ=%0d > true_occ=%0d at %0t",
                       CFG_NAME, af_rd_occupancy, async_q.size(), $time);
                sb_err_cnt++;
            end

            af_r_acc = af_rd_en && !af_empty;
            if (af_rd_en && af_empty) begin
                cov_b13++;
            end
            if (af_r_acc) begin
                if (async_q.size() == 0) begin
                    $error("[%s] ASYNC_FIFO QUEUE UNDERFLOW at %0t", CFG_NAME, $time);
                    sb_err_cnt++;
                    af_exp_dout_d1 <= '0;
                end else begin
                    tmp_af_word     = async_q.pop_front();
                    af_exp_dout_d1 <= tmp_af_word;
                end
                af_rd_valid_d1 <= 1'b1;
                af_acc_rd_cnt++;
            end else begin
                af_rd_valid_d1 <= 1'b0;
            end

            af_prev_valid <= 1'b1;
        end
    end

    // -------------------------------------------------------------------------
    // Utility & APB4 BFM Tasks (Drive on negedge, sample on posedge)
    // -------------------------------------------------------------------------
    task automatic co_reset_all();
        @(negedge PCLK);
        PSEL            = 1'b0;
        PENABLE         = 1'b0;
        PADDR           = 8'h00;
        PWRITE          = 1'b0;
        PWDATA          = 32'h0;
        sf_wr_en        = 1'b0;
        sf_rd_en        = 1'b0;
        sf_din          = '0;
        af_wr_en        = 1'b0;
        af_din          = '0;
        af_rd_en        = 1'b0;
        error_count_in  = 32'h0;
        test_running_in = 1'b0;
        test_pass_in    = 1'b0;
        test_fail_in    = 1'b0;
        wr_clk_en       = 1'b1;
        rd_clk_en       = 1'b1;

        PRESETn         = 1'b0;
        wr_rst_n        = 1'b0;
        rd_rst_n        = 1'b0;
        sync_q.delete();
        async_q.delete();
        repeat (4) @(posedge PCLK);
        @(negedge PCLK);
        PRESETn  = 1'b1;
        wr_rst_n = 1'b1;
        rd_rst_n = 1'b1;
        @(posedge PCLK);
    endtask

    task automatic wait_cdc_settle();
        repeat (12) @(posedge PCLK);
        if (wr_clk_en && wr_rst_n) repeat (12) @(posedge wr_clk);
        if (rd_clk_en && rd_rst_n) repeat (10) @(posedge rd_clk);
        repeat (8) @(posedge PCLK);
    endtask

    // APB4 Read (supports IDLE gap or back-to-back hold_sel_next)
    task automatic apb_read(
        input  logic [7:0]  addr,
        output logic [31:0] rdata,
        output logic        slverr,
        input  bit          hold_sel_next = 1'b0
    );
        @(negedge PCLK);
        PSEL    = 1'b1;
        PENABLE = 1'b0;
        PADDR   = addr;
        PWRITE  = 1'b0;
        PWDATA  = 32'h0;

        @(posedge PCLK); // SETUP sample
        if (PSLVERR !== 1'b0) begin
            $error("[%s] APB SETUP ERROR: PSLVERR=%b != 0 on read addr=0x%02h", CFG_NAME, PSLVERR, addr);
            task_err_cnt++;
        end

        @(negedge PCLK);
        PENABLE = 1'b1;

        @(posedge PCLK); // ACCESS sample
        if (PREADY !== 1'b1) begin
            $error("[%s] APB ACCESS ERROR: PREADY=%b != 1 on read addr=0x%02h", CFG_NAME, PREADY, addr);
            task_err_cnt++;
        end
        rdata  = PRDATA;
        slverr = PSLVERR;
        apb_txn_cnt++;

        if (!hold_sel_next) begin
            @(negedge PCLK);
            PSEL    = 1'b0;
            PENABLE = 1'b0;
            PADDR   = 8'h00;
            cov_b01++;
        end else begin
            cov_b02++;
        end

        if (!slverr && addr[1:0] == 2'b00 && (addr >> 2) <= 8) begin
            reg_read_mask[addr >> 2] = 1'b1;
            if (&reg_read_mask) cov_b04++;
        end
    endtask

    // APB4 Write (supports IDLE gap or back-to-back hold_sel_next)
    task automatic apb_write(
        input  logic [7:0]  addr,
        input  logic [31:0] wdata,
        output logic        slverr,
        input  bit          hold_sel_next = 1'b0
    );
        logic [31:0] rdata_obs;
        @(negedge PCLK);
        PSEL    = 1'b1;
        PENABLE = 1'b0;
        PADDR   = addr;
        PWRITE  = 1'b1;
        PWDATA  = wdata;

        @(posedge PCLK); // SETUP sample
        if (PSLVERR !== 1'b0) begin
            $error("[%s] APB SETUP ERROR: PSLVERR=%b != 0 on write addr=0x%02h", CFG_NAME, PSLVERR, addr);
            task_err_cnt++;
        end

        @(negedge PCLK);
        PENABLE = 1'b1;

        @(posedge PCLK); // ACCESS sample
        if (PREADY !== 1'b1) begin
            $error("[%s] APB ACCESS ERROR: PREADY=%b != 1 on write addr=0x%02h", CFG_NAME, PREADY, addr);
            task_err_cnt++;
        end
        rdata_obs = PRDATA;
        slverr    = PSLVERR;
        apb_txn_cnt++;

        if (slverr && (rdata_obs !== 32'h0)) begin
            $error("[%s] APB WRITE ERROR: PRDATA=0x%08h != 0 when PSLVERR=1 (addr=0x%02h)",
                   CFG_NAME, rdata_obs, addr);
            task_err_cnt++;
        end

        if (!hold_sel_next) begin
            @(negedge PCLK);
            PSEL    = 1'b0;
            PENABLE = 1'b0;
            PWRITE  = 1'b0;
            PADDR   = 8'h00;
            PWDATA  = 32'h0;
            cov_b01++;
        end else begin
            cov_b02++;
        end
    endtask

    // Aborted SETUP (PSEL=1, PENABLE=0 -> PSEL=0)
    task automatic apb_aborted_setup(input logic [7:0] addr, input logic [31:0] wdata);
        @(negedge PCLK);
        PSEL    = 1'b1;
        PENABLE = 1'b0;
        PADDR   = addr;
        PWRITE  = 1'b1;
        PWDATA  = wdata;

        @(posedge PCLK);
        if (PSLVERR !== 1'b0) begin
            $error("[%s] ABORTED SETUP FAIL: PSLVERR=%b != 0", CFG_NAME, PSLVERR);
            task_err_cnt++;
        end

        @(negedge PCLK);
        PSEL    = 1'b0;
        PENABLE = 1'b0;
        PWRITE  = 1'b0;
        PADDR   = 8'h00;
        PWDATA  = 32'h0;
        @(posedge PCLK);
        apb_txn_cnt++;
        cov_b03++;
    endtask

    task automatic check_apb_read(
        input string       tag,
        input logic [7:0]  addr,
        input logic [31:0] exp_val,
        input logic        exp_err = 1'b0,
        input bit          hold_sel_next = 1'b0
    );
        logic [31:0] got_val;
        logic        got_err;
        apb_read(addr, got_val, got_err, hold_sel_next);
        if (got_err !== exp_err || got_val !== exp_val) begin
            $error("[%s] %s READ FAIL addr=0x%02h: got=(val=0x%08h err=%b) exp=(val=0x%08h err=%b)",
                   CFG_NAME, tag, addr, got_val, got_err, exp_val, exp_err);
            task_err_cnt++;
        end
    endtask

    // Sync FIFO drive helper (1 PCLK cycle)
    task automatic sync_step(input logic w_en, input logic r_en, input logic [FIFO_DATA_WIDTH-1:0] d);
        @(negedge PCLK);
        sf_wr_en = w_en;
        sf_rd_en = r_en;
        sf_din   = d;
        @(posedge PCLK);
        @(negedge PCLK);
        sf_wr_en = 1'b0;
        sf_rd_en = 1'b0;
    endtask

    // Async FIFO write burst helper (wr_clk domain)
    task automatic async_push_words(input int count);
        for (int i = 0; i < count; i++) begin
            @(negedge wr_clk);
            af_wr_en = 1'b1;
            af_din   = next_rand_word();
            @(posedge wr_clk);
        end
        @(negedge wr_clk);
        af_wr_en = 1'b0;
    endtask

    // Async FIFO read burst helper (rd_clk domain)
    task automatic async_pop_words(input int count);
        for (int i = 0; i < count; i++) begin
            @(negedge rd_clk);
            af_rd_en = 1'b1;
            @(posedge rd_clk);
        end
        @(negedge rd_clk);
        af_rd_en = 1'b0;
    endtask

    // -------------------------------------------------------------------------
    // Directed Test Cases: APB-TC01 .. APB-TC08
    // -------------------------------------------------------------------------
    task automatic run_tc01_reset_defaults();
        log_msg("APB-TC01: Reset Defaults & Co-Reset");
        co_reset_all();
        // Verify immediately after reset release (before CDC settle too, and all 9 regs)
        if (ctrl_reg !== 32'h0 || PREADY !== 1'b1 || PSLVERR !== 1'b0) begin
            $error("[%s] TC01 reset pin check failed: ctrl=0x%08h PREADY=%b PSLVERR=%b",
                   CFG_NAME, ctrl_reg, PREADY, PSLVERR);
            task_err_cnt++;
        end
        check_apb_read("TC01_SYNC_STATUS",    ADDR_SYNC_STATUS,    32'h0000_000A);
        check_apb_read("TC01_SYNC_COUNT",     ADDR_SYNC_COUNT,     32'h0000_0000);
        check_apb_read("TC01_ASYNC_STATUS",   ADDR_ASYNC_STATUS,   32'h0000_000A);
        check_apb_read("TC01_ASYNC_WR_COUNT", ADDR_ASYNC_WR_COUNT, 32'h0000_0000);
        check_apb_read("TC01_ASYNC_RD_COUNT", ADDR_ASYNC_RD_COUNT, 32'h0000_0000);
        check_apb_read("TC01_CONTROL",        ADDR_CONTROL,        32'h0000_0000);
        check_apb_read("TC01_ERROR_COUNT",    ADDR_ERROR_COUNT,    32'h0000_0000);
        check_apb_read("TC01_FIFO_INFO",      ADDR_FIFO_INFO,      EXP_FIFO_INFO);
        check_apb_read("TC01_DEMO_STATUS",    ADDR_DEMO_STATUS,    32'h0000_0000);
        cov_b00++;
    endtask

    task automatic run_tc02_apb_protocol();
        logic [31:0] rd_val;
        logic        err;
        log_msg("APB-TC02: APB4 SETUP/ACCESS Timing, Back-to-Back, Aborted SETUP");
        co_reset_all();

        // Back-to-back sequence (PSEL=1 held across consecutive SETUP->ACCESS transitions):
        //   1. Write CONTROL = 0x5
        //   2. Read  CONTROL == 0x5
        //   3. Illegal write to RO SYNC_STATUS -> PSLVERR=1
        //   4. Read  FIFO_INFO == EXP_FIFO_INFO (PSLVERR=0)
        //   5. Invalid address 0x24 -> PSLVERR=1, PRDATA=0
        //   6. Read  CONTROL == 0x5 (verify error did not corrupt)
        apb_write(ADDR_CONTROL, 32'h0000_0005, err, 1'b1);
        if (err !== 1'b0) begin $error("[%s] TC02 b2b write err", CFG_NAME); task_err_cnt++; end

        check_apb_read("TC02_B2B_CTRL1", ADDR_CONTROL, 32'h0000_0005, 1'b0, 1'b1);

        apb_write(ADDR_SYNC_STATUS, 32'hDEAD_BEEF, err, 1'b1);
        if (err !== 1'b1) begin $error("[%s] TC02 b2b RO write did not error", CFG_NAME); task_err_cnt++; end

        check_apb_read("TC02_B2B_INFO", ADDR_FIFO_INFO, EXP_FIFO_INFO, 1'b0, 1'b1);

        apb_read(8'h24, rd_val, err, 1'b1);
        if (err !== 1'b1 || rd_val !== 32'h0) begin
            $error("[%s] TC02 b2b invalid read fail: val=0x%08h err=%b", CFG_NAME, rd_val, err);
            task_err_cnt++;
        end

        check_apb_read("TC02_B2B_CTRL2", ADDR_CONTROL, 32'h0000_0005, 1'b0, 1'b0);

        // Aborted SETUP must not overwrite CONTROL (currently 0x5)
        apb_aborted_setup(ADDR_CONTROL, 32'h0000_0002);
        check_apb_read("TC02_AFTER_ABORT", ADDR_CONTROL, 32'h0000_0005);
        if (ctrl_reg !== 32'h0000_0005) begin
            $error("[%s] TC02 aborted setup mutated ctrl_reg=0x%08h", CFG_NAME, ctrl_reg);
            task_err_cnt++;
        end
    endtask

    task automatic run_tc03_live_sync_fifo();
        logic [31:0] st_val, cnt_val;
        logic        err;
        logic [3:0]  exp_st;
        log_msg("APB-TC03: Live sync_fifo Status & Occupancy Tracking");
        co_reset_all();

        // Fill 0 -> FIFO_DEPTH, checking APB at every level
        for (int lvl = 0; lvl <= FIFO_DEPTH; lvl++) begin
            exp_st = {(lvl <= AE_THRESH), (lvl >= AF_THRESH), (lvl == 0), (lvl == FIFO_DEPTH)};
            apb_read(ADDR_SYNC_STATUS, st_val, err);
            if (err || st_val !== {28'b0, exp_st}) begin
                $error("[%s] TC03 fill lvl=%0d SYNC_STATUS=0x%08h exp=0x%08h",
                       CFG_NAME, lvl, st_val, {28'b0, exp_st});
                task_err_cnt++;
            end
            apb_read(ADDR_SYNC_COUNT, cnt_val, err);
            if (err || cnt_val !== lvl) begin
                $error("[%s] TC03 fill lvl=%0d SYNC_COUNT=%0d exp=%0d",
                       CFG_NAME, lvl, cnt_val, lvl);
                task_err_cnt++;
            end
            if (st_val[0]) cov_b09++;
            if (st_val[1]) cov_b09++;
            if (st_val[2]) cov_b09++;
            if (st_val[3]) cov_b09++;
            if (lvl < FIFO_DEPTH) begin
                sync_step(1'b1, 1'b0, next_rand_word());
            end
        end

        // Overflow attempt at full
        sync_step(1'b1, 1'b0, next_rand_word());
        check_apb_read("TC03_OVERFLOW_CNT", ADDR_SYNC_COUNT, FIFO_DEPTH);

        // Simultaneous R/W at mid occupancy
        sync_step(1'b0, 1'b1, '0); // now FIFO_DEPTH - 1
        sync_step(1'b1, 1'b1, next_rand_word());
        check_apb_read("TC03_SIM_RW_CNT", ADDR_SYNC_COUNT, FIFO_DEPTH - 1);

        // Drain back to 0
        for (int lvl = FIFO_DEPTH - 1; lvl >= 0; lvl--) begin
            exp_st = {(lvl <= AE_THRESH), (lvl >= AF_THRESH), (lvl == 0), (lvl == FIFO_DEPTH)};
            check_apb_read("TC03_DRAIN_ST",  ADDR_SYNC_STATUS, {28'b0, exp_st});
            check_apb_read("TC03_DRAIN_CNT", ADDR_SYNC_COUNT,  lvl);
            if (lvl > 0) begin
                sync_step(1'b0, 1'b1, '0);
            end
        end

        // Underflow attempt at empty
        sync_step(1'b0, 1'b1, '0);
        check_apb_read("TC03_UNDERFLOW_ST",  ADDR_SYNC_STATUS, 32'h0000_000A);
        check_apb_read("TC03_UNDERFLOW_CNT", ADDR_SYNC_COUNT,  32'h0000_0000);
    endtask

    task automatic run_tc04_control_and_info();
        logic        err;
        logic [31:0] patterns [0:4];
        log_msg("APB-TC04: 0x14 CONTROL RW Mask & 0x1C FIFO_INFO");
        co_reset_all();

        check_apb_read("TC04_FIFO_INFO", ADDR_FIFO_INFO, EXP_FIFO_INFO);
        if (EXP_FIFO_INFO == 32'h0701_2020) cov_b19++;

        patterns[0] = 32'hFFFF_FFFF;
        patterns[1] = 32'hAAAA_AAA5;
        patterns[2] = 32'hFFFF_FFF7;
        patterns[3] = 32'h0000_0007;
        patterns[4] = 32'h0000_0000;

        for (int i = 0; i < 5; i++) begin
            apb_write(ADDR_CONTROL, patterns[i], err);
            if (err !== 1'b0) begin
                $error("[%s] TC04 CONTROL write err for 0x%08h", CFG_NAME, patterns[i]);
                task_err_cnt++;
            end
            if (ctrl_reg !== (patterns[i] & 32'h0000_0007)) begin
                $error("[%s] TC04 ctrl_reg=0x%08h != exp=0x%08h",
                       CFG_NAME, ctrl_reg, (patterns[i] & 32'h0000_0007));
                task_err_cnt++;
            end
            check_apb_read("TC04_CTRL_RD", ADDR_CONTROL, (patterns[i] & 32'h0000_0007));
        end
        cov_b05++;
    endtask

    task automatic run_tc05_invalid_and_ro_errors();
        logic [31:0] rd_val;
        logic        err;
        logic [7:0]  unaligned_addrs [0:4];
        logic [7:0]  unmapped_addrs  [0:4];
        logic [7:0]  ro_addrs        [0:7];

        log_msg("APB-TC05: Invalid/Unaligned PADDR & All 8 RO-Register Writes");
        co_reset_all();

        // Pre-load sentinel CONTROL=0x5 and push 2 words into sync_fifo
        apb_write(ADDR_CONTROL, 32'h0000_0005, err);
        sync_step(1'b1, 1'b0, next_rand_word());
        sync_step(1'b1, 1'b0, next_rand_word());

        unaligned_addrs[0] = 8'h01;
        unaligned_addrs[1] = 8'h02;
        unaligned_addrs[2] = 8'h03;
        unaligned_addrs[3] = 8'h15;
        unaligned_addrs[4] = 8'h1E;

        unmapped_addrs[0]  = 8'h24;
        unmapped_addrs[1]  = 8'h28;
        unmapped_addrs[2]  = 8'h40;
        unmapped_addrs[3]  = 8'h80;
        unmapped_addrs[4]  = 8'hFC;

        ro_addrs[0] = ADDR_SYNC_STATUS;
        ro_addrs[1] = ADDR_SYNC_COUNT;
        ro_addrs[2] = ADDR_ASYNC_STATUS;
        ro_addrs[3] = ADDR_ASYNC_WR_COUNT;
        ro_addrs[4] = ADDR_ASYNC_RD_COUNT;
        ro_addrs[5] = ADDR_ERROR_COUNT;
        ro_addrs[6] = ADDR_FIFO_INFO;
        ro_addrs[7] = ADDR_DEMO_STATUS;

        for (int i = 0; i < 5; i++) begin
            apb_read(unaligned_addrs[i], rd_val, err);
            if (err !== 1'b1 || rd_val !== 32'h0) begin
                $error("[%s] TC05 unaligned read 0x%02h fail: val=0x%08h err=%b",
                       CFG_NAME, unaligned_addrs[i], rd_val, err);
                task_err_cnt++;
            end
            apb_write(unaligned_addrs[i], 32'hDEAD_BEEF, err);
            if (err !== 1'b1) begin
                $error("[%s] TC05 unaligned write 0x%02h did not assert PSLVERR",
                       CFG_NAME, unaligned_addrs[i]);
                task_err_cnt++;
            end
            cov_b06++;
        end

        for (int i = 0; i < 5; i++) begin
            apb_read(unmapped_addrs[i], rd_val, err);
            if (err !== 1'b1 || rd_val !== 32'h0) begin
                $error("[%s] TC05 unmapped read 0x%02h fail: val=0x%08h err=%b",
                       CFG_NAME, unmapped_addrs[i], rd_val, err);
                task_err_cnt++;
            end
            apb_write(unmapped_addrs[i], 32'hDEAD_BEEF, err);
            if (err !== 1'b1) begin
                $error("[%s] TC05 unmapped write 0x%02h did not assert PSLVERR",
                       CFG_NAME, unmapped_addrs[i]);
                task_err_cnt++;
            end
            cov_b07++;
        end

        for (int i = 0; i < 8; i++) begin
            apb_write(ro_addrs[i], 32'hDEAD_BEEF, err);
            if (err !== 1'b1) begin
                $error("[%s] TC05 RO write 0x%02h did not assert PSLVERR", CFG_NAME, ro_addrs[i]);
                task_err_cnt++;
            end
            ro_write_err_mask[i] = 1'b1;
        end
        if (&ro_write_err_mask) cov_b08++;

        // Confirm sentinel CONTROL and live sync_fifo occupancy untouched
        check_apb_read("TC05_SENTINEL_CTRL", ADDR_CONTROL,    32'h0000_0005);
        check_apb_read("TC05_SYNC_CNT",      ADDR_SYNC_COUNT, 32'h0000_0002);
        sync_step(1'b0, 1'b1, '0);
        sync_step(1'b0, 1'b1, '0);
    endtask

    task automatic run_tc06_async_cdc_monotonicity();
        logic [31:0] st_val, wr_cnt, rd_cnt;
        logic        err;
        int          prev_wr, prev_rd;
        logic        fill_done, drain_done;

        log_msg("APB-TC06: Live async_fifo CDC Snapshot Coherency & Monotonicity");
        co_reset_all();
        wait_cdc_settle();

        // Phase A1: Paced fill 0 -> FIFO_DEPTH/2 while polling APB 0x08 & 0x0C
        prev_wr   = 0;
        fill_done = 1'b0;
        fork
            begin
                for (int i = 0; i < (FIFO_DEPTH / 2); i++) begin
                    async_push_words(1);
                    repeat (3) @(posedge wr_clk);
                end
                fill_done = 1'b1;
            end
            begin
                while (!fill_done) begin
                    apb_read(ADDR_ASYNC_WR_COUNT, wr_cnt, err);
                    apb_read(ADDR_ASYNC_STATUS,   st_val, err);
                    if (int'(wr_cnt) < prev_wr || int'(wr_cnt) > (FIFO_DEPTH / 2)) begin
                        $error("[%s] TC06-A1 non-monotonic wr_cnt=%0d prev=%0d", CFG_NAME, wr_cnt, prev_wr);
                        task_err_cnt++;
                    end
                    prev_wr = int'(wr_cnt);
                    cov_b11++;
                end
            end
        join

        wait_cdc_settle();
        check_apb_read("TC06_MID_STATUS", ADDR_ASYNC_STATUS,   32'h0000_0000);
        check_apb_read("TC06_MID_WR_CNT", ADDR_ASYNC_WR_COUNT, FIFO_DEPTH / 2);
        check_apb_read("TC06_MID_RD_CNT", ADDR_ASYNC_RD_COUNT, FIFO_DEPTH / 2);

        // Phase A2: Burst fill FIFO_DEPTH/2 -> FIFO_DEPTH while polling APB
        fill_done = 1'b0;
        fork
            begin
                async_push_words(FIFO_DEPTH - (FIFO_DEPTH / 2));
                fill_done = 1'b1;
            end
            begin
                while (!fill_done) begin
                    apb_read(ADDR_ASYNC_WR_COUNT, wr_cnt, err);
                    apb_read(ADDR_ASYNC_STATUS,   st_val, err);
                    if (int'(wr_cnt) < prev_wr || int'(wr_cnt) > FIFO_DEPTH) begin
                        $error("[%s] TC06-A2 non-monotonic wr_cnt=%0d prev=%0d", CFG_NAME, wr_cnt, prev_wr);
                        task_err_cnt++;
                    end
                    prev_wr = int'(wr_cnt);
                    cov_b11++;
                end
            end
        join

        // Overflow probe while full
        async_push_words(2);

        wait_cdc_settle();
        check_apb_read("TC06_FULL_STATUS", ADDR_ASYNC_STATUS,   32'h0000_0005); // full=1, af=1
        check_apb_read("TC06_FULL_WR_CNT", ADDR_ASYNC_WR_COUNT, FIFO_DEPTH);
        check_apb_read("TC06_FULL_RD_CNT", ADDR_ASYNC_RD_COUNT, FIFO_DEPTH);
        if (EXP_FIFO_INFO == 32'h0701_2020) cov_b19++;

        // Phase B: Drain FIFO_DEPTH -> 0 while polling APB 0x08, 0x0C & 0x10 concurrently
        prev_rd    = FIFO_DEPTH;
        prev_wr    = FIFO_DEPTH;
        drain_done = 1'b0;
        fork
            begin
                async_pop_words(FIFO_DEPTH);
                drain_done = 1'b1;
            end
            begin
                while (!drain_done) begin
                    apb_read(ADDR_ASYNC_RD_COUNT, rd_cnt, err);
                    apb_read(ADDR_ASYNC_WR_COUNT, wr_cnt, err);
                    apb_read(ADDR_ASYNC_STATUS,   st_val, err);
                    if (int'(rd_cnt) > prev_rd || int'(wr_cnt) > prev_wr) begin
                        $error("[%s] TC06 drain monotonicity fail: rd=%0d (prev=%0d) wr=%0d (prev=%0d)",
                               CFG_NAME, rd_cnt, prev_rd, wr_cnt, prev_wr);
                        task_err_cnt++;
                    end
                    prev_rd = int'(rd_cnt);
                    prev_wr = int'(wr_cnt);
                    cov_b12++;
                end
            end
        join

        // Underflow probe while empty
        async_pop_words(2);

        wait_cdc_settle();
        check_apb_read("TC06_EMPTY_STATUS", ADDR_ASYNC_STATUS,   32'h0000_000A);
        check_apb_read("TC06_EMPTY_WR_CNT", ADDR_ASYNC_WR_COUNT, 32'h0000_0000);
        check_apb_read("TC06_EMPTY_RD_CNT", ADDR_ASYNC_RD_COUNT, 32'h0000_0000);
    endtask

    task automatic run_tc07_stopped_and_reset_clocks();
        log_msg("APB-TC07: Stopped/In-Reset Async Clocks & Cycle-1 ASYNC_STATUS=0xA Preservation");

        // (a) rd_clk stopped immediately out of co-reset
        @(negedge PCLK);
        PSEL = 1'b0; PENABLE = 1'b0; PWRITE = 1'b0;
        sf_wr_en = 1'b0; sf_rd_en = 1'b0;
        af_wr_en = 1'b0; af_rd_en = 1'b0;
        wr_clk_en = 1'b1;
        rd_clk_en = 1'b0;
        PRESETn = 1'b0; wr_rst_n = 1'b0; rd_rst_n = 1'b0;
        sync_q.delete(); async_q.delete();
        repeat (4) @(posedge PCLK);
        @(negedge PCLK);
        PRESETn = 1'b1; wr_rst_n = 1'b1; rd_rst_n = 1'b1;

        // Read immediately on Cycle 1 and repeatedly for 20 PCLK cycles while rd_clk is stopped
        for (int k = 0; k < 8; k++) begin
            check_apb_read("TC07a_RD_STOP_ST",  ADDR_ASYNC_STATUS,   32'h0000_000A);
            check_apb_read("TC07a_RD_STOP_CNT", ADDR_ASYNC_RD_COUNT, 32'h0000_0000);
            check_apb_read("TC07a_RD_STOP_ERR", ADDR_ERROR_COUNT,    32'h0000_0000);
            check_apb_read("TC07a_RD_STOP_DM",  ADDR_DEMO_STATUS,    32'h0000_0000);
        end
        cov_b14++;

        // Push 4 words via wr_clk while rd_clk remains stopped
        async_push_words(4);
        repeat (16) @(posedge PCLK);
        check_apb_read("TC07a_WR_CNT_4", ADDR_ASYNC_WR_COUNT, 32'd4);
        check_apb_read("TC07a_RD_CNT_0", ADDR_ASYNC_RD_COUNT, 32'd0);

        // Resume rd_clk and verify convergence
        rd_clk_en = 1'b1;
        wait_cdc_settle();
        check_apb_read("TC07a_RESUMED_RD", ADDR_ASYNC_RD_COUNT, 32'd4);
        async_pop_words(4);
        wait_cdc_settle();

        // (b) rd_rst_n held at 0 while rd_clk toggles
        @(negedge PCLK);
        PRESETn = 1'b0; wr_rst_n = 1'b0; rd_rst_n = 1'b0;
        sync_q.delete(); async_q.delete();
        repeat (4) @(posedge PCLK);
        @(negedge PCLK);
        PRESETn = 1'b1; wr_rst_n = 1'b1; // keep rd_rst_n = 0
        repeat (10) @(posedge rd_clk);
        check_apb_read("TC07b_RD_RST_ST",  ADDR_ASYNC_STATUS,   32'h0000_000A);
        check_apb_read("TC07b_RD_RST_CNT", ADDR_ASYNC_RD_COUNT, 32'h0000_0000);
        cov_b15++;

        // (c) wr_clk stopped from reset (no hang, PREADY=1, ASYNC_STATUS=0xA, ASYNC_WR_COUNT=0)
        @(negedge PCLK);
        wr_clk_en = 1'b0; rd_clk_en = 1'b1;
        PRESETn = 1'b0; wr_rst_n = 1'b0; rd_rst_n = 1'b0;
        sync_q.delete(); async_q.delete();
        repeat (4) @(posedge PCLK);
        @(negedge PCLK);
        PRESETn = 1'b1; wr_rst_n = 1'b1; rd_rst_n = 1'b1;
        repeat (10) @(posedge PCLK);
        check_apb_read("TC07c_WR_STOP_ST",  ADDR_ASYNC_STATUS,   32'h0000_000A);
        check_apb_read("TC07c_WR_STOP_CNT", ADDR_ASYNC_WR_COUNT, 32'h0000_0000);
        wr_clk_en = 1'b1;
        wait_cdc_settle();
        async_push_words(3);
        wait_cdc_settle();
        check_apb_read("TC07c_WR_RESUMED",  ADDR_ASYNC_WR_COUNT, 32'd3);
        async_pop_words(3);
        wait_cdc_settle();
        cov_b16++;
    endtask

    task automatic run_tc08_checker_cdc();
        log_msg("APB-TC08: 32-bit ERROR_COUNT & DEMO_STATUS CDC");
        co_reset_all();

        @(negedge rd_clk);
        error_count_in  = 32'hA55A_1234;
        test_running_in = 1'b1;
        test_pass_in    = 1'b0;
        test_fail_in    = 1'b0;
        wait_cdc_settle();
        check_apb_read("TC08_ERR_A55A", ADDR_ERROR_COUNT, 32'hA55A_1234);
        check_apb_read("TC08_DM_RUN",   ADDR_DEMO_STATUS, 32'h0000_0001);

        @(negedge rd_clk);
        error_count_in  = 32'h0000_0000;
        test_running_in = 1'b0;
        test_pass_in    = 1'b1;
        test_fail_in    = 1'b0;
        wait_cdc_settle();
        check_apb_read("TC08_ERR_ZERO", ADDR_ERROR_COUNT, 32'h0000_0000);
        check_apb_read("TC08_DM_PASS",  ADDR_DEMO_STATUS, 32'h0000_0002);

        @(negedge rd_clk);
        error_count_in  = 32'h0000_0007;
        test_running_in = 1'b0;
        test_pass_in    = 1'b0;
        test_fail_in    = 1'b1;
        wait_cdc_settle();
        check_apb_read("TC08_ERR_7",    ADDR_ERROR_COUNT, 32'h0000_0007);
        check_apb_read("TC08_DM_FAIL",  ADDR_DEMO_STATUS, 32'h0000_0004);
        cov_b17++;
    endtask

    // -------------------------------------------------------------------------
    // Concurrent Randomized Sync + Async + APB4 Stress Test
    // -------------------------------------------------------------------------
    task automatic run_concurrent_random_stress();
        int sf_start_txns, af_start_txns, apb_start_txns;
        int regime;
        int w_prob, r_prob;
        bit sf_done_flag, af_wr_done_flag, af_rd_done_flag, apb_done_flag;

        log_msg($sformatf("RANDOM STRESS: target sync>=%0d, async>=%0d, apb>=%0d",
                          SYNC_RAND_TARGET, ASYNC_RAND_TARGET, APB_RAND_TARGET));
        co_reset_all();
        wait_cdc_settle();

        sf_start_txns   = sf_acc_wr_cnt + sf_acc_rd_cnt;
        af_start_txns   = af_acc_wr_cnt + af_acc_rd_cnt;
        apb_start_txns  = apb_txn_cnt;
        sf_done_flag    = 1'b0;
        af_wr_done_flag = 1'b0;
        af_rd_done_flag = 1'b0;
        apb_done_flag   = 1'b0;
        rand_traffic_enable = 1'b1;
        seed_t1 = prng_seed ^ 32'h1111_1111;
        seed_t2 = prng_seed ^ 32'h2222_2222;
        seed_t3 = prng_seed ^ 32'h3333_3333;
        seed_t4 = prng_seed ^ 32'h4444_4444;

        fork
            // Thread 1: Sync FIFO random stimulus on PCLK
            begin
                int cyc = 0;
                bit t1_done = 1'b0;
                logic [63:0] w64_sf;
                while (!t1_done) begin
                    regime = (cyc / 400) % 3;
                    w_prob = (regime == 0) ? 80 : ((regime == 1) ? 50 : 25);
                    r_prob = (regime == 0) ? 25 : ((regime == 1) ? 50 : 80);
                    @(negedge PCLK);
                    sf_wr_en = (($urandom(seed_t1) % 100) < w_prob);
                    sf_rd_en = (($urandom(seed_t1) % 100) < r_prob);
                    w64_sf   = {$urandom(seed_t1), $urandom(seed_t1)};
                    sf_din   = w64_sf[FIFO_DATA_WIDTH-1:0];
                    @(posedge PCLK);
                    cyc++;
                    if ((sf_acc_wr_cnt + sf_acc_rd_cnt - sf_start_txns) >= SYNC_RAND_TARGET &&
                        af_wr_done_flag && af_rd_done_flag && apb_done_flag) begin
                        t1_done = 1'b1;
                    end
                end
                @(negedge PCLK);
                sf_wr_en = 1'b0;
                sf_rd_en = 1'b0;
                sf_done_flag = 1'b1;
            end

            // Thread 2: Async FIFO random writer on wr_clk
            begin
                int cyc = 0;
                logic [63:0] w64_af;
                while ((af_acc_wr_cnt - (af_start_txns / 2)) < (ASYNC_RAND_TARGET / 2)) begin
                    regime = (cyc / 500) % 3;
                    w_prob = (regime == 0) ? 85 : ((regime == 1) ? 55 : 25);
                    @(negedge wr_clk);
                    af_wr_en = (($urandom(seed_t2) % 100) < w_prob);
                    w64_af   = {$urandom(seed_t2), $urandom(seed_t2)};
                    af_din   = w64_af[FIFO_DATA_WIDTH-1:0];
                    @(posedge wr_clk);
                    cyc++;
                end
                @(negedge wr_clk);
                af_wr_en = 1'b0;
                af_wr_done_flag = 1'b1;
            end

            // Thread 3: Async FIFO random reader on rd_clk
            begin
                int cyc = 0;
                while (!af_wr_done_flag || (async_q.size() > 0) ||
                       ((af_acc_wr_cnt + af_acc_rd_cnt - af_start_txns) < ASYNC_RAND_TARGET)) begin
                    regime = (cyc / 300) % 3;
                    r_prob = (regime == 0) ? 30 : ((regime == 1) ? 60 : 90);
                    if (af_wr_done_flag) r_prob = 100;
                    @(negedge rd_clk);
                    af_rd_en = (($urandom(seed_t3) % 100) < r_prob);
                    @(posedge rd_clk);
                    cyc++;
                end
                @(negedge rd_clk);
                af_rd_en = 1'b0;
                af_rd_done_flag = 1'b1;
            end

            // Thread 4: Concurrent APB4 BFM traffic on PCLK
            begin
                int op;
                bit t4_done = 1'b0;
                logic [31:0] rdat;
                logic        serr;
                logic [7:0]  valid_addrs [0:8];
                valid_addrs[0] = ADDR_SYNC_STATUS;
                valid_addrs[1] = ADDR_SYNC_COUNT;
                valid_addrs[2] = ADDR_ASYNC_STATUS;
                valid_addrs[3] = ADDR_ASYNC_WR_COUNT;
                valid_addrs[4] = ADDR_ASYNC_RD_COUNT;
                valid_addrs[5] = ADDR_CONTROL;
                valid_addrs[6] = ADDR_ERROR_COUNT;
                valid_addrs[7] = ADDR_FIFO_INFO;
                valid_addrs[8] = ADDR_DEMO_STATUS;

                while (!t4_done) begin
                    op = $urandom(seed_t4) % 100;
                    if (op < 75) begin
                        int idx;
                        bit b2b;
                        idx = $urandom(seed_t4) % 9;
                        b2b = (($urandom(seed_t4) % 3) == 0);
                        apb_read(valid_addrs[idx], rdat, serr, b2b);
                        if (serr !== 1'b0) begin
                            $error("[%s] RAND APB read 0x%02h unexpected PSLVERR", CFG_NAME, valid_addrs[idx]);
                            task_err_cnt++;
                        end
                        if (valid_addrs[idx] == ADDR_FIFO_INFO && rdat !== EXP_FIFO_INFO) begin
                            $error("[%s] RAND FIFO_INFO mismatch: 0x%08h != 0x%08h",
                                   CFG_NAME, rdat, EXP_FIFO_INFO);
                            task_err_cnt++;
                        end
                    end else if (op < 85) begin
                        logic [31:0] wd;
                        wd = $urandom(seed_t4);
                        apb_write(ADDR_CONTROL, wd, serr, 1'b0);
                        if (serr !== 1'b0 || ctrl_reg !== (wd & 32'h7)) begin
                            $error("[%s] RAND APB CONTROL write fail: wd=0x%08h ctrl=0x%08h err=%b",
                                   CFG_NAME, wd, ctrl_reg, serr);
                            task_err_cnt++;
                        end
                    end else if (op < 93) begin
                        int ro_idx;
                        ro_idx = $urandom(seed_t4) % 9;
                        if (ro_idx == 5) ro_idx = 0; // avoid CONTROL
                        apb_write(valid_addrs[ro_idx], 32'hCAFE_BABE, serr, 1'b0);
                        if (serr !== 1'b1) begin
                            $error("[%s] RAND RO write 0x%02h missed PSLVERR", CFG_NAME, valid_addrs[ro_idx]);
                            task_err_cnt++;
                        end
                    end else begin
                        logic [7:0] bad_addr;
                        bad_addr = (op < 97) ? 8'h3C : 8'h09;
                        apb_read(bad_addr, rdat, serr, 1'b0);
                        if (serr !== 1'b1 || rdat !== 32'h0) begin
                            $error("[%s] RAND bad addr 0x%02h fail: rdat=0x%08h err=%b",
                                   CFG_NAME, bad_addr, rdat, serr);
                            task_err_cnt++;
                        end
                    end
                    if ((apb_txn_cnt - apb_start_txns) >= APB_RAND_TARGET &&
                        af_wr_done_flag && af_rd_done_flag) begin
                        t4_done = 1'b1;
                    end
                end
                apb_done_flag = 1'b1;
            end
        join

        rand_traffic_enable = 1'b0;

        // Drain Sync FIFO completely and verify steady state across both FIFOs
        while (!sf_empty) begin
            sync_step(1'b0, 1'b1, '0);
        end
        while (!af_empty) begin
            async_pop_words(1);
        end
        wait_cdc_settle();

        check_apb_read("RAND_FINAL_SYNC_ST",  ADDR_SYNC_STATUS,    32'h0000_000A);
        check_apb_read("RAND_FINAL_SYNC_CNT", ADDR_SYNC_COUNT,     32'h0000_0000);
        check_apb_read("RAND_FINAL_ASYNC_ST", ADDR_ASYNC_STATUS,   32'h0000_000A);
        check_apb_read("RAND_FINAL_WR_CNT",   ADDR_ASYNC_WR_COUNT, 32'h0000_0000);
        check_apb_read("RAND_FINAL_RD_CNT",   ADDR_ASYNC_RD_COUNT, 32'h0000_0000);

        if (sync_q.size() != 0 || async_q.size() != 0) begin
            $error("[%s] RAND queues non-empty after drain: sync=%0d async=%0d",
                   CFG_NAME, sync_q.size(), async_q.size());
            task_err_cnt++;
        end

        cov_b18++;
        log_msg($sformatf("RANDOM STRESS DONE: sync_txns=%0d async_txns=%0d apb_txns=%0d err=%0d",
                          sf_acc_wr_cnt + sf_acc_rd_cnt - sf_start_txns,
                          af_acc_wr_cnt + af_acc_rd_cnt - af_start_txns,
                          apb_txn_cnt - apb_start_txns, err_count));
    endtask

    // -------------------------------------------------------------------------
    // Runner Sequencer
    // -------------------------------------------------------------------------
    initial begin
        runner_active       = 1'b0;
        done                = 1'b0;
        sb_err_cnt          = 0;
        task_err_cnt        = 0;
        sf_acc_wr_cnt       = 0;
        sf_acc_rd_cnt       = 0;
        af_acc_wr_cnt       = 0;
        af_acc_rd_cnt       = 0;
        apb_txn_cnt         = 0;
        reg_read_mask       = 9'b0;
        ro_write_err_mask   = 8'b0;
        rand_traffic_enable = 1'b0;
        cov_b00 = 0; cov_b01 = 0; cov_b02 = 0; cov_b03 = 0; cov_b04 = 0;
        cov_b05 = 0; cov_b06 = 0; cov_b07 = 0; cov_b08 = 0; cov_b09 = 0;
        cov_b10 = 0; cov_b11 = 0; cov_b12 = 0; cov_b13 = 0; cov_b14 = 0;
        cov_b15 = 0; cov_b16 = 0; cov_b17 = 0; cov_b18 = 0; cov_b19 = 0;

        PRESETn         = 1'b0;
        wr_rst_n        = 1'b0;
        rd_rst_n        = 1'b0;
        wr_clk_en       = 1'b1;
        rd_clk_en       = 1'b1;
        PSEL            = 1'b0;
        PENABLE         = 1'b0;
        PADDR           = 8'h00;
        PWRITE          = 1'b0;
        PWDATA          = 32'h0;
        sf_wr_en        = 1'b0;
        sf_rd_en        = 1'b0;
        sf_din          = '0;
        af_wr_en        = 1'b0;
        af_din          = '0;
        af_rd_en        = 1'b0;
        error_count_in  = 32'h0;
        test_running_in = 1'b0;
        test_pass_in    = 1'b0;
        test_fail_in    = 1'b0;

        @(posedge start);
        prng_seed     = seed_in;
        runner_active = 1'b1;
        #1;

        log_msg($sformatf("START: DATA_WIDTH=%0d, FIFO_DEPTH=%0d, AF=%0d, AE=%0d, FIFO_INFO=0x%08h",
                          FIFO_DATA_WIDTH, FIFO_DEPTH, AF_THRESH, AE_THRESH, EXP_FIFO_INFO));

        run_tc01_reset_defaults();
        run_tc02_apb_protocol();
        run_tc03_live_sync_fifo();
        run_tc04_control_and_info();
        run_tc05_invalid_and_ro_errors();
        run_tc06_async_cdc_monotonicity();
        if (RUN_CLK_STOP_TC) begin
            run_tc07_stopped_and_reset_clocks();
            run_tc08_checker_cdc();
        end
        run_concurrent_random_stress();

        log_msg($sformatf("COMPLETE: total_fifo=%0d total_apb=%0d errors=%0d",
                          total_fifo_txns, total_apb_txns, err_count));
        runner_active = 1'b0;
        done          = 1'b1;
    end

    // Optional concurrent SVA properties for Questa vlog -sv +define+SVA
`ifdef SVA
    property p_apb_pready_always_high;
        @(posedge PCLK) disable iff (!PRESETn || !runner_active) (PREADY == 1'b1);
    endproperty
    assert property (p_apb_pready_always_high);

    property p_apb_pslverr_zero_idle_setup;
        @(posedge PCLK) disable iff (!PRESETn || !runner_active)
            (!PSEL || !PENABLE) |-> (PSLVERR == 1'b0);
    endproperty
    assert property (p_apb_pslverr_zero_idle_setup);

    property p_apb_ctrl_upper_masked;
        @(posedge PCLK) disable iff (!PRESETn || !runner_active)
            (ctrl_reg[31:3] == 29'b0);
    endproperty
    assert property (p_apb_ctrl_upper_masked);

    property p_sync_full_af_coherent;
        @(posedge PCLK) disable iff (!PRESETn || !runner_active)
            (sf_full |-> sf_almost_full);
    endproperty
    assert property (p_sync_full_af_coherent);

    property p_sync_empty_ae_coherent;
        @(posedge PCLK) disable iff (!PRESETn || !runner_active)
            (sf_empty |-> sf_almost_empty);
    endproperty
    assert property (p_sync_empty_ae_coherent);

    property p_async_wr_flags_coherent;
        @(posedge wr_clk) disable iff (!wr_rst_n || !runner_active)
            (af_full |-> af_almost_full);
    endproperty
    assert property (p_async_wr_flags_coherent);

    property p_async_rd_flags_coherent;
        @(posedge rd_clk) disable iff (!rd_rst_n || !runner_active)
            (af_empty |-> af_almost_empty);
    endproperty
    assert property (p_async_rd_flags_coherent);
`endif

endmodule


module tb_apb_fifo_slave;

    int           log_fd;
    int           base_seed;
    logic         start_cfg0, start_cfg1;
    logic         done_cfg0,  done_cfg1;
    int           err_cfg0,   err_cfg1;
    int           fifo_cfg0,  fifo_cfg1;
    int           apb_cfg0,   apb_cfg1;
    logic [639:0] cov_cfg0,   cov_cfg1;

    apb_fifo_tb_runner #(
        .FIFO_DATA_WIDTH   (8),
        .FIFO_DEPTH        (16),
        .AF_THRESH         (14),
        .AE_THRESH         (2),
        .SYNC_RAND_TARGET  (6000),
        .ASYNC_RAND_TARGET (6000),
        .APB_RAND_TARGET   (2200),
        .RUN_CLK_STOP_TC   (1'b1),
        .CFG_NAME          ("CFG0_DEFAULT_8x16")
    ) u_cfg0 (
        .start           (start_cfg0),
        .log_fd          (log_fd),
        .seed_in         (base_seed),
        .done            (done_cfg0),
        .err_count       (err_cfg0),
        .total_fifo_txns (fifo_cfg0),
        .total_apb_txns  (apb_cfg0),
        .cov_packed      (cov_cfg0)
    );

    apb_fifo_tb_runner #(
        .FIFO_DATA_WIDTH   (32),
        .FIFO_DEPTH        (32),
        .AF_THRESH         (28),
        .AE_THRESH         (4),
        .SYNC_RAND_TARGET  (2000),
        .ASYNC_RAND_TARGET (2000),
        .APB_RAND_TARGET   (600),
        .RUN_CLK_STOP_TC   (1'b0),
        .CFG_NAME          ("CFG1_PARAM_32x32")
    ) u_cfg1 (
        .start           (start_cfg1),
        .log_fd          (log_fd),
        .seed_in         (base_seed + 32'h0001_0001),
        .done            (done_cfg1),
        .err_count       (err_cfg1),
        .total_fifo_txns (fifo_cfg1),
        .total_apb_txns  (apb_cfg1),
        .cov_packed      (cov_cfg1)
    );

    task automatic write_both(input string s);
        $display("%s", s);
        if (log_fd != 0) $fdisplay(log_fd, "%s", s);
    endtask

    function automatic string bin_name(input int idx);
        case (idx)
            0:  return "Reset defaults & co-reset (0x00/0x08=0xA, 0x1C)";
            1:  return "APB4 IDLE-gap reads and writes";
            2:  return "APB4 back-to-back transfers (PSEL held)";
            3:  return "APB4 aborted SETUP (no write, PSLVERR=0)";
            4:  return "All 9 registers read (0x00..0x20)";
            5:  return "0x14 CONTROL RW & [31:3] zero masking";
            6:  return "Unaligned PADDR[1:0]!=0 PSLVERR & PRDATA=0";
            7:  return "Unmapped PADDR PSLVERR & PRDATA=0";
            8:  return "Illegal PWRITE=1 to all 8 RO registers";
            9:  return "Live sync_fifo flags & count via APB";
            10: return "sync_fifo overflow/underflow/simultaneous R/W";
            11: return "Live async_fifo CDC fill monotonicity";
            12: return "Live async_fifo CDC drain & RD<=WR";
            13: return "async_fifo overflow/underflow/wrap-around";
            14: return "Cycle-1 ASYNC_STATUS=0xA with rd_clk stopped";
            15: return "rd_rst_n=0 held while rd_clk toggles";
            16: return "wr_clk stopped / wr_rst_n=0 no-hang recovery";
            17: return "0x18 ERROR_COUNT & 0x20 DEMO_STATUS CDC";
            18: return "Concurrent randomized Sync+Async+APB stress";
            19: return "Parameterized 32x32 FIFO_INFO=0x07012020 & depth";
            default: return "Unknown";
        endcase
    endfunction

    initial begin
        int total_err;
        int total_fifo;
        int total_apb;
        int bins_hit;

        base_seed = 32'h2026_1125;
        if ($value$plusargs("SEED=%d", base_seed)) begin
            // Seed overridden via +SEED=<int>
        end

        log_fd = $fopen("testbench/logs/tb_apb_fifo_slave.log", "w");
        if (log_fd == 0) begin
            $display("FATAL: Unable to open testbench/logs/tb_apb_fifo_slave.log");
            $fatal(1, "LOG OPEN FAILED");
        end

        $dumpfile("testbench/waves/tb_apb_fifo_slave.vcd");
        $dumpvars(0);

        start_cfg0 = 1'b0;
        start_cfg1 = 1'b0;

        write_both("====================================================================");
        write_both($sformatf(" tb_apb_fifo_slave START (SEED=0x%08h)", base_seed));
        write_both("====================================================================");

        #10;
        start_cfg0 = 1'b1;
        @(posedge done_cfg0);

        #20;
        start_cfg1 = 1'b1;
        @(posedge done_cfg1);

        total_err  = err_cfg0 + err_cfg1;
        total_fifo = fifo_cfg0 + fifo_cfg1;
        total_apb  = apb_cfg0 + apb_cfg1;
        bins_hit   = 0;

        write_both("====================================================================");
        write_both(" COVERAGE SUMMARY (20 BINS)");
        for (int i = 0; i < 20; i++) begin
            int c0, c1, tot;
            c0  = int'(cov_cfg0[i*32 +: 32]);
            c1  = int'(cov_cfg1[i*32 +: 32]);
            tot = c0 + c1;
            if (tot > 0) bins_hit++;
            write_both($sformatf("   [%02d] %-48s : %6d (cfg0=%5d, cfg1=%5d)",
                                 i, bin_name(i), tot, c0, c1));
        end
        write_both("--------------------------------------------------------------------");
        write_both($sformatf("   Coverage Bins Hit     : %0d / 20 (%0.1f%%)",
                             bins_hit, (bins_hit * 100.0) / 20.0));
        write_both($sformatf("   Total FIFO Txns       : %0d (cfg0=%0d, cfg1=%0d)",
                             total_fifo, fifo_cfg0, fifo_cfg1));
        write_both($sformatf("   Total APB4 Txns       : %0d (cfg0=%0d, cfg1=%0d)",
                             total_apb, apb_cfg0, apb_cfg1));
        write_both($sformatf("   Total Errors          : %0d (cfg0=%0d, cfg1=%0d)",
                             total_err, err_cfg0, err_cfg1));
        write_both("====================================================================");

        if (total_err == 0 && bins_hit == 20 && total_fifo >= 10000 && total_apb >= 2000) begin
            write_both("TEST PASSED");
            $fclose(log_fd);
            $finish;
        end else begin
            write_both("TEST FAILED");
            $fclose(log_fd);
            $fatal(1, "TEST FAILED: errors=%0d bins=%0d/20 fifo=%0d apb=%0d",
                   total_err, bins_hit, total_fifo, total_apb);
        end
    end

    // Global 50 ms watchdog
    initial begin
        #50_000_000;
        write_both($sformatf("TEST FAILED (WATCHDOG TIMEOUT at %0t)", $time));
        if (log_fd != 0) $fclose(log_fd);
        $fatal(1, "WATCHDOG TIMEOUT");
    end

endmodule
