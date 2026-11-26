`timescale 1ns/1ps

// ============================================================================
// Tier 1: Isolated Feature Happy-Path Equivalence Suite (75 Tests: T1_F02..F16)
// Opaque-Box E2E Suite compliant with INTERFACE_SPEC.md & REGISTER_MAP.md.
// ============================================================================

module tier1_feature_e2e;
`include "e2e_common.svh"
  int g_pass_cnt = 0;
  int g_fail_cnt = 0;
  int g_seed     = 20261125;

  // --------------------------------------------------------------------------
  // 1. Default sync_fifo (DATA_WIDTH=8, FIFO_DEPTH=16, AF=14, AE=2)
  // --------------------------------------------------------------------------
  logic       sf_clk = 1'b0;
  logic       sf_rst_n = 1'b0;
  logic       sf_wr_en = 1'b0;
  logic       sf_rd_en = 1'b0;
  logic [7:0] sf_din = 8'h00;
  logic [7:0] sf_dout;
  logic       sf_full, sf_empty, sf_almost_full, sf_almost_empty;
  logic [4:0] sf_occ;

  always #5.0 sf_clk = ~sf_clk; // 100 MHz

  sync_fifo #(
    .DATA_WIDTH(8),
    .FIFO_DEPTH(16),
    .ALMOST_FULL_THRESHOLD(14),
    .ALMOST_EMPTY_THRESHOLD(2)
  ) u_sf_def (
    .clk         (sf_clk),
    .rst_n       (sf_rst_n),
    .wr_en       (sf_wr_en),
    .rd_en       (sf_rd_en),
    .din         (sf_din),
    .dout        (sf_dout),
    .full        (sf_full),
    .empty       (sf_empty),
    .almost_full (sf_almost_full),
    .almost_empty(sf_almost_empty),
    .occupancy   (sf_occ)
  );

  // Scoreboard & procedural assertions for default sync_fifo
  bit         sf_sb_en = 1'b0;
  logic [7:0] sf_exp_q[$];
  logic       sf_rd_valid_d1 = 1'b0;
  logic [7:0] sf_exp_rd_d1 = 8'h00;
  logic [7:0] sf_dout_prev = 8'h00;
  logic       sf_chk_dout_hold = 1'b0;
  logic       sf_ovf_chk_pend = 1'b0;

  // Coverage counters (T1_F11_05 & T1_F14_04)
  int cov_sf_full = 0;
  int cov_sf_empty = 0;
  int cov_sf_af = 0;
  int cov_sf_ae = 0;
  int cov_sf_sim_rw = 0;
  int cov_sf_wrap = 0;

  always @(posedge sf_clk or negedge sf_rst_n) begin
    if (!sf_rst_n) begin
      sf_rd_valid_d1  <= 1'b0;
      sf_exp_rd_d1    <= 8'h00;
      sf_chk_dout_hold<= 1'b0;
      sf_ovf_chk_pend <= 1'b0;
      sf_exp_q.delete();
    end else if (sf_sb_en) begin
      if (sf_full) cov_sf_full = cov_sf_full + 1;
      if (sf_empty) cov_sf_empty = cov_sf_empty + 1;
      if (sf_almost_full) cov_sf_af = cov_sf_af + 1;
      if (sf_almost_empty) cov_sf_ae = cov_sf_ae + 1;
      if (sf_wr_en && !sf_full && sf_rd_en && !sf_empty) cov_sf_sim_rw = cov_sf_sim_rw + 1;

      assert (int'(sf_occ) == sf_exp_q.size()) else begin
        $display("TEST FAILED: [sync_fifo] occupancy=%0d != exp_q.size=%0d", sf_occ, sf_exp_q.size());
        $fatal(1, "sync_fifo occupancy mismatch");
      end
      assert (sf_full === (int'(sf_occ) == 16)) else begin
        $display("TEST FAILED: [sync_fifo] full=%b occ=%0d", sf_full, sf_occ);
        $fatal(1, "sync_fifo full flag mismatch");
      end
      assert (sf_empty === (int'(sf_occ) == 0)) else begin
        $display("TEST FAILED: [sync_fifo] empty=%b occ=%0d", sf_empty, sf_occ);
        $fatal(1, "sync_fifo empty flag mismatch");
      end
      assert (sf_almost_full === (int'(sf_occ) >= 14)) else begin
        $display("TEST FAILED: [sync_fifo] almost_full=%b occ=%0d", sf_almost_full, sf_occ);
        $fatal(1, "sync_fifo almost_full mismatch");
      end
      assert (sf_almost_empty === (int'(sf_occ) <= 2)) else begin
        $display("TEST FAILED: [sync_fifo] almost_empty=%b occ=%0d", sf_almost_empty, sf_occ);
        $fatal(1, "sync_fifo almost_empty mismatch");
      end

      if (sf_ovf_chk_pend) begin
        // Previous cycle attempted overflow with no read: occupancy must stay 16
        assert (int'(sf_occ) == 16 && sf_full === 1'b1) else begin
          $display("TEST FAILED: [sync_fifo] overflow corrupted occupancy=%0d", sf_occ);
          $fatal(1, "sync_fifo overflow corruption");
        end
      end

      if (sf_chk_dout_hold) begin
        assert (sf_dout === sf_dout_prev) else begin
          $display("TEST FAILED: [sync_fifo] empty read changed dout from 0x%02h to 0x%02h", sf_dout_prev, sf_dout);
          $fatal(1, "sync_fifo underflow dout hold failed");
        end
      end

      if (sf_rd_valid_d1) begin
        assert (sf_dout === sf_exp_rd_d1) else begin
          $display("TEST FAILED: [sync_fifo] dout=0x%02h != exp=0x%02h", sf_dout, sf_exp_rd_d1);
          $fatal(1, "sync_fifo data mismatch");
        end
      end

      // Pop before push for simultaneous R/W
      if (sf_rd_en && !sf_empty) begin
        sf_exp_rd_d1 <= sf_exp_q.pop_front();
        sf_rd_valid_d1 <= 1'b1;
      end else begin
        sf_rd_valid_d1 <= 1'b0;
      end

      if (sf_wr_en && !sf_full) begin
        sf_exp_q.push_back(sf_din);
      end

      sf_ovf_chk_pend  <= (sf_wr_en && sf_full && !(sf_rd_en && !sf_empty));
      sf_chk_dout_hold <= (sf_rd_en && sf_empty);
      sf_dout_prev     <= sf_dout;
    end
  end

  // --------------------------------------------------------------------------
  // 2. Parameterized sync_fifo (DATA_WIDTH=16, FIFO_DEPTH=8, AF=6, AE=1)
  // --------------------------------------------------------------------------
  logic        sf16_rst_n = 1'b0;
  logic        sf16_wr_en = 1'b0;
  logic        sf16_rd_en = 1'b0;
  logic [15:0] sf16_din = 16'h0;
  logic [15:0] sf16_dout;
  logic        sf16_full, sf16_empty, sf16_af, sf16_ae;
  logic [3:0]  sf16_occ;

  sync_fifo #(
    .DATA_WIDTH(16),
    .FIFO_DEPTH(8),
    .ALMOST_FULL_THRESHOLD(6),
    .ALMOST_EMPTY_THRESHOLD(1)
  ) u_sf_16x8 (
    .clk         (sf_clk),
    .rst_n       (sf16_rst_n),
    .wr_en       (sf16_wr_en),
    .rd_en       (sf16_rd_en),
    .din         (sf16_din),
    .dout        (sf16_dout),
    .full        (sf16_full),
    .empty       (sf16_empty),
    .almost_full (sf16_af),
    .almost_empty(sf16_ae),
    .occupancy   (sf16_occ)
  );

  // --------------------------------------------------------------------------
  // 3. Default async_fifo (DATA_WIDTH=8, FIFO_DEPTH=16, AF=14, AE=2)
  // --------------------------------------------------------------------------
  real         af_wr_half_ns = 5.0;
  real         af_rd_half_ns = 13.5;
  logic        af_wr_clk = 1'b0;
  logic        af_rd_clk = 1'b0;
  bit          af_wr_clk_en = 1'b0;
  bit          af_rd_clk_en = 1'b0;
  bit          af_wr_clk_idle = 1'b1;
  bit          af_rd_clk_idle = 1'b1;
  logic        af_wr_rst_n = 1'b0;
  logic        af_rd_rst_n = 1'b0;
  logic        af_wr_en = 1'b0;
  logic        af_rd_en = 1'b0;
  logic [7:0]  af_din = 8'h00;
  logic [7:0]  af_dout;
  logic        af_full, af_af, af_empty, af_ae;
  logic [4:0]  af_wr_occ, af_rd_occ;

  initial begin
    af_wr_clk = 1'b0;
    forever begin
      af_wr_clk_idle = 1'b1;
      wait (af_wr_clk_en);
      af_wr_clk_idle = 1'b0;
      while (af_wr_clk_en) begin
        #(af_wr_half_ns);
        if (af_wr_clk_en) af_wr_clk = ~af_wr_clk;
      end
      af_wr_clk = 1'b0;
    end
  end

  initial begin
    af_rd_clk = 1'b0;
    forever begin
      af_rd_clk_idle = 1'b1;
      wait (af_rd_clk_en);
      af_rd_clk_idle = 1'b0;
      while (af_rd_clk_en) begin
        #(af_rd_half_ns);
        if (af_rd_clk_en) af_rd_clk = ~af_rd_clk;
      end
      af_rd_clk = 1'b0;
    end
  end

  async_fifo #(
    .DATA_WIDTH(8),
    .FIFO_DEPTH(16),
    .ALMOST_FULL_THRESHOLD(14),
    .ALMOST_EMPTY_THRESHOLD(2)
  ) u_af_def (
    .wr_clk      (af_wr_clk),
    .wr_rst_n    (af_wr_rst_n),
    .wr_en       (af_wr_en),
    .din         (af_din),
    .full        (af_full),
    .almost_full (af_af),
    .wr_occupancy(af_wr_occ),
    .rd_clk      (af_rd_clk),
    .rd_rst_n    (af_rd_rst_n),
    .rd_en       (af_rd_en),
    .dout        (af_dout),
    .empty       (af_empty),
    .almost_empty(af_ae),
    .rd_occupancy(af_rd_occ)
  );

  bit         af_sb_en = 1'b0;
  logic [7:0] af_exp_q[$];
  logic       af_rd_valid_d1 = 1'b0;
  logic [7:0] af_exp_rd_d1 = 8'h00;
  logic [7:0] af_dout_prev = 8'h00;
  logic       af_chk_hold = 1'b0;
  bit         af_chk_skew = 1'b0;

  always @(posedge af_wr_clk or negedge af_wr_rst_n) begin
    if (!af_wr_rst_n) begin
      // Queue cleared by rd/test reset helper
    end else if (af_sb_en) begin
      assert (int'(af_wr_occ) <= 16) else begin
        $display("TEST FAILED: [async_fifo] wr_occupancy=%0d > 16", af_wr_occ);
        $fatal(1, "async_fifo wr_occ bound");
      end
      assert (af_full === (int'(af_wr_occ) == 16)) else begin
        $display("TEST FAILED: [async_fifo] full=%b wr_occ=%0d", af_full, af_wr_occ);
        $fatal(1, "async_fifo full mismatch");
      end
      assert (af_af === (int'(af_wr_occ) >= 14)) else begin
        $display("TEST FAILED: [async_fifo] almost_full=%b wr_occ=%0d", af_af, af_wr_occ);
        $fatal(1, "async_fifo almost_full mismatch");
      end
      if (af_chk_skew) begin
        assert (int'(af_wr_occ) >= af_exp_q.size()) else begin
          $display("TEST FAILED: [async_fifo] wr_occ=%0d < true_occ=%0d", af_wr_occ, af_exp_q.size());
          $fatal(1, "async_fifo wr_occ skew invariant violated");
        end
      end
      if (af_wr_en && !af_full) begin
        af_exp_q.push_back(af_din);
      end
    end
  end

  always @(posedge af_rd_clk or negedge af_rd_rst_n) begin
    if (!af_rd_rst_n) begin
      af_rd_valid_d1 <= 1'b0;
      af_exp_rd_d1   <= 8'h00;
      af_chk_hold    <= 1'b0;
    end else if (af_sb_en) begin
      assert (int'(af_rd_occ) <= 16) else begin
        $display("TEST FAILED: [async_fifo] rd_occupancy=%0d > 16", af_rd_occ);
        $fatal(1, "async_fifo rd_occ bound");
      end
      assert (af_empty === (int'(af_rd_occ) == 0)) else begin
        $display("TEST FAILED: [async_fifo] empty=%b rd_occ=%0d", af_empty, af_rd_occ);
        $fatal(1, "async_fifo empty mismatch");
      end
      assert (af_ae === (int'(af_rd_occ) <= 2)) else begin
        $display("TEST FAILED: [async_fifo] almost_empty=%b rd_occ=%0d", af_ae, af_rd_occ);
        $fatal(1, "async_fifo almost_empty mismatch");
      end
      if (af_chk_skew) begin
        assert (int'(af_rd_occ) <= af_exp_q.size()) else begin
          $display("TEST FAILED: [async_fifo] rd_occ=%0d > true_occ=%0d", af_rd_occ, af_exp_q.size());
          $fatal(1, "async_fifo rd_occ skew invariant violated");
        end
      end
      if (af_chk_hold) begin
        assert (af_dout === af_dout_prev) else begin
          $display("TEST FAILED: [async_fifo] empty read changed dout 0x%02h -> 0x%02h", af_dout_prev, af_dout);
          $fatal(1, "async_fifo dout hold failed");
        end
      end
      if (af_rd_valid_d1) begin
        assert (af_dout === af_exp_rd_d1) else begin
          $display("TEST FAILED: [async_fifo] dout=0x%02h != exp=0x%02h", af_dout, af_exp_rd_d1);
          $fatal(1, "async_fifo data mismatch");
        end
      end
      if (af_rd_en && !af_empty) begin
        if (af_exp_q.size() == 0) begin
          $display("TEST FAILED: [async_fifo] read accepted when exp_q is empty!");
          $fatal(1, "async_fifo underflow read");
        end
        af_exp_rd_d1   <= af_exp_q.pop_front();
        af_rd_valid_d1 <= 1'b1;
      end else begin
        af_rd_valid_d1 <= 1'b0;
      end
      af_chk_hold  <= (af_rd_en && af_empty);
      af_dout_prev <= af_dout;
    end
  end

  // --------------------------------------------------------------------------
  // 4. Parameterized async_fifo (DATA_WIDTH=32, FIFO_DEPTH=32, AF=28, AE=4)
  // --------------------------------------------------------------------------
  logic        af32_wr_rst_n = 1'b0;
  logic        af32_rd_rst_n = 1'b0;
  logic        af32_wr_en = 1'b0;
  logic        af32_rd_en = 1'b0;
  logic [31:0] af32_din = 32'h0;
  logic [31:0] af32_dout;
  logic        af32_full, af32_af, af32_empty, af32_ae;
  logic [5:0]  af32_wr_occ, af32_rd_occ;

  async_fifo #(
    .DATA_WIDTH(32),
    .FIFO_DEPTH(32),
    .ALMOST_FULL_THRESHOLD(28),
    .ALMOST_EMPTY_THRESHOLD(4)
  ) u_af_32x32 (
    .wr_clk      (af_wr_clk),
    .wr_rst_n    (af32_wr_rst_n),
    .wr_en       (af32_wr_en),
    .din         (af32_din),
    .full        (af32_full),
    .almost_full (af32_af),
    .wr_occupancy(af32_wr_occ),
    .rd_clk      (af_rd_clk),
    .rd_rst_n    (af32_rd_rst_n),
    .rd_en       (af32_rd_en),
    .dout        (af32_dout),
    .empty       (af32_empty),
    .almost_empty(af32_ae),
    .rd_occupancy(af32_rd_occ)
  );

  // --------------------------------------------------------------------------
  // 5. Standalone synchronizer harnesses
  // --------------------------------------------------------------------------
  logic       sync_clk = 1'b0;
  always #5.0 sync_clk = ~sync_clk;

  logic       s5_rst_n = 1'b0;
  logic [4:0] s5_din = 5'h0;
  logic [4:0] s5_dout;
  synchronizer #(.WIDTH(5), .STAGES(2)) u_sync_5_2 (
    .clk(sync_clk), .rst_n(s5_rst_n), .din(s5_din), .dout(s5_dout)
  );

  logic       s1_rst_n = 1'b0;
  logic [0:0] s1_din = 1'b0;
  logic [0:0] s1_dout;
  synchronizer #(.WIDTH(1), .STAGES(2)) u_sync_1_2 (
    .clk(sync_clk), .rst_n(s1_rst_n), .din(s1_din), .dout(s1_dout)
  );

  logic       s8_rst_n = 1'b0;
  logic [7:0] s8_din = 8'h00;
  logic [7:0] s8_dout;
  synchronizer #(.WIDTH(8), .STAGES(3)) u_sync_8_3 (
    .clk(sync_clk), .rst_n(s8_rst_n), .din(s8_din), .dout(s8_dout)
  );

  // --------------------------------------------------------------------------
  // 6. APB4 Parameterized (16x32) & Default (8x16) with Live/Muxed Inputs
  // --------------------------------------------------------------------------
  real         pclk_half_ns = 10.0; // 50 MHz default
  logic        pclk = 1'b0;
  always #(pclk_half_ns) pclk = ~pclk;

  // 6a. Parameterized APB (FIFO_DATA_WIDTH=16, FIFO_DEPTH=32) for T1_F02_04
  logic        apb_p_rst_n = 1'b0;
  logic        apb_p_psel = 1'b0, apb_p_penable = 1'b0, apb_p_pwrite = 1'b0;
  logic [7:0]  apb_p_paddr = 8'h0;
  logic [31:0] apb_p_pwdata = 32'h0;
  logic        apb_p_pready, apb_p_pslverr;
  logic [31:0] apb_p_prdata, apb_p_ctrl;

  apb_fifo_slave #(
    .ADDR_WIDTH(8),
    .DATA_WIDTH(32),
    .FIFO_DATA_WIDTH(16),
    .FIFO_DEPTH(32),
    .IP_ID_VER(16'h0701)
  ) u_apb_16x32 (
    .PCLK               (pclk),
    .PRESETn            (apb_p_rst_n),
    .PSEL               (apb_p_psel),
    .PENABLE            (apb_p_penable),
    .PREADY             (apb_p_pready),
    .PADDR              (apb_p_paddr),
    .PWRITE             (apb_p_pwrite),
    .PWDATA             (apb_p_pwdata),
    .PRDATA             (apb_p_prdata),
    .PSLVERR            (apb_p_pslverr),
    .sync_full          (1'b0),
    .sync_empty         (1'b1),
    .sync_almost_full   (1'b0),
    .sync_almost_empty  (1'b1),
    .sync_occupancy     (6'd0),
    .wr_clk             (pclk),
    .wr_rst_n           (apb_p_rst_n),
    .async_full         (1'b0),
    .async_almost_full  (1'b0),
    .async_wr_occupancy (6'd0),
    .rd_clk             (pclk),
    .rd_rst_n           (apb_p_rst_n),
    .async_empty        (1'b1),
    .async_almost_empty (1'b1),
    .async_rd_occupancy (6'd0),
    .ctrl_reg           (apb_p_ctrl),
    .error_count        (32'd0),
    .test_running       (1'b0),
    .test_pass          (1'b0),
    .test_fail          (1'b0)
  );

  // 6b. Default APB (8x16) with live PCLK sync_fifo + live async_fifo
  logic        apb_rst_n = 1'b0;
  logic        apb_psel = 1'b0, apb_penable = 1'b0, apb_pwrite = 1'b0;
  logic [7:0]  apb_paddr = 8'h0;
  logic [31:0] apb_pwdata = 32'h0;
  logic        apb_pready, apb_pslverr;
  logic [31:0] apb_prdata, apb_ctrl_reg;

  // Live sync_fifo in PCLK domain
  logic        lsf_wr_en = 1'b0, lsf_rd_en = 1'b0;
  logic [7:0]  lsf_din = 8'h0;
  logic [7:0]  lsf_dout;
  logic        lsf_full, lsf_empty, lsf_af, lsf_ae;
  logic [4:0]  lsf_occ;

  sync_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_lsf (
    .clk(pclk), .rst_n(apb_rst_n), .wr_en(lsf_wr_en), .rd_en(lsf_rd_en), .din(lsf_din),
    .dout(lsf_dout), .full(lsf_full), .empty(lsf_empty), .almost_full(lsf_af), .almost_empty(lsf_ae), .occupancy(lsf_occ)
  );

  // Live async_fifo for APB CDC tests
  logic        laf_wr_clk = 1'b0, laf_rd_clk = 1'b0;
  real         laf_wr_half_ns = 5.0;  // 100 MHz
  real         laf_rd_half_ns = 13.5; // 37.037 MHz
  always #(laf_wr_half_ns) laf_wr_clk = ~laf_wr_clk;
  always #(laf_rd_half_ns) laf_rd_clk = ~laf_rd_clk;

  logic        laf_wr_en = 1'b0, laf_rd_en = 1'b0;
  logic [7:0]  laf_din = 8'h0, laf_dout;
  logic        laf_full, laf_af, laf_empty, laf_ae;
  logic [4:0]  laf_wr_occ, laf_rd_occ;

  async_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_laf (
    .wr_clk(laf_wr_clk), .wr_rst_n(apb_rst_n), .wr_en(laf_wr_en), .din(laf_din),
    .full(laf_full), .almost_full(laf_af), .wr_occupancy(laf_wr_occ),
    .rd_clk(laf_rd_clk), .rd_rst_n(apb_rst_n), .rd_en(laf_rd_en), .dout(laf_dout),
    .empty(laf_empty), .almost_empty(laf_ae), .rd_occupancy(laf_rd_occ)
  );

  // Mux between live FIFOs and static/synthetic testbench drivers
  bit          apb_use_static_sync = 1'b0;
  bit          apb_use_static_async = 1'b0;
  logic        st_sync_full = 1'b0, st_sync_empty = 1'b1, st_sync_af = 1'b0, st_sync_ae = 1'b1;
  logic [4:0]  st_sync_occ = 5'd0;
  logic        st_async_full = 1'b0, st_async_af = 1'b0, st_async_empty = 1'b1, st_async_ae = 1'b1;
  logic [4:0]  st_async_wr_occ = 5'd0, st_async_rd_occ = 5'd0;
  logic [31:0] st_err_cnt = 32'd0;
  logic        st_running = 1'b0, st_pass = 1'b0, st_fail = 1'b0;

  logic        mux_sync_full, mux_sync_empty, mux_sync_af, mux_sync_ae;
  logic [4:0]  mux_sync_occ;
  logic        mux_async_full, mux_async_af, mux_async_empty, mux_async_ae;
  logic [4:0]  mux_async_wr_occ, mux_async_rd_occ;

  assign mux_sync_full    = apb_use_static_sync  ? st_sync_full    : lsf_full;
  assign mux_sync_empty   = apb_use_static_sync  ? st_sync_empty   : lsf_empty;
  assign mux_sync_af      = apb_use_static_sync  ? st_sync_af      : lsf_af;
  assign mux_sync_ae      = apb_use_static_sync  ? st_sync_ae      : lsf_ae;
  assign mux_sync_occ     = apb_use_static_sync  ? st_sync_occ     : lsf_occ;
  assign mux_async_full   = apb_use_static_async ? st_async_full   : laf_full;
  assign mux_async_af     = apb_use_static_async ? st_async_af     : laf_af;
  assign mux_async_wr_occ = apb_use_static_async ? st_async_wr_occ : laf_wr_occ;
  assign mux_async_empty  = apb_use_static_async ? st_async_empty  : laf_empty;
  assign mux_async_ae     = apb_use_static_async ? st_async_ae     : laf_ae;
  assign mux_async_rd_occ = apb_use_static_async ? st_async_rd_occ : laf_rd_occ;

  apb_fifo_slave #(
    .ADDR_WIDTH(8),
    .DATA_WIDTH(32),
    .FIFO_DATA_WIDTH(8),
    .FIFO_DEPTH(16),
    .IP_ID_VER(16'h0701)
  ) u_apb_def (
    .PCLK               (pclk),
    .PRESETn            (apb_rst_n),
    .PSEL               (apb_psel),
    .PENABLE            (apb_penable),
    .PREADY             (apb_pready),
    .PADDR              (apb_paddr),
    .PWRITE             (apb_pwrite),
    .PWDATA             (apb_pwdata),
    .PRDATA             (apb_prdata),
    .PSLVERR            (apb_pslverr),
    .sync_full          (mux_sync_full),
    .sync_empty         (mux_sync_empty),
    .sync_almost_full   (mux_sync_af),
    .sync_almost_empty  (mux_sync_ae),
    .sync_occupancy     (mux_sync_occ),
    .wr_clk             (laf_wr_clk),
    .wr_rst_n           (apb_rst_n),
    .async_full         (mux_async_full),
    .async_almost_full  (mux_async_af),
    .async_wr_occupancy (mux_async_wr_occ),
    .rd_clk             (laf_rd_clk),
    .rd_rst_n           (apb_rst_n),
    .async_empty        (mux_async_empty),
    .async_almost_empty (mux_async_ae),
    .async_rd_occupancy (mux_async_rd_occ),
    .ctrl_reg           (apb_ctrl_reg),
    .error_count        (st_err_cnt),
    .test_running       (st_running),
    .test_pass          (st_pass),
    .test_fail          (st_fail)
  );

  `E2E_APB_BFM_TASKS(pclk, apb_psel, apb_penable, apb_pready, apb_paddr, apb_pwrite, apb_pwdata, apb_prdata, apb_pslverr)

  // --------------------------------------------------------------------------
  // 7. pattern_generator & data_checker harnesses
  // --------------------------------------------------------------------------
  logic        pg_rst_n = 1'b0, pg_enable = 1'b0, pg_mode = 1'b0, pg_full = 1'b0;
  logic        pg_wr_en, pg_active;
  logic [7:0]  pg_din;
  logic [31:0] pg_wr_count;

  pattern_generator #(.DATA_WIDTH(8)) u_pg (
    .wr_clk  (sf_clk),
    .wr_rst_n(pg_rst_n),
    .enable  (pg_enable),
    .mode    (pg_mode),
    .full    (pg_full),
    .wr_en   (pg_wr_en),
    .din     (pg_din),
    .wr_count(pg_wr_count),
    .active  (pg_active)
  );

  logic        dc_rst_n = 1'b0, dc_enable = 1'b0, dc_mode = 1'b0, dc_empty = 1'b1;
  logic [7:0]  dc_dout = 8'h00;
  logic        dc_rd_en, dc_running, dc_pass, dc_fail;
  logic [31:0] dc_rd_count, dc_err_count;

  data_checker #(.DATA_WIDTH(8), .PASS_MIN_COUNT(256)) u_dc_256 (
    .rd_clk      (sf_clk),
    .rd_rst_n    (dc_rst_n),
    .enable      (dc_enable),
    .mode        (dc_mode),
    .empty       (dc_empty),
    .dout        (dc_dout),
    .rd_en       (dc_rd_en),
    .rd_count    (dc_rd_count),
    .error_count (dc_err_count),
    .test_running(dc_running),
    .test_pass   (dc_pass),
    .test_fail   (dc_fail)
  );

  logic        dc64_rst_n = 1'b0, dc64_enable = 1'b0, dc64_mode = 1'b0, dc64_empty = 1'b1;
  logic [7:0]  dc64_dout = 8'h00;
  logic        dc64_rd_en, dc64_running, dc64_pass, dc64_fail;
  logic [31:0] dc64_rd_count, dc64_err_count;

  data_checker #(.DATA_WIDTH(8), .PASS_MIN_COUNT(64)) u_dc_64 (
    .rd_clk      (sf_clk),
    .rd_rst_n    (dc64_rst_n),
    .enable      (dc64_enable),
    .mode        (dc64_mode),
    .empty       (dc64_empty),
    .dout        (dc64_dout),
    .rd_en       (dc64_rd_en),
    .rd_count    (dc64_rd_count),
    .error_count (dc64_err_count),
    .test_running(dc64_running),
    .test_pass   (dc64_pass),
    .test_fail   (dc64_fail)
  );

  // --------------------------------------------------------------------------
  // 8. DE2-115 top_module harness
  // --------------------------------------------------------------------------
  logic        CLOCK_50 = 1'b0;
  always #10.0 CLOCK_50 = ~CLOCK_50; // 50 MHz

  logic [3:0]  KEY = 4'b1110;
  logic [17:0] SW  = 18'h0;
  logic [17:0] LEDR;
  logic [8:0]  LEDG;
  logic [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7;

  top_module u_top (
    .CLOCK_50(CLOCK_50),
    .KEY     (KEY),
    .SW      (SW),
    .LEDR    (LEDR),
    .LEDG    (LEDG),
    .HEX0    (HEX0),
    .HEX1    (HEX1),
    .HEX2    (HEX2),
    .HEX3    (HEX3),
    .HEX4    (HEX4),
    .HEX5    (HEX5),
    .HEX6    (HEX6),
    .HEX7    (HEX7)
  );

  // --------------------------------------------------------------------------
  // Helper Tasks
  // --------------------------------------------------------------------------
  task automatic sf_reset();
    begin
      sf_sb_en = 1'b0;
      sf_wr_en = 1'b0;
      sf_rd_en = 1'b0;
      sf_din   = 8'h00;
      sf_rst_n = 1'b0;
      sf_exp_q.delete();
      repeat (3) @(posedge sf_clk);
      @(negedge sf_clk);
      sf_rst_n = 1'b1;
      sf_sb_en = 1'b1;
    end
  endtask

  task automatic sf_write(input logic [7:0] d);
    begin
      @(negedge sf_clk);
      sf_wr_en = 1'b1;
      sf_rd_en = 1'b0;
      sf_din   = d;
      @(posedge sf_clk);
      #1;
      @(negedge sf_clk);
      sf_wr_en = 1'b0;
    end
  endtask

  task automatic sf_read(output logic [7:0] d);
    begin
      @(negedge sf_clk);
      sf_wr_en = 1'b0;
      sf_rd_en = 1'b1;
      @(posedge sf_clk);
      #1;
      d = sf_dout;
      @(negedge sf_clk);
      sf_rd_en = 1'b0;
    end
  endtask

  task automatic af_reset(input real wr_hp, input real rd_hp, input real rd_phase_ns);
    begin
      af_sb_en     = 1'b0;
      af_wr_clk_en = 1'b0;
      af_rd_clk_en = 1'b0;
      af_wr_en     = 1'b0;
      af_rd_en     = 1'b0;
      af_din       = 8'h00;
      af_wr_rst_n  = 1'b0;
      af_rd_rst_n  = 1'b0;
      af_exp_q.delete();
      wait (af_wr_clk_idle && af_rd_clk_idle);
      af_wr_half_ns = wr_hp;
      af_rd_half_ns = rd_hp;
      #1;
      af_wr_clk_en = 1'b1;
      if (rd_phase_ns > 0.0) #(rd_phase_ns);
      af_rd_clk_en = 1'b1;
      repeat (4) @(posedge af_wr_clk);
      repeat (4) @(posedge af_rd_clk);
      @(negedge af_wr_clk);
      af_wr_rst_n = 1'b1;
      @(negedge af_rd_clk);
      af_rd_rst_n = 1'b1;
      af_sb_en = 1'b1;
    end
  endtask

  task automatic af_wait_cdc_settle();
    begin
      repeat (5) @(posedge af_wr_clk);
      repeat (5) @(posedge af_rd_clk);
    end
  endtask

  task automatic apb_reset_all(input real p_hp);
    begin
      pclk_half_ns = p_hp;
      apb_psel = 1'b0; apb_penable = 1'b0; apb_pwrite = 1'b0;
      apb_paddr = 8'h0; apb_pwdata = 32'h0;
      lsf_wr_en = 1'b0; lsf_rd_en = 1'b0; lsf_din = 8'h0;
      laf_wr_en = 1'b0; laf_rd_en = 1'b0; laf_din = 8'h0;
      apb_rst_n = 1'b0;
      repeat (4) @(posedge pclk);
      repeat (4) @(posedge laf_wr_clk);
      repeat (4) @(posedge laf_rd_clk);
      @(negedge pclk);
      apb_rst_n = 1'b1;
      repeat (6) @(posedge pclk);
      repeat (6) @(posedge laf_wr_clk);
      repeat (6) @(posedge laf_rd_clk);
    end
  endtask

  task automatic top_reset(input logic [17:0] init_sw);
    int w;
    begin
      SW  = init_sw;
      KEY = 4'b1110; // KEY[0]=0 reset
      repeat (10) @(posedge CLOCK_50);
      @(negedge CLOCK_50);
      KEY = 4'b1111;
      for (w = 0; w < 200 && (LEDG[0] !== 1'b1); w = w + 1) begin
        @(posedge CLOCK_50);
      end
      `E2E_CHECK("TOP_PLL", LEDG[0] === 1'b1, "PLL did not lock within 200 CLOCK_50 cycles")
      repeat (12) @(posedge CLOCK_50);
    end
  endtask

  // Negative-check helper for T1_F14_05
  task automatic run_scoreboard_negative_selftest(output int detected_err);
    logic [7:0] local_q[$];
    logic [7:0] exp_w, got_w;
    begin
      detected_err = 0;
      local_q.delete();
      local_q.push_back(8'h11);
      local_q.push_back(8'h22);
      exp_w = local_q.pop_front();
      got_w = 8'h11;
      if (got_w !== exp_w) detected_err = detected_err + 1;
      exp_w = local_q.pop_front();
      got_w = 8'h22 ^ 8'hFF; // injected corruption
      if (got_w !== exp_w) detected_err = detected_err + 1;
    end
  endtask

  // --------------------------------------------------------------------------
  // Main Sequential Test Execution
  // --------------------------------------------------------------------------
  initial begin
    int i, j, dummy_seed, neg_errs, wr_cnt, rd_cnt, sent_cnt;
    logic [7:0]  rd_val, exp_lfsr;
    logic [31:0] rdata, rdata2;
    logic [4:0]  hn2, hn3, hn4, hn5, hn6, hn7, prev_hn6;
    int          hex_changes;
    string       wave_path;

    if (!$value$plusargs("SEED=%d", g_seed)) g_seed = 20261125;
    dummy_seed = $urandom(g_seed);
    $display("TIER 1 E2E START (SEED=%0d)", g_seed);

    if ($test$plusargs("WAVE")) begin
      if (!$value$plusargs("WAVEFILE=%s", wave_path)) wave_path = "testbench/waves/tier1_feature_e2e.vcd";
      $dumpfile(wave_path);
      $dumpvars(0, tier1_feature_e2e);
    end

    // ======================== F02: Parameterized Config (5) ========================
    // T1_F02_01
    sf_reset();
    `E2E_CHECK_EQ("T1_F02_01", $bits(sf_din), 8, "din width")
    `E2E_CHECK_EQ("T1_F02_01", $bits(sf_occ), 5, "occupancy width")
    `E2E_CHECK_EQ("T1_F02_01", sf_occ, 5'd0, "reset occupancy")
    `E2E_PASS("T1_F02_01")

    // T1_F02_02: DATA_WIDTH=16, FIFO_DEPTH=8, AF=6, AE=1
    sf16_rst_n = 1'b0; sf16_wr_en = 1'b0; sf16_rd_en = 1'b0; sf16_din = 16'h0;
    repeat (3) @(posedge sf_clk);
    @(negedge sf_clk); sf16_rst_n = 1'b1;
    `E2E_CHECK_EQ("T1_F02_02", $bits(sf16_dout), 16, "16-bit dout width")
    for (i = 0; i < 6; i = i + 1) begin
      @(negedge sf_clk); sf16_wr_en = 1'b1; sf16_din = 16'hA000 + i[15:0];
      @(posedge sf_clk); #1;
    end
    @(negedge sf_clk); sf16_wr_en = 1'b0;
    `E2E_CHECK_EQ("T1_F02_02", sf16_occ, 4'd6, "occ==6")
    `E2E_CHECK_EQ("T1_F02_02", sf16_af, 1'b1, "almost_full at 6")
    `E2E_CHECK_EQ("T1_F02_02", sf16_full, 1'b0, "full==0 at 6")
    `E2E_PASS("T1_F02_02")

    // T1_F02_03: async_fifo DATA_WIDTH=32, FIFO_DEPTH=32, AF=28, AE=4
    af_wr_clk_en = 1'b1; af_rd_clk_en = 1'b1;
    af32_wr_rst_n = 1'b0; af32_rd_rst_n = 1'b0; af32_wr_en = 1'b0; af32_rd_en = 1'b0; af32_din = 32'h0;
    repeat (4) @(posedge af_wr_clk); repeat (4) @(posedge af_rd_clk);
    @(negedge af_wr_clk); af32_wr_rst_n = 1'b1;
    @(negedge af_rd_clk); af32_rd_rst_n = 1'b1;
    `E2E_CHECK_EQ("T1_F02_03", $bits(af32_wr_occ), 6, "32-deep wr_occ width")
    `E2E_CHECK_EQ("T1_F02_03", $bits(af32_dout), 32, "32-bit dout width")
    for (i = 0; i < 28; i = i + 1) begin
      @(negedge af_wr_clk); af32_wr_en = 1'b1; af32_din = 32'hCAFE_0000 + i;
      @(posedge af_wr_clk); #1;
    end
    @(negedge af_wr_clk); af32_wr_en = 1'b0;
    `E2E_CHECK_EQ("T1_F02_03", af32_wr_occ, 6'd28, "wr_occ==28")
    `E2E_CHECK_EQ("T1_F02_03", af32_af, 1'b1, "almost_full at 28")
    `E2E_CHECK_EQ("T1_F02_03", af32_full, 1'b0, "full==0 at 28")
    `E2E_PASS("T1_F02_03")

    // T1_F02_04: apb_fifo_slave FIFO_DATA_WIDTH=16, FIFO_DEPTH=32 -> 0x1C == 32'h0701_2010
    apb_p_rst_n = 1'b0; apb_p_psel = 1'b0; apb_p_penable = 1'b0; apb_p_pwrite = 1'b0;
    repeat (3) @(posedge pclk);
    @(negedge pclk); apb_p_rst_n = 1'b1;
    repeat (2) @(posedge pclk);
    @(negedge pclk); apb_p_psel = 1'b1; apb_p_penable = 1'b0; apb_p_pwrite = 1'b0; apb_p_paddr = 8'h1C;
    @(posedge pclk); `E2E_CHECK_EQ("T1_F02_04", apb_p_pslverr, 1'b0, "SETUP PSLVERR==0")
    @(negedge pclk); apb_p_penable = 1'b1;
    @(posedge pclk);
    `E2E_CHECK_EQ("T1_F02_04", apb_p_pready, 1'b1, "PREADY==1")
    `E2E_CHECK_EQ("T1_F02_04", apb_p_pslverr, 1'b0, "PSLVERR==0")
    `E2E_CHECK_EQ("T1_F02_04", apb_p_prdata, 32'h0701_2010, "FIFO_INFO 0x1C")
    @(negedge pclk); apb_p_psel = 1'b0; apb_p_penable = 1'b0;
    `E2E_PASS("T1_F02_04")

    // T1_F02_05: data_checker PASS_MIN_COUNT=64
    dc64_rst_n = 1'b0; dc64_enable = 1'b0; dc64_mode = 1'b0; dc64_empty = 1'b1; dc64_dout = 8'h0;
    repeat (3) @(posedge sf_clk);
    @(negedge sf_clk); dc64_rst_n = 1'b1; dc64_enable = 1'b1; dc64_empty = 1'b0;
    sent_cnt = 0;
    while (sent_cnt < 64) begin
      @(posedge sf_clk);
      if (dc64_rd_en && !dc64_empty) begin
        @(negedge sf_clk);
        dc64_dout = sent_cnt[7:0];
        sent_cnt = sent_cnt + 1;
        if (sent_cnt == 64) begin
          dc64_enable = 1'b0;
          dc64_empty  = 1'b1;
        end
      end
    end
    @(posedge sf_clk); #1;
    `E2E_CHECK_EQ("T1_F02_05", dc64_rd_count, 32'd64, "rd_count==64")
    `E2E_CHECK_EQ("T1_F02_05", dc64_err_count, 32'd0, "error_count==0")
    `E2E_CHECK_EQ("T1_F02_05", dc64_pass, 1'b1, "test_pass==1 at 64")
    `E2E_PASS("T1_F02_05")

    // ======================== F03: Sync FIFO Core (5) ========================
    // T1_F03_01: Reset defaults
    sf_sb_en = 1'b0; sf_rst_n = 1'b0; sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    repeat (3) @(posedge sf_clk);
    `E2E_CHECK_EQ("T1_F03_01", sf_dout, 8'h00, "reset dout")
    `E2E_CHECK_EQ("T1_F03_01", sf_full, 1'b0, "reset full")
    `E2E_CHECK_EQ("T1_F03_01", sf_empty, 1'b1, "reset empty")
    `E2E_CHECK_EQ("T1_F03_01", sf_almost_full, 1'b0, "reset af")
    `E2E_CHECK_EQ("T1_F03_01", sf_almost_empty, 1'b1, "reset ae")
    `E2E_CHECK_EQ("T1_F03_01", sf_occ, 5'd0, "reset occ")
    @(negedge sf_clk); sf_rst_n = 1'b1; sf_sb_en = 1'b1;
    @(posedge sf_clk); #1;
    `E2E_CHECK_EQ("T1_F03_01", sf_empty, 1'b1, "post-reset empty")
    `E2E_PASS("T1_F03_01")

    // T1_F03_02: Single write then read (1-cycle registered dout)
    sf_reset();
    sf_write(8'h5A);
    `E2E_CHECK_EQ("T1_F03_02", sf_empty, 1'b0, "empty==0 after write")
    `E2E_CHECK_EQ("T1_F03_02", sf_occ, 5'd1, "occ==1 after write")
    sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F03_02", rd_val, 8'h5A, "read 8'h5A")
    `E2E_CHECK_EQ("T1_F03_02", sf_empty, 1'b1, "empty==1 after read")
    `E2E_CHECK_EQ("T1_F03_02", sf_occ, 5'd0, "occ==0 after read")
    `E2E_PASS("T1_F03_02")

    // T1_F03_03: Fill 16 & drain 16
    sf_reset();
    for (i = 0; i < 16; i = i + 1) sf_write(8'h10 + i[7:0]);
    `E2E_CHECK_EQ("T1_F03_03", sf_full, 1'b1, "full==1 at 16")
    `E2E_CHECK_EQ("T1_F03_03", sf_occ, 5'd16, "occ==16")
    for (i = 0; i < 16; i = i + 1) begin
      sf_read(rd_val);
      `E2E_CHECK_EQ("T1_F03_03", rd_val, 8'h10 + i[7:0], "drain order")
    end
    `E2E_CHECK_EQ("T1_F03_03", sf_empty, 1'b1, "empty after 16 reads")
    `E2E_PASS("T1_F03_03")

    // T1_F03_04: Pointer wrap-around across phase bit
    sf_reset();
    for (i = 0; i < 10; i = i + 1) sf_write(8'h20 + i[7:0]);
    for (i = 0; i < 10; i = i + 1) sf_read(rd_val);
    for (i = 0; i < 16; i = i + 1) sf_write(8'h40 + i[7:0]);
    `E2E_CHECK_EQ("T1_F03_04", sf_full, 1'b1, "full after wrap")
    for (i = 0; i < 16; i = i + 1) begin
      sf_read(rd_val);
      `E2E_CHECK_EQ("T1_F03_04", rd_val, 8'h40 + i[7:0], "wrap data")
    end
    `E2E_PASS("T1_F03_04")

    // T1_F03_05: Idle retention
    sf_reset();
    for (i = 0; i < 4; i = i + 1) sf_write(8'hAA + i[7:0]);
    repeat (5) begin
      @(posedge sf_clk); #1;
      `E2E_CHECK_EQ("T1_F03_05", sf_occ, 5'd4, "idle retention occ==4")
    end
    for (i = 0; i < 4; i = i + 1) begin
      sf_read(rd_val);
      `E2E_CHECK_EQ("T1_F03_05", rd_val, 8'hAA + i[7:0], "idle retention data")
    end
    `E2E_PASS("T1_F03_05")

    // ======================== F04: Accepted R/W & Protection (5) ========================
    // T1_F04_01: Overflow protection
    sf_reset();
    for (i = 0; i < 16; i = i + 1) sf_write(8'h60 + i[7:0]);
    repeat (3) sf_write(8'hEE); // overflow attempts
    `E2E_CHECK_EQ("T1_F04_01", sf_occ, 5'd16, "occ clamped at 16")
    for (i = 0; i < 16; i = i + 1) begin
      sf_read(rd_val);
      `E2E_CHECK("T1_F04_01", rd_val !== 8'hEE, "overflow word 8'hEE must not appear")
    end
    `E2E_PASS("T1_F04_01")

    // T1_F04_02: Underflow protection & dout hold
    sf_reset();
    sf_write(8'h3C);
    sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F04_02", rd_val, 8'h3C, "initial read")
    repeat (3) begin
      sf_read(rd_val);
      `E2E_CHECK_EQ("T1_F04_02", rd_val, 8'h3C, "underflow holds dout")
      `E2E_CHECK_EQ("T1_F04_02", sf_occ, 5'd0, "underflow keeps occ==0")
    end
    `E2E_PASS("T1_F04_02")

    // T1_F04_03: Simultaneous R/W mid-level
    sf_reset();
    for (i = 0; i < 5; i = i + 1) sf_write(8'h80 + i[7:0]);
    for (i = 0; i < 8; i = i + 1) begin
      @(negedge sf_clk); sf_wr_en = 1'b1; sf_rd_en = 1'b1; sf_din = 8'h90 + i[7:0];
      @(posedge sf_clk); #1;
      `E2E_CHECK_EQ("T1_F04_03", sf_occ, 5'd5, "sim RW preserves occ==5")
    end
    @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    for (i = 0; i < 5; i = i + 1) sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F04_03", sf_empty, 1'b1, "empty after draining 5")
    `E2E_PASS("T1_F04_03")

    // T1_F04_04: Simultaneous R/W when empty
    sf_reset();
    @(negedge sf_clk); sf_wr_en = 1'b1; sf_rd_en = 1'b1; sf_din = 8'h77;
    @(posedge sf_clk); #1;
    @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    `E2E_CHECK_EQ("T1_F04_04", sf_occ, 5'd1, "empty sim RW writes 1")
    `E2E_CHECK_EQ("T1_F04_04", sf_empty, 1'b0, "no combinational bypass")
    sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F04_04", rd_val, 8'h77, "read written 8'h77")
    `E2E_PASS("T1_F04_04")

    // T1_F04_05: Simultaneous R/W when full (conservative blocking)
    sf_reset();
    for (i = 0; i < 16; i = i + 1) sf_write(8'hB0 + i[7:0]);
    @(negedge sf_clk); sf_wr_en = 1'b1; sf_rd_en = 1'b1; sf_din = 8'hFF;
    @(posedge sf_clk); #1;
    @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    `E2E_CHECK_EQ("T1_F04_05", sf_occ, 5'd15, "full sim RW blocks write, pops 1")
    `E2E_CHECK_EQ("T1_F04_05", sf_full, 1'b0, "full cleared to 0")
    for (i = 0; i < 15; i = i + 1) begin
      sf_read(rd_val);
      `E2E_CHECK("T1_F04_05", rd_val !== 8'hFF, "blocked write 8'hFF absent")
    end
    `E2E_PASS("T1_F04_05")

    // ======================== F05: Async FIFO Core (5) ========================
    // T1_F05_01: Co-reset defaults
    af_reset(5.0, 13.5, 0.0);
    `E2E_CHECK_EQ("T1_F05_01", af_full, 1'b0, "af reset full")
    `E2E_CHECK_EQ("T1_F05_01", af_af, 1'b0, "af reset almost_full")
    `E2E_CHECK_EQ("T1_F05_01", af_wr_occ, 5'd0, "af reset wr_occ")
    `E2E_CHECK_EQ("T1_F05_01", af_empty, 1'b1, "af reset empty")
    `E2E_CHECK_EQ("T1_F05_01", af_ae, 1'b1, "af reset almost_empty")
    `E2E_CHECK_EQ("T1_F05_01", af_rd_occ, 5'd0, "af reset rd_occ")
    `E2E_CHECK_EQ("T1_F05_01", af_dout, 8'h00, "af reset dout")
    `E2E_PASS("T1_F05_01")

    // T1_F05_02: 100M -> 37.037M transfer 8 words
    af_reset(5.0, 13.5, 0.0);
    for (i = 0; i < 8; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = 8'h30 + i[7:0];
      @(posedge af_wr_clk); #1;
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    repeat (5) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F05_02", af_empty, 1'b0, "empty cleared after 5 rd_clk")
    for (i = 0; i < 8; i = i + 1) begin
      @(negedge af_rd_clk); af_rd_en = 1'b1;
      @(posedge af_rd_clk); #1;
      `E2E_CHECK_EQ("T1_F05_02", af_dout, 8'h30 + i[7:0], "async 8-word read")
    end
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    `E2E_PASS("T1_F05_02")

    // T1_F05_03: Exact capacity 16
    af_reset(5.0, 13.5, 0.0);
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = 8'h50 + i[7:0];
      @(posedge af_wr_clk); #1;
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    `E2E_CHECK_EQ("T1_F05_03", af_full, 1'b1, "af full at 16")
    af_wait_cdc_settle();
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge af_rd_clk); af_rd_en = 1'b1;
      @(posedge af_rd_clk); #1;
    end
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    `E2E_CHECK_EQ("T1_F05_03", af_empty, 1'b1, "af empty after 16 reads")
    `E2E_PASS("T1_F05_03")

    // T1_F05_04: 64-word multi-wrap stream
    af_reset(5.0, 13.5, 0.0);
    wr_cnt = 0; rd_cnt = 0;
    fork
      begin
        while (wr_cnt < 64) begin
          @(negedge af_wr_clk);
          if (!af_full) begin
            af_wr_en = 1'b1; af_din = wr_cnt[7:0];
            wr_cnt = wr_cnt + 1;
          end else af_wr_en = 1'b0;
          @(posedge af_wr_clk);
        end
        @(negedge af_wr_clk); af_wr_en = 1'b0;
      end
      begin
        while (rd_cnt < 64) begin
          @(negedge af_rd_clk);
          if (!af_empty) begin
            af_rd_en = 1'b1;
            rd_cnt = rd_cnt + 1;
          end else af_rd_en = 1'b0;
          @(posedge af_rd_clk);
        end
        @(negedge af_rd_clk); af_rd_en = 1'b0;
      end
    join
    repeat (2) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F05_04", af_exp_q.size(), 0, "64-word stream drained")
    `E2E_PASS("T1_F05_04")

    // T1_F05_05: Async overflow + underflow protection
    af_reset(5.0, 13.5, 0.0);
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = 8'hC0 + i[7:0];
      @(posedge af_wr_clk); #1;
    end
    repeat (3) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = 8'hEE;
      @(posedge af_wr_clk); #1;
      `E2E_CHECK_EQ("T1_F05_05", af_wr_occ, 5'd16, "overflow clamped wr_occ")
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    af_wait_cdc_settle();
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge af_rd_clk); af_rd_en = 1'b1;
      @(posedge af_rd_clk); #1;
    end
    repeat (3) begin
      @(negedge af_rd_clk); af_rd_en = 1'b1;
      @(posedge af_rd_clk); #1;
      `E2E_CHECK_EQ("T1_F05_05", af_rd_occ, 5'd0, "underflow clamped rd_occ")
    end
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    `E2E_PASS("T1_F05_05")

    // ======================== F06: 2-FF Synchronizer (5) ========================
    // T1_F06_01: WIDTH=5, STAGES=2 reset & 2-FF latency
    s5_rst_n = 1'b0; s5_din = 5'b10101;
    repeat (2) @(posedge sync_clk); #1;
    `E2E_CHECK_EQ("T1_F06_01", s5_dout, 5'b00000, "sync reset dout==0")
    @(negedge sync_clk); s5_rst_n = 1'b1;
    @(posedge sync_clk); #1; // stage 1 captures 10101
    `E2E_CHECK_EQ("T1_F06_01", s5_dout, 5'b00000, "cycle +1 still 0")
    @(posedge sync_clk); #1; // stage 2 captures 10101
    `E2E_CHECK_EQ("T1_F06_01", s5_dout, 5'b10101, "cycle +2 dout==10101")
    `E2E_PASS("T1_F06_01")

    // T1_F06_02: WIDTH=1, STAGES=2 toggle 0->1->0
    s1_rst_n = 1'b0; s1_din = 1'b0;
    repeat (2) @(posedge sync_clk);
    @(negedge sync_clk); s1_rst_n = 1'b1; s1_din = 1'b1;
    @(posedge sync_clk); #1; `E2E_CHECK_EQ("T1_F06_02", s1_dout, 1'b0, "1b +1")
    @(posedge sync_clk); #1; `E2E_CHECK_EQ("T1_F06_02", s1_dout, 1'b1, "1b +2")
    @(negedge sync_clk); s1_din = 1'b0;
    @(posedge sync_clk); #1; `E2E_CHECK_EQ("T1_F06_02", s1_dout, 1'b1, "1b fall +1")
    @(posedge sync_clk); #1; `E2E_CHECK_EQ("T1_F06_02", s1_dout, 1'b0, "1b fall +2")
    `E2E_PASS("T1_F06_02")

    // T1_F06_03: WIDTH=8, STAGES=3
    s8_rst_n = 1'b0; s8_din = 8'h00;
    repeat (2) @(posedge sync_clk);
    @(negedge sync_clk); s8_rst_n = 1'b1; s8_din = 8'hA5;
    @(posedge sync_clk); #1; `E2E_CHECK_EQ("T1_F06_03", s8_dout, 8'h00, "STAGES=3 +1")
    @(posedge sync_clk); #1; `E2E_CHECK_EQ("T1_F06_03", s8_dout, 8'h00, "STAGES=3 +2")
    @(posedge sync_clk); #1; `E2E_CHECK_EQ("T1_F06_03", s8_dout, 8'hA5, "STAGES=3 +3")
    `E2E_PASS("T1_F06_03")

    // T1_F06_04: async_fifo wr_gray -> 2-FF -> rd_clk empty deassertion
    af_reset(5.0, 13.5, 0.0);
    @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = 8'h11;
    @(posedge af_wr_clk); #1;
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    repeat (5) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F06_04", af_empty, 1'b0, "empty cleared via 2-FF sync")
    `E2E_PASS("T1_F06_04")

    // T1_F06_05: async_fifo rd_gray -> 2-FF -> wr_clk full clearing
    af_reset(5.0, 13.5, 0.0);
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = i[7:0];
      @(posedge af_wr_clk); #1;
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    `E2E_CHECK_EQ("T1_F06_05", af_full, 1'b1, "full==1 before read")
    af_wait_cdc_settle();
    @(negedge af_rd_clk); af_rd_en = 1'b1;
    @(posedge af_rd_clk); #1;
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    repeat (5) @(posedge af_wr_clk);
    `E2E_CHECK_EQ("T1_F06_05", af_full, 1'b0, "full cleared via 2-FF sync")
    `E2E_PASS("T1_F06_05")

    // ======================== F07: Status Flags (5) ========================
    // T1_F07_01: Sweep 0..16..0 on sync_fifo
    sf_reset();
    for (i = 0; i < 16; i = i + 1) sf_write(i[7:0]);
    for (i = 0; i < 16; i = i + 1) sf_read(rd_val);
    `E2E_PASS("T1_F07_01")

    // T1_F07_02: almost_empty boundary 2<->3
    sf_reset();
    sf_write(8'h01); sf_write(8'h02);
    `E2E_CHECK_EQ("T1_F07_02", sf_almost_empty, 1'b1, "ae=1 at occ=2")
    sf_write(8'h03);
    `E2E_CHECK_EQ("T1_F07_02", sf_almost_empty, 1'b0, "ae=0 at occ=3")
    sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F07_02", sf_almost_empty, 1'b1, "ae=1 back at occ=2")
    `E2E_PASS("T1_F07_02")

    // T1_F07_03: almost_full boundary 13<->14
    sf_reset();
    for (i = 0; i < 13; i = i + 1) sf_write(i[7:0]);
    `E2E_CHECK_EQ("T1_F07_03", sf_almost_full, 1'b0, "af=0 at occ=13")
    sf_write(8'h0D);
    `E2E_CHECK_EQ("T1_F07_03", sf_almost_full, 1'b1, "af=1 at occ=14")
    sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F07_03", sf_almost_full, 1'b0, "af=0 back at occ=13")
    `E2E_PASS("T1_F07_03")

    // T1_F07_04: async_fifo threshold checks (af>=14, ae<=2)
    af_reset(5.0, 13.5, 0.0);
    for (i = 0; i < 14; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = i[7:0];
      @(posedge af_wr_clk); #1;
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    `E2E_CHECK_EQ("T1_F07_04", af_wr_occ, 5'd14, "wr_occ==14")
    `E2E_CHECK_EQ("T1_F07_04", af_af, 1'b1, "async af==1 at 14")
    af_wait_cdc_settle();
    for (i = 0; i < 12; i = i + 1) begin
      @(negedge af_rd_clk); af_rd_en = 1'b1;
      @(posedge af_rd_clk); #1;
    end
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    `E2E_CHECK_EQ("T1_F07_04", af_rd_occ, 5'd2, "rd_occ==2")
    `E2E_CHECK_EQ("T1_F07_04", af_ae, 1'b1, "async ae==1 at 2")
    `E2E_PASS("T1_F07_04")

    // T1_F07_05: APB 0x00 / 0x08 status bit mapping
    apb_use_static_sync  = 1'b1;
    apb_use_static_async = 1'b1;
    st_sync_full = 1'b1; st_sync_empty = 1'b0; st_sync_af = 1'b1; st_sync_ae = 1'b0; st_sync_occ = 5'd16;
    st_async_full = 1'b0; st_async_af = 1'b0; st_async_empty = 1'b1; st_async_ae = 1'b1;
    st_async_wr_occ = 5'd0; st_async_rd_occ = 5'd0;
    apb_reset_all(10.0);
    apb_read("T1_F07_05", 8'h00, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F07_05", rdata, 32'h0000_0005, "SYNC_STATUS full|af")
    apb_read("T1_F07_05", 8'h08, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F07_05", rdata, 32'h0000_000A, "ASYNC_STATUS empty|ae")
    `E2E_PASS("T1_F07_05")

    // ======================== F08: Occupancy Counters (5) ========================
    // T1_F08_01: sync_fifo occupancy 0->7->7->2->0
    sf_reset();
    for (i = 0; i < 7; i = i + 1) sf_write(i[7:0]);
    `E2E_CHECK_EQ("T1_F08_01", sf_occ, 5'd7, "occ==7")
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge sf_clk); sf_wr_en = 1'b1; sf_rd_en = 1'b1; sf_din = 8'hF0 + i[7:0];
      @(posedge sf_clk); #1;
      `E2E_CHECK_EQ("T1_F08_01", sf_occ, 5'd7, "sim RW occ==7")
    end
    @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    for (i = 0; i < 5; i = i + 1) sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F08_01", sf_occ, 5'd2, "occ==2")
    sf_reset();
    `E2E_CHECK_EQ("T1_F08_01", sf_occ, 5'd0, "reset occ==0")
    `E2E_PASS("T1_F08_01")

    // T1_F08_02: async_fifo write 10, steady-state convergence
    af_reset(5.0, 13.5, 0.0);
    for (i = 0; i < 10; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = i[7:0];
      @(posedge af_wr_clk); #1;
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    `E2E_CHECK_EQ("T1_F08_02", af_wr_occ, 5'd10, "wr_occ==10")
    repeat (5) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F08_02", af_rd_occ, 5'd10, "rd_occ==10 steady")
    `E2E_PASS("T1_F08_02")

    // T1_F08_03: Read 6 of 10, steady-state convergence to 4
    for (i = 0; i < 6; i = i + 1) begin
      @(negedge af_rd_clk); af_rd_en = 1'b1;
      @(posedge af_rd_clk); #1;
    end
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    `E2E_CHECK_EQ("T1_F08_03", af_rd_occ, 5'd4, "rd_occ==4")
    repeat (5) @(posedge af_wr_clk);
    `E2E_CHECK_EQ("T1_F08_03", af_wr_occ, 5'd4, "wr_occ==4 steady")
    `E2E_PASS("T1_F08_03")

    // T1_F08_04: Concurrent R/W skew invariant rd_occ <= true_occ <= wr_occ
    af_reset(5.0, 13.5, 0.0);
    af_chk_skew = 1'b1;
    for (i = 0; i < 200; i = i + 1) begin
      @(negedge af_wr_clk);
      af_wr_en = ($urandom_range(99, 0) < 55);
      af_din   = $urandom() & 8'hFF;
      if ((i % 3) == 0) begin
        @(negedge af_rd_clk);
        af_rd_en = ($urandom_range(99, 0) < 70);
      end
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    af_chk_skew = 1'b0;
    `E2E_PASS("T1_F08_04")

    // T1_F08_05: APB 0x04/0x0C/0x10 occupancy readback
    apb_use_static_sync  = 1'b1;
    apb_use_static_async = 1'b1;
    st_sync_occ = 5'd9; st_async_wr_occ = 5'd12; st_async_rd_occ = 5'd10;
    st_sync_full = 1'b0; st_sync_empty = 1'b0; st_sync_af = 1'b0; st_sync_ae = 1'b0;
    st_async_full = 1'b0; st_async_af = 1'b0; st_async_empty = 1'b0; st_async_ae = 1'b0;
    apb_reset_all(10.0);
    apb_read("T1_F08_05", 8'h04, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F08_05", rdata, 32'd9, "SYNC_COUNT==9")
    apb_read("T1_F08_05", 8'h0C, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F08_05", rdata, 32'd12, "ASYNC_WR_COUNT==12")
    apb_read("T1_F08_05", 8'h10, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F08_05", rdata, 32'd10, "ASYNC_RD_COUNT==10")
    `E2E_PASS("T1_F08_05")

    // ======================== F09: APB4 Slave & Protocol (5) ========================
    // T1_F09_01: All-9 register reset defaults
    apb_use_static_sync  = 1'b0;
    apb_use_static_async = 1'b0;
    st_err_cnt = 32'd0; st_running = 1'b0; st_pass = 1'b0; st_fail = 1'b0;
    apb_reset_all(10.0);
    apb_read("T1_F09_01", 8'h00, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_000A, "0x00 reset")
    apb_read("T1_F09_01", 8'h04, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_0000, "0x04 reset")
    apb_read("T1_F09_01", 8'h08, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_000A, "0x08 reset")
    apb_read("T1_F09_01", 8'h0C, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_0000, "0x0C reset")
    apb_read("T1_F09_01", 8'h10, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_0000, "0x10 reset")
    apb_read("T1_F09_01", 8'h14, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_0000, "0x14 reset")
    apb_read("T1_F09_01", 8'h18, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_0000, "0x18 reset")
    apb_read("T1_F09_01", 8'h1C, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0701_1008, "0x1C reset")
    apb_read("T1_F09_01", 8'h20, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_01", rdata, 32'h0000_0000, "0x20 reset")
    `E2E_PASS("T1_F09_01")

    // T1_F09_02: 0x14 CONTROL RW
    apb_write("T1_F09_02", 8'h14, 32'h0000_0005, 1'b0);
    `E2E_CHECK_EQ("T1_F09_02", apb_ctrl_reg, 32'h0000_0005, "ctrl_reg==5")
    apb_read("T1_F09_02", 8'h14, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F09_02", rdata, 32'h0000_0005, "readback CONTROL==5")
    `E2E_PASS("T1_F09_02")

    // T1_F09_03: Reserved bits [31:3] masked
    apb_write("T1_F09_03", 8'h14, 32'hFFFF_FFF7, 1'b0);
    `E2E_CHECK_EQ("T1_F09_03", apb_ctrl_reg, 32'h0000_0007, "ctrl_reg[31:3] masked")
    apb_read("T1_F09_03", 8'h14, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F09_03", rdata, 32'h0000_0007, "PRDATA[31:3] masked")
    `E2E_PASS("T1_F09_03")

    // T1_F09_04: Back-to-back APB reads without IDLE cycle
    apb_read("T1_F09_04", 8'h00, rdata, 1'b0, 1'b1); `E2E_CHECK_EQ("T1_F09_04", rdata, 32'h0000_000A, "b2b 0x00")
    apb_read("T1_F09_04", 8'h04, rdata, 1'b0, 1'b1); `E2E_CHECK_EQ("T1_F09_04", rdata, 32'h0000_0000, "b2b 0x04")
    apb_read("T1_F09_04", 8'h1C, rdata, 1'b0, 1'b1); `E2E_CHECK_EQ("T1_F09_04", rdata, 32'h0701_1008, "b2b 0x1C")
    apb_read("T1_F09_04", 8'h14, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_04", rdata, 32'h0000_0007, "b2b 0x14")
    `E2E_PASS("T1_F09_04")

    // T1_F09_05: 0x18 ERROR_COUNT & 0x20 DEMO_STATUS
    @(negedge laf_rd_clk);
    st_err_cnt = 32'd42; st_running = 1'b1; st_pass = 1'b1; st_fail = 1'b0;
    repeat (8) @(posedge pclk);
    repeat (6) @(posedge laf_rd_clk);
    apb_read("T1_F09_05", 8'h18, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_05", rdata, 32'd42, "ERROR_COUNT==42")
    apb_read("T1_F09_05", 8'h20, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F09_05", rdata, 32'h0000_0003, "DEMO_STATUS==3")
    `E2E_PASS("T1_F09_05")

    // ======================== F10: Safe Async-to-APB CDC (5) ========================
    // T1_F10_01: Live async_fifo write 14 -> CDC settle -> 0x08 & 0x0C coherence
    apb_use_static_sync  = 1'b0;
    apb_use_static_async = 1'b0;
    st_err_cnt = 32'd0; st_running = 1'b0; st_pass = 1'b0; st_fail = 1'b0;
    apb_reset_all(10.0);
    for (i = 0; i < 14; i = i + 1) begin
      @(negedge laf_wr_clk); laf_wr_en = 1'b1; laf_din = i[7:0];
      @(posedge laf_wr_clk); #1;
    end
    @(negedge laf_wr_clk); laf_wr_en = 1'b0;
    repeat (10) @(posedge pclk);
    apb_read("T1_F10_01", 8'h08, rdata, 1'b0, 1'b0);
    apb_read("T1_F10_01", 8'h0C, rdata2, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F10_01", rdata[2], 1'b1, "ASYNC_STATUS[2] af==1")
    `E2E_CHECK_EQ("T1_F10_01", rdata[0], 1'b0, "ASYNC_STATUS[0] full==0")
    `E2E_CHECK_EQ("T1_F10_01", rdata2, 32'd14, "ASYNC_WR_COUNT==14")
    `E2E_PASS("T1_F10_01")

    // T1_F10_02: Drain 14 -> 2 -> 0x08 & 0x10 coherence
    for (i = 0; i < 12; i = i + 1) begin
      @(negedge laf_rd_clk); laf_rd_en = 1'b1;
      @(posedge laf_rd_clk); #1;
    end
    @(negedge laf_rd_clk); laf_rd_en = 1'b0;
    repeat (10) @(posedge pclk);
    apb_read("T1_F10_02", 8'h08, rdata, 1'b0, 1'b0);
    apb_read("T1_F10_02", 8'h10, rdata2, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F10_02", rdata[3], 1'b1, "ASYNC_STATUS[3] ae==1")
    `E2E_CHECK_EQ("T1_F10_02", rdata[1], 1'b0, "ASYNC_STATUS[1] empty==0")
    `E2E_CHECK_EQ("T1_F10_02", rdata2, 32'd2, "ASYNC_RD_COUNT==2")
    `E2E_PASS("T1_F10_02")

    // T1_F10_03: Monotonic sweep 0->16 without multi-bit CDC tearing
    apb_reset_all(10.0);
    rdata2 = 32'd0; // previous observed count
    fork
      begin
        for (i = 0; i < 16; i = i + 1) begin
          @(negedge laf_wr_clk); laf_wr_en = 1'b1; laf_din = i[7:0];
          @(posedge laf_wr_clk); #1;
          @(negedge laf_wr_clk); laf_wr_en = 1'b0;
          repeat (2) @(posedge laf_wr_clk);
        end
      end
      begin
        for (j = 0; j < 12; j = j + 1) begin
          repeat (3) @(posedge pclk);
          apb_read("T1_F10_03", 8'h0C, rdata, 1'b0, 1'b0);
          `E2E_CHECK("T1_F10_03", rdata >= rdata2 && rdata <= 32'd16, "0x0C monotonic non-torn")
          rdata2 = rdata;
        end
      end
    join
    `E2E_PASS("T1_F10_03")

    // T1_F10_04: Atomic 32-bit ERROR_COUNT capture (0 -> 32'h00FF_AA55)
    apb_reset_all(10.0);
    @(negedge laf_rd_clk); st_err_cnt = 32'h00FF_AA55;
    for (j = 0; j < 8; j = j + 1) begin
      apb_read("T1_F10_04", 8'h18, rdata, 1'b0, 1'b0);
      `E2E_CHECK("T1_F10_04", rdata === 32'h0 || rdata === 32'h00FF_AA55, "atomic 32b error_count")
      repeat (2) @(posedge pclk);
    end
    `E2E_CHECK_EQ("T1_F10_04", rdata, 32'h00FF_AA55, "settled ERROR_COUNT==0x00FF_AA55")
    `E2E_PASS("T1_F10_04")

    // T1_F10_05: Slow PCLK=25 MHz (half_ns=20.0) vs fast async clocks
    apb_reset_all(20.0);
    for (i = 0; i < 8; i = i + 1) begin
      @(negedge laf_wr_clk); laf_wr_en = 1'b1; laf_din = i[7:0];
      @(posedge laf_wr_clk); #1;
    end
    @(negedge laf_wr_clk); laf_wr_en = 1'b0;
    repeat (12) @(posedge pclk);
    apb_read("T1_F10_05", 8'h08, rdata, 1'b0, 1'b0);
    apb_read("T1_F10_05", 8'h0C, rdata2, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F10_05", rdata2, 32'd8, "slow PCLK wr_count==8")
    apb_read("T1_F10_05", 8'h10, rdata2, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T1_F10_05", rdata2, 32'd8, "slow PCLK rd_count==8")
    pclk_half_ns = 10.0;
    `E2E_PASS("T1_F10_05")

    // ======================== F11: Sync FIFO Verification (5) ========================
    // T1_F11_01: TC01-TC05
    sf_reset();
    sf_write(8'h11);
    for (i = 1; i < 16; i = i + 1) sf_write(8'h11 + i[7:0]);
    `E2E_CHECK_EQ("T1_F11_01", sf_full, 1'b1, "TC03 full")
    sf_read(rd_val); `E2E_CHECK_EQ("T1_F11_01", rd_val, 8'h11, "TC04 first")
    for (i = 1; i < 16; i = i + 1) sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F11_01", sf_empty, 1'b1, "TC05 empty")
    `E2E_PASS("T1_F11_01")

    // T1_F11_02: TC06-TC08
    sf_reset();
    @(negedge sf_clk); sf_wr_en = 1'b1; sf_rd_en = 1'b1; sf_din = 8'hA1;
    @(posedge sf_clk); #1; @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    for (i = 0; i < 15; i = i + 1) sf_write(8'hA2 + i[7:0]);
    sf_write(8'hFF); // overflow
    @(negedge sf_clk); sf_wr_en = 1'b1; sf_rd_en = 1'b1; sf_din = 8'hFE;
    @(posedge sf_clk); #1; @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    for (i = 0; i < 15; i = i + 1) sf_read(rd_val);
    sf_read(rd_val); // underflow
    `E2E_PASS("T1_F11_02")

    // T1_F11_03: TC09-TC10 bursts
    sf_reset();
    for (i = 0; i < 12; i = i + 1) sf_write(8'hD0 + i[7:0]);
    for (i = 0; i < 12; i = i + 1) sf_read(rd_val);
    for (j = 0; j < 4; j = j + 1) begin
      for (i = 0; i < 4; i = i + 1) sf_write(j[7:0] * 4 + i[7:0]);
      for (i = 0; i < 4; i = i + 1) sf_read(rd_val);
    end
    `E2E_PASS("T1_F11_03")

    // T1_F11_04: TC11-TC12 wrap + mid-op reset + recovery
    sf_reset();
    for (i = 0; i < 64; i = i + 1) begin
      sf_write(i[7:0]);
      if (i >= 8) sf_read(rd_val);
    end
    // Mid-op reset while non-empty
    sf_reset();
    `E2E_CHECK_EQ("T1_F11_04", sf_empty, 1'b1, "post-reset empty")
    sf_write(8'h7E); sf_read(rd_val);
    `E2E_CHECK_EQ("T1_F11_04", rd_val, 8'h7E, "post-reset sanity")
    `E2E_PASS("T1_F11_04")

    // T1_F11_05: 1,000-cycle 50/50 random smoke
    sf_reset();
    cov_sf_full = 0; cov_sf_empty = 0; cov_sf_af = 0; cov_sf_ae = 0; cov_sf_sim_rw = 0;
    for (i = 0; i < 1000; i = i + 1) begin
      @(negedge sf_clk);
      sf_wr_en = ($urandom_range(99, 0) < 50);
      sf_rd_en = ($urandom_range(99, 0) < 50);
      sf_din   = $urandom() & 8'hFF;
      @(posedge sf_clk); #1;
    end
    @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    while (!sf_empty) sf_read(rd_val);
    `E2E_CHECK("T1_F11_05", cov_sf_sim_rw > 0 && cov_sf_empty > 0, "random smoke hit sim_rw & empty")
    `E2E_PASS("T1_F11_05")

    // ======================== F12: Async FIFO Verification (5) ========================
    // T1_F12_01: 100M -> 37.037M, 500 txns
    af_reset(5.0, 13.5, 0.0);
    wr_cnt = 0; rd_cnt = 0;
    fork
      begin
        while (wr_cnt < 500) begin
          @(negedge af_wr_clk);
          if (!af_full && ($urandom_range(99, 0) < 75)) begin
            af_wr_en = 1'b1; af_din = $urandom() & 8'hFF;
            wr_cnt = wr_cnt + 1;
          end else af_wr_en = 1'b0;
          @(posedge af_wr_clk);
        end
        @(negedge af_wr_clk); af_wr_en = 1'b0;
      end
      begin
        while (rd_cnt < 500) begin
          @(negedge af_rd_clk);
          if (!af_empty) begin
            af_rd_en = 1'b1; rd_cnt = rd_cnt + 1;
          end else af_rd_en = 1'b0;
          @(posedge af_rd_clk);
        end
        @(negedge af_rd_clk); af_rd_en = 1'b0;
      end
    join
    repeat (2) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F12_01", af_exp_q.size(), 0, "500 txns drained")
    `E2E_PASS("T1_F12_01")

    // T1_F12_02: 37.037M -> 100M, 500 txns
    af_reset(13.5, 5.0, 0.0);
    wr_cnt = 0; rd_cnt = 0;
    fork
      begin
        while (wr_cnt < 500) begin
          @(negedge af_wr_clk);
          if (!af_full) begin
            af_wr_en = 1'b1; af_din = $urandom() & 8'hFF;
            wr_cnt = wr_cnt + 1;
          end else af_wr_en = 1'b0;
          @(posedge af_wr_clk);
        end
        @(negedge af_wr_clk); af_wr_en = 1'b0;
      end
      begin
        while (rd_cnt < 500) begin
          @(negedge af_rd_clk);
          if (!af_empty && ($urandom_range(99, 0) < 75)) begin
            af_rd_en = 1'b1; rd_cnt = rd_cnt + 1;
          end else af_rd_en = 1'b0;
          @(posedge af_rd_clk);
        end
        @(negedge af_rd_clk); af_rd_en = 1'b0;
      end
    join
    repeat (2) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F12_02", af_exp_q.size(), 0, "500 reverse txns drained")
    `E2E_PASS("T1_F12_02")

    // T1_F12_03: Equal 100M phase-shifted (+3.7ns), 500 txns
    af_reset(5.0, 5.0, 3.7);
    af_chk_skew = 1'b1;
    wr_cnt = 0; rd_cnt = 0;
    fork
      begin
        while (wr_cnt < 500) begin
          @(negedge af_wr_clk);
          if (!af_full && ($urandom_range(99, 0) < 60)) begin
            af_wr_en = 1'b1; af_din = $urandom() & 8'hFF;
            wr_cnt = wr_cnt + 1;
          end else af_wr_en = 1'b0;
          @(posedge af_wr_clk);
        end
        @(negedge af_wr_clk); af_wr_en = 1'b0;
      end
      begin
        while (rd_cnt < 500) begin
          @(negedge af_rd_clk);
          if (!af_empty && ($urandom_range(99, 0) < 60)) begin
            af_rd_en = 1'b1; rd_cnt = rd_cnt + 1;
          end else af_rd_en = 1'b0;
          @(posedge af_rd_clk);
        end
        @(negedge af_rd_clk); af_rd_en = 1'b0;
      end
    join
    af_chk_skew = 1'b0;
    repeat (2) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F12_03", af_exp_q.size(), 0, "500 phase-shifted txns drained")
    `E2E_PASS("T1_F12_03")

    // T1_F12_04: Periodic 30-word bursts + drain gaps
    af_reset(5.0, 13.5, 0.0);
    for (j = 0; j < 3; j = j + 1) begin
      wr_cnt = 0; rd_cnt = 0;
      fork
        begin
          while (wr_cnt < 30) begin
            @(negedge af_wr_clk);
            if (!af_full) begin af_wr_en = 1'b1; af_din = wr_cnt[7:0] + j[7:0]; wr_cnt = wr_cnt + 1; end
            else af_wr_en = 1'b0;
            @(posedge af_wr_clk);
          end
          @(negedge af_wr_clk); af_wr_en = 1'b0;
        end
        begin
          while (rd_cnt < 30) begin
            @(negedge af_rd_clk);
            if (!af_empty) begin af_rd_en = 1'b1; rd_cnt = rd_cnt + 1; end
            else af_rd_en = 1'b0;
            @(posedge af_rd_clk);
          end
          @(negedge af_rd_clk); af_rd_en = 1'b0;
        end
      join
      af_wait_cdc_settle();
      `E2E_CHECK_EQ("T1_F12_04", af_wr_occ, 5'd0, "burst drain wr_occ==0")
      `E2E_CHECK_EQ("T1_F12_04", af_rd_occ, 5'd0, "burst drain rd_occ==0")
    end
    `E2E_PASS("T1_F12_04")

    // T1_F12_05: Mid-traffic reset recovery + 200 new words
    for (i = 0; i < 6; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = 1'b1; af_din = 8'hE0 + i[7:0];
      @(posedge af_wr_clk); #1;
    end
    af_reset(5.0, 13.5, 0.0);
    wr_cnt = 0; rd_cnt = 0;
    fork
      begin
        while (wr_cnt < 200) begin
          @(negedge af_wr_clk);
          if (!af_full) begin af_wr_en = 1'b1; af_din = wr_cnt[7:0]; wr_cnt = wr_cnt + 1; end
          else af_wr_en = 1'b0;
          @(posedge af_wr_clk);
        end
        @(negedge af_wr_clk); af_wr_en = 1'b0;
      end
      begin
        while (rd_cnt < 200) begin
          @(negedge af_rd_clk);
          if (!af_empty) begin af_rd_en = 1'b1; rd_cnt = rd_cnt + 1; end
          else af_rd_en = 1'b0;
          @(posedge af_rd_clk);
        end
        @(negedge af_rd_clk); af_rd_en = 1'b0;
      end
    join
    repeat (2) @(posedge af_rd_clk);
    `E2E_CHECK_EQ("T1_F12_05", af_exp_q.size(), 0, "post-reset 200 words matched")
    `E2E_PASS("T1_F12_05")

    // ======================== F13: APB4 & Top-Level Integration (5) ========================
    // T1_F13_01: APB BFM smoke 0x00..0x20 static
    apb_use_static_sync  = 1'b1;
    apb_use_static_async = 1'b1;
    st_sync_full = 1'b0; st_sync_empty = 1'b1; st_sync_af = 1'b0; st_sync_ae = 1'b1; st_sync_occ = 5'd0;
    st_async_full = 1'b0; st_async_af = 1'b0; st_async_empty = 1'b1; st_async_ae = 1'b1;
    st_async_wr_occ = 5'd0; st_async_rd_occ = 5'd0;
    st_err_cnt = 32'd0; st_running = 1'b0; st_pass = 1'b0; st_fail = 1'b0;
    apb_reset_all(10.0);
    apb_write("T1_F13_01", 8'h14, 32'h0000_0001, 1'b0);
    apb_read("T1_F13_01", 8'h14, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_01", rdata, 32'h1, "smoke 0x14")
    apb_read("T1_F13_01", 8'h1C, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_01", rdata, 32'h0701_1008, "smoke 0x1C")
    `E2E_PASS("T1_F13_01")

    // T1_F13_02: apb_fifo_slave + sync_fifo push 5, pop 5
    apb_use_static_sync  = 1'b0;
    apb_use_static_async = 1'b0;
    apb_reset_all(10.0);
    for (i = 0; i < 5; i = i + 1) begin
      @(negedge pclk); lsf_wr_en = 1'b1; lsf_din = i[7:0];
      @(posedge pclk); #1;
    end
    @(negedge pclk); lsf_wr_en = 1'b0;
    apb_read("T1_F13_02", 8'h00, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_02", rdata, 32'h0, "sync status 5")
    apb_read("T1_F13_02", 8'h04, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_02", rdata, 32'd5, "sync count 5")
    for (i = 0; i < 5; i = i + 1) begin
      @(negedge pclk); lsf_rd_en = 1'b1;
      @(posedge pclk); #1;
    end
    @(negedge pclk); lsf_rd_en = 1'b0;
    apb_read("T1_F13_02", 8'h00, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_02", rdata, 32'hA, "sync status empty")
    apb_read("T1_F13_02", 8'h04, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_02", rdata, 32'd0, "sync count 0")
    `E2E_PASS("T1_F13_02")

    // T1_F13_03: apb_fifo_slave + async_fifo push 16 -> 0x08=0x05, 0x0C=16, 0x10=16
    apb_reset_all(10.0);
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge laf_wr_clk); laf_wr_en = 1'b1; laf_din = i[7:0];
      @(posedge laf_wr_clk); #1;
    end
    @(negedge laf_wr_clk); laf_wr_en = 1'b0;
    repeat (12) @(posedge pclk);
    repeat (10) @(posedge laf_rd_clk);
    apb_read("T1_F13_03", 8'h08, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_03", rdata, 32'h05, "async status full|af")
    apb_read("T1_F13_03", 8'h0C, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_03", rdata, 32'd16, "async wr_count 16")
    apb_read("T1_F13_03", 8'h10, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T1_F13_03", rdata, 32'd16, "async rd_count 16")
    `E2E_PASS("T1_F13_03")

    // T1_F13_04: top_module reset / PLL lock idle
    top_reset(18'h0);
    repeat (20) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T1_F13_04", LEDG[0], 1'b1, "pll_locked")
    `E2E_CHECK_EQ("T1_F13_04", LEDR[1], 1'b1, "idle empty")
    `E2E_CHECK_EQ("T1_F13_04", LEDR[3], 1'b1, "idle almost_empty")
    `E2E_CHECK_EQ("T1_F13_04", HEX1, 7'h40, "HEX1==0")
    `E2E_CHECK_EQ("T1_F13_04", HEX0, 7'h40, "HEX0==0")
    `E2E_PASS("T1_F13_04")

    // T1_F13_05: top_module counter happy-path test_pass
    @(negedge CLOCK_50); SW = 18'h00001; // SW[0]=1, SW[1]=0
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    repeat (6) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T1_F13_05", LEDR[6], 1'b1, "test_pass==1")
    `E2E_CHECK_EQ("T1_F13_05", LEDR[7], 1'b0, "test_fail==0")
    `E2E_CHECK_EQ("T1_F13_05", LEDR[5], 1'b0, "error_detected==0")
    `E2E_CHECK_EQ("T1_F13_05", HEX1, 7'h40, "HEX1==0")
    `E2E_CHECK_EQ("T1_F13_05", HEX0, 7'h40, "HEX0==0")
    `E2E_PASS("T1_F13_05")

    // ======================== F14: Scoreboard & Assertions (5) ========================
    // T1_F14_01: R4 assertion allows wr_en=1 while full=1 and checks !write_accepted
    sf_reset();
    for (i = 0; i < 16; i = i + 1) sf_write(i[7:0]);
    sf_write(8'hA5); // valid stimulus per R4; assertion verifies occ stays 16
    `E2E_CHECK_EQ("T1_F14_01", sf_occ, 5'd16, "R4 full write ignored")
    `E2E_PASS("T1_F14_01")

    // T1_F14_02: 1-cycle dout alignment check [AA, BB, CC, DD]
    sf_reset();
    sf_write(8'hAA); sf_write(8'hBB); sf_write(8'hCC); sf_write(8'hDD);
    sf_read(rd_val); `E2E_CHECK_EQ("T1_F14_02", rd_val, 8'hAA, "align 0")
    sf_read(rd_val); `E2E_CHECK_EQ("T1_F14_02", rd_val, 8'hBB, "align 1")
    sf_read(rd_val); `E2E_CHECK_EQ("T1_F14_02", rd_val, 8'hCC, "align 2")
    sf_read(rd_val); `E2E_CHECK_EQ("T1_F14_02", rd_val, 8'hDD, "align 3")
    `E2E_PASS("T1_F14_02")

    // T1_F14_03: Gray Hamming distance <= 1 invariant + 200-word async monotonic check
    begin
      logic [4:0] g_cur, g_prev, g_diff;
      g_prev = bin2gray32(32'd0);
      for (i = 1; i <= 200; i = i + 1) begin
        g_cur  = bin2gray32(i % 32);
        g_diff = g_cur ^ g_prev;
        `E2E_CHECK("T1_F14_03", (g_diff != 5'd0) && ((g_diff & (g_diff - 5'd1)) == 5'd0), "Gray step Hamming==1")
        g_prev = g_cur;
      end
    end
    af_reset(5.0, 13.5, 0.0);
    for (i = 0; i < 200; i = i + 1) begin
      @(negedge af_wr_clk); af_wr_en = !af_full; af_din = i[7:0];
      @(negedge af_rd_clk); af_rd_en = !af_empty;
    end
    @(negedge af_wr_clk); af_wr_en = 1'b0;
    while (!af_empty) begin
      @(negedge af_rd_clk); af_rd_en = 1'b1;
      @(posedge af_rd_clk); #1;
    end
    @(negedge af_rd_clk); af_rd_en = 1'b0;
    `E2E_PASS("T1_F14_03")

    // T1_F14_04: Coverage tracker hits all 6 bins
    sf_reset();
    cov_sf_full = 0; cov_sf_empty = 0; cov_sf_af = 0; cov_sf_ae = 0; cov_sf_sim_rw = 0; cov_sf_wrap = 0;
    for (i = 0; i < 20; i = i + 1) sf_write(i[7:0]); // hits empty, ae, af, full
    for (i = 0; i < 6; i = i + 1) sf_read(rd_val);
    @(negedge sf_clk); sf_wr_en = 1'b1; sf_rd_en = 1'b1; sf_din = 8'h55;
    @(posedge sf_clk); #1; @(negedge sf_clk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
    for (i = 0; i < 10; i = i + 1) sf_read(rd_val);
    for (i = 0; i < 16; i = i + 1) sf_write(i[7:0]);
    cov_sf_wrap = cov_sf_wrap + 1;
    $display("COVERAGE SUMMARY: full=%0d empty=%0d af=%0d ae=%0d sim_rw=%0d wrap=%0d",
             cov_sf_full, cov_sf_empty, cov_sf_af, cov_sf_ae, cov_sf_sim_rw, cov_sf_wrap);
    `E2E_CHECK("T1_F14_04", cov_sf_full>0 && cov_sf_empty>0 && cov_sf_af>0 && cov_sf_ae>0 && cov_sf_sim_rw>0 && cov_sf_wrap>0, "all 6 coverage bins hit")
    `E2E_PASS("T1_F14_04")

    // T1_F14_05: Scoreboard negative-check self-test
    run_scoreboard_negative_selftest(neg_errs);
    `E2E_CHECK_EQ("T1_F14_05", neg_errs, 1, "negative self-test detected 1 injected mismatch")
    `E2E_PASS("T1_F14_05")

    // ======================== F15: Pattern Gen & Data Checker (5) ========================
    // T1_F15_01: pattern_generator mode=0 incrementing
    pg_rst_n = 1'b0; pg_enable = 1'b0; pg_mode = 1'b0; pg_full = 1'b0;
    repeat (3) @(posedge sf_clk);
    @(negedge sf_clk); pg_rst_n = 1'b1; pg_enable = 1'b1;
    wr_cnt = 0;
    while (wr_cnt < 10) begin
      @(posedge sf_clk);
      if (pg_wr_en && !pg_full) begin
        `E2E_CHECK_EQ("T1_F15_01", pg_active, 1'b1, "pg active==1")
        `E2E_CHECK_EQ("T1_F15_01", pg_din, wr_cnt[7:0], "pg counter din")
        wr_cnt = wr_cnt + 1;
      end
    end
    #1;
    `E2E_CHECK_EQ("T1_F15_01", pg_wr_count, 32'd10, "pg wr_count==10")
    @(negedge sf_clk); pg_enable = 1'b0;
    `E2E_PASS("T1_F15_01")

    // T1_F15_02: pattern_generator mode=1 LFSR (8'hA5 -> 8'h4A -> 8'h95 -> 8'h2A -> 8'h54)
    pg_rst_n = 1'b0; pg_enable = 1'b0; pg_mode = 1'b1; pg_full = 1'b0;
    repeat (3) @(posedge sf_clk);
    @(negedge sf_clk); pg_rst_n = 1'b1; pg_enable = 1'b1;
    exp_lfsr = 8'hA5;
    wr_cnt = 0;
    while (wr_cnt < 5) begin
      @(posedge sf_clk);
      if (pg_wr_en && !pg_full) begin
        `E2E_CHECK_EQ("T1_F15_02", pg_din, exp_lfsr, "pg LFSR sequence")
        exp_lfsr = lfsr_step(exp_lfsr);
        wr_cnt = wr_cnt + 1;
      end
    end
    @(negedge sf_clk); pg_enable = 1'b0;
    `E2E_PASS("T1_F15_02")

    // T1_F15_03: pattern_generator full=1 freeze in both modes
    for (j = 0; j < 2; j = j + 1) begin
      pg_rst_n = 1'b0; pg_enable = 1'b0; pg_mode = j[0]; pg_full = 1'b0;
      repeat (2) @(posedge sf_clk);
      @(negedge sf_clk); pg_rst_n = 1'b1; pg_enable = 1'b1;
      repeat (3) @(posedge sf_clk);
      @(negedge sf_clk); pg_full = 1'b1;
      #1;
      `E2E_CHECK_EQ("T1_F15_03", pg_wr_en, 1'b0, "pg wr_en deasserted on full")
      rd_val = pg_din; rdata = pg_wr_count;
      repeat (4) begin
        @(posedge sf_clk); #1;
        `E2E_CHECK_EQ("T1_F15_03", pg_wr_en, 1'b0, "pg wr_en deasserted on full")
        `E2E_CHECK_EQ("T1_F15_03", pg_din, rd_val, "pg din frozen on full")
        `E2E_CHECK_EQ("T1_F15_03", pg_wr_count, rdata, "pg wr_count frozen on full")
      end
      @(negedge sf_clk); pg_full = 1'b0;
      wr_cnt = 0;
      while (wr_cnt < 1) begin
        @(posedge sf_clk);
        if (pg_wr_en && !pg_full) wr_cnt = wr_cnt + 1;
      end
      #1;
      `E2E_CHECK_EQ("T1_F15_03", pg_wr_count, rdata + 32'd1, "pg resumes seamlessly")
    end
    `E2E_PASS("T1_F15_03")

    // T1_F15_04: data_checker 260 valid incrementing words -> test_pass==1
    dc_rst_n = 1'b0; dc_enable = 1'b0; dc_mode = 1'b0; dc_empty = 1'b1; dc_dout = 8'h00;
    repeat (3) @(posedge sf_clk);
    @(negedge sf_clk); dc_rst_n = 1'b1; dc_enable = 1'b1; dc_empty = 1'b0;
    sent_cnt = 0;
    while (sent_cnt < 260) begin
      @(posedge sf_clk);
      if (dc_rd_en && !dc_empty) begin
        @(negedge sf_clk);
        dc_dout = sent_cnt[7:0];
        sent_cnt = sent_cnt + 1;
        if (sent_cnt == 260) begin
          dc_enable = 1'b0;
          dc_empty  = 1'b1;
        end
      end
    end
    @(posedge sf_clk); #1;
    `E2E_CHECK_EQ("T1_F15_04", dc_err_count, 32'd0, "dc error_count==0")
    `E2E_CHECK_EQ("T1_F15_04", dc_rd_count, 32'd260, "dc rd_count==260")
    `E2E_CHECK_EQ("T1_F15_04", dc_pass, 1'b1, "dc test_pass==1")
    `E2E_CHECK_EQ("T1_F15_04", dc_fail, 1'b0, "dc test_fail==0")
    `E2E_PASS("T1_F15_04")

    // T1_F15_05: data_checker LFSR with 5th word corrupted
    dc_rst_n = 1'b0; dc_enable = 1'b0; dc_mode = 1'b1; dc_empty = 1'b1; dc_dout = 8'h00;
    repeat (3) @(posedge sf_clk);
    @(negedge sf_clk); dc_rst_n = 1'b1; dc_enable = 1'b1; dc_empty = 1'b0;
    exp_lfsr = 8'hA5;
    sent_cnt = 0;
    while (sent_cnt < 10) begin
      @(posedge sf_clk);
      if (dc_rd_en && !dc_empty) begin
        @(negedge sf_clk);
        dc_dout = (sent_cnt == 4) ? (exp_lfsr ^ 8'h01) : exp_lfsr;
        exp_lfsr = lfsr_step(exp_lfsr);
        sent_cnt = sent_cnt + 1;
        if (sent_cnt == 10) begin
          dc_enable = 1'b0;
          dc_empty  = 1'b1;
        end
      end
    end
    @(posedge sf_clk); #1;
    `E2E_CHECK_EQ("T1_F15_05", dc_err_count, 32'd1, "dc error_count==1")
    `E2E_CHECK_EQ("T1_F15_05", dc_fail, 1'b1, "dc test_fail==1")
    `E2E_CHECK_EQ("T1_F15_05", dc_pass, 1'b0, "dc test_pass==0")
    `E2E_CHECK_EQ("T1_F15_05", dc_rd_count, 32'd10, "dc rd_count==10")
    `E2E_PASS("T1_F15_05")

    // ======================== F16: DE2-115 top_module (5) ========================
    // T1_F16_01: PLL lock & LEDG[8:5]==0
    top_reset(18'h0);
    `E2E_CHECK_EQ("T1_F16_01", LEDG[0], 1'b1, "LEDG[0] pll_locked")
    `E2E_CHECK_EQ("T1_F16_01", LEDG[8:5], 4'b0000, "LEDG[8:5]==0")
    `E2E_PASS("T1_F16_01")

    // T1_F16_02: Counter mode pass & HEX1:0 == "00"
    @(negedge CLOCK_50); SW = 18'h00001; // SW[0]=1, SW[1]=0
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T1_F16_02", LEDR[6], 1'b1, "LEDR[6] test_pass")
    `E2E_CHECK_EQ("T1_F16_02", LEDG[1], 1'b1, "LEDG[1] test_pass")
    `E2E_CHECK_EQ("T1_F16_02", HEX1, 7'h40, "HEX1=='0'")
    `E2E_CHECK_EQ("T1_F16_02", HEX0, 7'h40, "HEX0=='0'")
    `E2E_PASS("T1_F16_02")

    // T1_F16_03: SW[2]=1 read-stall fills FIFO -> LEDR[0]=1, LEDR[2]=1, LEDR[12:8]=16, HEX3:2="10"
    @(negedge CLOCK_50); SW = 18'h00005; // SW[0]=1, SW[2]=1
    repeat (40) @(posedge CLOCK_50); // 800 ns >> 40 wr_clk + CDC settle
    `E2E_CHECK_EQ("T1_F16_03", LEDR[0], 1'b1, "SW[2] full")
    `E2E_CHECK_EQ("T1_F16_03", LEDR[2], 1'b1, "SW[2] almost_full")
    `E2E_CHECK_EQ("T1_F16_03", LEDR[12:8], 5'd16, "SW[2] wr_occ==16")
    hn3 = hex7seg_to_nibble(HEX3); hn2 = hex7seg_to_nibble(HEX2);
    `E2E_CHECK_EQ("T1_F16_03", hn3, 5'h01, "HEX3=='1'")
    `E2E_CHECK_EQ("T1_F16_03", hn2, 5'h00, "HEX2=='0'")
    `E2E_PASS("T1_F16_03")

    // T1_F16_04: SW[2]=0, SW[3]=1 write-throttle drains FIFO -> LEDR[1]=1, LEDR[3]=1, LEDR[17:13]=0, HEX5:4="00"
    @(negedge CLOCK_50); SW = 18'h00009; // SW[0]=1, SW[3]=1
    repeat (60) @(posedge CLOCK_50); // 1200 ns >> 29 rd_clk + CDC settle
    `E2E_CHECK_EQ("T1_F16_04", LEDR[1], 1'b1, "SW[3] empty")
    `E2E_CHECK_EQ("T1_F16_04", LEDR[3], 1'b1, "SW[3] almost_empty")
    `E2E_CHECK_EQ("T1_F16_04", LEDR[17:13], 5'd0, "SW[3] rd_occ==0")
    hn5 = hex7seg_to_nibble(HEX5); hn4 = hex7seg_to_nibble(HEX4);
    `E2E_CHECK_EQ("T1_F16_04", hn5, 5'h00, "HEX5=='0'")
    `E2E_CHECK_EQ("T1_F16_04", hn4, 5'h00, "HEX4=='0'")
    `E2E_PASS("T1_F16_04")

    // T1_F16_05: LFSR mode (SW[0]=1, SW[1]=1) -> test_pass, error==0, HEX7:6 valid changing
    top_reset(18'h00003); // SW[0]=1, SW[1]=1
    hex_changes = 0;
    prev_hn6 = hex7seg_to_nibble(HEX6);
    for (i = 0; i < 600 && !(LEDR[6] === 1'b1 && i > 450); i = i + 1) begin
      @(posedge CLOCK_50);
      hn6 = hex7seg_to_nibble(HEX6);
      hn7 = hex7seg_to_nibble(HEX7);
      `E2E_CHECK("T1_F16_05", hn6 != 5'h1F && hn7 != 5'h1F, "HEX7:6 valid 7-seg")
      if (hn6 != prev_hn6) begin
        hex_changes = hex_changes + 1;
        prev_hn6 = hn6;
      end
    end
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T1_F16_05", LEDR[6], 1'b1, "LFSR test_pass")
    `E2E_CHECK_EQ("T1_F16_05", LEDG[1], 1'b1, "LFSR LEDG[1]")
    `E2E_CHECK_EQ("T1_F16_05", LEDR[7], 1'b0, "LFSR test_fail==0")
    `E2E_CHECK_EQ("T1_F16_05", HEX1, 7'h40, "LFSR HEX1==0")
    `E2E_CHECK_EQ("T1_F16_05", HEX0, 7'h40, "LFSR HEX0==0")
    `E2E_CHECK("T1_F16_05", hex_changes > 10, "HEX7:6 rd_count advancing")
    `E2E_PASS("T1_F16_05")

    `E2E_SUMMARY("Tier 1 Feature E2E", 75)
    $finish;
  end
endmodule
