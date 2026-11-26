`timescale 1ns/1ps

// ============================================================================
// Tier 2: Boundary, Parameter Variation, Error & Corner Suite (75 Tests)
// Opaque-Box E2E Suite compliant with INTERFACE_SPEC.md & REGISTER_MAP.md.
// ============================================================================

// Reusable parameterized sync_fifo test harness for non-default configs
module t2_sync_harness #(
  parameter int DATA_WIDTH = 8,
  parameter int FIFO_DEPTH = 16,
  parameter int AF = 14,
  parameter int AE = 2,
  parameter int AW = $clog2(FIFO_DEPTH)
)(
  input  logic clk
);
  logic                  rst_n = 1'b0;
  logic                  wr_en = 1'b0;
  logic                  rd_en = 1'b0;
  logic [DATA_WIDTH-1:0] din = '0;
  logic [DATA_WIDTH-1:0] dout;
  logic                  full, empty, almost_full, almost_empty;
  logic [AW:0]           occupancy;

  sync_fifo #(
    .DATA_WIDTH(DATA_WIDTH),
    .FIFO_DEPTH(FIFO_DEPTH),
    .ALMOST_FULL_THRESHOLD(AF),
    .ALMOST_EMPTY_THRESHOLD(AE)
  ) dut (
    .clk         (clk),
    .rst_n       (rst_n),
    .wr_en       (wr_en),
    .rd_en       (rd_en),
    .din         (din),
    .dout        (dout),
    .full        (full),
    .empty       (empty),
    .almost_full (almost_full),
    .almost_empty(almost_empty),
    .occupancy   (occupancy)
  );

  bit                    sb_en = 1'b0;
  logic [DATA_WIDTH-1:0] exp_q[$];
  logic                  rd_valid_d1 = 1'b0;
  logic [DATA_WIDTH-1:0] exp_rd_d1 = '0;
  logic [DATA_WIDTH-1:0] dout_prev = '0;
  logic                  chk_hold = 1'b0;
  int                    full_hits = 0;
  int                    empty_hits = 0;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_valid_d1 <= 1'b0;
      exp_rd_d1   <= '0;
      chk_hold    <= 1'b0;
      exp_q.delete();
    end else if (sb_en) begin
      if (full)  full_hits  = full_hits + 1;
      if (empty) empty_hits = empty_hits + 1;

      assert (int'(occupancy) == exp_q.size() && int'(occupancy) <= FIFO_DEPTH) else begin
        $display("TEST FAILED: [sync(%0d,%0d)] occ=%0d exp=%0d", DATA_WIDTH, FIFO_DEPTH, occupancy, exp_q.size());
        $fatal(1, "sync harness occupancy mismatch");
      end
      assert (full === (int'(occupancy) == FIFO_DEPTH)) else begin
        $display("TEST FAILED: [sync(%0d,%0d)] full=%b occ=%0d", DATA_WIDTH, FIFO_DEPTH, full, occupancy);
        $fatal(1, "sync harness full mismatch");
      end
      assert (empty === (int'(occupancy) == 0)) else begin
        $display("TEST FAILED: [sync(%0d,%0d)] empty=%b occ=%0d", DATA_WIDTH, FIFO_DEPTH, empty, occupancy);
        $fatal(1, "sync harness empty mismatch");
      end
      assert (almost_full === (int'(occupancy) >= AF)) else begin
        $display("TEST FAILED: [sync(%0d,%0d)] af=%b occ=%0d AF=%0d", DATA_WIDTH, FIFO_DEPTH, almost_full, occupancy, AF);
        $fatal(1, "sync harness almost_full mismatch");
      end
      assert (almost_empty === (int'(occupancy) <= AE)) else begin
        $display("TEST FAILED: [sync(%0d,%0d)] ae=%b occ=%0d AE=%0d", DATA_WIDTH, FIFO_DEPTH, almost_empty, occupancy, AE);
        $fatal(1, "sync harness almost_empty mismatch");
      end
      if (chk_hold) begin
        assert (dout === dout_prev) else begin
          $display("TEST FAILED: [sync(%0d,%0d)] dout changed on empty read", DATA_WIDTH, FIFO_DEPTH);
          $fatal(1, "sync harness dout hold failure");
        end
      end
      if (rd_valid_d1) begin
        assert (dout === exp_rd_d1) else begin
          $display("TEST FAILED: [sync(%0d,%0d)] dout=0x%0h exp=0x%0h", DATA_WIDTH, FIFO_DEPTH, dout, exp_rd_d1);
          $fatal(1, "sync harness data mismatch");
        end
      end
      if (rd_en && !empty) begin
        exp_rd_d1   <= exp_q.pop_front();
        rd_valid_d1 <= 1'b1;
      end else begin
        rd_valid_d1 <= 1'b0;
      end
      if (wr_en && !full) begin
        exp_q.push_back(din);
      end
      chk_hold  <= (rd_en && empty);
      dout_prev <= dout;
    end
  end

  task automatic do_reset();
    begin
      sb_en = 1'b0; wr_en = 1'b0; rd_en = 1'b0; din = '0; rst_n = 1'b0;
      exp_q.delete();
      repeat (3) @(posedge clk);
      @(negedge clk); rst_n = 1'b1; sb_en = 1'b1;
    end
  endtask

  task automatic do_write(input logic [DATA_WIDTH-1:0] d);
    begin
      @(negedge clk); wr_en = 1'b1; rd_en = 1'b0; din = d;
      @(posedge clk); #1;
      @(negedge clk); wr_en = 1'b0;
    end
  endtask

  task automatic do_read(output logic [DATA_WIDTH-1:0] d);
    begin
      @(negedge clk); wr_en = 1'b0; rd_en = 1'b1;
      @(posedge clk); #1;
      d = dout;
      @(negedge clk); rd_en = 1'b0;
    end
  endtask
endmodule

// Reusable parameterized async_fifo test harness
module t2_async_harness #(
  parameter int DATA_WIDTH = 8,
  parameter int FIFO_DEPTH = 16,
  parameter int AF = 14,
  parameter int AE = 2,
  parameter int AW = $clog2(FIFO_DEPTH)
);
  real                   wr_hp = 5.0;
  real                   rd_hp = 13.5;
  bit                    wr_clk_en = 1'b0;
  bit                    rd_clk_en = 1'b0;
  bit                    wr_clk_idle = 1'b1;
  bit                    rd_clk_idle = 1'b1;
  logic                  wr_clk = 1'b0;
  logic                  rd_clk = 1'b0;
  logic                  wr_rst_n = 1'b0;
  logic                  rd_rst_n = 1'b0;
  logic                  wr_en = 1'b0;
  logic                  rd_en = 1'b0;
  logic [DATA_WIDTH-1:0] din = '0;
  logic [DATA_WIDTH-1:0] dout;
  logic                  full, almost_full, empty, almost_empty;
  logic [AW:0]           wr_occupancy, rd_occupancy;

  initial begin
    wr_clk = 1'b0;
    forever begin
      wr_clk_idle = 1'b1;
      wait (wr_clk_en);
      wr_clk_idle = 1'b0;
      while (wr_clk_en) begin
        #(wr_hp);
        if (wr_clk_en) wr_clk = ~wr_clk;
      end
      wr_clk = 1'b0;
    end
  end

  initial begin
    rd_clk = 1'b0;
    forever begin
      rd_clk_idle = 1'b1;
      wait (rd_clk_en);
      rd_clk_idle = 1'b0;
      while (rd_clk_en) begin
        #(rd_hp);
        if (rd_clk_en) rd_clk = ~rd_clk;
      end
      rd_clk = 1'b0;
    end
  end

  async_fifo #(
    .DATA_WIDTH(DATA_WIDTH),
    .FIFO_DEPTH(FIFO_DEPTH),
    .ALMOST_FULL_THRESHOLD(AF),
    .ALMOST_EMPTY_THRESHOLD(AE)
  ) dut (
    .wr_clk      (wr_clk),
    .wr_rst_n    (wr_rst_n),
    .wr_en       (wr_en),
    .din         (din),
    .full        (full),
    .almost_full (almost_full),
    .wr_occupancy(wr_occupancy),
    .rd_clk      (rd_clk),
    .rd_rst_n    (rd_rst_n),
    .rd_en       (rd_en),
    .dout        (dout),
    .empty       (empty),
    .almost_empty(almost_empty),
    .rd_occupancy(rd_occupancy)
  );

  bit                    sb_en = 1'b0;
  bit                    chk_skew = 1'b0;
  bit                    chk_mono_wr = 1'b0;
  bit                    chk_mono_rd = 1'b0;
  logic [AW:0]           prev_wr_occ = '0;
  logic [AW:0]           prev_rd_occ = '0;
  logic [DATA_WIDTH-1:0] exp_q[$];
  logic                  rd_valid_d1 = 1'b0;
  logic [DATA_WIDTH-1:0] exp_rd_d1 = '0;
  logic [DATA_WIDTH-1:0] dout_prev = '0;
  logic                  chk_hold = 1'b0;

  always @(posedge wr_clk or negedge wr_rst_n) begin
    if (!wr_rst_n) begin
      prev_wr_occ <= '0;
    end else if (sb_en) begin
      assert (int'(wr_occupancy) <= FIFO_DEPTH) else begin
        $display("TEST FAILED: [async(%0d,%0d)] wr_occ=%0d > %0d", DATA_WIDTH, FIFO_DEPTH, wr_occupancy, FIFO_DEPTH);
        $fatal(1, "async wr_occ bound");
      end
      assert (full === (int'(wr_occupancy) == FIFO_DEPTH)) else begin
        $display("TEST FAILED: [async(%0d,%0d)] full=%b wr_occ=%0d", DATA_WIDTH, FIFO_DEPTH, full, wr_occupancy);
        $fatal(1, "async full mismatch");
      end
      assert (almost_full === (int'(wr_occupancy) >= AF)) else begin
        $display("TEST FAILED: [async(%0d,%0d)] af=%b wr_occ=%0d", DATA_WIDTH, FIFO_DEPTH, almost_full, wr_occupancy);
        $fatal(1, "async af mismatch");
      end
      if (chk_skew) begin
        assert (int'(wr_occupancy) >= exp_q.size()) else begin
          $display("TEST FAILED: [async(%0d,%0d)] wr_occ=%0d < true_occ=%0d", DATA_WIDTH, FIFO_DEPTH, wr_occupancy, exp_q.size());
          $fatal(1, "async wr_occ skew violated");
        end
      end
      if (chk_mono_wr) begin
        assert (wr_occupancy >= prev_wr_occ) else begin
          $display("TEST FAILED: [async(%0d,%0d)] wr_occ decreased %0d -> %0d with rd_en=0", DATA_WIDTH, FIFO_DEPTH, prev_wr_occ, wr_occupancy);
          $fatal(1, "async wr_occ non-monotonic");
        end
      end
      prev_wr_occ <= wr_occupancy;
      if (wr_en && !full) exp_q.push_back(din);
    end
  end

  always @(posedge rd_clk or negedge rd_rst_n) begin
    if (!rd_rst_n) begin
      rd_valid_d1 <= 1'b0;
      exp_rd_d1   <= '0;
      chk_hold    <= 1'b0;
      prev_rd_occ <= '0;
    end else if (sb_en) begin
      assert (int'(rd_occupancy) <= FIFO_DEPTH) else begin
        $display("TEST FAILED: [async(%0d,%0d)] rd_occ=%0d > %0d", DATA_WIDTH, FIFO_DEPTH, rd_occupancy, FIFO_DEPTH);
        $fatal(1, "async rd_occ bound");
      end
      assert (empty === (int'(rd_occupancy) == 0)) else begin
        $display("TEST FAILED: [async(%0d,%0d)] empty=%b rd_occ=%0d", DATA_WIDTH, FIFO_DEPTH, empty, rd_occupancy);
        $fatal(1, "async empty mismatch");
      end
      assert (almost_empty === (int'(rd_occupancy) <= AE)) else begin
        $display("TEST FAILED: [async(%0d,%0d)] ae=%b rd_occ=%0d", DATA_WIDTH, FIFO_DEPTH, almost_empty, rd_occupancy);
        $fatal(1, "async ae mismatch");
      end
      if (chk_skew) begin
        assert (int'(rd_occupancy) <= exp_q.size()) else begin
          $display("TEST FAILED: [async(%0d,%0d)] rd_occ=%0d > true_occ=%0d", DATA_WIDTH, FIFO_DEPTH, rd_occupancy, exp_q.size());
          $fatal(1, "async rd_occ skew violated");
        end
      end
      if (chk_mono_rd) begin
        assert (rd_occupancy <= prev_rd_occ) else begin
          $display("TEST FAILED: [async(%0d,%0d)] rd_occ increased %0d -> %0d with wr_en=0", DATA_WIDTH, FIFO_DEPTH, prev_rd_occ, rd_occupancy);
          $fatal(1, "async rd_occ non-monotonic");
        end
      end
      prev_rd_occ <= rd_occupancy;
      if (chk_hold) begin
        assert (dout === dout_prev) else begin
          $display("TEST FAILED: [async(%0d,%0d)] dout changed on empty read", DATA_WIDTH, FIFO_DEPTH);
          $fatal(1, "async dout hold failed");
        end
      end
      if (rd_valid_d1) begin
        assert (dout === exp_rd_d1) else begin
          $display("TEST FAILED: [async(%0d,%0d)] dout=0x%0h exp=0x%0h", DATA_WIDTH, FIFO_DEPTH, dout, exp_rd_d1);
          $fatal(1, "async data mismatch");
        end
      end
      if (rd_en && !empty) begin
        if (exp_q.size() == 0) begin
          $display("TEST FAILED: [async(%0d,%0d)] read on empty exp_q", DATA_WIDTH, FIFO_DEPTH);
          $fatal(1, "async underflow");
        end
        exp_rd_d1   <= exp_q.pop_front();
        rd_valid_d1 <= 1'b1;
      end else begin
        rd_valid_d1 <= 1'b0;
      end
      chk_hold  <= (rd_en && empty);
      dout_prev <= dout;
    end
  end

  task automatic do_reset(input real whp, input real rhp, input bit coincident);
    begin
      sb_en = 1'b0; chk_skew = 1'b0; chk_mono_wr = 1'b0; chk_mono_rd = 1'b0;
      wr_clk_en = 1'b0; rd_clk_en = 1'b0;
      wr_en = 1'b0; rd_en = 1'b0; din = '0;
      wr_rst_n = 1'b0; rd_rst_n = 1'b0;
      exp_q.delete();
      wait (wr_clk_idle && rd_clk_idle);
      wr_hp = whp; rd_hp = rhp;
      #1;
      if (coincident) begin
        wr_clk_en = 1'b1; rd_clk_en = 1'b1;
      end else begin
        wr_clk_en = 1'b1;
        #1.3;
        rd_clk_en = 1'b1;
      end
      repeat (4) @(posedge wr_clk);
      repeat (4) @(posedge rd_clk);
      @(negedge wr_clk); wr_rst_n = 1'b1;
      @(negedge rd_clk); rd_rst_n = 1'b1;
      sb_en = 1'b1;
    end
  endtask

  task automatic run_stream(input int n_txns, input int wr_prob, input int rd_prob);
    int wc, rc;
    begin
      wc = 0; rc = 0;
      fork
        begin
          while (wc < n_txns) begin
            @(negedge wr_clk);
            if (!full && ($urandom_range(99, 0) < wr_prob)) begin
              wr_en = 1'b1; din = $urandom();
              wc = wc + 1;
            end else wr_en = 1'b0;
            @(posedge wr_clk);
          end
          @(negedge wr_clk); wr_en = 1'b0;
        end
        begin
          while (rc < n_txns) begin
            @(negedge rd_clk);
            if (!empty && ($urandom_range(99, 0) < rd_prob)) begin
              rd_en = 1'b1; rc = rc + 1;
            end else rd_en = 1'b0;
            @(posedge rd_clk);
          end
          @(negedge rd_clk); rd_en = 1'b0;
        end
      join
      repeat (2) @(posedge rd_clk);
    end
  endtask
endmodule

module tier2_boundary_e2e;
`include "e2e_common.svh"
  int g_pass_cnt = 0;
  int g_fail_cnt = 0;
  int g_seed     = 20261125;

  logic clk = 1'b0;
  always #5.0 clk = ~clk; // 100 MHz

  // Sync FIFO parameterized harnesses
  t2_sync_harness #(.DATA_WIDTH(1),  .FIFO_DEPTH(2),   .AF(2),   .AE(0))  u_sf_1x2    (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(32), .FIFO_DEPTH(6),   .AF(5),   .AE(1))  u_sf_32x6   (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(16), .FIFO_DEPTH(10),  .AF(10),  .AE(0))  u_sf_16x10  (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(10),  .AF(8),   .AE(2))  u_sf_8x10   (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(6),   .AF(5),   .AE(1))  u_sf_8x6    (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(16),  .AF(14),  .AE(2))  u_sf_def    (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(32), .FIFO_DEPTH(16),  .AF(14),  .AE(2))  u_sf_32x16  (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(32), .FIFO_DEPTH(32),  .AF(28),  .AE(4))  u_sf_32x32  (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(4),   .AF(3),   .AE(1))  u_sf_8x4    (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(8),   .AF(6),   .AE(2))  u_sf_8x8    (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(16),  .AF(1),   .AE(0))  u_sf_af1    (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(16),  .AF(8),   .AE(8))  u_sf_af8    (.clk(clk));
  t2_sync_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(16),  .AF(16),  .AE(15)) u_sf_af16   (.clk(clk));

  // Async FIFO parameterized harnesses
  t2_async_harness #(.DATA_WIDTH(16), .FIFO_DEPTH(4),   .AF(4),   .AE(0))  u_af_16x4   ();
  t2_async_harness #(.DATA_WIDTH(32), .FIFO_DEPTH(32),  .AF(28),  .AE(4))  u_af_32x32  ();
  t2_async_harness #(.DATA_WIDTH(16), .FIFO_DEPTH(32),  .AF(28),  .AE(4))  u_af_16x32  ();
  t2_async_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(4),   .AF(3),   .AE(1))  u_af_8x4    ();
  t2_async_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(16),  .AF(14),  .AE(2))  u_af_def    ();
  t2_async_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(16),  .AF(1),   .AE(15)) u_af_ovlp   ();
  t2_async_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(32),  .AF(30),  .AE(2))  u_af_8x32   ();
  t2_async_harness #(.DATA_WIDTH(8),  .FIFO_DEPTH(128), .AF(112), .AE(16)) u_af_8x128  ();
  t2_async_harness #(.DATA_WIDTH(32), .FIFO_DEPTH(64),  .AF(56),  .AE(8))  u_af_32x64  ();

  // Max APB (24x255) + Sync FIFO (24x255) for T2_F02_05
  logic        m255_rst_n = 1'b0, m255_wr_en = 1'b0, m255_rd_en = 1'b0;
  logic [23:0] m255_din = 24'h0, m255_dout;
  logic        m255_full, m255_empty, m255_af, m255_ae;
  logic [8:0]  m255_occ;
  sync_fifo #(.DATA_WIDTH(24), .FIFO_DEPTH(255), .ALMOST_FULL_THRESHOLD(250), .ALMOST_EMPTY_THRESHOLD(5)) u_sf_24x255 (
    .clk(clk), .rst_n(m255_rst_n), .wr_en(m255_wr_en), .rd_en(m255_rd_en), .din(m255_din),
    .dout(m255_dout), .full(m255_full), .empty(m255_empty), .almost_full(m255_af), .almost_empty(m255_ae), .occupancy(m255_occ)
  );
  logic        apb255_psel = 1'b0, apb255_penable = 1'b0, apb255_pwrite = 1'b0;
  logic [7:0]  apb255_paddr = 8'h0;
  logic [31:0] apb255_pwdata = 32'h0, apb255_prdata, apb255_ctrl;
  logic        apb255_pready, apb255_pslverr;
  apb_fifo_slave #(.FIFO_DATA_WIDTH(24), .FIFO_DEPTH(255)) u_apb_24x255 (
    .PCLK(clk), .PRESETn(m255_rst_n), .PSEL(apb255_psel), .PENABLE(apb255_penable), .PREADY(apb255_pready),
    .PADDR(apb255_paddr), .PWRITE(apb255_pwrite), .PWDATA(apb255_pwdata), .PRDATA(apb255_prdata), .PSLVERR(apb255_pslverr),
    .sync_full(m255_full), .sync_empty(m255_empty), .sync_almost_full(m255_af), .sync_almost_empty(m255_ae), .sync_occupancy(m255_occ),
    .wr_clk(clk), .wr_rst_n(m255_rst_n), .async_full(1'b0), .async_almost_full(1'b0), .async_wr_occupancy(9'd0),
    .rd_clk(clk), .rd_rst_n(m255_rst_n), .async_empty(1'b1), .async_almost_empty(1'b1), .async_rd_occupancy(9'd0),
    .ctrl_reg(apb255_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  // APB + Sync (16x10) for T2_F13_02
  logic        s10_rst_n = 1'b0, s10_wr_en = 1'b0, s10_rd_en = 1'b0;
  logic [15:0] s10_din = 16'h0, s10_dout;
  logic        s10_full, s10_empty, s10_af, s10_ae;
  logic [4:0]  s10_occ;
  sync_fifo #(.DATA_WIDTH(16), .FIFO_DEPTH(10), .ALMOST_FULL_THRESHOLD(8), .ALMOST_EMPTY_THRESHOLD(2)) u_sf_a10 (
    .clk(clk), .rst_n(s10_rst_n), .wr_en(s10_wr_en), .rd_en(s10_rd_en), .din(s10_din),
    .dout(s10_dout), .full(s10_full), .empty(s10_empty), .almost_full(s10_af), .almost_empty(s10_ae), .occupancy(s10_occ)
  );
  logic        apb10_psel = 1'b0, apb10_penable = 1'b0, apb10_pwrite = 1'b0;
  logic [7:0]  apb10_paddr = 8'h0;
  logic [31:0] apb10_pwdata = 32'h0, apb10_prdata, apb10_ctrl;
  logic        apb10_pready, apb10_pslverr;
  apb_fifo_slave #(.FIFO_DATA_WIDTH(16), .FIFO_DEPTH(10)) u_apb_16x10 (
    .PCLK(clk), .PRESETn(s10_rst_n), .PSEL(apb10_psel), .PENABLE(apb10_penable), .PREADY(apb10_pready),
    .PADDR(apb10_paddr), .PWRITE(apb10_pwrite), .PWDATA(apb10_pwdata), .PRDATA(apb10_prdata), .PSLVERR(apb10_pslverr),
    .sync_full(s10_full), .sync_empty(s10_empty), .sync_almost_full(s10_af), .sync_almost_empty(s10_ae), .sync_occupancy(s10_occ),
    .wr_clk(clk), .wr_rst_n(s10_rst_n), .async_full(1'b0), .async_almost_full(1'b0), .async_wr_occupancy(5'd0),
    .rd_clk(clk), .rd_rst_n(s10_rst_n), .async_empty(1'b1), .async_almost_empty(1'b1), .async_rd_occupancy(5'd0),
    .ctrl_reg(apb10_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  // APB + Async (32x64) for T2_F13_03
  logic        a64_rst_n = 1'b0, a64_wr_en = 1'b0, a64_rd_en = 1'b0;
  logic        a64_rd_clk = 1'b0;
  always #13.5 a64_rd_clk = ~a64_rd_clk;
  logic [31:0] a64_din = 32'h0, a64_dout;
  logic        a64_full, a64_af, a64_empty, a64_ae;
  logic [6:0]  a64_wr_occ, a64_rd_occ;
  async_fifo #(.DATA_WIDTH(32), .FIFO_DEPTH(64), .ALMOST_FULL_THRESHOLD(56), .ALMOST_EMPTY_THRESHOLD(8)) u_af_a64 (
    .wr_clk(clk), .wr_rst_n(a64_rst_n), .wr_en(a64_wr_en), .din(a64_din),
    .full(a64_full), .almost_full(a64_af), .wr_occupancy(a64_wr_occ),
    .rd_clk(a64_rd_clk), .rd_rst_n(a64_rst_n), .rd_en(a64_rd_en), .dout(a64_dout),
    .empty(a64_empty), .almost_empty(a64_ae), .rd_occupancy(a64_rd_occ)
  );
  logic        apb64_psel = 1'b0, apb64_penable = 1'b0, apb64_pwrite = 1'b0;
  logic [7:0]  apb64_paddr = 8'h0;
  logic [31:0] apb64_pwdata = 32'h0, apb64_prdata, apb64_ctrl;
  logic        apb64_pready, apb64_pslverr;
  apb_fifo_slave #(.FIFO_DATA_WIDTH(32), .FIFO_DEPTH(64)) u_apb_32x64 (
    .PCLK(clk), .PRESETn(a64_rst_n), .PSEL(apb64_psel), .PENABLE(apb64_penable), .PREADY(apb64_pready),
    .PADDR(apb64_paddr), .PWRITE(apb64_pwrite), .PWDATA(apb64_pwdata), .PRDATA(apb64_prdata), .PSLVERR(apb64_pslverr),
    .sync_full(1'b0), .sync_empty(1'b1), .sync_almost_full(1'b0), .sync_almost_empty(1'b1), .sync_occupancy(7'd0),
    .wr_clk(clk), .wr_rst_n(a64_rst_n), .async_full(a64_full), .async_almost_full(a64_af), .async_wr_occupancy(a64_wr_occ),
    .rd_clk(a64_rd_clk), .rd_rst_n(a64_rst_n), .async_empty(a64_empty), .async_almost_empty(a64_ae), .async_rd_occupancy(a64_rd_occ),
    .ctrl_reg(apb64_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  // Synchronizers for F06
  logic        sy1_rst_n = 1'b0, sy1_din = 1'b0, sy1_dout;
  synchronizer #(.WIDTH(1), .STAGES(2)) u_sy_1_2 (.clk(clk), .rst_n(sy1_rst_n), .din(sy1_din), .dout(sy1_dout));

  logic        sy4_rst_n = 1'b0;
  logic [4:0]  sy4_din = 5'h0, sy4_dout;
  synchronizer #(.WIDTH(5), .STAGES(4)) u_sy_5_4 (.clk(clk), .rst_n(sy4_rst_n), .din(sy4_din), .dout(sy4_dout));

  logic        sy5_rst_n = 1'b0;
  logic [4:0]  sy5_din = 5'h0, sy5_dout;
  synchronizer #(.WIDTH(5), .STAGES(2)) u_sy_5_2 (.clk(clk), .rst_n(sy5_rst_n), .din(sy5_din), .dout(sy5_dout));

  logic        sy32_rst_n = 1'b0;
  logic [31:0] sy32_din = 32'h0, sy32_dout;
  synchronizer #(.WIDTH(32), .STAGES(2)) u_sy_32_2 (.clk(clk), .rst_n(sy32_rst_n), .din(sy32_din), .dout(sy32_dout));

  // Main APB4 slave (8x16) for F09 & F10 & F13_01 & F14_05 with controllable clocks
  real         ap_pclk_hp = 10.0;
  real         ap_wr_hp   = 5.0;
  real         ap_rd_hp   = 13.5;
  bit          ap_wr_clk_en = 1'b1;
  bit          ap_rd_clk_en = 1'b1;
  logic        ap_pclk = 1'b0, ap_wr_clk = 1'b0, ap_rd_clk = 1'b0;
  initial begin ap_pclk = 1'b0; forever #(ap_pclk_hp) ap_pclk = ~ap_pclk; end
  initial begin ap_wr_clk = 1'b0; forever begin #(ap_wr_hp); if (ap_wr_clk_en) ap_wr_clk = ~ap_wr_clk; else ap_wr_clk = 1'b0; end end
  initial begin ap_rd_clk = 1'b0; forever begin #(ap_rd_hp); if (ap_rd_clk_en) ap_rd_clk = ~ap_rd_clk; else ap_rd_clk = 1'b0; end end

  logic        ap_presetn = 1'b0, ap_wr_rst_n = 1'b0, ap_rd_rst_n = 1'b0;
  logic        ap_psel = 1'b0, ap_penable = 1'b0, ap_pwrite = 1'b0;
  logic [7:0]  ap_paddr = 8'h0;
  logic [31:0] ap_pwdata = 32'h0, ap_prdata, ap_ctrl;
  logic        ap_pready, ap_pslverr;
  logic        ap_af_full = 1'b0, ap_af_af = 1'b0, ap_af_empty = 1'b1, ap_af_ae = 1'b1;
  logic [4:0]  ap_af_wr_occ = 5'd0, ap_af_rd_occ = 5'd0;
  logic [31:0] ap_err_cnt = 32'd0;
  logic        ap_run = 1'b0, ap_pass = 1'b0, ap_fail = 1'b0;

  apb_fifo_slave #(.FIFO_DATA_WIDTH(8), .FIFO_DEPTH(16)) u_apb_main (
    .PCLK(ap_pclk), .PRESETn(ap_presetn), .PSEL(ap_psel), .PENABLE(ap_penable), .PREADY(ap_pready),
    .PADDR(ap_paddr), .PWRITE(ap_pwrite), .PWDATA(ap_pwdata), .PRDATA(ap_prdata), .PSLVERR(ap_pslverr),
    .sync_full(1'b0), .sync_empty(1'b1), .sync_almost_full(1'b0), .sync_almost_empty(1'b1), .sync_occupancy(5'd0),
    .wr_clk(ap_wr_clk), .wr_rst_n(ap_wr_rst_n), .async_full(ap_af_full), .async_almost_full(ap_af_af), .async_wr_occupancy(ap_af_wr_occ),
    .rd_clk(ap_rd_clk), .rd_rst_n(ap_rd_rst_n), .async_empty(ap_af_empty), .async_almost_empty(ap_af_ae), .async_rd_occupancy(ap_af_rd_occ),
    .ctrl_reg(ap_ctrl), .error_count(ap_err_cnt), .test_running(ap_run), .test_pass(ap_pass), .test_fail(ap_fail)
  );

  `E2E_APB_BFM_TASKS(ap_pclk, ap_psel, ap_penable, ap_pready, ap_paddr, ap_pwrite, ap_pwdata, ap_prdata, ap_pslverr)

  // APB protocol monitor for T2_F14_05
  bit ap_mon_en = 1'b0;
  always @(posedge ap_pclk) begin
    if (ap_mon_en && ap_presetn && (!ap_psel || !ap_penable)) begin
      assert (ap_pslverr === 1'b0) else begin
        $display("TEST FAILED: [T2_F14_05] PSLVERR=%b outside ACCESS (PSEL=%b PENABLE=%b)", ap_pslverr, ap_psel, ap_penable);
        $fatal(1, "APB PSLVERR outside ACCESS");
      end
    end
  end

  // Pattern generator & Data checker harnesses for F15
  logic        pg16_rst_n = 1'b0, pg16_en = 1'b0, pg16_mode = 1'b1, pg16_full = 1'b0, pg16_wr_en, pg16_act;
  logic [15:0] pg16_din; logic [31:0] pg16_cnt;
  pattern_generator #(.DATA_WIDTH(16)) u_pg16 (.wr_clk(clk), .wr_rst_n(pg16_rst_n), .enable(pg16_en), .mode(pg16_mode), .full(pg16_full), .wr_en(pg16_wr_en), .din(pg16_din), .wr_count(pg16_cnt), .active(pg16_act));

  logic        pg12_rst_n = 1'b0, pg12_en = 1'b0, pg12_mode = 1'b1, pg12_full = 1'b0, pg12_wr_en, pg12_act;
  logic [11:0] pg12_din; logic [31:0] pg12_cnt;
  pattern_generator #(.DATA_WIDTH(12)) u_pg12 (.wr_clk(clk), .wr_rst_n(pg12_rst_n), .enable(pg12_en), .mode(pg12_mode), .full(pg12_full), .wr_en(pg12_wr_en), .din(pg12_din), .wr_count(pg12_cnt), .active(pg12_act));

  logic        pg24_rst_n = 1'b0, pg24_en = 1'b0, pg24_mode = 1'b1, pg24_full = 1'b0, pg24_wr_en, pg24_act;
  logic [23:0] pg24_din; logic [31:0] pg24_cnt;
  pattern_generator #(.DATA_WIDTH(24)) u_pg24 (.wr_clk(clk), .wr_rst_n(pg24_rst_n), .enable(pg24_en), .mode(pg24_mode), .full(pg24_full), .wr_en(pg24_wr_en), .din(pg24_din), .wr_count(pg24_cnt), .active(pg24_act));

  logic        pg8_rst_n = 1'b0, pg8_en = 1'b0, pg8_mode = 1'b1, pg8_full = 1'b0, pg8_wr_en, pg8_act;
  logic [7:0]  pg8_din; logic [31:0] pg8_cnt;
  pattern_generator #(.DATA_WIDTH(8)) u_pg8 (.wr_clk(clk), .wr_rst_n(pg8_rst_n), .enable(pg8_en), .mode(pg8_mode), .full(pg8_full), .wr_en(pg8_wr_en), .din(pg8_din), .wr_count(pg8_cnt), .active(pg8_act));

  logic        dc16_rst_n = 1'b0, dc16_en = 1'b0, dc16_mode = 1'b0, dc16_empty = 1'b1;
  logic [7:0]  dc16_dout = 8'h0;
  logic        dc16_rd_en, dc16_run, dc16_pass, dc16_fail;
  logic [31:0] dc16_rd_cnt, dc16_err_cnt;
  data_checker #(.DATA_WIDTH(8), .PASS_MIN_COUNT(16)) u_dc16 (
    .rd_clk(clk), .rd_rst_n(dc16_rst_n), .enable(dc16_en), .mode(dc16_mode), .empty(dc16_empty),
    .dout(dc16_dout), .rd_en(dc16_rd_en), .rd_count(dc16_rd_cnt), .error_count(dc16_err_cnt),
    .test_running(dc16_run), .test_pass(dc16_pass), .test_fail(dc16_fail)
  );

  logic        dcw16_rst_n = 1'b0, dcw16_en = 1'b0, dcw16_mode = 1'b1, dcw16_empty = 1'b1;
  logic [15:0] dcw16_dout = 16'h0;
  logic        dcw16_rd_en, dcw16_run, dcw16_pass, dcw16_fail;
  logic [31:0] dcw16_rd_cnt, dcw16_err_cnt;
  data_checker #(.DATA_WIDTH(16), .PASS_MIN_COUNT(8)) u_dc_w16 (
    .rd_clk(clk), .rd_rst_n(dcw16_rst_n), .enable(dcw16_en), .mode(dcw16_mode), .empty(dcw16_empty),
    .dout(dcw16_dout), .rd_en(dcw16_rd_en), .rd_count(dcw16_rd_cnt), .error_count(dcw16_err_cnt),
    .test_running(dcw16_run), .test_pass(dcw16_pass), .test_fail(dcw16_fail)
  );

  // DE2-115 top_module for F13 & F16
  logic        CLOCK_50 = 1'b0;
  always #10.0 CLOCK_50 = ~CLOCK_50;
  logic [3:0]  KEY = 4'b1110;
  logic [17:0] SW  = 18'h0;
  logic [17:0] LEDR;
  logic [8:0]  LEDG;
  logic [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7;

  top_module u_top (
    .CLOCK_50(CLOCK_50), .KEY(KEY), .SW(SW), .LEDR(LEDR), .LEDG(LEDG),
    .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .HEX7(HEX7)
  );

  // Generic APB helper for specific 255 / 10 / 64 instances
  task automatic apb_read_255(input string tid, input logic [7:0] addr, output logic [31:0] rd);
    begin
      @(negedge clk); apb255_psel = 1'b1; apb255_penable = 1'b0; apb255_pwrite = 1'b0; apb255_paddr = addr;
      @(posedge clk); `E2E_CHECK_EQ(tid, apb255_pslverr, 1'b0, "255 SETUP PSLVERR")
      @(negedge clk); apb255_penable = 1'b1;
      @(posedge clk); `E2E_CHECK_EQ(tid, apb255_pready, 1'b1, "255 PREADY")
      `E2E_CHECK_EQ(tid, apb255_pslverr, 1'b0, "255 PSLVERR")
      rd = apb255_prdata;
      @(negedge clk); apb255_psel = 1'b0; apb255_penable = 1'b0;
    end
  endtask

  task automatic apb_read_10(input string tid, input logic [7:0] addr, output logic [31:0] rd);
    begin
      @(negedge clk); apb10_psel = 1'b1; apb10_penable = 1'b0; apb10_pwrite = 1'b0; apb10_paddr = addr;
      @(posedge clk); `E2E_CHECK_EQ(tid, apb10_pslverr, 1'b0, "10 SETUP PSLVERR")
      @(negedge clk); apb10_penable = 1'b1;
      @(posedge clk); `E2E_CHECK_EQ(tid, apb10_pready, 1'b1, "10 PREADY")
      rd = apb10_prdata;
      @(negedge clk); apb10_psel = 1'b0; apb10_penable = 1'b0;
    end
  endtask

  task automatic apb_read_64(input string tid, input logic [7:0] addr, output logic [31:0] rd);
    begin
      @(negedge clk); apb64_psel = 1'b1; apb64_penable = 1'b0; apb64_pwrite = 1'b0; apb64_paddr = addr;
      @(posedge clk); `E2E_CHECK_EQ(tid, apb64_pslverr, 1'b0, "64 SETUP PSLVERR")
      @(negedge clk); apb64_penable = 1'b1;
      @(posedge clk); `E2E_CHECK_EQ(tid, apb64_pready, 1'b1, "64 PREADY")
      rd = apb64_prdata;
      @(negedge clk); apb64_psel = 1'b0; apb64_penable = 1'b0;
    end
  endtask

  task automatic apb_co_reset(input real php, input real whp, input real rhp);
    begin
      ap_psel = 1'b0; ap_penable = 1'b0; ap_pwrite = 1'b0; ap_paddr = 8'h0; ap_pwdata = 32'h0;
      ap_af_full = 1'b0; ap_af_af = 1'b0; ap_af_wr_occ = 5'd0;
      ap_af_empty = 1'b1; ap_af_ae = 1'b1; ap_af_rd_occ = 5'd0;
      ap_err_cnt = 32'd0; ap_run = 1'b0; ap_pass = 1'b0; ap_fail = 1'b0;
      ap_pclk_hp = php; ap_wr_hp = whp; ap_rd_hp = rhp;
      ap_wr_clk_en = 1'b1; ap_rd_clk_en = 1'b1;
      ap_presetn = 1'b0; ap_wr_rst_n = 1'b0; ap_rd_rst_n = 1'b0;
      repeat (4) @(posedge ap_pclk);
      repeat (4) @(posedge ap_wr_clk);
      repeat (4) @(posedge ap_rd_clk);
      @(negedge ap_pclk); ap_presetn = 1'b1;
      @(negedge ap_wr_clk); ap_wr_rst_n = 1'b1;
      @(negedge ap_rd_clk); ap_rd_rst_n = 1'b1;
      repeat (6) @(posedge ap_pclk);
      repeat (6) @(posedge ap_wr_clk);
      repeat (6) @(posedge ap_rd_clk);
    end
  endtask

  task automatic top_reset(input logic [17:0] init_sw);
    int w;
    begin
      SW = init_sw; KEY = 4'b1110;
      repeat (10) @(posedge CLOCK_50);
      @(negedge CLOCK_50); KEY = 4'b1111;
      for (w = 0; w < 200 && (LEDG[0] !== 1'b1); w = w + 1) begin
        @(posedge CLOCK_50);
      end
      `E2E_CHECK("TOP_PLL", LEDG[0] === 1'b1, "PLL did not lock")
      repeat (12) @(posedge CLOCK_50);
    end
  endtask

  initial begin
    int i, j, dummy_seed, cnt, seen_mask, coherent_samples;
    logic        d1;
    logic [7:0]  d8, exp_l;
    logic [15:0] d16;
    logic [31:0] d32, rdata, rdata2, r_stat_before, r_stat_after;
    logic [6:0]  f_h0, f_h1, f_h2, f_h3, f_h4, f_h5, f_h6, f_h7;
    logic [4:0]  hn;
    string       wave_path;

    if (!$value$plusargs("SEED=%d", g_seed)) g_seed = 20261125;
    dummy_seed = $urandom(g_seed);
    $display("TIER 2 E2E START (SEED=%0d)", g_seed);

    if ($test$plusargs("WAVE")) begin
      if (!$value$plusargs("WAVEFILE=%s", wave_path)) wave_path = "testbench/waves/tier2_boundary_e2e.vcd";
      $dumpfile(wave_path);
      $dumpvars(0, tier2_boundary_e2e);
    end

    // ======================== F02: Parameter Variations (5) ========================
    // T2_F02_01: sync_fifo(1, 2, 2, 0)
    u_sf_1x2.do_reset();
    u_sf_1x2.do_write(1'b0); u_sf_1x2.do_write(1'b1);
    `E2E_CHECK_EQ("T2_F02_01", u_sf_1x2.full, 1'b1, "1x2 full")
    u_sf_1x2.do_read(d1); `E2E_CHECK_EQ("T2_F02_01", d1, 1'b0, "1x2 rd 0")
    u_sf_1x2.do_read(d1); `E2E_CHECK_EQ("T2_F02_01", d1, 1'b1, "1x2 rd 1")
    `E2E_CHECK_EQ("T2_F02_01", u_sf_1x2.empty, 1'b1, "1x2 empty")
    `E2E_PASS("T2_F02_01")

    // T2_F02_02: sync_fifo(32, 6, 5, 1) non-pow2
    u_sf_32x6.do_reset();
    for (j = 0; j < 3; j = j + 1) begin
      for (i = 0; i < 6; i = i + 1) u_sf_32x6.do_write(32'h1000_0000 + j * 16 + i);
      `E2E_CHECK_EQ("T2_F02_02", u_sf_32x6.full, 1'b1, "32x6 full")
      for (i = 0; i < 3; i = i + 1) u_sf_32x6.do_read(d32);
      for (i = 0; i < 3; i = i + 1) u_sf_32x6.do_write(32'h2000_0000 + j * 16 + i);
      for (i = 0; i < 6; i = i + 1) u_sf_32x6.do_read(d32);
    end
    `E2E_PASS("T2_F02_02")

    // T2_F02_03: sync_fifo(16, 10, 10, 0) non-pow2 + extreme thresholds
    u_sf_16x10.do_reset();
    for (i = 0; i < 10; i = i + 1) begin
      `E2E_CHECK_EQ("T2_F02_03", u_sf_16x10.almost_full, 1'b0, "af==0 below 10")
      u_sf_16x10.do_write(16'hB000 + i[15:0]);
      `E2E_CHECK_EQ("T2_F02_03", u_sf_16x10.almost_empty, 1'b0, "ae==0 above 0")
    end
    `E2E_CHECK_EQ("T2_F02_03", u_sf_16x10.almost_full, 1'b1, "af==1 at 10")
    for (i = 0; i < 10; i = i + 1) u_sf_16x10.do_read(d16);
    `E2E_CHECK_EQ("T2_F02_03", u_sf_16x10.almost_empty, 1'b1, "ae==1 at 0")
    `E2E_PASS("T2_F02_03")

    // T2_F02_04: async_fifo(16, 4, 4, 0) min valid depth=4, 80 words (20 wraps)
    u_af_16x4.do_reset(5.0, 13.5, 1'b0);
    u_af_16x4.run_stream(80, 75, 100);
    `E2E_CHECK_EQ("T2_F02_04", u_af_16x4.exp_q.size(), 0, "16x4 80 words drained")
    `E2E_PASS("T2_F02_04")

    // T2_F02_05: apb(24, 255) + sync_fifo(24, 255)
    m255_rst_n = 1'b0; m255_wr_en = 1'b0; m255_rd_en = 1'b0; m255_din = 24'h0;
    repeat (3) @(posedge clk);
    @(negedge clk); m255_rst_n = 1'b1;
    for (i = 0; i < 255; i = i + 1) begin
      @(negedge clk); m255_wr_en = 1'b1; m255_din = i[23:0];
      @(posedge clk); #1;
    end
    @(negedge clk); m255_wr_en = 1'b0;
    apb_read_255("T2_F02_05", 8'h1C, rdata); `E2E_CHECK_EQ("T2_F02_05", rdata, 32'h0701_FF18, "255 FIFO_INFO")
    apb_read_255("T2_F02_05", 8'h04, rdata); `E2E_CHECK_EQ("T2_F02_05", rdata, 32'd255, "255 SYNC_COUNT")
    apb_read_255("T2_F02_05", 8'h00, rdata); `E2E_CHECK_EQ("T2_F02_05", rdata, 32'h0000_0005, "255 SYNC_STATUS")
    `E2E_PASS("T2_F02_05")

    // ======================== F03: Sync Core Boundaries (5) ========================
    // T2_F03_01: Modulo-10 pointer wrap boundary
    u_sf_8x10.do_reset();
    for (i = 0; i < 10; i = i + 1) u_sf_8x10.do_write(i[7:0]);
    for (i = 0; i < 9; i = i + 1)  u_sf_8x10.do_read(d8);
    for (i = 0; i < 9; i = i + 1)  u_sf_8x10.do_write(8'hA0 + i[7:0]);
    `E2E_CHECK_EQ("T2_F03_01", u_sf_8x10.full, 1'b1, "mod-10 full")
    for (i = 0; i < 10; i = i + 1) u_sf_8x10.do_read(d8);
    `E2E_CHECK_EQ("T2_F03_01", u_sf_8x10.empty, 1'b1, "mod-10 empty")
    `E2E_PASS("T2_F03_01")

    // T2_F03_02: Async reset mid-cycle while full=1, wr_en=1, rd_en=1
    u_sf_def.do_reset();
    for (i = 0; i < 16; i = i + 1) u_sf_def.do_write(8'h30 + i[7:0]);
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'h77;
    #2; // 3ns before posedge clk
    u_sf_def.sb_en = 1'b0;
    u_sf_def.rst_n = 1'b0;
    u_sf_def.exp_q.delete();
    #1;
    `E2E_CHECK_EQ("T2_F03_02", u_sf_def.empty, 1'b1, "mid-cycle async rst empty")
    `E2E_CHECK_EQ("T2_F03_02", u_sf_def.almost_empty, 1'b1, "mid-cycle async rst ae")
    `E2E_CHECK_EQ("T2_F03_02", u_sf_def.full, 1'b0, "mid-cycle async rst full")
    `E2E_CHECK_EQ("T2_F03_02", u_sf_def.occupancy, 5'd0, "mid-cycle async rst occ")
    `E2E_CHECK_EQ("T2_F03_02", u_sf_def.dout, 8'h00, "mid-cycle async rst dout")
    `E2E_PASS("T2_F03_02")

    // T2_F03_03: Sync reset deassertion timing
    u_sf_def.do_reset();
    @(posedge clk); #1;
    u_sf_def.sb_en = 1'b0; u_sf_def.rst_n = 1'b0; u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0; u_sf_def.exp_q.delete();
    repeat (2) @(posedge clk);
    #1; u_sf_def.rst_n = 1'b1; u_sf_def.sb_en = 1'b1;
    @(posedge clk); #1;
    `E2E_CHECK_EQ("T2_F03_03", u_sf_def.empty, 1'b1, "rst release +1ns empty")
    `E2E_CHECK_EQ("T2_F03_03", u_sf_def.occupancy, 5'd0, "rst release +1ns occ==0")
    `E2E_PASS("T2_F03_03")

    // T2_F03_04: Extreme bit patterns on 32-bit sync_fifo
    u_sf_32x16.do_reset();
    u_sf_32x16.do_write(32'h0000_0000);
    u_sf_32x16.do_write(32'hFFFF_FFFF);
    u_sf_32x16.do_write(32'hAAAA_5555);
    u_sf_32x16.do_write(32'h5555_AAAA);
    u_sf_32x16.do_read(d32); `E2E_CHECK_EQ("T2_F03_04", d32, 32'h0000_0000, "pattern 0")
    u_sf_32x16.do_read(d32); `E2E_CHECK_EQ("T2_F03_04", d32, 32'hFFFF_FFFF, "pattern F")
    u_sf_32x16.do_read(d32); `E2E_CHECK_EQ("T2_F03_04", d32, 32'hAAAA_5555, "pattern A5")
    u_sf_32x16.do_read(d32); `E2E_CHECK_EQ("T2_F03_04", d32, 32'h5555_AAAA, "pattern 5A")
    `E2E_PASS("T2_F03_04")

    // T2_F03_05: Reset while dout == 32'hDEAD_BEEF
    u_sf_32x32.do_reset();
    u_sf_32x32.do_write(32'hDEAD_BEEF);
    u_sf_32x32.do_read(d32);
    `E2E_CHECK_EQ("T2_F03_05", d32, 32'hDEAD_BEEF, "loaded DEAD_BEEF")
    u_sf_32x32.sb_en = 1'b0; u_sf_32x32.rst_n = 1'b0; u_sf_32x32.exp_q.delete();
    #1;
    `E2E_CHECK_EQ("T2_F03_05", u_sf_32x32.dout, 32'h0000_0000, "reset cleared dout")
    `E2E_PASS("T2_F03_05")

    // ======================== F04: Sync R/W Boundaries (5) ========================
    // T2_F04_01: Sustained 10-cycle overflow
    u_sf_8x4.do_reset();
    for (i = 0; i < 4; i = i + 1) u_sf_8x4.do_write(8'h10 + i[7:0]);
    for (i = 0; i < 10; i = i + 1) u_sf_8x4.do_write(8'hF0 + i[7:0]);
    `E2E_CHECK_EQ("T2_F04_01", u_sf_8x4.occupancy, 3'd4, "4-deep overflow occ==4")
    for (i = 0; i < 4; i = i + 1) begin
      u_sf_8x4.do_read(d8);
      `E2E_CHECK_EQ("T2_F04_01", d8, 8'h10 + i[7:0], "original 4 intact")
    end
    `E2E_PASS("T2_F04_01")

    // T2_F04_02: Sustained 10-cycle underflow holding 8'hC3
    u_sf_8x4.do_reset();
    u_sf_8x4.do_write(8'hC3);
    u_sf_8x4.do_read(d8);
    `E2E_CHECK_EQ("T2_F04_02", d8, 8'hC3, "read C3")
    for (i = 0; i < 10; i = i + 1) begin
      u_sf_8x4.do_read(d8);
      `E2E_CHECK_EQ("T2_F04_02", d8, 8'hC3, "underflow holds C3")
    end
    `E2E_PASS("T2_F04_02")

    // T2_F04_03: Boundary sim R/W at occ=1, 2, 14, 15
    u_sf_def.do_reset();
    u_sf_def.do_write(8'h01); // occ=1
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'h02;
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_03", u_sf_def.occupancy, 5'd1, "sim RW occ=1")
    @(negedge clk); u_sf_def.rd_en = 1'b0; u_sf_def.din = 8'h03; // occ->2
    @(posedge clk); #1;
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'h04;
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_03", u_sf_def.occupancy, 5'd2, "sim RW occ=2")
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    for (i = 0; i < 12; i = i + 1) u_sf_def.do_write(8'h20 + i[7:0]); // occ=14
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'h30;
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_03", u_sf_def.occupancy, 5'd14, "sim RW occ=14")
    @(negedge clk); u_sf_def.rd_en = 1'b0; u_sf_def.din = 8'h31; // occ->15
    @(posedge clk); #1;
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'h32;
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_03", u_sf_def.occupancy, 5'd15, "sim RW occ=15")
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    `E2E_PASS("T2_F04_03")

    // T2_F04_04: Alternating empty sim R/W (0->1) and full sim R/W (16->15->15)
    u_sf_def.do_reset();
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'h51;
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_04", u_sf_def.occupancy, 5'd1, "empty sim RW -> 1")
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    for (i = 0; i < 15; i = i + 1) u_sf_def.do_write(8'h60 + i[7:0]);
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'hEE;
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_04", u_sf_def.occupancy, 5'd15, "full sim RW -> 15")
    @(negedge clk); u_sf_def.din = 8'hAA;
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_04", u_sf_def.occupancy, 5'd15, "occ=15 sim RW -> 15")
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    `E2E_PASS("T2_F04_04")

    // T2_F04_05: Continuous 32-cycle sim R/W at DEPTH=8 starting at occ=4
    u_sf_8x8.do_reset();
    for (i = 0; i < 4; i = i + 1) u_sf_8x8.do_write(i[7:0]);
    for (i = 0; i < 32; i = i + 1) begin
      @(negedge clk); u_sf_8x8.wr_en = 1'b1; u_sf_8x8.rd_en = 1'b1; u_sf_8x8.din = 8'h40 + i[7:0];
      @(posedge clk); #1; `E2E_CHECK_EQ("T2_F04_05", u_sf_8x8.occupancy, 4'd4, "32-cycle sim RW occ==4")
    end
    @(negedge clk); u_sf_8x8.wr_en = 1'b0; u_sf_8x8.rd_en = 1'b0;
    for (i = 0; i < 4; i = i + 1) u_sf_8x8.do_read(d8);
    `E2E_PASS("T2_F04_05")

    // ======================== F05: Async Core Boundaries (5) ========================
    // T2_F05_01: 150M -> 10M (15:1), 128 txns
    u_af_32x32.do_reset(3.333, 50.0, 1'b0);
    u_af_32x32.run_stream(128, 80, 100);
    `E2E_CHECK_EQ("T2_F05_01", u_af_32x32.exp_q.size(), 0, "15:1 drained")
    `E2E_PASS("T2_F05_01")

    // T2_F05_02: 10M -> 150M (1:15), 128 txns
    u_af_16x32.do_reset(50.0, 3.333, 1'b0);
    u_af_16x32.run_stream(128, 100, 80);
    `E2E_CHECK_EQ("T2_F05_02", u_af_16x32.exp_q.size(), 0, "1:15 drained")
    `E2E_PASS("T2_F05_02")

    // T2_F05_03: Sustained 20-cycle async overflow at depth=4
    u_af_8x4.do_reset(5.0, 13.5, 1'b0);
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge u_af_8x4.wr_clk); u_af_8x4.wr_en = 1'b1; u_af_8x4.din = 8'h80 + i[7:0];
      @(posedge u_af_8x4.wr_clk); #1;
    end
    for (i = 0; i < 20; i = i + 1) begin
      @(negedge u_af_8x4.wr_clk); u_af_8x4.wr_en = 1'b1; u_af_8x4.din = 8'hE0 + i[7:0];
      @(posedge u_af_8x4.wr_clk); #1;
    end
    @(negedge u_af_8x4.wr_clk); u_af_8x4.wr_en = 1'b0;
    repeat (5) @(posedge u_af_8x4.rd_clk);
    for (i = 0; i < 4; i = i + 1) begin
      @(negedge u_af_8x4.rd_clk); u_af_8x4.rd_en = 1'b1;
      @(posedge u_af_8x4.rd_clk); #1;
      `E2E_CHECK_EQ("T2_F05_03", u_af_8x4.dout, 8'h80 + i[7:0], "4-deep overflow drain")
    end
    @(negedge u_af_8x4.rd_clk); u_af_8x4.rd_en = 1'b0;
    `E2E_PASS("T2_F05_03")

    // T2_F05_04: Sustained 20-cycle async underflow holding 8'h9E
    u_af_8x4.do_reset(5.0, 13.5, 1'b0);
    @(negedge u_af_8x4.wr_clk); u_af_8x4.wr_en = 1'b1; u_af_8x4.din = 8'h9E;
    @(posedge u_af_8x4.wr_clk); #1;
    @(negedge u_af_8x4.wr_clk); u_af_8x4.wr_en = 1'b0;
    repeat (5) @(posedge u_af_8x4.rd_clk);
    @(negedge u_af_8x4.rd_clk); u_af_8x4.rd_en = 1'b1;
    @(posedge u_af_8x4.rd_clk); #1;
    `E2E_CHECK_EQ("T2_F05_04", u_af_8x4.dout, 8'h9E, "read 9E")
    for (i = 0; i < 20; i = i + 1) begin
      @(negedge u_af_8x4.rd_clk); u_af_8x4.rd_en = 1'b1;
      @(posedge u_af_8x4.rd_clk); #1;
      `E2E_CHECK_EQ("T2_F05_04", u_af_8x4.dout, 8'h9E, "underflow holds 9E")
    end
    @(negedge u_af_8x4.rd_clk); u_af_8x4.rd_en = 1'b0;
    `E2E_PASS("T2_F05_04")

    // T2_F05_05: Asymmetric reset release (wr_rst_n early, then rd_rst_n early)
    u_af_def.sb_en = 1'b0; u_af_def.wr_rst_n = 1'b0; u_af_def.rd_rst_n = 1'b0;
    u_af_def.wr_en = 1'b0; u_af_def.rd_en = 1'b0; u_af_def.exp_q.delete();
    u_af_def.wr_clk_en = 1'b0; u_af_def.rd_clk_en = 1'b0;
    wait (u_af_def.wr_clk_idle && u_af_def.rd_clk_idle);
    u_af_def.wr_hp = 5.0; u_af_def.rd_hp = 13.5;
    #1;
    u_af_def.wr_clk_en = 1'b1; #1.3; u_af_def.rd_clk_en = 1'b1;
    repeat (4) @(posedge u_af_def.wr_clk);
    @(negedge u_af_def.wr_clk); u_af_def.wr_rst_n = 1'b1;
    repeat (5) @(posedge u_af_def.wr_clk);
    @(negedge u_af_def.rd_clk); u_af_def.rd_rst_n = 1'b1;
    u_af_def.sb_en = 1'b1;
    u_af_def.run_stream(64, 70, 100);
    `E2E_CHECK_EQ("T2_F05_05", u_af_def.exp_q.size(), 0, "asym reset wr_rst_n early 64 words")
    // Also verify rd_rst_n releasing 5 rd_clk cycles before wr_rst_n
    u_af_def.sb_en = 1'b0; u_af_def.wr_rst_n = 1'b0; u_af_def.rd_rst_n = 1'b0;
    u_af_def.wr_en = 1'b0; u_af_def.rd_en = 1'b0; u_af_def.exp_q.delete();
    repeat (4) @(posedge u_af_def.rd_clk);
    @(negedge u_af_def.rd_clk); u_af_def.rd_rst_n = 1'b1;
    repeat (5) @(posedge u_af_def.rd_clk);
    @(negedge u_af_def.wr_clk); u_af_def.wr_rst_n = 1'b1;
    u_af_def.sb_en = 1'b1;
    u_af_def.run_stream(64, 70, 100);
    `E2E_CHECK_EQ("T2_F05_05", u_af_def.exp_q.size(), 0, "asym reset rd_rst_n early 64 words")
    `E2E_PASS("T2_F05_05")

    // ======================== F06: Synchronizer Corners (5) ========================
    // T2_F06_01: Level capture & async reset clear on WIDTH=1, STAGES=2
    sy1_rst_n = 1'b0; sy1_din = 1'b0;
    repeat (2) @(posedge clk);
    @(negedge clk); sy1_rst_n = 1'b1; sy1_din = 1'b1;
    repeat (2) @(posedge clk); #1;
    `E2E_CHECK_EQ("T2_F06_01", sy1_dout, 1'b1, "level captured")
    #2; sy1_rst_n = 1'b0; #1;
    `E2E_CHECK_EQ("T2_F06_01", sy1_dout, 1'b0, "async reset cleared")
    `E2E_PASS("T2_F06_01")

    // T2_F06_02: STAGES=4
    sy4_rst_n = 1'b0; sy4_din = 5'h00;
    repeat (2) @(posedge clk);
    @(negedge clk); sy4_rst_n = 1'b1; sy4_din = 5'h1F;
    repeat (3) begin
      @(posedge clk); #1; `E2E_CHECK_EQ("T2_F06_02", sy4_dout, 5'h00, "STAGES=4 wait")
    end
    @(posedge clk); #1; `E2E_CHECK_EQ("T2_F06_02", sy4_dout, 5'h1F, "STAGES=4 capture")
    `E2E_PASS("T2_F06_02")

    // T2_F06_03: Mid-flight async reset when stage-1 != stage-2
    sy5_rst_n = 1'b0; sy5_din = 5'h00;
    repeat (2) @(posedge clk);
    @(negedge clk); sy5_rst_n = 1'b1; sy5_din = 5'h1F;
    @(posedge clk); #2; // stage-1=5'h1F, stage-2=5'h00
    sy5_rst_n = 1'b0; sy5_din = 5'h00; #1;
    `E2E_CHECK_EQ("T2_F06_03", sy5_dout, 5'h00, "mid-flight reset dout==0")
    @(negedge clk); sy5_rst_n = 1'b1;
    repeat (3) begin
      @(posedge clk); #1; `E2E_CHECK_EQ("T2_F06_03", sy5_dout, 5'h00, "no stale leak after reset")
    end
    `E2E_PASS("T2_F06_03")

    // T2_F06_04: 32-bit one-hot sweep
    sy32_rst_n = 1'b0; sy32_din = 32'h0;
    repeat (2) @(posedge clk);
    @(negedge clk); sy32_rst_n = 1'b1;
    for (i = 0; i < 32; i = i + 1) begin
      @(negedge clk); sy32_din = (32'h0000_0001 << i);
      repeat (2) @(posedge clk); #1;
      `E2E_CHECK_EQ("T2_F06_04", sy32_dout, (32'h0000_0001 << i), "32-bit one-hot")
    end
    `E2E_PASS("T2_F06_04")

    // T2_F06_05: Coincident 0ps delta 100M/100M clocks in async_fifo (200 cycles)
    u_af_def.do_reset(5.0, 5.0, 1'b1);
    u_af_def.run_stream(200, 60, 60);
    `E2E_CHECK_EQ("T2_F06_05", u_af_def.exp_q.size(), 0, "coincident 200 txns")
    `E2E_PASS("T2_F06_05")

    // ======================== F07: Extreme Thresholds (5) ========================
    // T2_F07_01: AF=1, AE=0
    u_sf_af1.do_reset();
    for (i = 0; i < 16; i = i + 1) u_sf_af1.do_write(i[7:0]);
    for (i = 0; i < 16; i = i + 1) u_sf_af1.do_read(d8);
    `E2E_PASS("T2_F07_01")

    // T2_F07_02: AF=8, AE=8 (both asserted at occ==8)
    u_sf_af8.do_reset();
    for (i = 0; i < 8; i = i + 1) u_sf_af8.do_write(i[7:0]);
    `E2E_CHECK_EQ("T2_F07_02", u_sf_af8.almost_full, 1'b1, "AF==AE==8 af=1")
    `E2E_CHECK_EQ("T2_F07_02", u_sf_af8.almost_empty, 1'b1, "AF==AE==8 ae=1")
    for (i = 8; i < 16; i = i + 1) u_sf_af8.do_write(i[7:0]);
    for (i = 0; i < 16; i = i + 1) u_sf_af8.do_read(d8);
    `E2E_PASS("T2_F07_02")

    // T2_F07_03: AF=16, AE=15
    u_sf_af16.do_reset();
    for (i = 0; i < 15; i = i + 1) u_sf_af16.do_write(i[7:0]);
    `E2E_CHECK_EQ("T2_F07_03", u_sf_af16.almost_empty, 1'b1, "ae=1 at 15")
    `E2E_CHECK_EQ("T2_F07_03", u_sf_af16.almost_full, 1'b0, "af=0 at 15")
    u_sf_af16.do_write(8'h0F);
    `E2E_CHECK_EQ("T2_F07_03", u_sf_af16.almost_empty, 1'b0, "ae=0 at 16")
    `E2E_CHECK_EQ("T2_F07_03", u_sf_af16.almost_full, 1'b1, "af=1 at 16")
    `E2E_PASS("T2_F07_03")

    // T2_F07_04: Overlapping async AF=1, AE=15
    u_af_ovlp.do_reset(5.0, 13.5, 1'b0);
    u_af_ovlp.run_stream(32, 70, 70);
    `E2E_CHECK_EQ("T2_F07_04", u_af_ovlp.exp_q.size(), 0, "async overlapping thresholds")
    `E2E_PASS("T2_F07_04")

    // T2_F07_05: Depth-32 rapid oscillation around AF=30, AE=2
    u_af_8x32.do_reset(5.0, 13.5, 1'b0);
    u_af_8x32.run_stream(120, 80, 60);
    `E2E_CHECK_EQ("T2_F07_05", u_af_8x32.exp_q.size(), 0, "depth-32 oscillation")
    `E2E_PASS("T2_F07_05")

    // ======================== F08: Occupancy Boundaries (5) ========================
    // T2_F08_01: Clamp on overflow/underflow
    u_sf_def.do_reset();
    for (i = 0; i < 18; i = i + 1) u_sf_def.do_write(i[7:0]);
    `E2E_CHECK_EQ("T2_F08_01", u_sf_def.occupancy, 5'd16, "clamped at 16")
    for (i = 0; i < 18; i = i + 1) u_sf_def.do_read(d8);
    `E2E_CHECK_EQ("T2_F08_01", u_sf_def.occupancy, 5'd0, "clamped at 0")
    `E2E_PASS("T2_F08_01")

    // T2_F08_02: DEPTH=128 (8'h80) full count
    u_af_8x128.do_reset(5.0, 13.5, 1'b0);
    for (i = 0; i < 128; i = i + 1) begin
      @(negedge u_af_8x128.wr_clk); u_af_8x128.wr_en = 1'b1; u_af_8x128.din = i[7:0];
      @(posedge u_af_8x128.wr_clk); #1;
    end
    @(negedge u_af_8x128.wr_clk); u_af_8x128.wr_en = 1'b0;
    `E2E_CHECK_EQ("T2_F08_02", u_af_8x128.wr_occupancy, 8'd128, "128 wr_occ")
    `E2E_CHECK_EQ("T2_F08_02", u_af_8x128.full, 1'b1, "128 full")
    repeat (5) @(posedge u_af_8x128.rd_clk);
    `E2E_CHECK_EQ("T2_F08_02", u_af_8x128.rd_occupancy, 8'd128, "128 rd_occ")
    for (i = 0; i < 128; i = i + 1) begin
      @(negedge u_af_8x128.rd_clk); u_af_8x128.rd_en = 1'b1;
      @(posedge u_af_8x128.rd_clk); #1;
    end
    @(negedge u_af_8x128.rd_clk); u_af_8x128.rd_en = 1'b0;
    `E2E_CHECK_EQ("T2_F08_02", u_af_8x128.rd_occupancy, 8'd0, "128 drained")
    `E2E_PASS("T2_F08_02")

    // T2_F08_03: Stopped rd_clk while filling to full
    u_af_def.do_reset(5.0, 13.5, 1'b0);
    u_af_def.rd_clk_en = 1'b0;
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge u_af_def.wr_clk); u_af_def.wr_en = 1'b1; u_af_def.din = i[7:0];
      @(posedge u_af_def.wr_clk); #1;
      `E2E_CHECK_EQ("T2_F08_03", u_af_def.wr_occupancy, i[4:0] + 5'd1, "wr_occ advances with rd_clk stopped")
    end
    @(negedge u_af_def.wr_clk); u_af_def.wr_en = 1'b0;
    `E2E_CHECK_EQ("T2_F08_03", u_af_def.full, 1'b1, "full with rd_clk stopped")
    `E2E_PASS("T2_F08_03")

    // T2_F08_04: Stopped wr_clk while draining 16 to empty
    u_af_def.rd_clk_en = 1'b1;
    repeat (5) @(posedge u_af_def.rd_clk);
    u_af_def.wr_clk_en = 1'b0;
    for (i = 15; i >= 0; i = i - 1) begin
      @(negedge u_af_def.rd_clk); u_af_def.rd_en = 1'b1;
      @(posedge u_af_def.rd_clk); #1;
      `E2E_CHECK_EQ("T2_F08_04", u_af_def.rd_occupancy, i[4:0], "rd_occ decrements with wr_clk stopped")
    end
    @(negedge u_af_def.rd_clk); u_af_def.rd_en = 1'b0;
    `E2E_CHECK_EQ("T2_F08_04", u_af_def.empty, 1'b1, "empty with wr_clk stopped")
    `E2E_PASS("T2_F08_04")

    // T2_F08_05: Continuous skew bound during 100M / 37.037M burst
    u_af_def.do_reset(5.0, 13.5, 1'b0);
    u_af_def.chk_skew = 1'b1;
    u_af_def.run_stream(150, 75, 100);
    u_af_def.chk_skew = 1'b0;
    `E2E_PASS("T2_F08_05")

    // ======================== F09: APB4 Error & Timing Corners (5) ========================
    ap_mon_en = 1'b1;
    apb_co_reset(10.0, 5.0, 13.5);
    apb_write("T2_F09_01", 8'h14, 32'h0000_0003, 1'b0);

    // T2_F09_01: Unmapped addresses 0x24, 0x28, 0x80, 0xFC
    apb_read ("T2_F09_01", 8'h24, rdata, 1'b1, 1'b0);
    apb_write("T2_F09_01", 8'h24, 32'hFFFF_FFFF, 1'b1);
    apb_read ("T2_F09_01", 8'h28, rdata, 1'b1, 1'b0);
    apb_write("T2_F09_01", 8'h80, 32'h1234_5678, 1'b1);
    apb_read ("T2_F09_01", 8'hFC, rdata, 1'b1, 1'b0);
    `E2E_CHECK_EQ("T2_F09_01", ap_ctrl, 32'h0000_0003, "ctrl_reg preserved after unmapped errors")
    `E2E_PASS("T2_F09_01")

    // T2_F09_02: Unaligned addresses 0x01, 0x02, 0x03, 0x15, 0x1E
    apb_read ("T2_F09_02", 8'h01, rdata, 1'b1, 1'b0);
    apb_write("T2_F09_02", 8'h02, 32'h1, 1'b1);
    apb_read ("T2_F09_02", 8'h03, rdata, 1'b1, 1'b0);
    apb_write("T2_F09_02", 8'h15, 32'h7, 1'b1);
    apb_read ("T2_F09_02", 8'h1E, rdata, 1'b1, 1'b0);
    `E2E_CHECK_EQ("T2_F09_02", ap_ctrl, 32'h0000_0003, "ctrl_reg preserved after unaligned errors")
    `E2E_PASS("T2_F09_02")

    // T2_F09_03: Write 32'hDEAD_BEEF to all 8 RO registers
    apb_write("T2_F09_03", 8'h00, 32'hDEAD_BEEF, 1'b1);
    apb_write("T2_F09_03", 8'h04, 32'hDEAD_BEEF, 1'b1);
    apb_write("T2_F09_03", 8'h08, 32'hDEAD_BEEF, 1'b1);
    apb_write("T2_F09_03", 8'h0C, 32'hDEAD_BEEF, 1'b1);
    apb_write("T2_F09_03", 8'h10, 32'hDEAD_BEEF, 1'b1);
    apb_write("T2_F09_03", 8'h18, 32'hDEAD_BEEF, 1'b1);
    apb_write("T2_F09_03", 8'h1C, 32'hDEAD_BEEF, 1'b1);
    apb_write("T2_F09_03", 8'h20, 32'hDEAD_BEEF, 1'b1);
    `E2E_PASS("T2_F09_03")

    // T2_F09_04: SETUP-edge timing (valid PRDATA/PSLVERR on 1st ACCESS posedge & IDLE clear)
    apb_write("T2_F09_04", 8'h14, 32'h0000_0007, 1'b0);
    apb_read ("T2_F09_04", 8'h14, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T2_F09_04", rdata, 32'h0000_0007, "1st ACCESS edge PRDATA==7")
    #1;
    `E2E_CHECK_EQ("T2_F09_04", ap_pslverr, 1'b0, "post-ACCESS IDLE PSLVERR==0")
    `E2E_CHECK_EQ("T2_F09_04", ap_prdata,  32'h0000_0000, "post-ACCESS IDLE PRDATA==0")
    apb_read ("T2_F09_04", 8'hFC, rdata, 1'b1, 1'b0);
    #1;
    `E2E_CHECK_EQ("T2_F09_04", ap_pslverr, 1'b0, "post-error ACCESS IDLE PSLVERR==0")
    `E2E_CHECK_EQ("T2_F09_04", ap_prdata,  32'h0000_0000, "post-error ACCESS IDLE PRDATA==0")
    `E2E_PASS("T2_F09_04")

    // T2_F09_05: Error recovery leaving 0x14 intact
    apb_write("T2_F09_05", 8'h14, 32'h0000_0005, 1'b0);
    apb_write("T2_F09_05", 8'h1C, 32'hFFFF_FFFF, 1'b1);
    apb_read ("T2_F09_05", 8'h14, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T2_F09_05", rdata, 32'h0000_0005, "0x14 intact after RO write error")
    `E2E_PASS("T2_F09_05")

    // ======================== F10: APB CDC Edge Cases (5) ========================
    // T2_F10_01: Cycle-1 Clobber Prevention (rd_clk stopped / in reset)
    ap_psel = 1'b0; ap_penable = 1'b0; ap_pwrite = 1'b0;
    ap_af_full = 1'b0; ap_af_af = 1'b0; ap_af_wr_occ = 5'd0;
    ap_af_empty = 1'b1; ap_af_ae = 1'b1; ap_af_rd_occ = 5'd0;
    ap_presetn = 1'b0; ap_wr_rst_n = 1'b0; ap_rd_rst_n = 1'b0;
    repeat (4) @(posedge ap_pclk);
    repeat (4) @(posedge ap_wr_clk);
    repeat (4) @(posedge ap_rd_clk);
    ap_rd_clk_en = 1'b0; // Stop rd_clk completely!
    @(negedge ap_pclk);
    ap_presetn = 1'b1; ap_wr_rst_n = 1'b1; // rd_rst_n stays 0 & rd_clk stopped
    // Immediately read 0x08 on Cycle 1
    ap_psel = 1'b1; ap_penable = 1'b0; ap_pwrite = 1'b0; ap_paddr = 8'h08;
    @(posedge ap_pclk); `E2E_CHECK_EQ("T2_F10_01", ap_pslverr, 1'b0, "Cycle-1 SETUP PSLVERR==0")
    @(negedge ap_pclk); ap_penable = 1'b1;
    @(posedge ap_pclk);
    `E2E_CHECK_EQ("T2_F10_01", ap_pready, 1'b1, "Cycle-1 PREADY==1")
    `E2E_CHECK_EQ("T2_F10_01", ap_prdata, 32'h0000_000A, "Cycle-1 ASYNC_STATUS==0x0A (no clobber!)")
    @(negedge ap_pclk); ap_psel = 1'b0; ap_penable = 1'b0;
    `E2E_PASS("T2_F10_01")

    // T2_F10_02: Stopped wr_clk & rd_clk zero-hang reads
    apb_co_reset(10.0, 5.0, 13.5);
    @(negedge ap_wr_clk); ap_af_wr_occ = 5'd7;
    @(negedge ap_rd_clk); ap_af_rd_occ = 5'd5; ap_af_empty = 1'b0; ap_af_ae = 1'b0;
    repeat (10) @(posedge ap_pclk);
    repeat (8)  @(posedge ap_wr_clk);
    repeat (8)  @(posedge ap_rd_clk);
    ap_wr_clk_en = 1'b0; ap_rd_clk_en = 1'b0;
    for (i = 0; i < 4; i = i + 1) begin
      apb_read("T2_F10_02", 8'h08, rdata, 1'b0, 1'b0);
      apb_read("T2_F10_02", 8'h0C, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T2_F10_02", rdata, 32'd7, "stopped wr_occ==7")
      apb_read("T2_F10_02", 8'h10, rdata, 1'b0, 1'b0); `E2E_CHECK_EQ("T2_F10_02", rdata, 32'd5, "stopped rd_occ==5")
      apb_read("T2_F10_02", 8'h18, rdata, 1'b0, 1'b0);
      apb_read("T2_F10_02", 8'h20, rdata, 1'b0, 1'b0);
    end
    `E2E_PASS("T2_F10_02")

    // T2_F10_03: PCLK=100 MHz (hp=5.0), rd_clk=5 MHz (hp=100.0) coherent rd_status vs rd_count
    apb_co_reset(5.0, 5.0, 100.0);
    fork
      begin
        for (i = 0; i <= 16; i = i + 1) begin
          @(negedge ap_rd_clk);
          ap_af_rd_occ = i[4:0];
          ap_af_empty  = (i == 0);
          ap_af_ae     = (i <= 2);
          @(posedge ap_rd_clk);
        end
      end
      begin
        coherent_samples = 0;
        for (j = 0; j < 40; j = j + 1) begin
          apb_read("T2_F10_03", 8'h08, r_stat_before, 1'b0, 1'b1);
          apb_read("T2_F10_03", 8'h10, rdata2,        1'b0, 1'b1);
          apb_read("T2_F10_03", 8'h08, r_stat_after,  1'b0, 1'b0);
          if (r_stat_before == r_stat_after) begin
            coherent_samples = coherent_samples + 1;
            `E2E_CHECK("T2_F10_03", r_stat_before[1] === (rdata2 == 32'd0), "coherent empty vs rd_occ")
            `E2E_CHECK("T2_F10_03", r_stat_before[3] === (rdata2 <= 32'd2), "coherent ae vs rd_occ")
          end
          repeat (2) @(posedge ap_pclk);
        end
        `E2E_CHECK("T2_F10_03", coherent_samples > 0, "at least one coherent bracketed sample")
      end
    join
    `E2E_PASS("T2_F10_03")

    // T2_F10_04: PCLK=10 MHz (hp=50.0), wr_clk=100 MHz (hp=5.0)
    apb_co_reset(50.0, 5.0, 13.5);
    for (i = 0; i <= 16; i = i + 1) begin
      @(negedge ap_wr_clk);
      ap_af_wr_occ = i[4:0];
      ap_af_full   = (i == 16);
      ap_af_af     = (i >= 14);
      @(posedge ap_wr_clk);
    end
    repeat (6) @(posedge ap_pclk);
    apb_read("T2_F10_04", 8'h08, rdata, 1'b0, 1'b0);
    apb_read("T2_F10_04", 8'h0C, rdata2, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T2_F10_04", rdata[0], 1'b1, "full==1")
    `E2E_CHECK_EQ("T2_F10_04", rdata[2], 1'b1, "af==1")
    `E2E_CHECK_EQ("T2_F10_04", rdata2, 32'd16, "wr_occ==16")
    `E2E_PASS("T2_F10_04")

    // T2_F10_05: Mid-flight CDC co-reset & recovery
    apb_co_reset(10.0, 5.0, 13.5);
    @(negedge ap_wr_clk); ap_af_wr_occ = 5'd9;
    repeat (4) @(posedge ap_pclk);
    // Co-assert all 3 resets together mid-flight
    apb_co_reset(10.0, 5.0, 13.5);
    apb_read("T2_F10_05", 8'h08, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T2_F10_05", rdata, 32'h0000_000A, "post co-reset 0x0A")
    @(negedge ap_wr_clk); ap_af_wr_occ = 5'd11;
    repeat (10) @(posedge ap_pclk);
    apb_read("T2_F10_05", 8'h0C, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T2_F10_05", rdata, 32'd11, "post co-reset resumes live tracking")
    `E2E_PASS("T2_F10_05")
    ap_mon_en = 1'b0;

    // ======================== F11: Sync Stress (5) ========================
    // T2_F11_01: Non-pow2 DEPTH=6 TC01-TC12 equivalence
    u_sf_8x6.do_reset();
    for (i = 0; i < 6; i = i + 1) u_sf_8x6.do_write(i[7:0]);
    u_sf_8x6.do_write(8'hEE); // overflow
    for (i = 0; i < 6; i = i + 1) u_sf_8x6.do_read(d8);
    u_sf_8x6.do_read(d8); // underflow
    for (i = 0; i < 3; i = i + 1) u_sf_8x6.do_write(8'h50 + i[7:0]);
    for (i = 0; i < 12; i = i + 1) begin
      @(negedge clk); u_sf_8x6.wr_en = 1'b1; u_sf_8x6.rd_en = 1'b1; u_sf_8x6.din = 8'h70 + i[7:0];
      @(posedge clk); #1;
    end
    @(negedge clk); u_sf_8x6.wr_en = 1'b0; u_sf_8x6.rd_en = 1'b0;
    for (i = 0; i < 3; i = i + 1) u_sf_8x6.do_read(d8);
    `E2E_PASS("T2_F11_01")

    // T2_F11_02: 80/20 Write-Heavy 5,000 cycles
    u_sf_def.do_reset();
    u_sf_def.full_hits = 0;
    for (i = 0; i < 5000; i = i + 1) begin
      @(negedge clk);
      u_sf_def.wr_en = ($urandom_range(99, 0) < 80);
      u_sf_def.rd_en = ($urandom_range(99, 0) < 20);
      u_sf_def.din   = $urandom() & 8'hFF;
      @(posedge clk); #1;
    end
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    while (!u_sf_def.empty) u_sf_def.do_read(d8);
    `E2E_CHECK("T2_F11_02", u_sf_def.full_hits >= 50, "80/20 hit full >= 50 times")
    `E2E_PASS("T2_F11_02")

    // T2_F11_03: 20/80 Read-Heavy 5,000 cycles
    u_sf_def.do_reset();
    u_sf_def.empty_hits = 0;
    for (i = 0; i < 5000; i = i + 1) begin
      @(negedge clk);
      u_sf_def.wr_en = ($urandom_range(99, 0) < 20);
      u_sf_def.rd_en = ($urandom_range(99, 0) < 80);
      u_sf_def.din   = $urandom() & 8'hFF;
      @(posedge clk); #1;
    end
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    while (!u_sf_def.empty) u_sf_def.do_read(d8);
    `E2E_CHECK("T2_F11_03", u_sf_def.empty_hits >= 50, "20/80 hit empty >= 50 times")
    `E2E_PASS("T2_F11_03")

    // T2_F11_04: 50/50 5,000 cycles with periodic mid-flight resets (32x32)
    u_sf_32x32.do_reset();
    for (i = 0; i < 5000; i = i + 1) begin
      if ((i > 0) && ((i % 1000) == 0)) u_sf_32x32.do_reset();
      @(negedge clk);
      u_sf_32x32.wr_en = ($urandom_range(99, 0) < 50);
      u_sf_32x32.rd_en = ($urandom_range(99, 0) < 50);
      u_sf_32x32.din   = $urandom();
      @(posedge clk); #1;
    end
    @(negedge clk); u_sf_32x32.wr_en = 1'b0; u_sf_32x32.rd_en = 1'b0;
    while (!u_sf_32x32.empty) u_sf_32x32.do_read(d32);
    `E2E_PASS("T2_F11_04")

    // T2_F11_05: Full->empty->full ping-pong x 50
    u_sf_def.do_reset();
    for (j = 0; j < 50; j = j + 1) begin
      for (i = 0; i < 16; i = i + 1) u_sf_def.do_write(j[7:0] ^ i[7:0]);
      `E2E_CHECK_EQ("T2_F11_05", u_sf_def.full, 1'b1, "ping-pong full")
      for (i = 0; i < 16; i = i + 1) u_sf_def.do_read(d8);
      `E2E_CHECK_EQ("T2_F11_05", u_sf_def.empty, 1'b1, "ping-pong empty")
    end
    `E2E_PASS("T2_F11_05")

    // ======================== F12: Async Stress (5) ========================
    // T2_F12_01: 100M -> 37.037M 2,000 bursty txns
    u_af_def.do_reset(5.0, 13.5, 1'b0);
    u_af_def.run_stream(2000, 75, 85);
    `E2E_CHECK_EQ("T2_F12_01", u_af_def.exp_q.size(), 0, "2000 txns 100->37")
    `E2E_PASS("T2_F12_01")

    // T2_F12_02: 37.037M -> 100M 2,000 bursty txns
    u_af_def.do_reset(13.5, 5.0, 1'b0);
    u_af_def.run_stream(2000, 85, 75);
    `E2E_CHECK_EQ("T2_F12_02", u_af_def.exp_q.size(), 0, "2000 txns 37->100")
    `E2E_PASS("T2_F12_02")

    // T2_F12_03: Prime-period 13.3ns vs 29.7ns 2,000 txns
    u_af_def.do_reset(6.65, 14.85, 1'b0);
    u_af_def.run_stream(2000, 70, 80);
    `E2E_CHECK_EQ("T2_F12_03", u_af_def.exp_q.size(), 0, "2000 txns prime periods")
    `E2E_PASS("T2_F12_03")

    // T2_F12_04: DATA_WIDTH=32, DEPTH=64, 1,000 txns
    u_af_32x64.do_reset(5.0, 13.5, 1'b0);
    u_af_32x64.run_stream(1000, 70, 90);
    `E2E_CHECK_EQ("T2_F12_04", u_af_32x64.exp_q.size(), 0, "1000 txns 32x64")
    `E2E_PASS("T2_F12_04")

    // T2_F12_05: DEPTH=4 500-wrap (2,000 txns)
    u_af_8x4.do_reset(5.0, 13.5, 1'b0);
    u_af_8x4.run_stream(2000, 70, 90);
    `E2E_CHECK_EQ("T2_F12_05", u_af_8x4.exp_q.size(), 0, "2000 txns depth-4")
    `E2E_PASS("T2_F12_05")

    // ======================== F13: Integration Corners (5) ========================
    // T2_F13_01: Aborted APB SETUP
    apb_co_reset(10.0, 5.0, 13.5);
    apb_write("T2_F13_01", 8'h14, 32'h0000_0005, 1'b0);
    apb_aborted_setup("T2_F13_01", 8'h14, 1'b1, 32'h0000_0002);
    apb_read("T2_F13_01", 8'h14, rdata, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T2_F13_01", rdata, 32'h0000_0005, "aborted SETUP did not write")
    `E2E_PASS("T2_F13_01")

    // T2_F13_02: sync_fifo(16, 10) + APB
    s10_rst_n = 1'b0; s10_wr_en = 1'b0; s10_rd_en = 1'b0; s10_din = 16'h0;
    repeat (3) @(posedge clk);
    @(negedge clk); s10_rst_n = 1'b1;
    apb_read_10("T2_F13_02", 8'h1C, rdata); `E2E_CHECK_EQ("T2_F13_02", rdata, 32'h0701_0A10, "16x10 INFO")
    for (i = 0; i < 10; i = i + 1) begin
      @(negedge clk); s10_wr_en = 1'b1; s10_din = i[15:0];
      @(posedge clk); #1;
    end
    @(negedge clk); s10_wr_en = 1'b0;
    apb_read_10("T2_F13_02", 8'h04, rdata); `E2E_CHECK_EQ("T2_F13_02", rdata, 32'd10, "16x10 count==10")
    `E2E_PASS("T2_F13_02")

    // T2_F13_03: async_fifo(32, 64) + APB
    a64_rst_n = 1'b0; a64_wr_en = 1'b0; a64_rd_en = 1'b0; a64_din = 32'h0;
    repeat (4) @(posedge clk); repeat (4) @(posedge a64_rd_clk);
    @(negedge clk); a64_rst_n = 1'b1;
    apb_read_64("T2_F13_03", 8'h1C, rdata); `E2E_CHECK_EQ("T2_F13_03", rdata, 32'h0701_4020, "32x64 INFO")
    for (i = 0; i < 64; i = i + 1) begin
      @(negedge clk); a64_wr_en = 1'b1; a64_din = i;
      @(posedge clk); #1;
    end
    @(negedge clk); a64_wr_en = 1'b0;
    repeat (12) @(posedge clk); repeat (12) @(posedge a64_rd_clk);
    apb_read_64("T2_F13_03", 8'h0C, rdata); `E2E_CHECK_EQ("T2_F13_03", rdata, 32'd64, "32x64 wr_count==64")
    apb_read_64("T2_F13_03", 8'h10, rdata); `E2E_CHECK_EQ("T2_F13_03", rdata, 32'd64, "32x64 rd_count==64")
    `E2E_PASS("T2_F13_03")

    // T2_F13_04: top_module KEY[0]=0 dominance over SW & KEY[3:1]
    KEY = 4'b1110; SW = 18'h0000F;
    repeat (30) @(posedge CLOCK_50);
    KEY = 4'b0000; SW = 18'h00003;
    repeat (20) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T2_F13_04", LEDR[1], 1'b1, "KEY[0]=0 empty")
    `E2E_CHECK_EQ("T2_F13_04", LEDR[3], 1'b1, "KEY[0]=0 ae")
    `E2E_CHECK_EQ("T2_F13_04", LEDR[6], 1'b0, "KEY[0]=0 pass==0")
    `E2E_CHECK_EQ("T2_F13_04", LEDR[7], 1'b0, "KEY[0]=0 fail==0")
    `E2E_PASS("T2_F13_04")

    // T2_F13_05: top_module KEY[1] soft-clear + SW[1] mode switch
    top_reset(18'h00001); // mode=0
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    `E2E_CHECK_EQ("T2_F13_05", LEDR[6], 1'b1, "mode 0 passed")
    @(negedge CLOCK_50); SW = 18'h00003; KEY = 4'b1101; // KEY[1]=0 soft-clear + LFSR mode
    repeat (10) @(posedge CLOCK_50);
    @(negedge CLOCK_50); KEY = 4'b1111;
    repeat (10) @(posedge CLOCK_50);
    for (i = 0; i < 800 && !(LEDR[6] === 1'b1 && i > 350); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T2_F13_05", LEDR[6], 1'b1, "LFSR mode passed after KEY[1] clear")
    `E2E_CHECK_EQ("T2_F13_05", LEDR[7], 1'b0, "LFSR fail==0")
    `E2E_PASS("T2_F13_05")

    // ======================== F14: Scoreboard & Protocol Corners (5) ========================
    // T2_F14_01: Empty-read scoreboard safety (37M -> 100M, rd_en=1 continuously)
    u_af_def.do_reset(13.5, 5.0, 1'b0);
    fork
      begin
        for (i = 0; i < 30; i = i + 1) begin
          @(negedge u_af_def.wr_clk); u_af_def.wr_en = (i % 2 == 0); u_af_def.din = i[7:0];
          @(posedge u_af_def.wr_clk);
        end
        @(negedge u_af_def.wr_clk); u_af_def.wr_en = 1'b0;
      end
      begin
        for (j = 0; j < 120; j = j + 1) begin
          @(negedge u_af_def.rd_clk); u_af_def.rd_en = 1'b1; // constantly reading even when empty
          @(posedge u_af_def.rd_clk);
        end
        @(negedge u_af_def.rd_clk); u_af_def.rd_en = 1'b0;
      end
    join
    `E2E_CHECK_EQ("T2_F14_01", u_af_def.exp_q.size(), 0, "empty-read safety drained")
    `E2E_PASS("T2_F14_01")

    // T2_F14_02: Full sim R/W scoreboard safety
    u_sf_def.do_reset();
    for (i = 0; i < 16; i = i + 1) u_sf_def.do_write(i[7:0]);
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'hDE;
    @(posedge clk); #1;
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    `E2E_CHECK_EQ("T2_F14_02", u_sf_def.occupancy, 5'd15, "full sim RW occ==15")
    `E2E_CHECK_EQ("T2_F14_02", u_sf_def.exp_q.size(), 15, "full sim RW exp_q==15")
    `E2E_PASS("T2_F14_02")

    // T2_F14_03: Empty sim R/W scoreboard safety
    u_sf_def.do_reset();
    @(negedge clk); u_sf_def.wr_en = 1'b1; u_sf_def.rd_en = 1'b1; u_sf_def.din = 8'hAD;
    @(posedge clk); #1;
    @(negedge clk); u_sf_def.wr_en = 1'b0; u_sf_def.rd_en = 1'b0;
    `E2E_CHECK_EQ("T2_F14_03", u_sf_def.occupancy, 5'd1, "empty sim RW occ==1")
    `E2E_CHECK_EQ("T2_F14_03", u_sf_def.exp_q.size(), 1, "empty sim RW exp_q==1")
    `E2E_PASS("T2_F14_03")

    // T2_F14_04: Unidirectional wr_occ / rd_occ monotonicity
    u_af_def.do_reset(5.0, 13.5, 1'b0);
    u_af_def.chk_mono_wr = 1'b1;
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge u_af_def.wr_clk); u_af_def.wr_en = 1'b1; u_af_def.din = i[7:0];
      @(posedge u_af_def.wr_clk); #1;
    end
    @(negedge u_af_def.wr_clk); u_af_def.wr_en = 1'b0;
    u_af_def.chk_mono_wr = 1'b0;
    repeat (5) @(posedge u_af_def.rd_clk);
    u_af_def.chk_mono_rd = 1'b1;
    for (i = 0; i < 16; i = i + 1) begin
      @(negedge u_af_def.rd_clk); u_af_def.rd_en = 1'b1;
      @(posedge u_af_def.rd_clk); #1;
    end
    @(negedge u_af_def.rd_clk); u_af_def.rd_en = 1'b0;
    u_af_def.chk_mono_rd = 1'b0;
    `E2E_PASS("T2_F14_04")

    // T2_F14_05: APB PSLVERR==0 outside ACCESS across 500 valid + error txns
    apb_co_reset(10.0, 5.0, 13.5);
    ap_mon_en = 1'b1;
    for (i = 0; i < 500; i = i + 1) begin
      if ((i % 4) == 0)      apb_read("T2_F14_05", 8'h08, rdata, 1'b0, 1'b0);
      else if ((i % 4) == 1) apb_write("T2_F14_05", 8'h14, i & 32'h7, 1'b0);
      else if ((i % 4) == 2) apb_read("T2_F14_05", 8'hFC, rdata, 1'b1, 1'b0);
      else                   apb_write("T2_F14_05", 8'h00, 32'h1234, 1'b1);
    end
    ap_mon_en = 1'b0;
    `E2E_PASS("T2_F14_05")

    // ======================== F15: Pattern Gen & Checker Corners (5) ========================
    // T2_F15_01: DATA_WIDTH=16 LFSR (16'hA5A5, 16'h4A4A, 16'h9595) + 16-bit data_checker boundary
    pg16_rst_n = 1'b0; pg16_en = 1'b0; repeat (2) @(posedge clk);
    @(negedge clk); pg16_rst_n = 1'b1; pg16_en = 1'b1;
    exp_l = 8'hA5; cnt = 0;
    while (cnt < 3) begin
      @(posedge clk);
      if (pg16_wr_en && !pg16_full) begin
        `E2E_CHECK_EQ("T2_F15_01", pg16_din, {exp_l, exp_l}, "16-bit LFSR replication")
        exp_l = lfsr_step(exp_l);
        cnt = cnt + 1;
      end
    end
    @(negedge clk); pg16_en = 1'b0;
    dcw16_rst_n = 1'b0; dcw16_en = 1'b0; dcw16_mode = 1'b1; dcw16_empty = 1'b1; dcw16_dout = 16'h0;
    repeat (3) @(posedge clk);
    @(negedge clk); dcw16_rst_n = 1'b1; dcw16_en = 1'b1; dcw16_empty = 1'b0;
    exp_l = 8'hA5; cnt = 0;
    while (cnt < 8) begin
      @(posedge clk);
      if (dcw16_rd_en && !dcw16_empty) begin
        @(negedge clk);
        dcw16_dout = {exp_l, exp_l};
        exp_l = lfsr_step(exp_l);
        cnt = cnt + 1;
        if (cnt == 8) begin dcw16_en = 1'b0; dcw16_empty = 1'b1; end
      end
    end
    @(posedge clk); #1;
    `E2E_CHECK_EQ("T2_F15_01", dcw16_rd_cnt, 32'd8, "16-bit data_checker rd_count==8")
    `E2E_CHECK_EQ("T2_F15_01", dcw16_err_cnt, 32'd0, "16-bit data_checker err==0")
    `E2E_CHECK_EQ("T2_F15_01", dcw16_pass, 1'b1, "16-bit data_checker pass==1")
    `E2E_CHECK_EQ("T2_F15_01", dcw16_fail, 1'b0, "16-bit data_checker fail==0")
    @(negedge clk); dcw16_en = 1'b1; dcw16_empty = 1'b0;
    @(posedge clk);
    if (dcw16_rd_en && !dcw16_empty) begin
      @(negedge clk);
      dcw16_dout = {exp_l, exp_l} ^ 16'h0100;
      dcw16_en = 1'b0; dcw16_empty = 1'b1;
    end
    @(posedge clk); #1;
    `E2E_CHECK_EQ("T2_F15_01", dcw16_err_cnt, 32'd1, "16-bit data_checker upper-byte mismatch err==1")
    `E2E_CHECK_EQ("T2_F15_01", dcw16_fail, 1'b1, "16-bit data_checker fail==1")
    `E2E_CHECK_EQ("T2_F15_01", dcw16_pass, 1'b0, "16-bit data_checker pass==0")
    `E2E_PASS("T2_F15_01")

    // T2_F15_02: DATA_WIDTH=12 & 24 LFSR replication/truncation
    pg12_rst_n = 1'b0; pg12_en = 1'b0; pg24_rst_n = 1'b0; pg24_en = 1'b0;
    repeat (2) @(posedge clk);
    @(negedge clk); pg12_rst_n = 1'b1; pg12_en = 1'b1; pg24_rst_n = 1'b1; pg24_en = 1'b1;
    exp_l = 8'hA5; cnt = 0;
    while (cnt < 2) begin
      @(posedge clk);
      if (pg12_wr_en && !pg12_full) begin
        rdata = lfsr_expand32(exp_l, 12);
        `E2E_CHECK_EQ("T2_F15_02", pg12_din, rdata[11:0], "12-bit LFSR")
        `E2E_CHECK_EQ("T2_F15_02", pg24_din, {exp_l, exp_l, exp_l}, "24-bit LFSR")
        exp_l = lfsr_step(exp_l);
        cnt = cnt + 1;
      end
    end
    @(negedge clk); pg12_en = 1'b0; pg24_en = 1'b0;
    `E2E_PASS("T2_F15_02")

    // T2_F15_03: Maximal-length 255-state LFSR period
    pg8_rst_n = 1'b0; pg8_en = 1'b0; repeat (2) @(posedge clk);
    @(negedge clk); pg8_rst_n = 1'b1; pg8_en = 1'b1;
    cnt = 0;
    while (cnt < 256) begin
      @(posedge clk);
      if (pg8_wr_en && !pg8_full) begin
        `E2E_CHECK("T2_F15_03", pg8_din !== 8'h00, "LFSR never hits 0x00")
        if (cnt > 0 && cnt < 255) `E2E_CHECK("T2_F15_03", pg8_din !== 8'hA5, "LFSR period >= 255")
        if (cnt == 255) `E2E_CHECK_EQ("T2_F15_03", pg8_din, 8'hA5, "LFSR repeats 8'hA5 at index 255")
        cnt = cnt + 1;
      end
    end
    @(negedge clk); pg8_en = 1'b0;
    `E2E_PASS("T2_F15_03")

    // T2_F15_04: Stall-Safe In-Flight Check on enable=0 (ISS-012)
    dc16_rst_n = 1'b0; dc16_en = 1'b0; dc16_mode = 1'b0; dc16_empty = 1'b1; dc16_dout = 8'h0;
    repeat (3) @(posedge clk);
    @(negedge clk); dc16_rst_n = 1'b1; dc16_en = 1'b1; dc16_empty = 1'b0;
    cnt = 0;
    while (cnt < 16) begin
      @(posedge clk);
      if (dc16_rd_en && !dc16_empty) begin
        @(negedge clk);
        dc16_dout = cnt[7:0];
        // Pause enable=0 for 2 cycles on every 4th word while dout is in flight!
        if ((cnt % 4) == 3 || cnt == 15) begin
          dc16_en = 1'b0;
          @(posedge clk); #1; // In-flight word MUST still be evaluated here!
          `E2E_CHECK_EQ("T2_F15_04", dc16_rd_cnt, cnt + 1, "in-flight word evaluated on enable=0")
          `E2E_CHECK_EQ("T2_F15_04", dc16_err_cnt, 32'd0, "0 errors on pause")
          if (cnt < 15) begin
            repeat (2) @(posedge clk);
            @(negedge clk); dc16_en = 1'b1;
          end
        end
        cnt = cnt + 1;
      end
    end
    `E2E_CHECK_EQ("T2_F15_04", dc16_pass, 1'b1, "stall-safe test_pass==1")
    `E2E_PASS("T2_F15_04")

    // T2_F15_05: Sticky test_fail across subsequent 100 valid words
    dc16_rst_n = 1'b0; dc16_en = 1'b0; dc16_mode = 1'b0; dc16_empty = 1'b1; dc16_dout = 8'h0;
    repeat (3) @(posedge clk);
    @(negedge clk); dc16_rst_n = 1'b1; dc16_en = 1'b1; dc16_empty = 1'b0;
    cnt = 0;
    while (cnt < 110) begin
      @(posedge clk);
      if (dc16_rd_en && !dc16_empty) begin
        @(negedge clk);
        dc16_dout = (cnt == 9) ? (cnt[7:0] ^ 8'hFF) : cnt[7:0];
        cnt = cnt + 1;
        if (cnt == 110) begin dc16_en = 1'b0; dc16_empty = 1'b1; end
      end
    end
    @(posedge clk); #1;
    `E2E_CHECK_EQ("T2_F15_05", dc16_err_cnt, 32'd1, "err_cnt==1")
    `E2E_CHECK_EQ("T2_F15_05", dc16_fail, 1'b1, "sticky test_fail==1")
    `E2E_CHECK_EQ("T2_F15_05", dc16_pass, 1'b0, "test_pass==0")
    `E2E_PASS("T2_F15_05")

    // ======================== F16: DE2-115 Board Corners (5) ========================
    // T2_F16_01: Active-low HEX decoder digits 0..F observed on HEX6
    top_reset(18'h00001);
    seen_mask = 0;
    for (i = 0; i < 1500 && (seen_mask != 16'hFFFF); i = i + 1) begin
      @(posedge CLOCK_50);
      hn = hex7seg_to_nibble(HEX6);
      `E2E_CHECK("T2_F16_01", hn != 5'h1F, "valid 7-seg on HEX6")
      seen_mask = seen_mask | (1 << hn[3:0]);
    end
    `E2E_CHECK_EQ("T2_F16_01", seen_mask, 16'hFFFF, "observed all 16 hex digits 0..F")
    `E2E_PASS("T2_F16_01")

    // T2_F16_02: KEY[3]=0 HEX freeze while LEDR/LEDG live-update
    @(negedge CLOCK_50); SW = 18'h00005; // SW[0]=1, SW[2]=1 -> fill FIFO to 16 ("10" on HEX3:2)
    repeat (40) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T2_F16_02", LEDR[12:8], 5'd16, "filled to 16")
    @(negedge CLOCK_50); KEY = 4'b0111; // KEY[3]=0 freeze HEX
    repeat (4) @(posedge CLOCK_50);
    f_h0 = HEX0; f_h1 = HEX1; f_h2 = HEX2; f_h3 = HEX3;
    f_h4 = HEX4; f_h5 = HEX5; f_h6 = HEX6; f_h7 = HEX7;
    // Drain FIFO via SW[2]=0, SW[3]=1 while KEY[3] stays 0
    @(negedge CLOCK_50); SW = 18'h00009;
    for (i = 0; i < 50; i = i + 1) begin
      @(posedge CLOCK_50);
      `E2E_CHECK_EQ("T2_F16_02", {HEX7,HEX6,HEX5,HEX4,HEX3,HEX2,HEX1,HEX0}, {f_h7,f_h6,f_h5,f_h4,f_h3,f_h2,f_h1,f_h0}, "HEX frozen on KEY[3]=0")
    end
    `E2E_CHECK_EQ("T2_F16_02", LEDR[1], 1'b1, "LEDR[1] empty updated live while HEX frozen")
    @(negedge CLOCK_50); KEY = 4'b1111; // Release KEY[3]
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T2_F16_02", hex7seg_to_nibble(HEX3), 5'h00, "HEX3 snapped to 0")
    `E2E_CHECK_EQ("T2_F16_02", hex7seg_to_nibble(HEX2), 5'h00, "HEX2 snapped to 0")
    `E2E_PASS("T2_F16_02")

    // T2_F16_03: Simultaneous SW[2]=1 & SW[3]=1 holds FIFO occupancy steady at mid-fill
    top_reset(18'h00000); // start empty & idle
    @(negedge CLOCK_50); SW = 18'h00005; // SW[0]=1, SW[2]=1 (read-stalled)
    repeat (6) @(posedge CLOCK_50);      // mid-fill (0 < wr_occ < 16)
    @(negedge CLOCK_50); SW = 18'h0000D; // SW[0]=1, SW[2]=1, SW[3]=1 (write-throttled)
    repeat (10) @(posedge CLOCK_50);
    rdata = {27'd0, LEDR[12:8]};
    `E2E_CHECK("T2_F16_03", (rdata > 32'd0) && (rdata < 32'd16), "non-saturated mid-fill wr_occ before SW[3] hold")
    repeat (40) begin
      @(posedge CLOCK_50);
      `E2E_CHECK_EQ("T2_F16_03", {27'd0, LEDR[12:8]}, rdata, "wr_occ steady under SW[2]&SW[3]")
    end
    @(negedge CLOCK_50); SW = 18'h00001; // release stall/throttle
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    repeat (6) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T2_F16_03", LEDR[6], 1'b1, "resumed pass==1")
    `E2E_CHECK_EQ("T2_F16_03", LEDR[5], 1'b0, "resumed err==0")
    `E2E_PASS("T2_F16_03")

    // T2_F16_04: KEY[1]=0 soft-clear restart
    @(negedge CLOCK_50); KEY = 4'b1101;
    repeat (8) @(posedge CLOCK_50);
    @(negedge CLOCK_50); KEY = 4'b1111;
    repeat (10) @(posedge CLOCK_50);
    for (i = 0; i < 700 && !(LEDR[6] === 1'b1 && i > 300); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    repeat (6) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T2_F16_04", LEDR[6], 1'b1, "restarted pass==1")
    `E2E_CHECK_EQ("T2_F16_04", HEX1, 7'h40, "restarted HEX1==0")
    `E2E_CHECK_EQ("T2_F16_04", HEX0, 7'h40, "restarted HEX0==0")
    `E2E_PASS("T2_F16_04")

    // T2_F16_05: Repeated SW[0] pause/resume x 4 with error_count==0
    top_reset(18'h00001);
    for (j = 0; j < 4; j = j + 1) begin
      repeat (60) @(posedge CLOCK_50);
      @(negedge CLOCK_50); SW = 18'h00000; // pause
      repeat (50) @(posedge CLOCK_50);
      `E2E_CHECK_EQ("T2_F16_05", LEDR[4], 1'b0, "paused test_running==0")
      @(negedge CLOCK_50); SW = 18'h00001; // resume
      repeat (15) @(posedge CLOCK_50);
      `E2E_CHECK_EQ("T2_F16_05", LEDR[4], 1'b1, "resumed test_running==1")
    end
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    repeat (6) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T2_F16_05", LEDR[6], 1'b1, "pause/resume pass==1")
    `E2E_CHECK_EQ("T2_F16_05", HEX1, 7'h40, "pause/resume HEX1==0")
    `E2E_CHECK_EQ("T2_F16_05", HEX0, 7'h40, "pause/resume HEX0==0")
    `E2E_PASS("T2_F16_05")

    `E2E_SUMMARY("Tier 2 Boundary E2E", 75)
    $finish;
  end
endmodule
