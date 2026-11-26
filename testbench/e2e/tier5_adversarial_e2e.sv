`timescale 1ns/1ps

// ============================================================================
// Tier 5: White-Box-Informed Adversarial Hardening Suite (14 Tests: T5_ADV_01..14)
// Strictly Opaque-Box (0 hierarchical DUT probes). Icarus Verilog 12.0 compatible.
// ============================================================================

module tier5_adversarial_e2e;
`include "e2e_common.svh"
  int g_pass_cnt = 0;
  int g_fail_cnt = 0;
  int g_seed     = 20261125;

  // Global watchdog (50 ms sim time)
  initial begin
    #50_000_000;
    $display("TEST FAILED: [TIER5] Global simulation watchdog timeout");
    $fatal(1, "Tier 5 global timeout");
  end

  // Shared 100 MHz clock for synchronous / helper blocks
  logic clk_100 = 1'b0;
  always #5.0 clk_100 = ~clk_100;

  // ==========================================================================
  // T5_ADV_01 Instances: sync_fifo(5,3,3,0) and sync_fifo(24,255,250,5)
  // ==========================================================================
  logic        s3_rst_n = 1'b0, s3_wr_en = 1'b0, s3_rd_en = 1'b0;
  logic [4:0]  s3_din = 5'h0, s3_dout;
  logic        s3_full, s3_empty, s3_af, s3_ae;
  logic [2:0]  s3_occ;

  sync_fifo #(
    .DATA_WIDTH(5), .FIFO_DEPTH(3), .ALMOST_FULL_THRESHOLD(3), .ALMOST_EMPTY_THRESHOLD(0)
  ) u_t1_sf3 (
    .clk(clk_100), .rst_n(s3_rst_n), .wr_en(s3_wr_en), .rd_en(s3_rd_en), .din(s3_din),
    .dout(s3_dout), .full(s3_full), .empty(s3_empty), .almost_full(s3_af), .almost_empty(s3_ae), .occupancy(s3_occ)
  );

  bit          s3_sb_en = 1'b0;
  logic [4:0]  s3_exp_q[$];
  logic        s3_rd_d1 = 1'b0;
  logic [4:0]  s3_exp_d1 = 5'h0;
  logic [4:0]  s3_dout_prev = 5'h0;
  logic        s3_uf_pend = 1'b0;

  always @(posedge clk_100 or negedge s3_rst_n) begin
    if (!s3_rst_n) begin
      s3_rd_d1     <= 1'b0;
      s3_exp_d1    <= 5'h0;
      s3_dout_prev <= 5'h0;
      s3_uf_pend   <= 1'b0;
      s3_exp_q.delete();
    end else if (s3_sb_en) begin
      assert (int'(s3_occ) <= 3 && int'(s3_occ) == s3_exp_q.size()) else begin
        $display("TEST FAILED: [T5_ADV_01/sf3] occ=%0d exp=%0d", s3_occ, s3_exp_q.size());
        $fatal(1, "sf3 occ mismatch");
      end
      assert (s3_full === (int'(s3_occ) == 3)) else $fatal(1, "sf3 full mismatch");
      assert (s3_empty === (int'(s3_occ) == 0)) else $fatal(1, "sf3 empty mismatch");
      assert (s3_af === (int'(s3_occ) >= 3)) else $fatal(1, "sf3 af mismatch");
      assert (s3_ae === (int'(s3_occ) <= 0)) else $fatal(1, "sf3 ae mismatch");

      if (s3_rd_d1) begin
        assert (s3_dout === s3_exp_d1) else begin
          $display("TEST FAILED: [T5_ADV_01/sf3] dout=0x%0h exp=0x%0h", s3_dout, s3_exp_d1);
          $fatal(1, "sf3 dout mismatch");
        end
      end else if (s3_uf_pend) begin
        assert (s3_dout === s3_dout_prev) else begin
          $display("TEST FAILED: [T5_ADV_01/sf3] dout changed on underflow");
          $fatal(1, "sf3 underflow dout hold failed");
        end
      end

      s3_dout_prev <= s3_dout;
      s3_uf_pend   <= (s3_rd_en && s3_empty);

      if (s3_rd_en && !s3_empty) begin
        s3_exp_d1 <= s3_exp_q.pop_front();
        s3_rd_d1  <= 1'b1;
      end else begin
        s3_rd_d1  <= 1'b0;
      end
      if (s3_wr_en && !s3_full) begin
        s3_exp_q.push_back(s3_din);
      end
    end
  end

  logic        s255_rst_n = 1'b0, s255_wr_en = 1'b0, s255_rd_en = 1'b0;
  logic [23:0] s255_din = 24'h0, s255_dout;
  logic        s255_full, s255_empty, s255_af, s255_ae;
  logic [8:0]  s255_occ;

  sync_fifo #(
    .DATA_WIDTH(24), .FIFO_DEPTH(255), .ALMOST_FULL_THRESHOLD(250), .ALMOST_EMPTY_THRESHOLD(5)
  ) u_t1_sf255 (
    .clk(clk_100), .rst_n(s255_rst_n), .wr_en(s255_wr_en), .rd_en(s255_rd_en), .din(s255_din),
    .dout(s255_dout), .full(s255_full), .empty(s255_empty), .almost_full(s255_af), .almost_empty(s255_ae), .occupancy(s255_occ)
  );

  bit          s255_sb_en = 1'b0;
  logic [23:0] s255_exp_q[$];
  logic        s255_rd_d1 = 1'b0;
  logic [23:0] s255_exp_d1 = 24'h0;
  logic [23:0] s255_dout_prev = 24'h0;
  logic        s255_uf_pend = 1'b0;

  always @(posedge clk_100 or negedge s255_rst_n) begin
    if (!s255_rst_n) begin
      s255_rd_d1     <= 1'b0;
      s255_exp_d1    <= 24'h0;
      s255_dout_prev <= 24'h0;
      s255_uf_pend   <= 1'b0;
      s255_exp_q.delete();
    end else if (s255_sb_en) begin
      assert (int'(s255_occ) <= 255 && int'(s255_occ) == s255_exp_q.size()) else begin
        $display("TEST FAILED: [T5_ADV_01/sf255] occ=%0d exp=%0d", s255_occ, s255_exp_q.size());
        $fatal(1, "sf255 occ mismatch");
      end
      assert (s255_full === (int'(s255_occ) == 255)) else $fatal(1, "sf255 full mismatch");
      assert (s255_empty === (int'(s255_occ) == 0)) else $fatal(1, "sf255 empty mismatch");
      assert (s255_af === (int'(s255_occ) >= 250)) else $fatal(1, "sf255 af mismatch");
      assert (s255_ae === (int'(s255_occ) <= 5)) else $fatal(1, "sf255 ae mismatch");

      if (s255_rd_d1) begin
        assert (s255_dout === s255_exp_d1) else begin
          $display("TEST FAILED: [T5_ADV_01/sf255] dout=0x%06h exp=0x%06h", s255_dout, s255_exp_d1);
          $fatal(1, "sf255 dout mismatch");
        end
      end else if (s255_uf_pend) begin
        assert (s255_dout === s255_dout_prev) else begin
          $display("TEST FAILED: [T5_ADV_01/sf255] dout changed on underflow");
          $fatal(1, "sf255 underflow dout hold failed");
        end
      end

      s255_dout_prev <= s255_dout;
      s255_uf_pend   <= (s255_rd_en && s255_empty);

      if (s255_rd_en && !s255_empty) begin
        s255_exp_d1 <= s255_exp_q.pop_front();
        s255_rd_d1  <= 1'b1;
      end else begin
        s255_rd_d1  <= 1'b0;
      end
      if (s255_wr_en && !s255_full) begin
        s255_exp_q.push_back(s255_din);
      end
    end
  end

  // ==========================================================================
  // T5_ADV_02 Instance: async_fifo(8,4,4,0) under 4 extreme clock regimes
  // ==========================================================================
  real         t2_wr_half = 5.0;
  real         t2_rd_half = 5.0;
  bit          t2_coincident = 1'b0;
  logic        t2_wr_clk = 1'b0;
  logic        t2_rd_clk_raw = 1'b0;
  logic        t2_rd_clk;
  logic        t2_rst_n = 1'b0;
  logic        t2_wr_en = 1'b0, t2_rd_en = 1'b0;
  logic [7:0]  t2_din = 8'h0, t2_dout;
  logic        t2_full, t2_af, t2_empty, t2_ae;
  logic [2:0]  t2_wr_occ, t2_rd_occ;

  always #(t2_wr_half) t2_wr_clk     = ~t2_wr_clk;
  always #(t2_rd_half) t2_rd_clk_raw = ~t2_rd_clk_raw;
  assign t2_rd_clk = t2_coincident ? t2_wr_clk : t2_rd_clk_raw;

  async_fifo #(
    .DATA_WIDTH(8), .FIFO_DEPTH(4), .ALMOST_FULL_THRESHOLD(4), .ALMOST_EMPTY_THRESHOLD(0)
  ) u_t2_af (
    .wr_clk(t2_wr_clk), .wr_rst_n(t2_rst_n), .wr_en(t2_wr_en), .din(t2_din),
    .full(t2_full), .almost_full(t2_af), .wr_occupancy(t2_wr_occ),
    .rd_clk(t2_rd_clk), .rd_rst_n(t2_rst_n), .rd_en(t2_rd_en), .dout(t2_dout),
    .empty(t2_empty), .almost_empty(t2_ae), .rd_occupancy(t2_rd_occ)
  );

  bit          t2_sb_en = 1'b0;
  logic [7:0]  t2_exp_q[$];
  int          t2_true_wr_cnt = 0;
  int          t2_true_rd_cnt = 0;
  int          t2_wr_acc_total = 0;
  logic        t2_rd_d1 = 1'b0;
  logic [7:0]  t2_exp_d1 = 8'h0;
  logic [7:0]  t2_dout_prev = 8'h0;
  logic        t2_uf_pend = 1'b0;

  always @(posedge t2_wr_clk or negedge t2_rst_n) begin
    if (!t2_rst_n) begin
      t2_true_wr_cnt <= 0;
    end else if (t2_sb_en) begin
      assert (int'(t2_wr_occ) <= 4) else $fatal(1, "t2 wr_occ > 4");
      assert (t2_full === (int'(t2_wr_occ) == 4)) else $fatal(1, "t2 full flag mismatch");
      assert (t2_af === (int'(t2_wr_occ) >= 4)) else $fatal(1, "t2 af flag mismatch");
      assert ((t2_true_wr_cnt - t2_true_rd_cnt) <= int'(t2_wr_occ)) else begin
        $display("TEST FAILED: [T5_ADV_02] true_occ=%0d > wr_occ=%0d", (t2_true_wr_cnt - t2_true_rd_cnt), t2_wr_occ);
        $fatal(1, "t2 true_occ > wr_occ");
      end
      if (t2_wr_en && !t2_full) begin
        t2_exp_q.push_back(t2_din);
        t2_true_wr_cnt <= t2_true_wr_cnt + 1;
        t2_wr_acc_total = t2_wr_acc_total + 1;
      end
    end
  end

  always @(posedge t2_rd_clk or negedge t2_rst_n) begin
    if (!t2_rst_n) begin
      t2_true_rd_cnt <= 0;
      t2_rd_d1       <= 1'b0;
      t2_exp_d1      <= 8'h0;
      t2_dout_prev   <= 8'h0;
      t2_uf_pend     <= 1'b0;
    end else if (t2_sb_en) begin
      assert (int'(t2_rd_occ) <= 4) else $fatal(1, "t2 rd_occ > 4");
      assert (t2_empty === (int'(t2_rd_occ) == 0)) else $fatal(1, "t2 empty flag mismatch");
      assert (t2_ae === (int'(t2_rd_occ) <= 0)) else $fatal(1, "t2 ae flag mismatch");
      assert (int'(t2_rd_occ) <= (t2_true_wr_cnt - t2_true_rd_cnt)) else begin
        $display("TEST FAILED: [T5_ADV_02] rd_occ=%0d > true_occ=%0d", t2_rd_occ, (t2_true_wr_cnt - t2_true_rd_cnt));
        $fatal(1, "t2 rd_occ > true_occ");
      end
      if (t2_rd_d1) begin
        assert (t2_dout === t2_exp_d1) else begin
          $display("TEST FAILED: [T5_ADV_02] dout=0x%02h exp=0x%02h", t2_dout, t2_exp_d1);
          $fatal(1, "t2 dout mismatch");
        end
      end else if (t2_uf_pend) begin
        assert (t2_dout === t2_dout_prev) else begin
          $display("TEST FAILED: [T5_ADV_02] dout changed on empty read");
          $fatal(1, "t2 empty dout hold failed");
        end
      end
      t2_dout_prev <= t2_dout;
      t2_uf_pend   <= (t2_rd_en && t2_empty);
      if (t2_rd_en && !t2_empty) begin
        t2_exp_d1      <= t2_exp_q.pop_front();
        t2_rd_d1       <= 1'b1;
        t2_true_rd_cnt <= t2_true_rd_cnt + 1;
      end else begin
        t2_rd_d1 <= 1'b0;
      end
    end
  end

  // ==========================================================================
  // T5_ADV_03 Instance: async_fifo mid-op dual reset + staggered reset release
  // ==========================================================================
  logic        t3_rd_clk = 1'b0;
  always #13.5 t3_rd_clk = ~t3_rd_clk; // 37.037 MHz

  logic        t3_wr_rst_n = 1'b0, t3_rd_rst_n = 1'b0;
  logic        t3_wr_en = 1'b0, t3_rd_en = 1'b0;
  logic [7:0]  t3_din = 8'h0, t3_dout;
  logic        t3_full, t3_af, t3_empty, t3_ae;
  logic [4:0]  t3_wr_occ, t3_rd_occ;

  async_fifo #(
    .DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)
  ) u_t3_af (
    .wr_clk(clk_100), .wr_rst_n(t3_wr_rst_n), .wr_en(t3_wr_en), .din(t3_din),
    .full(t3_full), .almost_full(t3_af), .wr_occupancy(t3_wr_occ),
    .rd_clk(t3_rd_clk), .rd_rst_n(t3_rd_rst_n), .rd_en(t3_rd_en), .dout(t3_dout),
    .empty(t3_empty), .almost_empty(t3_ae), .rd_occupancy(t3_rd_occ)
  );

  bit          t3_sb_en = 1'b0;
  logic [7:0]  t3_exp_q[$];
  logic        t3_rd_d1 = 1'b0;
  logic [7:0]  t3_exp_d1 = 8'h0;

  always @(posedge clk_100 or negedge t3_wr_rst_n) begin
    if (!t3_wr_rst_n) begin
      // queue managed explicitly across staggered resets
    end else if (t3_sb_en && t3_wr_en && !t3_full) begin
      t3_exp_q.push_back(t3_din);
    end
  end

  always @(posedge t3_rd_clk or negedge t3_rd_rst_n) begin
    if (!t3_rd_rst_n) begin
      t3_rd_d1  <= 1'b0;
      t3_exp_d1 <= 8'h0;
    end else if (t3_sb_en) begin
      if (t3_rd_d1) begin
        assert (t3_dout === t3_exp_d1) else begin
          $display("TEST FAILED: [T5_ADV_03] dout=0x%02h exp=0x%02h", t3_dout, t3_exp_d1);
          $fatal(1, "t3 dout mismatch");
        end
      end
      if (t3_rd_en && !t3_empty) begin
        t3_exp_d1 <= t3_exp_q.pop_front();
        t3_rd_d1  <= 1'b1;
      end else begin
        t3_rd_d1 <= 1'b0;
      end
    end
  end

  // ==========================================================================
  // T5_ADV_04 Instances: synchronizer(64,5) and synchronizer(1,2)
  // ==========================================================================
  logic        t4_rst64_n = 1'b0, t4_rst1_n = 1'b0;
  logic [63:0] t4_din64 = 64'h0, t4_dout64;
  logic        t4_din1 = 1'b0, t4_dout1;

  synchronizer #(.WIDTH(64), .STAGES(5)) u_t4_sync64 (
    .clk(clk_100), .rst_n(t4_rst64_n), .din(t4_din64), .dout(t4_dout64)
  );
  synchronizer #(.WIDTH(1), .STAGES(2)) u_t4_sync1 (
    .clk(clk_100), .rst_n(t4_rst1_n), .din(t4_din1), .dout(t4_dout1)
  );

  // ==========================================================================
  // T5_ADV_05 Instance: apb_fifo_slave(ADDR_WIDTH=12, FIFO_DEPTH=2)
  // ==========================================================================
  logic        t5_pclk = 1'b0;
  always #10.0 t5_pclk = ~t5_pclk; // 50 MHz

  logic        t5_presetn = 1'b0, t5_psel = 1'b0, t5_penable = 1'b0, t5_pwrite = 1'b0;
  logic [11:0] t5_paddr = 12'h0;
  logic [31:0] t5_pwdata = 32'h0, t5_prdata, t5_ctrl;
  logic        t5_pready, t5_pslverr;

  apb_fifo_slave #(
    .ADDR_WIDTH(12), .DATA_WIDTH(32), .FIFO_DATA_WIDTH(8), .FIFO_DEPTH(2)
  ) u_t5_apb (
    .PCLK(t5_pclk), .PRESETn(t5_presetn), .PSEL(t5_psel), .PENABLE(t5_penable), .PREADY(t5_pready),
    .PADDR(t5_paddr), .PWRITE(t5_pwrite), .PWDATA(t5_pwdata), .PRDATA(t5_prdata), .PSLVERR(t5_pslverr),
    .sync_full(1'b1), .sync_empty(1'b0), .sync_almost_full(1'b1), .sync_almost_empty(1'b0), .sync_occupancy(2'd2),
    .wr_clk(t5_pclk), .wr_rst_n(t5_presetn), .async_full(1'b0), .async_almost_full(1'b0), .async_wr_occupancy(2'd1),
    .rd_clk(t5_pclk), .rd_rst_n(t5_presetn), .async_empty(1'b0), .async_almost_empty(1'b1), .async_rd_occupancy(2'd1),
    .ctrl_reg(t5_ctrl), .error_count(32'd0), .test_running(1'b1), .test_pass(1'b0), .test_fail(1'b0)
  );

  task automatic t5_apb_txn(input string tid, input logic wr, input logic [11:0] addr, input logic [31:0] wd, output logic [31:0] rd, input logic exp_err);
    begin
      @(negedge t5_pclk);
      t5_psel = 1'b1; t5_penable = 1'b0; t5_pwrite = wr; t5_paddr = addr; t5_pwdata = wd;
      @(posedge t5_pclk);
      `E2E_CHECK_EQ(tid, t5_pslverr, 1'b0, "t5 SETUP PSLVERR==0")
      @(negedge t5_pclk);
      t5_penable = 1'b1;
      @(posedge t5_pclk);
      `E2E_CHECK_EQ(tid, t5_pready, 1'b1, "t5 PREADY==1")
      `E2E_CHECK_EQ(tid, t5_pslverr, exp_err, "t5 ACCESS PSLVERR")
      rd = t5_prdata;
      if (exp_err) `E2E_CHECK_EQ(tid, rd, 32'h0, "t5 err PRDATA==0")
      @(negedge t5_pclk);
      t5_psel = 1'b0; t5_penable = 1'b0; t5_pwrite = 1'b0;
    end
  endtask

  // ==========================================================================
  // T5_ADV_06 Instance: apb_fifo_slave back-to-back & mid-txn reset
  // ==========================================================================
  logic        t6_presetn = 1'b0, t6_psel = 1'b0, t6_penable = 1'b0, t6_pwrite = 1'b0;
  logic [7:0]  t6_paddr = 8'h0;
  logic [31:0] t6_pwdata = 32'h0, t6_prdata, t6_ctrl;
  logic        t6_pready, t6_pslverr;

  apb_fifo_slave #(.ADDR_WIDTH(8), .FIFO_DATA_WIDTH(8), .FIFO_DEPTH(16)) u_t6_apb (
    .PCLK(t5_pclk), .PRESETn(t6_presetn), .PSEL(t6_psel), .PENABLE(t6_penable), .PREADY(t6_pready),
    .PADDR(t6_paddr), .PWRITE(t6_pwrite), .PWDATA(t6_pwdata), .PRDATA(t6_prdata), .PSLVERR(t6_pslverr),
    .sync_full(1'b0), .sync_empty(1'b1), .sync_almost_full(1'b0), .sync_almost_empty(1'b1), .sync_occupancy(5'd0),
    .wr_clk(t5_pclk), .wr_rst_n(t6_presetn), .async_full(1'b0), .async_almost_full(1'b0), .async_wr_occupancy(5'd0),
    .rd_clk(t5_pclk), .rd_rst_n(t6_presetn), .async_empty(1'b1), .async_almost_empty(1'b1), .async_rd_occupancy(5'd0),
    .ctrl_reg(t6_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  task automatic t6_apb_b2b(input string tid, input logic wr, input logic [7:0] addr, input logic [31:0] wd, output logic [31:0] rd, input logic exp_err, input logic hold_next);
    begin
      @(negedge t5_pclk);
      t6_psel = 1'b1; t6_penable = 1'b0; t6_pwrite = wr; t6_paddr = addr; t6_pwdata = wd;
      @(posedge t5_pclk);
      `E2E_CHECK_EQ(tid, t6_pready, 1'b1, "t6 SETUP PREADY==1")
      `E2E_CHECK_EQ(tid, t6_pslverr, 1'b0, "t6 SETUP PSLVERR==0")
      @(negedge t5_pclk);
      t6_penable = 1'b1;
      @(posedge t5_pclk);
      `E2E_CHECK_EQ(tid, t6_pready, 1'b1, "t6 ACCESS PREADY==1")
      `E2E_CHECK_EQ(tid, t6_pslverr, exp_err, "t6 ACCESS PSLVERR")
      rd = t6_prdata;
      if (exp_err) `E2E_CHECK_EQ(tid, rd, 32'h0, "t6 err PRDATA==0")
      if (!hold_next) begin
        @(negedge t5_pclk);
        t6_psel = 1'b0; t6_penable = 1'b0; t6_pwrite = 1'b0;
      end
    end
  endtask

  // ==========================================================================
  // T5_ADV_07 Instances: async_fifo + apb_fifo_slave clock-freeze & staggered reset
  // ==========================================================================
  bit   t7_wr_clk_en = 1'b1;
  bit   t7_rd_clk_en = 1'b1;
  logic t7_wr_clk, t7_rd_clk;
  assign t7_wr_clk = t7_wr_clk_en ? clk_100 : 1'b0;
  assign t7_rd_clk = t7_rd_clk_en ? t3_rd_clk : 1'b0;

  logic        t7_presetn = 1'b0, t7_wr_rst_n = 1'b0, t7_rd_rst_n = 1'b0;
  logic        t7_af_wr_en = 1'b0, t7_af_rd_en = 1'b0;
  logic [7:0]  t7_af_din = 8'h0, t7_af_dout;
  logic        t7_af_full, t7_af_af, t7_af_empty, t7_af_ae;
  logic [4:0]  t7_af_wr_occ, t7_af_rd_occ;

  async_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_t7_af (
    .wr_clk(t7_wr_clk), .wr_rst_n(t7_wr_rst_n), .wr_en(t7_af_wr_en), .din(t7_af_din),
    .full(t7_af_full), .almost_full(t7_af_af), .wr_occupancy(t7_af_wr_occ),
    .rd_clk(t7_rd_clk), .rd_rst_n(t7_rd_rst_n), .rd_en(t7_af_rd_en), .dout(t7_af_dout),
    .empty(t7_af_empty), .almost_empty(t7_af_ae), .rd_occupancy(t7_af_rd_occ)
  );

  logic        t7_psel = 1'b0, t7_penable = 1'b0, t7_pwrite = 1'b0;
  logic [7:0]  t7_paddr = 8'h0;
  logic [31:0] t7_pwdata = 32'h0, t7_prdata, t7_ctrl;
  logic        t7_pready, t7_pslverr;

  apb_fifo_slave #(.ADDR_WIDTH(8), .FIFO_DATA_WIDTH(8), .FIFO_DEPTH(16)) u_t7_apb (
    .PCLK(t5_pclk), .PRESETn(t7_presetn), .PSEL(t7_psel), .PENABLE(t7_penable), .PREADY(t7_pready),
    .PADDR(t7_paddr), .PWRITE(t7_pwrite), .PWDATA(t7_pwdata), .PRDATA(t7_prdata), .PSLVERR(t7_pslverr),
    .sync_full(1'b0), .sync_empty(1'b1), .sync_almost_full(1'b0), .sync_almost_empty(1'b1), .sync_occupancy(5'd0),
    .wr_clk(t7_wr_clk), .wr_rst_n(t7_wr_rst_n), .async_full(t7_af_full), .async_almost_full(t7_af_af), .async_wr_occupancy(t7_af_wr_occ),
    .rd_clk(t7_rd_clk), .rd_rst_n(t7_rd_rst_n), .async_empty(t7_af_empty), .async_almost_empty(t7_af_ae), .async_rd_occupancy(t7_af_rd_occ),
    .ctrl_reg(t7_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  task automatic t7_apb_read(input string tid, input logic [7:0] addr, output logic [31:0] rd);
    begin
      @(negedge t5_pclk);
      t7_psel = 1'b1; t7_penable = 1'b0; t7_pwrite = 1'b0; t7_paddr = addr; t7_pwdata = 32'h0;
      @(posedge t5_pclk); `E2E_CHECK_EQ(tid, t7_pslverr, 1'b0, "t7 SETUP PSLVERR")
      @(negedge t5_pclk); t7_penable = 1'b1;
      @(posedge t5_pclk); `E2E_CHECK_EQ(tid, t7_pready, 1'b1, "t7 PREADY")
      `E2E_CHECK_EQ(tid, t7_pslverr, 1'b0, "t7 ACCESS PSLVERR")
      rd = t7_prdata;
      @(negedge t5_pclk); t7_psel = 1'b0; t7_penable = 1'b0;
    end
  endtask

  // ==========================================================================
  // T5_ADV_08 Instance: slow PCLK (10 MHz) vs fast rd_clk (100 MHz) coherence
  // ==========================================================================
  logic t8_pclk = 1'b0;
  always #50.0 t8_pclk = ~t8_pclk; // 10 MHz

  logic        t8_rst_n = 1'b0, t8_psel = 1'b0, t8_penable = 1'b0, t8_pwrite = 1'b0;
  logic [7:0]  t8_paddr = 8'h0;
  logic [31:0] t8_pwdata = 32'h0, t8_prdata, t8_ctrl;
  logic        t8_pready, t8_pslverr;
  logic [31:0] t8_err_cnt = 32'd0;
  logic        t8_run = 1'b0, t8_pass = 1'b0, t8_fail = 1'b0;

  apb_fifo_slave #(.ADDR_WIDTH(8), .FIFO_DATA_WIDTH(8), .FIFO_DEPTH(16)) u_t8_apb (
    .PCLK(t8_pclk), .PRESETn(t8_rst_n), .PSEL(t8_psel), .PENABLE(t8_penable), .PREADY(t8_pready),
    .PADDR(t8_paddr), .PWRITE(t8_pwrite), .PWDATA(t8_pwdata), .PRDATA(t8_prdata), .PSLVERR(t8_pslverr),
    .sync_full(1'b0), .sync_empty(1'b1), .sync_almost_full(1'b0), .sync_almost_empty(1'b1), .sync_occupancy(5'd0),
    .wr_clk(t5_pclk), .wr_rst_n(t8_rst_n), .async_full(1'b0), .async_almost_full(1'b0), .async_wr_occupancy(5'd0),
    .rd_clk(clk_100), .rd_rst_n(t8_rst_n), .async_empty(1'b1), .async_almost_empty(1'b1), .async_rd_occupancy(5'd0),
    .ctrl_reg(t8_ctrl), .error_count(t8_err_cnt), .test_running(t8_run), .test_pass(t8_pass), .test_fail(t8_fail)
  );

  task automatic t8_apb_read_hold(input string tid, input logic [7:0] addr, output logic [31:0] rd, input logic hold_next);
    begin
      @(negedge t8_pclk);
      t8_psel = 1'b1; t8_penable = 1'b0; t8_pwrite = 1'b0; t8_paddr = addr; t8_pwdata = 32'h0;
      @(posedge t8_pclk); `E2E_CHECK_EQ(tid, t8_pslverr, 1'b0, "t8 SETUP PSLVERR")
      @(negedge t8_pclk); t8_penable = 1'b1;
      @(posedge t8_pclk); `E2E_CHECK_EQ(tid, t8_pready, 1'b1, "t8 PREADY")
      `E2E_CHECK_EQ(tid, t8_pslverr, 1'b0, "t8 ACCESS PSLVERR")
      rd = t8_prdata;
      if (!hold_next) begin
        @(negedge t8_pclk); t8_psel = 1'b0; t8_penable = 1'b0;
      end
    end
  endtask

  // ==========================================================================
  // T5_ADV_09 Instances: Extreme-width PG -> AF -> DC chains (1-bit & 32-bit)
  // ==========================================================================
  // 1-bit chain
  logic        c1_rst_n = 1'b0, c1_en = 1'b0, c1_mode = 1'b0;
  logic        c1_pg_wr_en, c1_pg_act, c1_af_full, c1_af_af, c1_af_empty, c1_af_ae, c1_dc_rd_en;
  logic [0:0]  c1_pg_din, c1_af_dout;
  logic [2:0]  c1_wr_occ, c1_rd_occ;
  logic [31:0] c1_wr_cnt, c1_rd_cnt, c1_err_cnt;
  logic        c1_run, c1_pass, c1_fail;

  pattern_generator #(.DATA_WIDTH(1)) u_c1_pg (
    .wr_clk(clk_100), .wr_rst_n(c1_rst_n), .enable(c1_en), .mode(c1_mode),
    .full(c1_af_full), .wr_en(c1_pg_wr_en), .din(c1_pg_din), .wr_count(c1_wr_cnt), .active(c1_pg_act)
  );
  async_fifo #(.DATA_WIDTH(1), .FIFO_DEPTH(4), .ALMOST_FULL_THRESHOLD(4), .ALMOST_EMPTY_THRESHOLD(0)) u_c1_af (
    .wr_clk(clk_100), .wr_rst_n(c1_rst_n), .wr_en(c1_pg_wr_en), .din(c1_pg_din),
    .full(c1_af_full), .almost_full(c1_af_af), .wr_occupancy(c1_wr_occ),
    .rd_clk(t3_rd_clk), .rd_rst_n(c1_rst_n), .rd_en(c1_dc_rd_en), .dout(c1_af_dout),
    .empty(c1_af_empty), .almost_empty(c1_af_ae), .rd_occupancy(c1_rd_occ)
  );
  data_checker #(.DATA_WIDTH(1), .PASS_MIN_COUNT(64)) u_c1_dc (
    .rd_clk(t3_rd_clk), .rd_rst_n(c1_rst_n), .enable(c1_en), .mode(c1_mode),
    .empty(c1_af_empty), .dout(c1_af_dout), .rd_en(c1_dc_rd_en),
    .rd_count(c1_rd_cnt), .error_count(c1_err_cnt), .test_running(c1_run), .test_pass(c1_pass), .test_fail(c1_fail)
  );

  // 32-bit chain
  logic        c32_rst_n = 1'b0, c32_en = 1'b0, c32_mode = 1'b0;
  logic [31:0] c32_fault_mask = 32'h0;
  logic        c32_pg_wr_en, c32_pg_act, c32_af_full, c32_af_af, c32_af_empty, c32_af_ae, c32_dc_rd_en;
  logic [31:0] c32_pg_din, c32_af_dout;
  logic [4:0]  c32_wr_occ, c32_rd_occ;
  logic [31:0] c32_wr_cnt, c32_rd_cnt, c32_err_cnt;
  logic        c32_run, c32_pass, c32_fail;

  pattern_generator #(.DATA_WIDTH(32)) u_c32_pg (
    .wr_clk(clk_100), .wr_rst_n(c32_rst_n), .enable(c32_en), .mode(c32_mode),
    .full(c32_af_full), .wr_en(c32_pg_wr_en), .din(c32_pg_din), .wr_count(c32_wr_cnt), .active(c32_pg_act)
  );
  async_fifo #(.DATA_WIDTH(32), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_c32_af (
    .wr_clk(clk_100), .wr_rst_n(c32_rst_n), .wr_en(c32_pg_wr_en), .din(c32_pg_din),
    .full(c32_af_full), .almost_full(c32_af_af), .wr_occupancy(c32_wr_occ),
    .rd_clk(t3_rd_clk), .rd_rst_n(c32_rst_n), .rd_en(c32_dc_rd_en), .dout(c32_af_dout),
    .empty(c32_af_empty), .almost_empty(c32_af_ae), .rd_occupancy(c32_rd_occ)
  );
  data_checker #(.DATA_WIDTH(32), .PASS_MIN_COUNT(64)) u_c32_dc (
    .rd_clk(t3_rd_clk), .rd_rst_n(c32_rst_n), .enable(c32_en), .mode(c32_mode),
    .empty(c32_af_empty), .dout(c32_af_dout ^ c32_fault_mask), .rd_en(c32_dc_rd_en),
    .rd_count(c32_rd_cnt), .error_count(c32_err_cnt), .test_running(c32_run), .test_pass(c32_pass), .test_fail(c32_fail)
  );

  // ==========================================================================
  // T5_ADV_10 Instances: Standalone PG & DC (PASS_MIN_COUNT=16)
  // ==========================================================================
  logic        t10_pg_rst_n = 1'b0, t10_pg_en = 1'b0, t10_pg_mode = 1'b0, t10_pg_full = 1'b0;
  logic        t10_pg_wr_en, t10_pg_act;
  logic [7:0]  t10_pg_din;
  logic [31:0] t10_pg_wr_cnt;

  pattern_generator #(.DATA_WIDTH(8)) u_t10_pg (
    .wr_clk(clk_100), .wr_rst_n(t10_pg_rst_n), .enable(t10_pg_en), .mode(t10_pg_mode),
    .full(t10_pg_full), .wr_en(t10_pg_wr_en), .din(t10_pg_din), .wr_count(t10_pg_wr_cnt), .active(t10_pg_act)
  );

  logic        t10_dc_rst_n = 1'b0, t10_dc_en = 1'b0, t10_dc_mode = 1'b0, t10_dc_empty = 1'b1;
  logic [7:0]  t10_dc_dout = 8'h0;
  logic        t10_dc_rd_en, t10_dc_run, t10_dc_pass, t10_dc_fail;
  logic [31:0] t10_dc_rd_cnt, t10_dc_err_cnt;

  data_checker #(.DATA_WIDTH(8), .PASS_MIN_COUNT(16)) u_t10_dc (
    .rd_clk(clk_100), .rd_rst_n(t10_dc_rst_n), .enable(t10_dc_en), .mode(t10_dc_mode),
    .empty(t10_dc_empty), .dout(t10_dc_dout), .rd_en(t10_dc_rd_en),
    .rd_count(t10_dc_rd_cnt), .error_count(t10_dc_err_cnt),
    .test_running(t10_dc_run), .test_pass(t10_dc_pass), .test_fail(t10_dc_fail)
  );

  // ==========================================================================
  // T5_ADV_11 Instances: Full APB-Controlled Demo Chain (PASS_MIN_COUNT=256)
  // ==========================================================================
  logic        t11_rst_n = 1'b0;
  logic        t11_psel = 1'b0, t11_penable = 1'b0, t11_pwrite = 1'b0;
  logic [7:0]  t11_paddr = 8'h0;
  logic [31:0] t11_pwdata = 32'h0, t11_prdata, t11_ctrl;
  logic        t11_pready, t11_pslverr;
  logic [2:0]  t11_ctrl_wr, t11_ctrl_rd;

  synchronizer #(.WIDTH(3), .STAGES(2)) u_t11_sy_wr (.clk(clk_100), .rst_n(t11_rst_n), .din(t11_ctrl[2:0]), .dout(t11_ctrl_wr));
  synchronizer #(.WIDTH(3), .STAGES(2)) u_t11_sy_rd (.clk(t3_rd_clk), .rst_n(t11_rst_n), .din(t11_ctrl[2:0]), .dout(t11_ctrl_rd));

  logic        t11_wr_rst_eff, t11_rd_rst_eff;
  assign t11_wr_rst_eff = t11_rst_n & ~t11_ctrl_wr[1];
  assign t11_rd_rst_eff = t11_rst_n & ~t11_ctrl_rd[1];

  bit          t11_fault_en = 1'b0;
  logic        t11_pg_wr_en, t11_pg_act, t11_af_full, t11_af_af, t11_af_empty, t11_af_ae, t11_dc_rd_en;
  logic [7:0]  t11_pg_din, t11_af_dout;
  logic [4:0]  t11_wr_occ, t11_rd_occ;
  logic [31:0] t11_wr_cnt, t11_rd_cnt, t11_err_cnt;
  logic        t11_run, t11_pass, t11_fail;

  pattern_generator #(.DATA_WIDTH(8)) u_t11_pg (
    .wr_clk(clk_100), .wr_rst_n(t11_wr_rst_eff), .enable(t11_ctrl_wr[0]), .mode(t11_ctrl_wr[2]),
    .full(t11_af_full), .wr_en(t11_pg_wr_en), .din(t11_pg_din), .wr_count(t11_wr_cnt), .active(t11_pg_act)
  );
  async_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_t11_af (
    .wr_clk(clk_100), .wr_rst_n(t11_wr_rst_eff), .wr_en(t11_pg_wr_en), .din(t11_pg_din),
    .full(t11_af_full), .almost_full(t11_af_af), .wr_occupancy(t11_wr_occ),
    .rd_clk(t3_rd_clk), .rd_rst_n(t11_rd_rst_eff), .rd_en(t11_dc_rd_en), .dout(t11_af_dout),
    .empty(t11_af_empty), .almost_empty(t11_af_ae), .rd_occupancy(t11_rd_occ)
  );
  data_checker #(.DATA_WIDTH(8), .PASS_MIN_COUNT(256)) u_t11_dc (
    .rd_clk(t3_rd_clk), .rd_rst_n(t11_rd_rst_eff), .enable(t11_ctrl_rd[0]), .mode(t11_ctrl_rd[2]),
    .empty(t11_af_empty), .dout(t11_fault_en ? (t11_af_dout ^ 8'h01) : t11_af_dout), .rd_en(t11_dc_rd_en),
    .rd_count(t11_rd_cnt), .error_count(t11_err_cnt), .test_running(t11_run), .test_pass(t11_pass), .test_fail(t11_fail)
  );
  apb_fifo_slave #(.ADDR_WIDTH(8), .FIFO_DATA_WIDTH(8), .FIFO_DEPTH(16)) u_t11_apb (
    .PCLK(t5_pclk), .PRESETn(t11_rst_n), .PSEL(t11_psel), .PENABLE(t11_penable), .PREADY(t11_pready),
    .PADDR(t11_paddr), .PWRITE(t11_pwrite), .PWDATA(t11_pwdata), .PRDATA(t11_prdata), .PSLVERR(t11_pslverr),
    .sync_full(1'b0), .sync_empty(1'b1), .sync_almost_full(1'b0), .sync_almost_empty(1'b1), .sync_occupancy(5'd0),
    .wr_clk(clk_100), .wr_rst_n(t11_rst_n), .async_full(t11_af_full), .async_almost_full(t11_af_af), .async_wr_occupancy(t11_wr_occ),
    .rd_clk(t3_rd_clk), .rd_rst_n(t11_rst_n), .async_empty(t11_af_empty), .async_almost_empty(t11_af_ae), .async_rd_occupancy(t11_rd_occ),
    .ctrl_reg(t11_ctrl), .error_count(t11_err_cnt), .test_running(t11_run), .test_pass(t11_pass), .test_fail(t11_fail)
  );

  `E2E_APB_BFM_TASKS(t5_pclk, t11_psel, t11_penable, t11_pready, t11_paddr, t11_pwrite, t11_pwdata, t11_prdata, t11_pslverr)

  // ==========================================================================
  // T5_ADV_12..14 Instance: DE2-115 top_module (Opaque-Box Board I/O)
  // ==========================================================================
  logic        CLOCK_50 = 1'b0;
  always #10.0 CLOCK_50 = ~CLOCK_50; // 50 MHz

  logic [3:0]  KEY = 4'b1110;
  logic [17:0] SW  = 18'h0;
  logic [17:0] LEDR;
  logic [8:0]  LEDG;
  logic [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7;

  top_module u_top (
    .CLOCK_50(CLOCK_50), .KEY(KEY), .SW(SW), .LEDR(LEDR), .LEDG(LEDG),
    .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .HEX7(HEX7)
  );

  task automatic top_reset(input logic [17:0] init_sw, input logic [3:0] init_key);
    int w;
    begin
      SW  = init_sw;
      KEY = {init_key[3:1], 1'b0};
      repeat (10) @(posedge CLOCK_50);
      @(negedge CLOCK_50);
      KEY = {init_key[3:1], 1'b1};
      for (w = 0; w < 200 && (LEDG[0] !== 1'b1); w = w + 1) begin
        @(posedge CLOCK_50);
      end
      `E2E_CHECK("TOP_PLL", LEDG[0] === 1'b1, "PLL did not lock within 200 cycles")
      repeat (12) @(posedge CLOCK_50);
    end
  endtask

  // ==========================================================================
  // Main Adversarial Test Sequence
  // ==========================================================================
  initial begin
    int          dummy_seed, i, j, k, wr_cyc, rd_cyc, cyc;
    int          flips_done;
    logic [7:0]  t10_q[$], cur_cnt;
    logic [31:0] r0, r1, r2, prev_err, exp_info;
    logic [4:0]  hn0, hn1, hn6, hn7;
    logic [6:0]  fh0, fh1, fh2, fh3, fh4, fh5, fh6, fh7;
    bit          saw_7f, saw_80, saw_ff, saw_00_after_ff;
    bit          exp_rd_ok, exp_wr_ok, checked_running_on_drop;
    string       wave_path;

    if (!$value$plusargs("SEED=%d", g_seed)) g_seed = 20261125;
    dummy_seed = $urandom(g_seed);
    $display("TIER 5 ADVERSARIAL E2E START (SEED=%0d)", g_seed);

    if ($test$plusargs("WAVE")) begin
      if (!$value$plusargs("WAVEFILE=%s", wave_path)) wave_path = "testbench/waves/tier5_adversarial_e2e.vcd";
      $dumpfile(wave_path);
      $dumpvars(0, tier5_adversarial_e2e);
    end

    // ------------------------------------------------------------------------
    // T5_ADV_01: Odd sync_fifo(5,3,3,0) & sync_fifo(24,255,250,5) full/wrap/drain
    // ------------------------------------------------------------------------
    // Subtest A: DEPTH=3 (minimum odd depth, LAST_ADDR=2)
    s3_sb_en = 1'b0; s3_rst_n = 1'b0; s3_wr_en = 1'b0; s3_rd_en = 1'b0; s3_din = 5'h0;
    repeat (4) @(posedge clk_100);
    @(negedge clk_100); s3_rst_n = 1'b1; s3_sb_en = 1'b1;
    // Fill 3 words
    for (i = 0; i < 3; i = i + 1) begin
      @(negedge clk_100); s3_wr_en = 1'b1; s3_rd_en = 1'b0; s3_din = 5'(i + 5'h11);
      @(posedge clk_100); #1;
    end
    `E2E_CHECK_EQ("T5_ADV_01", s3_full, 1'b1, "sf3 full==1")
    `E2E_CHECK_EQ("T5_ADV_01", s3_af, 1'b1, "sf3 af==1")
    // Overflow 2 cycles
    repeat (2) begin
      @(negedge clk_100); s3_wr_en = 1'b1; s3_rd_en = 1'b0; s3_din = 5'h1F;
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_01", s3_occ, 3'd3, "sf3 overflow occ==3")
    end
    // Simultaneous R/W at full (3 cycles)
    for (i = 0; i < 3; i = i + 1) begin
      @(negedge clk_100); s3_wr_en = 1'b1; s3_rd_en = 1'b1; s3_din = 5'(i + 5'h04);
      @(posedge clk_100); #1;
    end
    // Drain to empty
    while (!s3_empty) begin
      @(negedge clk_100); s3_wr_en = 1'b0; s3_rd_en = 1'b1;
      @(posedge clk_100); #1;
    end
    // Underflow 2 cycles
    repeat (2) begin
      @(negedge clk_100); s3_wr_en = 1'b0; s3_rd_en = 1'b1;
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_01", s3_occ, 3'd0, "sf3 underflow occ==0")
    end
    // Simultaneous R/W at empty (3 cycles)
    for (i = 0; i < 3; i = i + 1) begin
      @(negedge clk_100); s3_wr_en = 1'b1; s3_rd_en = 1'b1; s3_din = 5'(i + 5'h08);
      @(posedge clk_100); #1;
    end
    // >=600-cycle multi-wrap random stress + drain
    for (cyc = 0; cyc < 650; cyc = cyc + 1) begin
      @(negedge clk_100);
      s3_wr_en = ($urandom_range(99, 0) < ((cyc < 200) ? 75 : (cyc < 400) ? 35 : 55));
      s3_rd_en = ($urandom_range(99, 0) < ((cyc < 200) ? 35 : (cyc < 400) ? 75 : 55));
      s3_din   = $urandom() & 5'h1F;
      @(posedge clk_100);
    end
    @(negedge clk_100); s3_wr_en = 1'b0;
    while (!s3_empty) begin
      @(negedge clk_100); s3_rd_en = 1'b1; @(posedge clk_100); #1;
    end
    @(negedge clk_100); s3_rd_en = 1'b0;
    @(posedge clk_100); #1;
    `E2E_CHECK_EQ("T5_ADV_01", s3_exp_q.size(), 0, "sf3 drained empty")
    s3_sb_en = 1'b0;

    // Subtest B: DEPTH=255 (LAST_ADDR=254, DATA_WIDTH=24)
    s255_sb_en = 1'b0; s255_rst_n = 1'b0; s255_wr_en = 1'b0; s255_rd_en = 1'b0; s255_din = 24'h0;
    repeat (4) @(posedge clk_100);
    @(negedge clk_100); s255_rst_n = 1'b1; s255_sb_en = 1'b1;
    for (i = 0; i < 255; i = i + 1) begin
      @(negedge clk_100); s255_wr_en = 1'b1; s255_rd_en = 1'b0; s255_din = 24'(24'hA50000 + i);
      @(posedge clk_100); #1;
    end
    `E2E_CHECK_EQ("T5_ADV_01", s255_full, 1'b1, "sf255 full==1")
    `E2E_CHECK_EQ("T5_ADV_01", s255_occ, 9'd255, "sf255 occ==255")
    // Overflow 2 cycles
    repeat (2) begin
      @(negedge clk_100); s255_wr_en = 1'b1; s255_rd_en = 1'b0; s255_din = 24'hFFFFFF;
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_01", s255_occ, 9'd255, "sf255 overflow occ==255")
    end
    // Sim R/W at full
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge clk_100); s255_wr_en = 1'b1; s255_rd_en = 1'b1; s255_din = 24'(24'h5A0000 + i);
      @(posedge clk_100); #1;
    end
    // Drain all
    while (!s255_empty) begin
      @(negedge clk_100); s255_wr_en = 1'b0; s255_rd_en = 1'b1;
      @(posedge clk_100); #1;
    end
    // Underflow 2 cycles
    repeat (2) begin
      @(negedge clk_100); s255_wr_en = 1'b0; s255_rd_en = 1'b1;
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_01", s255_occ, 9'd0, "sf255 underflow occ==0")
    end
    // Sim R/W at empty
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge clk_100); s255_wr_en = 1'b1; s255_rd_en = 1'b1; s255_din = 24'(24'h3C0000 + i);
      @(posedge clk_100); #1;
    end
    // >=650-cycle multi-wrap random stress + drain
    for (cyc = 0; cyc < 700; cyc = cyc + 1) begin
      @(negedge clk_100);
      s255_wr_en = ($urandom_range(99, 0) < ((cyc < 250) ? 80 : (cyc < 500) ? 30 : 60));
      s255_rd_en = ($urandom_range(99, 0) < ((cyc < 250) ? 30 : (cyc < 500) ? 80 : 60));
      s255_din   = $urandom() & 24'hFFFFFF;
      @(posedge clk_100);
    end
    @(negedge clk_100); s255_wr_en = 1'b0;
    while (!s255_empty) begin
      @(negedge clk_100); s255_rd_en = 1'b1; @(posedge clk_100); #1;
    end
    @(negedge clk_100); s255_rd_en = 1'b0;
    @(posedge clk_100); #1;
    `E2E_CHECK_EQ("T5_ADV_01", s255_exp_q.size(), 0, "sf255 drained empty")
    s255_sb_en = 1'b0;
    `E2E_PASS("T5_ADV_01")

    // ------------------------------------------------------------------------
    // T5_ADV_02: async_fifo(8,4,4,0) 4 extreme clock regimes (>=1,000 txns)
    // ------------------------------------------------------------------------
    t2_wr_acc_total = 0;
    for (k = 0; k < 4; k = k + 1) begin
      t2_sb_en = 1'b0; t2_rst_n = 1'b0; t2_wr_en = 1'b0; t2_rd_en = 1'b0; t2_din = 8'h0;
      t2_exp_q.delete();
      case (k)
        0: begin t2_coincident = 1'b0; t2_wr_half = 2.5;  t2_rd_half = 50.0; end // 20:1
        1: begin t2_coincident = 1'b0; t2_wr_half = 50.0; t2_rd_half = 2.5;  end // 1:20
        2: begin t2_coincident = 1'b0; t2_wr_half = 5.0;  t2_rd_half = 5.03; end // beat drift
        default: begin t2_coincident = 1'b1; t2_wr_half = 5.0; t2_rd_half = 5.0; end // 0-ps coincident
      endcase
      repeat (4) @(posedge t2_wr_clk);
      repeat (4) @(posedge t2_rd_clk);
      @(negedge t2_wr_clk);
      t2_rst_n = 1'b1;
      t2_sb_en = 1'b1;

      wr_cyc = 0; rd_cyc = 0;
      fork
        begin
          while ((k == 0) ? (rd_cyc < 350) : (wr_cyc < ((k == 1) ? 350 : 800))) begin
            @(negedge t2_wr_clk);
            t2_wr_en = ($urandom_range(99, 0) < 90);
            t2_din   = $urandom() & 8'hFF;
            wr_cyc   = wr_cyc + 1;
            @(posedge t2_wr_clk);
          end
          @(negedge t2_wr_clk); t2_wr_en = 1'b0;
        end
        begin
          while ((k == 0) ? (rd_cyc < 350) : (wr_cyc < ((k == 1) ? 350 : 800))) begin
            @(negedge t2_rd_clk);
            t2_rd_en = ($urandom_range(99, 0) < 90);
            rd_cyc   = rd_cyc + 1;
            @(posedge t2_rd_clk);
          end
          @(negedge t2_rd_clk); t2_rd_en = 1'b0;
        end
      join

      // Drain remaining words cleanly
      repeat (6) @(posedge t2_rd_clk);
      for (i = 0; i < 100 && (!t2_empty || t2_exp_q.size() > 0); i = i + 1) begin
        @(negedge t2_rd_clk);
        t2_rd_en = !t2_empty;
        @(posedge t2_rd_clk);
      end
      @(negedge t2_rd_clk); t2_rd_en = 1'b0;
      repeat (4) @(posedge t2_wr_clk);
      repeat (4) @(posedge t2_rd_clk);
      `E2E_CHECK_EQ("T5_ADV_02", t2_exp_q.size(), 0, "t2 queue drained")
      `E2E_CHECK_EQ("T5_ADV_02", t2_wr_occ, 3'd0, "t2 wr_occ==0")
      `E2E_CHECK_EQ("T5_ADV_02", t2_rd_occ, 3'd0, "t2 rd_occ==0")
      `E2E_CHECK_EQ("T5_ADV_02", t2_empty, 1'b1, "t2 empty==1")
    end
    `E2E_CHECK("T5_ADV_02", t2_wr_acc_total >= 1000, "t2 >= 1000 accepted txns")
    t2_sb_en = 1'b0;
    `E2E_PASS("T5_ADV_02")

    // ------------------------------------------------------------------------
    // T5_ADV_03: async_fifo mid-op dual reset + staggered reset releases
    // ------------------------------------------------------------------------
    t3_sb_en = 1'b0; t3_wr_rst_n = 1'b0; t3_rd_rst_n = 1'b0; t3_wr_en = 1'b0; t3_rd_en = 1'b0;
    t3_exp_q.delete();
    repeat (4) @(posedge clk_100); repeat (4) @(posedge t3_rd_clk);
    @(negedge clk_100); t3_wr_rst_n = 1'b1; t3_rd_rst_n = 1'b1; t3_sb_en = 1'b1;
    repeat (4) @(posedge clk_100); repeat (4) @(posedge t3_rd_clk);

    // Fill 8 words, read 2 words
    for (i = 0; i < 8; i = i + 1) begin
      @(negedge clk_100); t3_wr_en = 1'b1; t3_din = 8'(8'h30 + i);
      @(posedge clk_100);
    end
    @(negedge clk_100); t3_wr_en = 1'b0;
    repeat (5) @(posedge t3_rd_clk);
    for (i = 0; i < 2; i = i + 1) begin
      @(negedge t3_rd_clk); t3_rd_en = 1'b1;
      @(posedge t3_rd_clk);
    end
    // Keep wr_en=1 AND rd_en=1 active while FIFO is non-empty and assert dual async reset
    @(negedge clk_100); t3_wr_en = 1'b1; t3_din = 8'hEE;
    #2;
    t3_sb_en = 1'b0;
    t3_wr_rst_n = 1'b0; t3_rd_rst_n = 1'b0;
    t3_exp_q.delete();
    repeat (3) @(posedge clk_100);
    repeat (3) @(posedge t3_rd_clk);
    t3_wr_en = 1'b0; t3_rd_en = 1'b0;
    #1;
    `E2E_CHECK_EQ("T5_ADV_03", t3_full, 1'b0, "post-reset full==0")
    `E2E_CHECK_EQ("T5_ADV_03", t3_af, 1'b0, "post-reset af==0")
    `E2E_CHECK_EQ("T5_ADV_03", t3_wr_occ, 5'd0, "post-reset wr_occ==0")
    `E2E_CHECK_EQ("T5_ADV_03", t3_empty, 1'b1, "post-reset empty==1")
    `E2E_CHECK_EQ("T5_ADV_03", t3_ae, 1'b1, "post-reset ae==1")
    `E2E_CHECK_EQ("T5_ADV_03", t3_rd_occ, 5'd0, "post-reset rd_occ==0")
    `E2E_CHECK_EQ("T5_ADV_03", t3_dout, 8'h00, "post-reset dout==0")

    // Staggered (a): wr_rst_n released 15 wr_clk cycles before rd_rst_n while writing 4 words
    @(negedge clk_100); t3_wr_rst_n = 1'b1; t3_sb_en = 1'b1;
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge clk_100); t3_wr_en = 1'b1; t3_din = 8'(8'hA1 + i);
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_03", t3_empty, 1'b1, "stag-a rd_rst_n=0 empty==1")
      `E2E_CHECK_EQ("T5_ADV_03", t3_rd_occ, 5'd0, "stag-a rd_rst_n=0 rd_occ==0")
      `E2E_CHECK_EQ("T5_ADV_03", t3_dout, 8'h00, "stag-a rd_rst_n=0 dout==0")
    end
    @(negedge clk_100); t3_wr_en = 1'b0;
    repeat (11) @(posedge clk_100);
    @(negedge t3_rd_clk); t3_rd_rst_n = 1'b1;
    repeat (6) @(posedge t3_rd_clk);
    // Drain the 4 words + run 200 fresh words
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge t3_rd_clk); t3_rd_en = 1'b1; @(posedge t3_rd_clk);
    end
    @(negedge t3_rd_clk); t3_rd_en = 1'b0;
    @(posedge t3_rd_clk); #1;
    `E2E_CHECK_EQ("T5_ADV_03", t3_exp_q.size(), 0, "stag-a 4 words drained")
    fork
      begin
        for (i = 0; i < 200; i = i + 1) begin
          @(negedge clk_100);
          while (t3_full) begin t3_wr_en = 1'b0; @(posedge clk_100); @(negedge clk_100); end
          t3_wr_en = 1'b1; t3_din = i[7:0];
          @(posedge clk_100);
        end
        @(negedge clk_100); t3_wr_en = 1'b0;
      end
      begin
        int r_done;
        r_done = 0;
        while (r_done < 200) begin
          @(negedge t3_rd_clk);
          t3_rd_en = !t3_empty;
          if (t3_rd_en) r_done = r_done + 1;
          @(posedge t3_rd_clk);
        end
        @(negedge t3_rd_clk); t3_rd_en = 1'b0;
      end
    join
    repeat (4) @(posedge t3_rd_clk);
    `E2E_CHECK_EQ("T5_ADV_03", t3_exp_q.size(), 0, "stag-a 200 words drained")

    // Staggered (b): dual reset while wr_en=1, rd_en=1, then rd_rst_n released 15 rd_clk cycles before wr_rst_n
    @(negedge clk_100); t3_wr_en = 1'b1; t3_din = 8'h55;
    @(negedge t3_rd_clk); t3_rd_en = 1'b1;
    #2;
    t3_sb_en = 1'b0;
    t3_wr_rst_n = 1'b0; t3_rd_rst_n = 1'b0;
    t3_exp_q.delete();
    repeat (3) @(posedge clk_100); repeat (3) @(posedge t3_rd_clk);
    t3_wr_en = 1'b0; t3_rd_en = 1'b0;
    @(negedge t3_rd_clk); t3_rd_rst_n = 1'b1; t3_sb_en = 1'b1;
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge t3_rd_clk); t3_rd_en = 1'b1;
      @(posedge t3_rd_clk); #1;
      `E2E_CHECK_EQ("T5_ADV_03", t3_empty, 1'b1, "stag-b wr_rst_n=0 empty==1")
      `E2E_CHECK_EQ("T5_ADV_03", t3_rd_occ, 5'd0, "stag-b wr_rst_n=0 rd_occ==0")
      `E2E_CHECK_EQ("T5_ADV_03", t3_dout, 8'h00, "stag-b no spurious reads")
    end
    @(negedge t3_rd_clk); t3_rd_en = 1'b0;
    repeat (11) @(posedge t3_rd_clk);
    @(negedge clk_100); t3_wr_rst_n = 1'b1;
    repeat (6) @(posedge clk_100);
    fork
      begin
        for (i = 0; i < 200; i = i + 1) begin
          @(negedge clk_100);
          while (t3_full) begin t3_wr_en = 1'b0; @(posedge clk_100); @(negedge clk_100); end
          t3_wr_en = 1'b1; t3_din = 8'(8'hC0 ^ i[7:0]);
          @(posedge clk_100);
        end
        @(negedge clk_100); t3_wr_en = 1'b0;
      end
      begin
        int r_done;
        r_done = 0;
        while (r_done < 200) begin
          @(negedge t3_rd_clk);
          t3_rd_en = !t3_empty;
          if (t3_rd_en) r_done = r_done + 1;
          @(posedge t3_rd_clk);
        end
        @(negedge t3_rd_clk); t3_rd_en = 1'b0;
      end
    join
    repeat (4) @(posedge t3_rd_clk);
    `E2E_CHECK_EQ("T5_ADV_03", t3_exp_q.size(), 0, "stag-b 200 words drained")
    t3_sb_en = 1'b0;
    `E2E_PASS("T5_ADV_03")

    // ------------------------------------------------------------------------
    // T5_ADV_04: synchronizer(64,5) & synchronizer(1,2) latency & async reset
    // ------------------------------------------------------------------------
    t4_rst64_n = 1'b0; t4_din64 = 64'h0;
    t4_rst1_n  = 1'b0; t4_din1  = 1'b0;
    repeat (4) @(posedge clk_100); #1;
    `E2E_CHECK_EQ("T5_ADV_04", t4_dout64, 64'h0, "sync64 reset==0")
    `E2E_CHECK_EQ("T5_ADV_04", t4_dout1, 1'b0, "sync1 reset==0")

    @(negedge clk_100); t4_rst64_n = 1'b1; t4_rst1_n = 1'b1;
    // Walking-1 and checkerboard exact 5-cycle latency
    begin
      logic [63:0] pats[6];
      logic [63:0] prev_pat;
      pats[0] = 64'h0000_0000_0000_0001;
      pats[1] = 64'h0000_0000_8000_0000;
      pats[2] = 64'h0000_0001_0000_0000;
      pats[3] = 64'h8000_0000_0000_0000;
      pats[4] = 64'hAAAA_AAAA_AAAA_AAAA;
      pats[5] = 64'h5555_5555_5555_5555;
      prev_pat = 64'h0;
      for (i = 0; i < 6; i = i + 1) begin
        // Return to 0 cleanly between patterns to verify exact 5-cycle arrival
        @(negedge clk_100); t4_din64 = 64'h0;
        repeat (5) @(posedge clk_100); #1;
        `E2E_CHECK_EQ("T5_ADV_04", t4_dout64, 64'h0, "sync64 cleared")
        @(negedge clk_100); t4_din64 = pats[i];
        repeat (4) begin
          @(posedge clk_100); #1;
          `E2E_CHECK_EQ("T5_ADV_04", t4_dout64, 64'h0, "sync64 STAGES-1 hold")
        end
        @(posedge clk_100); #1;
        `E2E_CHECK_EQ("T5_ADV_04", t4_dout64, pats[i], "sync64 exact 5-cycle match")
        prev_pat = pats[i];
      end
    end

    // Mid-stream async reset while pipe stages hold distinct values (64'hAAAA... in stage 2, 64'hFFFF... in stage 0)
    @(negedge clk_100); t4_din64 = 64'h0;
    repeat (5) @(posedge clk_100);
    @(negedge clk_100); t4_din64 = 64'hAAAA_AAAA_AAAA_AAAA;
    repeat (2) @(posedge clk_100);
    @(negedge clk_100); t4_din64 = 64'hFFFF_FFFF_FFFF_FFFF;
    @(posedge clk_100); #1; // Now stage 0 = FFFF..., stage 2 = AAAA...
    t4_rst64_n = 1'b0;
    #1;
    `E2E_CHECK_EQ("T5_ADV_04", t4_dout64, 64'h0, "sync64 immediate async reset==0")
    t4_din64 = 64'hDEAD_BEEF_CAFE_BABE;
    repeat (2) @(posedge clk_100); #1;
    `E2E_CHECK_EQ("T5_ADV_04", t4_dout64, 64'h0, "sync64 held in reset==0")
    @(negedge clk_100); t4_din64 = 64'h0; t4_rst64_n = 1'b1;
    repeat (6) begin
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_04", t4_dout64, 64'h0, "sync64 zero stale leakage")
    end

    // WIDTH=1, STAGES=2 latency & async reset
    @(negedge clk_100); t4_din1 = 1'b1;
    @(posedge clk_100); #1; `E2E_CHECK_EQ("T5_ADV_04", t4_dout1, 1'b0, "sync1 cycle 1==0")
    @(posedge clk_100); #1; `E2E_CHECK_EQ("T5_ADV_04", t4_dout1, 1'b1, "sync1 cycle 2==1")
    #1; t4_rst1_n = 1'b0; #1;
    `E2E_CHECK_EQ("T5_ADV_04", t4_dout1, 1'b0, "sync1 immediate async reset==0")
    @(negedge clk_100); t4_din1 = 1'b0; t4_rst1_n = 1'b1;
    repeat (4) begin
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_04", t4_dout1, 1'b0, "sync1 zero stale leakage")
    end
    `E2E_PASS("T5_ADV_04")

    // ------------------------------------------------------------------------
    // T5_ADV_05: apb_fifo_slave(ADDR_WIDTH=12, FIFO_DEPTH=2) + 256-byte R/W sweep
    // ------------------------------------------------------------------------
    t5_presetn = 1'b0; t5_psel = 1'b0; t5_penable = 1'b0; t5_pwrite = 1'b0;
    repeat (4) @(posedge t5_pclk);
    @(negedge t5_pclk); t5_presetn = 1'b1;
    repeat (4) @(posedge t5_pclk);

    t5_apb_txn("T5_ADV_05", 1'b0, 12'h01C, 32'h0, r0, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_05", r0, 32'h0701_0208, "FIFO_INFO 2x8")
    t5_apb_txn("T5_ADV_05", 1'b0, 12'h004, 32'h0, r0, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_05", r0, 32'd2, "SYNC_COUNT==2")
    // Upper-address non-aliasing
    t5_apb_txn("T5_ADV_05", 1'b0, 12'h100, 32'h0, r0, 1'b1);
    t5_apb_txn("T5_ADV_05", 1'b1, 12'h114, 32'h0000_0007, r0, 1'b1);
    `E2E_CHECK_EQ("T5_ADV_05", t5_ctrl, 32'h0, "ctrl_reg unmutated by 0x114")

    // Exhaustive 256-byte sweep 0x00..0xFF for both read and write
    for (i = 0; i < 256; i = i + 1) begin
      bit is_valid_rd, is_valid_wr;
      is_valid_rd = ((i == 8'h00) || (i == 8'h04) || (i == 8'h08) || (i == 8'h0C) ||
                     (i == 8'h10) || (i == 8'h14) || (i == 8'h18) || (i == 8'h1C) || (i == 8'h20));
      is_valid_wr = (i == 8'h14);
      t5_apb_txn("T5_ADV_05", 1'b0, 12'(i), 32'h0, r0, !is_valid_rd);
      t5_apb_txn("T5_ADV_05", 1'b1, 12'(i), 32'h0000_0005, r0, !is_valid_wr);
      if (is_valid_wr) begin
        `E2E_CHECK_EQ("T5_ADV_05", t5_ctrl, 32'd5, "0x14 write updated ctrl")
      end else begin
        `E2E_CHECK_EQ("T5_ADV_05", t5_ctrl, (i < 8'h14) ? 32'd0 : 32'd5, "ctrl preserved across sweep")
      end
    end
    `E2E_PASS("T5_ADV_05")

    // ------------------------------------------------------------------------
    // T5_ADV_06: APB back-to-back zero-IDLE sequence & mid-txn PRESETn=0
    // ------------------------------------------------------------------------
    t6_presetn = 1'b0; t6_psel = 1'b0; t6_penable = 1'b0; t6_pwrite = 1'b0;
    repeat (4) @(posedge t5_pclk);
    @(negedge t5_pclk); t6_presetn = 1'b1;
    repeat (4) @(posedge t5_pclk);

    // Continuous PSEL=1 back-to-back sequence (0 IDLE cycles between txns)
    t6_apb_b2b("T5_ADV_06", 1'b1, 8'h14, 32'h0000_0005, r0, 1'b0, 1'b1); // write 5
    t6_apb_b2b("T5_ADV_06", 1'b0, 8'h14, 32'h0, r0, 1'b0, 1'b1); `E2E_CHECK_EQ("T5_ADV_06", r0, 32'd5, "RAW 0x14==5")
    t6_apb_b2b("T5_ADV_06", 1'b1, 8'h00, 32'h0000_000A, r0, 1'b1, 1'b1); // RO write err
    t6_apb_b2b("T5_ADV_06", 1'b0, 8'h15, 32'h0, r0, 1'b1, 1'b1); // unaligned read err
    t6_apb_b2b("T5_ADV_06", 1'b1, 8'hFF, 32'h0000_0001, r0, 1'b1, 1'b1); // unmapped write err
    t6_apb_b2b("T5_ADV_06", 1'b0, 8'h14, 32'h0, r0, 1'b0, 1'b1); `E2E_CHECK_EQ("T5_ADV_06", r0, 32'd5, "0x14 intact==5")
    t6_apb_b2b("T5_ADV_06", 1'b0, 8'h1C, 32'h0, r0, 1'b0, 1'b1); `E2E_CHECK_EQ("T5_ADV_06", r0, 32'h0701_1008, "0x1C info")
    t6_apb_b2b("T5_ADV_06", 1'b1, 8'h14, 32'h0000_0002, r0, 1'b0, 1'b1); // write 2
    t6_apb_b2b("T5_ADV_06", 1'b1, 8'h14, 32'hFFFF_FFF8, r0, 1'b0, 1'b1); // masked to 0
    t6_apb_b2b("T5_ADV_06", 1'b0, 8'h14, 32'h0, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T5_ADV_06", r0, 32'd0, "0x14 masked==0")

    // Aborted valid 0x14 SETUP
    @(negedge t5_pclk); t6_psel = 1'b1; t6_penable = 1'b0; t6_pwrite = 1'b1; t6_paddr = 8'h14; t6_pwdata = 32'h0000_0007;
    @(posedge t5_pclk); `E2E_CHECK_EQ("T5_ADV_06", t6_pslverr, 1'b0, "abort SETUP PSLVERR==0")
    @(negedge t5_pclk); t6_psel = 1'b0; t6_penable = 1'b0; t6_pwrite = 1'b0;
    @(posedge t5_pclk);
    `E2E_CHECK_EQ("T5_ADV_06", t6_pslverr, 1'b0, "post-abort IDLE PSLVERR==0")
    `E2E_CHECK_EQ("T5_ADV_06", t6_ctrl, 32'd0, "aborted write did not latch")

    // Mid-SETUP PRESETn=0
    @(negedge t5_pclk); t6_psel = 1'b1; t6_penable = 1'b0; t6_pwrite = 1'b1; t6_paddr = 8'h14; t6_pwdata = 32'h0000_0007;
    #2; t6_presetn = 1'b0;
    #1;
    `E2E_CHECK_EQ("T5_ADV_06", t6_ctrl, 32'h0, "mid-SETUP reset ctrl==0")
    `E2E_CHECK_EQ("T5_ADV_06", t6_prdata, 32'h0, "mid-SETUP reset PRDATA==0")
    `E2E_CHECK_EQ("T5_ADV_06", t6_pslverr, 1'b0, "mid-SETUP reset PSLVERR==0")
    `E2E_CHECK_EQ("T5_ADV_06", t6_pready, 1'b1, "mid-SETUP reset PREADY==1")
    @(negedge t5_pclk); t6_psel = 1'b0; t6_penable = 1'b0; t6_pwrite = 1'b0;
    repeat (2) @(posedge t5_pclk);
    @(negedge t5_pclk); t6_presetn = 1'b1;
    t6_apb_b2b("T5_ADV_06", 1'b0, 8'h14, 32'h0, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_06", r0, 32'd0, "post-SETUP-reset 0x14==0")

    // Mid-ACCESS PRESETn=0
    @(negedge t5_pclk); t6_psel = 1'b1; t6_penable = 1'b0; t6_pwrite = 1'b1; t6_paddr = 8'h14; t6_pwdata = 32'h0000_0007;
    @(posedge t5_pclk);
    @(negedge t5_pclk); t6_penable = 1'b1;
    #2; t6_presetn = 1'b0;
    #1;
    `E2E_CHECK_EQ("T5_ADV_06", t6_ctrl, 32'h0, "mid-ACCESS reset ctrl==0")
    `E2E_CHECK_EQ("T5_ADV_06", t6_prdata, 32'h0, "mid-ACCESS reset PRDATA==0")
    `E2E_CHECK_EQ("T5_ADV_06", t6_pslverr, 1'b0, "mid-ACCESS reset PSLVERR==0")
    `E2E_CHECK_EQ("T5_ADV_06", t6_pready, 1'b1, "mid-ACCESS reset PREADY==1")
    @(negedge t5_pclk); t6_psel = 1'b0; t6_penable = 1'b0; t6_pwrite = 1'b0;
    repeat (2) @(posedge t5_pclk);
    @(negedge t5_pclk); t6_presetn = 1'b1;
    t6_apb_b2b("T5_ADV_06", 1'b0, 8'h14, 32'h0, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_06", r0, 32'd0, "post-ACCESS-reset 0x14==0")
    `E2E_PASS("T5_ADV_06")

    // ------------------------------------------------------------------------
    // T5_ADV_07: APB dynamic mid-handshake clock freeze & staggered reset release
    // ------------------------------------------------------------------------
    t7_wr_clk_en = 1'b1; t7_rd_clk_en = 1'b1;
    t7_presetn = 1'b0; t7_wr_rst_n = 1'b0; t7_rd_rst_n = 1'b0;
    t7_af_wr_en = 1'b0; t7_af_rd_en = 1'b0; t7_psel = 1'b0; t7_penable = 1'b0;
    repeat (4) @(posedge t5_pclk);
    // (a) Release PRESETn 20 cycles before wr_rst_n while polling
    @(negedge t5_pclk); t7_presetn = 1'b1;
    for (i = 0; i < 4; i = i + 1) begin
      t7_apb_read("T5_ADV_07", 8'h08, r0); `E2E_CHECK_EQ("T5_ADV_07", r0, 32'h0A, "stag ASYNC_STATUS==0x0A")
      t7_apb_read("T5_ADV_07", 8'h0C, r0); `E2E_CHECK_EQ("T5_ADV_07", r0, 32'd0, "stag wr_cnt==0")
      t7_apb_read("T5_ADV_07", 8'h10, r0); `E2E_CHECK_EQ("T5_ADV_07", r0, 32'd0, "stag rd_cnt==0")
      t7_apb_read("T5_ADV_07", 8'h18, r0); `E2E_CHECK_EQ("T5_ADV_07", r0, 32'd0, "stag err==0")
      t7_apb_read("T5_ADV_07", 8'h20, r0); `E2E_CHECK_EQ("T5_ADV_07", r0, 32'd0, "stag demo==0")
    end
    // Release wr_rst_n 20 cycles before rd_rst_n, push 5 words
    @(negedge t7_wr_clk); t7_wr_rst_n = 1'b1;
    for (i = 0; i < 5; i = i + 1) begin
      @(negedge t7_wr_clk); t7_af_wr_en = 1'b1; t7_af_din = 8'(8'hD0 + i);
      @(posedge t7_wr_clk);
    end
    @(negedge t7_wr_clk); t7_af_wr_en = 1'b0;
    for (i = 0; i < 7; i = i + 1) begin
      t7_apb_read("T5_ADV_07", 8'h08, r0);
      `E2E_CHECK_EQ("T5_ADV_07", r0[1], 1'b1, "rd_rst_n=0 empty==1")
      `E2E_CHECK_EQ("T5_ADV_07", r0[3], 1'b1, "rd_rst_n=0 ae==1")
      t7_apb_read("T5_ADV_07", 8'h10, r1);
      `E2E_CHECK_EQ("T5_ADV_07", r1, 32'd0, "rd_rst_n=0 rd_cnt==0")
    end
    t7_apb_read("T5_ADV_07", 8'h0C, r0);
    `E2E_CHECK_EQ("T5_ADV_07", r0, 32'd5, "wr_cnt converged to 5")
    // Release rd_rst_n -> wait sync -> verify rd_cnt==5
    @(negedge t7_rd_clk); t7_rd_rst_n = 1'b1;
    repeat (12) @(posedge t5_pclk);
    t7_apb_read("T5_ADV_07", 8'h10, r0);
    `E2E_CHECK_EQ("T5_ADV_07", r0, 32'd5, "rd_cnt converged to 5")

    // (b) Dynamic mid-handshake clock freeze during active traffic
    fork
      begin
        for (i = 0; i < 40; i = i + 1) begin
          @(negedge t7_wr_clk); t7_af_wr_en = !t7_af_full; t7_af_din = i[7:0];
          @(posedge t7_wr_clk);
        end
        @(negedge t7_wr_clk); t7_af_wr_en = 1'b0;
      end
      begin
        for (i = 0; i < 20; i = i + 1) begin
          @(negedge t7_rd_clk); t7_af_rd_en = !t7_af_empty;
          @(posedge t7_rd_clk);
        end
        @(negedge t7_rd_clk); t7_af_rd_en = 1'b0;
      end
      begin
        repeat (5) @(posedge t5_pclk);
        // Freeze wr_clk & rd_clk cleanly at low phase
        wait (t7_wr_clk == 1'b0); t7_wr_clk_en = 1'b0;
        wait (t7_rd_clk == 1'b0); t7_rd_clk_en = 1'b0;
        for (j = 0; j < 6; j = j + 1) begin
          t7_apb_read("T5_ADV_07", 8'h08, r0);
          t7_apb_read("T5_ADV_07", 8'h0C, r1); `E2E_CHECK("T5_ADV_07", r1 <= 32'd16, "frozen wr_occ <= 16")
          t7_apb_read("T5_ADV_07", 8'h10, r2); `E2E_CHECK("T5_ADV_07", r2 <= 32'd16, "frozen rd_occ <= 16")
          t7_apb_read("T5_ADV_07", 8'h18, r0);
          t7_apb_read("T5_ADV_07", 8'h20, r0);
        end
        // Resume clocks
        t7_wr_clk_en = 1'b1; t7_rd_clk_en = 1'b1;
      end
    join
    // Drain FIFO cleanly & check wr_occ == rd_occ == 0
    while (!t7_af_empty) begin
      @(negedge t7_rd_clk); t7_af_rd_en = 1'b1; @(posedge t7_rd_clk);
    end
    @(negedge t7_rd_clk); t7_af_rd_en = 1'b0;
    repeat (15) @(posedge t5_pclk);
    t7_apb_read("T5_ADV_07", 8'h0C, r1);
    t7_apb_read("T5_ADV_07", 8'h10, r2);
    `E2E_CHECK_EQ("T5_ADV_07", r1, 32'd0, "resumed wr_occ==0")
    `E2E_CHECK_EQ("T5_ADV_07", r2, 32'd0, "resumed rd_occ==0")
    `E2E_PASS("T5_ADV_07")

    // ------------------------------------------------------------------------
    // T5_ADV_08: Slow PCLK (10 MHz) vs fast rd_clk (100 MHz) atomic coherence
    // ------------------------------------------------------------------------
    // Phase 1: error_count increments 1..300 every rd_clk with test_running=1, test_pass=0, test_fail=1
    t8_rst_n = 1'b0; t8_psel = 1'b0; t8_penable = 1'b0; t8_pwrite = 1'b0;
    t8_err_cnt = 32'd0; t8_run = 1'b0; t8_pass = 1'b0; t8_fail = 1'b0;
    repeat (4) @(posedge t8_pclk);
    @(negedge t8_pclk); t8_rst_n = 1'b1;
    repeat (4) @(posedge t8_pclk);
    prev_err = 32'd0;
    fork
      begin
        for (i = 1; i <= 300; i = i + 1) begin
          @(negedge clk_100);
          t8_err_cnt = i;
          t8_run     = 1'b1;
          t8_pass    = 1'b0;
          t8_fail    = 1'b1;
          @(posedge clk_100);
        end
      end
      begin
        for (j = 0; j < 25; j = j + 1) begin
          t8_apb_read_hold("T5_ADV_08", 8'h20, r0, 1'b1);
          t8_apb_read_hold("T5_ADV_08", 8'h18, r1, 1'b1);
          t8_apb_read_hold("T5_ADV_08", 8'h20, r2, 1'b0);
          `E2E_CHECK("T5_ADV_08", !(r0[1] && r0[2]), "P1 pass & fail mutex")
          `E2E_CHECK("T5_ADV_08", r1 >= prev_err, "P1 err non-decreasing")
          prev_err = r1;
          if (r0 == r2) begin
            `E2E_CHECK("T5_ADV_08", (r1 > 32'd0) === (r0[2] == 1'b1), "P1 atomic err vs fail")
          end
        end
      end
    join

    // Phase 2: start with test_pass=1, test_fail=0, error_count=0 -> transition to test_pass=0, test_fail=1, error_count=1..200
    t8_rst_n = 1'b0; t8_err_cnt = 32'd0; t8_run = 1'b0; t8_pass = 1'b0; t8_fail = 1'b0;
    repeat (3) @(posedge t8_pclk);
    @(negedge t8_pclk); t8_rst_n = 1'b1;
    @(negedge clk_100); t8_run = 1'b1; t8_pass = 1'b1; t8_fail = 1'b0; t8_err_cnt = 32'd0;
    repeat (6) @(posedge t8_pclk);
    prev_err = 32'd0;
    fork
      begin
        repeat (5) @(posedge t8_pclk);
        for (i = 1; i <= 200; i = i + 1) begin
          @(negedge clk_100);
          t8_err_cnt = i;
          t8_pass    = 1'b0;
          t8_fail    = 1'b1;
          @(posedge clk_100);
        end
      end
      begin
        for (j = 0; j < 25; j = j + 1) begin
          t8_apb_read_hold("T5_ADV_08", 8'h20, r0, 1'b1);
          t8_apb_read_hold("T5_ADV_08", 8'h18, r1, 1'b1);
          t8_apb_read_hold("T5_ADV_08", 8'h20, r2, 1'b0);
          `E2E_CHECK("T5_ADV_08", !(r0[1] && r0[2]), "P2 pass & fail mutex")
          `E2E_CHECK("T5_ADV_08", r1 >= prev_err, "P2 err non-decreasing")
          prev_err = r1;
          if (r0 == r2) begin
            `E2E_CHECK("T5_ADV_08", (r1 > 32'd0) === (r0[2] == 1'b1), "P2 atomic err vs fail")
          end
        end
      end
    join
    repeat (4) @(posedge t8_pclk);
    t8_apb_read_hold("T5_ADV_08", 8'h20, r0, 1'b1);
    t8_apb_read_hold("T5_ADV_08", 8'h18, r1, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_08", r1, 32'd200, "P2 final err==200")
    `E2E_CHECK_EQ("T5_ADV_08", r0[2:1], 2'b10, "P2 final fail=1 pass=0")
    `E2E_PASS("T5_ADV_08")

    // ------------------------------------------------------------------------
    // T5_ADV_09: Extreme-width PG -> AF -> DC chains (1-bit & 32-bit)
    // ------------------------------------------------------------------------
    // 1-bit mode=0 and mode=1
    for (k = 0; k < 2; k = k + 1) begin
      c1_rst_n = 1'b0; c1_en = 1'b0; c1_mode = k[0];
      repeat (4) @(posedge clk_100); repeat (4) @(posedge t3_rd_clk);
      @(negedge clk_100); c1_rst_n = 1'b1; c1_en = 1'b1;
      for (i = 0; i < 300 && (c1_rd_cnt < 32'd64); i = i + 1) begin
        @(posedge t3_rd_clk);
      end
      @(posedge t3_rd_clk); #1;
      `E2E_CHECK("T5_ADV_09", c1_rd_cnt >= 32'd64, "1-bit rd_count >= 64")
      `E2E_CHECK_EQ("T5_ADV_09", c1_err_cnt, 32'd0, "1-bit err==0")
      `E2E_CHECK_EQ("T5_ADV_09", c1_pass, 1'b1, "1-bit test_pass==1")
      `E2E_CHECK_EQ("T5_ADV_09", c1_fail, 1'b0, "1-bit test_fail==0")
    end

    // 32-bit mode=0 and mode=1 + MSB/LSB fault injection
    for (k = 0; k < 2; k = k + 1) begin
      c32_rst_n = 1'b0; c32_en = 1'b0; c32_mode = k[0]; c32_fault_mask = 32'h0;
      repeat (4) @(posedge clk_100); repeat (4) @(posedge t3_rd_clk);
      @(negedge clk_100); c32_rst_n = 1'b1; c32_en = 1'b1;
      for (i = 0; i < 300 && (c32_rd_cnt < 32'd64); i = i + 1) begin
        @(posedge t3_rd_clk);
      end
      @(posedge t3_rd_clk); #1;
      `E2E_CHECK("T5_ADV_09", c32_rd_cnt >= 32'd64, "32-bit rd_count >= 64")
      `E2E_CHECK_EQ("T5_ADV_09", c32_err_cnt, 32'd0, "32-bit err==0")
      `E2E_CHECK_EQ("T5_ADV_09", c32_pass, 1'b1, "32-bit test_pass==1")
      `E2E_CHECK_EQ("T5_ADV_09", c32_fail, 1'b0, "32-bit test_fail==0")
    end

    // Inject single-bit MSB fault ([31]) on 32-bit chain
    flips_done = 0;
    while (flips_done < 1) begin
      @(negedge t3_rd_clk);
      if (c32_dc_rd_en && !c32_af_empty) begin
        @(posedge t3_rd_clk); #1;
        c32_fault_mask = 32'h8000_0000;
        flips_done = 1;
        @(posedge t3_rd_clk); #1;
        c32_fault_mask = 32'h0;
      end else @(posedge t3_rd_clk);
    end
    @(posedge t3_rd_clk); #1;
    `E2E_CHECK_EQ("T5_ADV_09", c32_err_cnt, 32'd1, "32-bit MSB fault err==1")
    `E2E_CHECK_EQ("T5_ADV_09", c32_fail, 1'b1, "32-bit MSB test_fail==1")
    `E2E_CHECK_EQ("T5_ADV_09", c32_pass, 1'b0, "32-bit MSB test_pass==0")

    // Reset, run mode=1, inject single-bit LSB fault ([0])
    c32_rst_n = 1'b0; c32_en = 1'b0; c32_mode = 1'b1; c32_fault_mask = 32'h0;
    repeat (4) @(posedge clk_100); repeat (4) @(posedge t3_rd_clk);
    @(negedge clk_100); c32_rst_n = 1'b1; c32_en = 1'b1;
    repeat (15) @(posedge t3_rd_clk);
    flips_done = 0;
    while (flips_done < 1) begin
      @(negedge t3_rd_clk);
      if (c32_dc_rd_en && !c32_af_empty) begin
        @(posedge t3_rd_clk); #1;
        c32_fault_mask = 32'h0000_0001;
        flips_done = 1;
        @(posedge t3_rd_clk); #1;
        c32_fault_mask = 32'h0;
      end else @(posedge t3_rd_clk);
    end
    @(posedge t3_rd_clk); #1;
    `E2E_CHECK_EQ("T5_ADV_09", c32_err_cnt, 32'd1, "32-bit LSB fault err==1")
    `E2E_CHECK_EQ("T5_ADV_09", c32_fail, 1'b1, "32-bit LSB test_fail==1")
    `E2E_CHECK_EQ("T5_ADV_09", c32_pass, 1'b0, "32-bit LSB test_pass==0")
    `E2E_PASS("T5_ADV_09")

    // ------------------------------------------------------------------------
    // T5_ADV_10: PG 1-cycle enable pulse + alternating full + DC test_running/off-by-one/late-fault
    // ------------------------------------------------------------------------
    // (a) 1-cycle enable pulse on PG -> wr_count == 0
    t10_pg_rst_n = 1'b0; t10_pg_en = 1'b0; t10_pg_mode = 1'b0; t10_pg_full = 1'b0;
    repeat (3) @(posedge clk_100);
    @(negedge clk_100); t10_pg_rst_n = 1'b1;
    @(posedge clk_100);
    @(negedge clk_100); t10_pg_en = 1'b1;
    @(posedge clk_100); #1;
    `E2E_CHECK_EQ("T5_ADV_10", t10_pg_wr_cnt, 32'd0, "1-cyc pulse cycle 1 wr_count==0")
    @(negedge clk_100); t10_pg_en = 1'b0;
    repeat (4) begin
      @(posedge clk_100); #1;
      `E2E_CHECK_EQ("T5_ADV_10", t10_pg_wr_cnt, 32'd0, "1-cyc pulse wr_count stays 0")
      `E2E_CHECK_EQ("T5_ADV_10", t10_pg_wr_en, 1'b0, "1-cyc pulse wr_en==0")
    end

    // (b) Alternating full=0,1,0,1 on PG -> collect 20 words
    t10_q.delete();
    t10_pg_rst_n = 1'b0; t10_pg_en = 1'b0; t10_pg_mode = 1'b1; t10_pg_full = 1'b0;
    repeat (3) @(posedge clk_100);
    @(negedge clk_100); t10_pg_rst_n = 1'b1; t10_pg_en = 1'b1;
    i = 0;
    while (t10_q.size() < 20) begin
      @(negedge clk_100);
      t10_pg_full = i[0];
      #1;
      if (t10_pg_full) `E2E_CHECK_EQ("T5_ADV_10", t10_pg_wr_en, 1'b0, "pg wr_en==0 when full==1")
      @(posedge clk_100);
      if (t10_pg_wr_en && !t10_pg_full) t10_q.push_back(t10_pg_din);
      #1;
      `E2E_CHECK_EQ("T5_ADV_10", t10_pg_wr_cnt, t10_q.size(), "pg wr_count exact")
      i = i + 1;
    end
    @(negedge clk_100); t10_pg_en = 1'b0;

    // Alternating enable/empty on DC (PASS_MIN_COUNT=16)
    t10_dc_rst_n = 1'b0; t10_dc_en = 1'b0; t10_dc_mode = 1'b1; t10_dc_empty = 1'b1; t10_dc_dout = 8'h0;
    repeat (3) @(posedge clk_100);
    @(negedge clk_100); t10_dc_rst_n = 1'b1;
    checked_running_on_drop = 1'b0;
    begin
      bit         pend_v;
      logic [7:0] pend_d;
      pend_v = 1'b0;
      pend_d = 8'h00;
      i = 0; j = 0;
      while (i < 20) begin
        @(negedge clk_100);
        if (pend_v) t10_dc_dout = pend_d;
        if (t10_q.size() == 0) begin
          t10_dc_en = 1'b0; t10_dc_empty = 1'b1;
        end else if (pend_v && (i == 3)) begin
          // Drop enable on exact arrival cycle of rd_valid_d1==1
          t10_dc_en = 1'b0; t10_dc_empty = 1'b0;
        end else if ((j % 4) == 2) begin
          t10_dc_en = 1'b1; t10_dc_empty = 1'b1; // empty stall
        end else if ((j % 4) == 3) begin
          t10_dc_en = 1'b0; t10_dc_empty = 1'b0; // enable pause
        end else begin
          t10_dc_en = 1'b1; t10_dc_empty = 1'b0; // active read
        end
        #1;
        exp_rd_ok = (t10_dc_rd_en && !t10_dc_empty);
        @(posedge clk_100); #1;
        if (pend_v) begin
          if (!t10_dc_en) begin
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_run, 1'b1, "dc test_running==1 when enable=0 & rd_valid_d1=1")
            checked_running_on_drop = 1'b1;
          end
          i = i + 1;
          if (i == 15) begin
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_rd_cnt, 32'd15, "dc rd_count==15")
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_pass, 1'b0, "dc test_pass==0 at 15 (off-by-one)")
          end else if (i == 16) begin
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_rd_cnt, 32'd16, "dc rd_count==16")
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_pass, 1'b1, "dc test_pass==1 at 16")
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_fail, 1'b0, "dc test_fail==0 at 16")
          end else if (i == 20) begin
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_rd_cnt, 32'd20, "dc rd_count==20")
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_err_cnt, 32'd1, "dc late fault err==1")
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_fail, 1'b1, "dc late fault fail==1")
            `E2E_CHECK_EQ("T5_ADV_10", t10_dc_pass, 1'b0, "dc late fault pass dropped 1->0")
          end
        end
        if (exp_rd_ok) begin
          pend_v = 1'b1;
          pend_d = (t10_q.size() == 1) ? (t10_q.pop_front() ^ 8'h01) : t10_q.pop_front();
        end else begin
          pend_v = 1'b0;
        end
        j = j + 1;
      end
    end
    `E2E_CHECK("T5_ADV_10", checked_running_on_drop, "verified test_running on enable drop")
    `E2E_PASS("T5_ADV_10")

    // ------------------------------------------------------------------------
    // T5_ADV_11: Full APB demo chain -> test_pass==1 -> 2 late bit-flips -> soft_reset -> pass
    // ------------------------------------------------------------------------
    t11_rst_n = 1'b0; t11_fault_en = 1'b0;
    t11_psel = 1'b0; t11_penable = 1'b0; t11_pwrite = 1'b0;
    repeat (4) @(posedge t5_pclk); repeat (4) @(posedge clk_100); repeat (4) @(posedge t3_rd_clk);
    @(negedge t5_pclk); t11_rst_n = 1'b1;
    repeat (8) @(posedge t5_pclk);

    apb_write("T5_ADV_11", 8'h14, 32'h0000_0005, 1'b0); // enable + LFSR
    r1 = 32'h0;
    for (i = 0; i < 600 && (r1[1] !== 1'b1); i = i + 1) begin
      repeat (2) @(posedge t5_pclk);
      apb_read("T5_ADV_11", 8'h20, r1, 1'b0, 1'b0);
    end
    apb_read("T5_ADV_11", 8'h18, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_11", r1[1], 1'b1, "pre-fault test_pass==1")
    `E2E_CHECK_EQ("T5_ADV_11", r1[2], 1'b0, "pre-fault test_fail==0")
    `E2E_CHECK_EQ("T5_ADV_11", r0, 32'd0, "pre-fault err==0")

    // Inject 2 late bit-flips AFTER test_pass==1
    flips_done = 0;
    while (flips_done < 2) begin
      @(negedge t3_rd_clk);
      if (t11_dc_rd_en && !t11_af_empty) begin
        @(posedge t3_rd_clk); #1;
        t11_fault_en = 1'b1;
        flips_done = flips_done + 1;
        @(posedge t3_rd_clk); #1;
        t11_fault_en = 1'b0;
      end else @(posedge t3_rd_clk);
    end
    repeat (12) @(posedge t5_pclk);
    apb_read("T5_ADV_11", 8'h20, r1, 1'b0, 1'b0);
    apb_read("T5_ADV_11", 8'h18, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_11", r1[1], 1'b0, "post-fault test_pass dropped 1->0")
    `E2E_CHECK_EQ("T5_ADV_11", r1[2], 1'b1, "post-fault test_fail latched 1")
    `E2E_CHECK_EQ("T5_ADV_11", r0, 32'd2, "post-fault err==2")

    // Soft-reset recovery via 0x14 (3'h7 -> 3'h5)
    apb_write("T5_ADV_11", 8'h14, 32'h0000_0007, 1'b0);
    repeat (12) @(posedge t5_pclk);
    apb_write("T5_ADV_11", 8'h14, 32'h0000_0005, 1'b0);
    r1 = 32'h0;
    for (i = 0; i < 600 && (r1[1] !== 1'b1); i = i + 1) begin
      repeat (2) @(posedge t5_pclk);
      apb_read("T5_ADV_11", 8'h20, r1, 1'b0, 1'b0);
    end
    apb_read("T5_ADV_11", 8'h18, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T5_ADV_11", r1[1], 1'b1, "recovered test_pass==1")
    `E2E_CHECK_EQ("T5_ADV_11", r1[2], 1'b0, "recovered test_fail==0")
    `E2E_CHECK_EQ("T5_ADV_11", r0, 32'd0, "recovered err==0")
    `E2E_PASS("T5_ADV_11")

    // ------------------------------------------------------------------------
    // T5_ADV_12: top_module opaque-box SW[1] fault injection & KEY[1] recovery
    // ------------------------------------------------------------------------
    top_reset(18'h00001, 4'b1111); // Counter mode
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_12", LEDR[6], 1'b1, "initial pass==1")
    // Flip SW[1]=1 mid-run without soft-clear
    @(negedge CLOCK_50); SW = 18'h00003;
    repeat (80) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_12", LEDR[5], 1'b1, "fault LEDR[5] error_detected==1")
    `E2E_CHECK_EQ("T5_ADV_12", LEDR[7], 1'b1, "fault LEDR[7] test_fail==1")
    `E2E_CHECK_EQ("T5_ADV_12", LEDR[6], 1'b0, "fault LEDR[6] test_pass==0")
    `E2E_CHECK_EQ("T5_ADV_12", LEDG[1], 1'b0, "fault LEDG[1] test_pass==0")
    hn0 = hex7seg_to_nibble(HEX0); hn1 = hex7seg_to_nibble(HEX1);
    `E2E_CHECK("T5_ADV_12", hn0 != 5'h1F && hn1 != 5'h1F, "fault HEX1:0 valid")
    `E2E_CHECK("T5_ADV_12", {HEX1, HEX0} !== {7'h40, 7'h40}, "fault HEX1:0 non-zero")

    // Recover via KEY[1]=0 (5 CLOCK_50 cycles = 100 ns)
    @(negedge CLOCK_50); KEY = 4'b1101;
    repeat (5) @(posedge CLOCK_50);
    @(negedge CLOCK_50); KEY = 4'b1111;
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) @(posedge CLOCK_50);
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_12", LEDR[6], 1'b1, "recovered LEDR[6]==1")
    `E2E_CHECK_EQ("T5_ADV_12", LEDG[1], 1'b1, "recovered LEDG[1]==1")
    `E2E_CHECK_EQ("T5_ADV_12", LEDR[5], 1'b0, "recovered LEDR[5]==0")
    `E2E_CHECK_EQ("T5_ADV_12", LEDR[7], 1'b0, "recovered LEDR[7]==0")
    `E2E_CHECK_EQ("T5_ADV_12", HEX1, 7'h40, "recovered HEX1==0")
    `E2E_CHECK_EQ("T5_ADV_12", HEX0, 7'h40, "recovered HEX0==0")
    `E2E_PASS("T5_ADV_12")

    // ------------------------------------------------------------------------
    // T5_ADV_13: top_module HEX7:HEX6 0x7F->0x80 & 0xFF->0x00 rollover + SW[17:4]/KEY[2] invariance
    // ------------------------------------------------------------------------
    top_reset(18'h3FFF1, 4'b1011); // SW[17:4]=14'h3FFF, SW[0]=1, KEY[2]=0
    saw_7f = 1'b0; saw_80 = 1'b0; saw_ff = 1'b0; saw_00_after_ff = 1'b0;
    for (i = 0; i < 750; i = i + 1) begin
      @(posedge CLOCK_50);
      hn6 = hex7seg_to_nibble(HEX6);
      hn7 = hex7seg_to_nibble(HEX7);
      `E2E_CHECK("T5_ADV_13", hn6 != 5'h1F && hn7 != 5'h1F, "HEX7:6 valid 7-seg")
      cur_cnt = {hn7[3:0], hn6[3:0]};
      if (cur_cnt == 8'h7F) saw_7f = 1'b1;
      if (saw_7f && cur_cnt == 8'h80) saw_80 = 1'b1;
      if (saw_80 && cur_cnt == 8'hFF) saw_ff = 1'b1;
      if (saw_ff && cur_cnt == 8'h00) saw_00_after_ff = 1'b1;
    end
    `E2E_CHECK_EQ("T5_ADV_13", LEDR[6], 1'b1, "rollover test_pass==1")
    `E2E_CHECK_EQ("T5_ADV_13", LEDR[5], 1'b0, "rollover error_detected==0")
    `E2E_CHECK_EQ("T5_ADV_13", LEDR[7], 1'b0, "rollover test_fail==0")
    `E2E_CHECK("T5_ADV_13", saw_7f && saw_80 && saw_ff && saw_00_after_ff, "observed 7F->80 & FF->00 rollover")
    `E2E_PASS("T5_ADV_13")

    // ------------------------------------------------------------------------
    // T5_ADV_14: Simultaneous KEY[3]=0 + KEY[1]=0 & SW[1] fault + 2-cyc KEY[0]=0 relock
    // ------------------------------------------------------------------------
    // (a) Simultaneous KEY[3]=0 (freeze HEX) + KEY[1]=0 (soft-clear)
    top_reset(18'h00001, 4'b1111);
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[6], 1'b1, "part-a initial pass==1")
    @(negedge CLOCK_50); KEY = 4'b0111; // KEY[3]=0 freeze HEX
    repeat (4) @(posedge CLOCK_50);
    fh0 = HEX0; fh1 = HEX1; fh2 = HEX2; fh3 = HEX3; fh4 = HEX4; fh5 = HEX5; fh6 = HEX6; fh7 = HEX7;
    // Assert KEY[3]=0 AND KEY[1]=0 simultaneously
    @(negedge CLOCK_50); KEY = 4'b0101; SW = 18'h00000;
    for (i = 0; i < 16; i = i + 1) begin
      @(posedge CLOCK_50);
      `E2E_CHECK_EQ("T5_ADV_14", {HEX7,HEX6,HEX5,HEX4,HEX3,HEX2,HEX1,HEX0}, {fh7,fh6,fh5,fh4,fh3,fh2,fh1,fh0}, "HEX frozen during KEY[3]&KEY[1]")
    end
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[6], 1'b0, "LEDR[6]==0 live while HEX frozen")
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[1], 1'b1, "LEDR[1]==1 live while HEX frozen")
    // Unfreeze KEY[3]=1 -> HEX snaps to 00
    @(negedge CLOCK_50); KEY = 4'b1111;
    repeat (12) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_14", {HEX7,HEX6,HEX5,HEX4,HEX3,HEX2,HEX1,HEX0}, {8{7'h40}}, "HEX snapped to 00 on unfreeze")

    // (b) Inject SW[1] fault, then 2-cycle KEY[0]=0 global reset (40 ns) -> PLL relock & pass
    @(negedge CLOCK_50); SW = 18'h00001;
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[6], 1'b1, "part-b pre-fault pass==1")
    @(negedge CLOCK_50); SW = 18'h00003;
    repeat (80) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[5], 1'b1, "part-b fault LEDR[5]==1")
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[7], 1'b1, "part-b fault LEDR[7]==1")

    // Short 2-cycle KEY[0]=0 reset (40 ns)
    @(negedge CLOCK_50); SW = 18'h00001; KEY = 4'b1110;
    repeat (2) @(posedge CLOCK_50);
    @(negedge CLOCK_50); KEY = 4'b1111;
    for (i = 0; i < 200 && (LEDG[0] !== 1'b1); i = i + 1) @(posedge CLOCK_50);
    `E2E_CHECK("T5_ADV_14", LEDG[0] === 1'b1, "PLL relocked < 200 cycles after 2-cyc KEY[0]=0")
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) @(posedge CLOCK_50);
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[6], 1'b1, "part-b recovered LEDR[6]==1")
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[5], 1'b0, "part-b recovered LEDR[5]==0")
    `E2E_CHECK_EQ("T5_ADV_14", LEDR[7], 1'b0, "part-b recovered LEDR[7]==0")
    `E2E_PASS("T5_ADV_14")

    `E2E_SUMMARY("Tier 5 Adversarial E2E", 14)
    $finish;
  end
endmodule
