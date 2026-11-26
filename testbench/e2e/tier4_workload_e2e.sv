`timescale 1ns/1ps

// ============================================================================
// Tier 4: Real-World Workload & DE2-115 Board Scenarios (8 Tests: T4_WL_01..08)
// Opaque-Box E2E Suite compliant with INTERFACE_SPEC.md & REGISTER_MAP.md.
// ============================================================================

module tier4_workload_e2e;
`include "e2e_common.svh"
  int g_pass_cnt = 0;
  int g_fail_cnt = 0;
  int g_seed     = 20261125;

  // Clocks
  logic pclk = 1'b0, wr_clk = 1'b0, rd_clk = 1'b0, CLOCK_50 = 1'b0;
  always #10.0 pclk     = ~pclk;     // 50 MHz
  always #5.0  wr_clk   = ~wr_clk;   // 100 MHz
  always #13.5 rd_clk   = ~rd_clk;   // 37.037 MHz
  always #10.0 CLOCK_50 = ~CLOCK_50; // 50 MHz

  // --------------------------------------------------------------------------
  // Workload 1: Async Packet Streaming (8x16)
  // --------------------------------------------------------------------------
  logic       w1_rst_n = 1'b0, w1_wr_en = 1'b0, w1_rd_en = 1'b0;
  logic [7:0] w1_din = 8'h0, w1_dout;
  logic       w1_full, w1_af, w1_empty, w1_ae;
  logic [4:0] w1_wr_occ, w1_rd_occ;

  async_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_w1_af (
    .wr_clk(wr_clk), .wr_rst_n(w1_rst_n), .wr_en(w1_wr_en), .din(w1_din),
    .full(w1_full), .almost_full(w1_af), .wr_occupancy(w1_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(w1_rst_n), .rd_en(w1_rd_en), .dout(w1_dout),
    .empty(w1_empty), .almost_empty(w1_ae), .rd_occupancy(w1_rd_occ)
  );

  bit         w1_sb_en = 1'b0;
  logic [7:0] w1_exp_q[$];
  logic       w1_rd_valid_d1 = 1'b0;
  logic [7:0] w1_exp_rd_d1 = 8'h0;
  int         w1_rx_cnt = 0;

  always @(posedge wr_clk or negedge w1_rst_n) begin
    if (!w1_rst_n) begin
    end else if (w1_sb_en && w1_wr_en && !w1_full) begin
      w1_exp_q.push_back(w1_din);
    end
  end

  always @(posedge rd_clk or negedge w1_rst_n) begin
    if (!w1_rst_n) begin
      w1_rd_valid_d1 <= 1'b0;
      w1_exp_rd_d1   <= 8'h0;
    end else if (w1_sb_en) begin
      if (w1_rd_valid_d1) begin
        assert (w1_dout === w1_exp_rd_d1) else begin
          $display("TEST FAILED: [T4_WL_01] packet byte mismatch got=0x%02h exp=0x%02h", w1_dout, w1_exp_rd_d1);
          $fatal(1, "T4_WL_01 mismatch");
        end
        w1_rx_cnt = w1_rx_cnt + 1;
      end
      if (w1_rd_en && !w1_empty) begin
        w1_exp_rd_d1   <= w1_exp_q.pop_front();
        w1_rd_valid_d1 <= 1'b1;
      end else begin
        w1_rd_valid_d1 <= 1'b0;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Workload 2: Sensor Burst + APB Polling (sync_fifo 8x32 + apb_fifo_slave 8x32)
  // --------------------------------------------------------------------------
  logic        w2_rst_n = 1'b0, w2_wr_en = 1'b0, w2_rd_en = 1'b0;
  logic [7:0]  w2_din = 8'h0, w2_dout;
  logic        w2_full, w2_empty, w2_af, w2_ae;
  logic [5:0]  w2_occ;
  sync_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(32), .ALMOST_FULL_THRESHOLD(26), .ALMOST_EMPTY_THRESHOLD(4)) u_w2_sf (
    .clk(pclk), .rst_n(w2_rst_n), .wr_en(w2_wr_en), .rd_en(w2_rd_en), .din(w2_din),
    .dout(w2_dout), .full(w2_full), .empty(w2_empty), .almost_full(w2_af), .almost_empty(w2_ae), .occupancy(w2_occ)
  );
  logic        w2_psel = 1'b0, w2_penable = 1'b0, w2_pwrite = 1'b0;
  logic [7:0]  w2_paddr = 8'h0;
  logic [31:0] w2_pwdata = 32'h0, w2_prdata, w2_ctrl;
  logic        w2_pready, w2_pslverr;
  apb_fifo_slave #(.FIFO_DATA_WIDTH(8), .FIFO_DEPTH(32)) u_w2_apb (
    .PCLK(pclk), .PRESETn(w2_rst_n), .PSEL(w2_psel), .PENABLE(w2_penable), .PREADY(w2_pready),
    .PADDR(w2_paddr), .PWRITE(w2_pwrite), .PWDATA(w2_pwdata), .PRDATA(w2_prdata), .PSLVERR(w2_pslverr),
    .sync_full(w2_full), .sync_empty(w2_empty), .sync_almost_full(w2_af), .sync_almost_empty(w2_ae), .sync_occupancy(w2_occ),
    .wr_clk(pclk), .wr_rst_n(w2_rst_n), .async_full(1'b0), .async_almost_full(1'b0), .async_wr_occupancy(6'd0),
    .rd_clk(pclk), .rd_rst_n(w2_rst_n), .async_empty(1'b1), .async_almost_empty(1'b1), .async_rd_occupancy(6'd0),
    .ctrl_reg(w2_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  // --------------------------------------------------------------------------
  // Workloads 3 & 4: Full Integrated Demo + APB Subsystem
  // --------------------------------------------------------------------------
  logic        w3_rst_n = 1'b0;
  logic        w3_psel = 1'b0, w3_penable = 1'b0, w3_pwrite = 1'b0;
  logic [7:0]  w3_paddr = 8'h0;
  logic [31:0] w3_pwdata = 32'h0, w3_prdata, w3_ctrl;
  logic        w3_pready, w3_pslverr;
  logic [2:0]  w3_ctrl_wr, w3_ctrl_rd;
  synchronizer #(.WIDTH(3), .STAGES(2)) u_w3_sy_wr (.clk(wr_clk), .rst_n(w3_rst_n), .din(w3_ctrl[2:0]), .dout(w3_ctrl_wr));
  synchronizer #(.WIDTH(3), .STAGES(2)) u_w3_sy_rd (.clk(rd_clk), .rst_n(w3_rst_n), .din(w3_ctrl[2:0]), .dout(w3_ctrl_rd));

  bit          w3_stall_rd = 1'b0, w3_throttle_wr = 1'b0, w3_fault_en = 1'b0;
  logic        w3_pg_wr_en, w3_pg_act, w3_af_full, w3_af_af, w3_af_empty, w3_af_ae;
  logic [7:0]  w3_pg_din, w3_af_dout;
  logic [4:0]  w3_wr_occ, w3_rd_occ;
  logic [31:0] w3_wr_cnt, w3_rd_cnt, w3_err_cnt;
  logic        w3_dc_rd_en, w3_run, w3_pass, w3_fail;

  logic w3_wr_rst_eff, w3_rd_rst_eff;
  assign w3_wr_rst_eff = w3_rst_n & ~w3_ctrl_wr[1];
  assign w3_rd_rst_eff = w3_rst_n & ~w3_ctrl_rd[1];

  pattern_generator #(.DATA_WIDTH(8)) u_w3_pg (
    .wr_clk(wr_clk), .wr_rst_n(w3_wr_rst_eff), .enable(w3_ctrl_wr[0] & ~w3_throttle_wr), .mode(w3_ctrl_wr[2]),
    .full(w3_af_full), .wr_en(w3_pg_wr_en), .din(w3_pg_din), .wr_count(w3_wr_cnt), .active(w3_pg_act)
  );
  async_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_w3_af (
    .wr_clk(wr_clk), .wr_rst_n(w3_wr_rst_eff), .wr_en(w3_pg_wr_en), .din(w3_pg_din),
    .full(w3_af_full), .almost_full(w3_af_af), .wr_occupancy(w3_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(w3_rd_rst_eff), .rd_en(w3_dc_rd_en), .dout(w3_af_dout),
    .empty(w3_af_empty), .almost_empty(w3_af_ae), .rd_occupancy(w3_rd_occ)
  );
  data_checker #(.DATA_WIDTH(8), .PASS_MIN_COUNT(256)) u_w3_dc (
    .rd_clk(rd_clk), .rd_rst_n(w3_rd_rst_eff), .enable(w3_ctrl_rd[0] & ~w3_stall_rd), .mode(w3_ctrl_rd[2]),
    .empty(w3_af_empty), .dout(w3_fault_en ? (w3_af_dout ^ 8'h01) : w3_af_dout),
    .rd_en(w3_dc_rd_en), .rd_count(w3_rd_cnt), .error_count(w3_err_cnt),
    .test_running(w3_run), .test_pass(w3_pass), .test_fail(w3_fail)
  );
  apb_fifo_slave #(.FIFO_DATA_WIDTH(8), .FIFO_DEPTH(16)) u_w3_apb (
    .PCLK(pclk), .PRESETn(w3_rst_n), .PSEL(w3_psel), .PENABLE(w3_penable), .PREADY(w3_pready),
    .PADDR(w3_paddr), .PWRITE(w3_pwrite), .PWDATA(w3_pwdata), .PRDATA(w3_prdata), .PSLVERR(w3_pslverr),
    .sync_full(1'b0), .sync_empty(1'b1), .sync_almost_full(1'b0), .sync_almost_empty(1'b1), .sync_occupancy(5'd0),
    .wr_clk(wr_clk), .wr_rst_n(w3_rst_n), .async_full(w3_af_full), .async_almost_full(w3_af_af), .async_wr_occupancy(w3_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(w3_rst_n), .async_empty(w3_af_empty), .async_almost_empty(w3_af_ae), .async_rd_occupancy(w3_rd_occ),
    .ctrl_reg(w3_ctrl), .error_count(w3_err_cnt), .test_running(w3_run), .test_pass(w3_pass), .test_fail(w3_fail)
  );

  `E2E_APB_BFM_TASKS(pclk, w3_psel, w3_penable, w3_pready, w3_paddr, w3_pwrite, w3_pwdata, w3_prdata, w3_pslverr)

  // --------------------------------------------------------------------------
  // Workloads 5, 6, 7: DE2-115 top_module
  // --------------------------------------------------------------------------
  logic [3:0]  KEY = 4'b1110;
  logic [17:0] SW  = 18'h0;
  logic [17:0] LEDR;
  logic [8:0]  LEDG;
  logic [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7;

  top_module u_top (
    .CLOCK_50(CLOCK_50), .KEY(KEY), .SW(SW), .LEDR(LEDR), .LEDG(LEDG),
    .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .HEX7(HEX7)
  );

  // --------------------------------------------------------------------------
  // Workload 8: Multi-Config SoC Subsystem (sync 32x10 + async 16x32 + apb 16x32)
  // --------------------------------------------------------------------------
  logic        w8_rst_n = 1'b0;
  logic        w8_sf_wr = 1'b0, w8_sf_rd = 1'b0;
  logic [31:0] w8_sf_din = 32'h0, w8_sf_dout;
  logic        w8_sf_full, w8_sf_empty, w8_sf_af, w8_sf_ae;
  logic [4:0]  w8_sf_occ;
  sync_fifo #(.DATA_WIDTH(32), .FIFO_DEPTH(10), .ALMOST_FULL_THRESHOLD(8), .ALMOST_EMPTY_THRESHOLD(2)) u_w8_sf (
    .clk(pclk), .rst_n(w8_rst_n), .wr_en(w8_sf_wr), .rd_en(w8_sf_rd), .din(w8_sf_din),
    .dout(w8_sf_dout), .full(w8_sf_full), .empty(w8_sf_empty), .almost_full(w8_sf_af), .almost_empty(w8_sf_ae), .occupancy(w8_sf_occ)
  );

  logic        w8_af_wr = 1'b0, w8_af_rd = 1'b0;
  logic [15:0] w8_af_din = 16'h0, w8_af_dout;
  logic        w8_af_full, w8_af_af, w8_af_empty, w8_af_ae;
  logic [5:0]  w8_af_wr_occ, w8_af_rd_occ;
  async_fifo #(.DATA_WIDTH(16), .FIFO_DEPTH(32), .ALMOST_FULL_THRESHOLD(28), .ALMOST_EMPTY_THRESHOLD(4)) u_w8_af (
    .wr_clk(wr_clk), .wr_rst_n(w8_rst_n), .wr_en(w8_af_wr), .din(w8_af_din),
    .full(w8_af_full), .almost_full(w8_af_af), .wr_occupancy(w8_af_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(w8_rst_n), .rd_en(w8_af_rd), .dout(w8_af_dout),
    .empty(w8_af_empty), .almost_empty(w8_af_ae), .rd_occupancy(w8_af_rd_occ)
  );

  logic        w8_psel = 1'b0, w8_penable = 1'b0, w8_pwrite = 1'b0;
  logic [7:0]  w8_paddr = 8'h0;
  logic [31:0] w8_pwdata = 32'h0, w8_prdata, w8_ctrl;
  logic        w8_pready, w8_pslverr;
  apb_fifo_slave #(.FIFO_DATA_WIDTH(16), .FIFO_DEPTH(32)) u_w8_apb (
    .PCLK(pclk), .PRESETn(w8_rst_n), .PSEL(w8_psel), .PENABLE(w8_penable), .PREADY(w8_pready),
    .PADDR(w8_paddr), .PWRITE(w8_pwrite), .PWDATA(w8_pwdata), .PRDATA(w8_prdata), .PSLVERR(w8_pslverr),
    .sync_full(w8_sf_full), .sync_empty(w8_sf_empty), .sync_almost_full(w8_sf_af), .sync_almost_empty(w8_sf_ae), .sync_occupancy({1'b0, w8_sf_occ}),
    .wr_clk(wr_clk), .wr_rst_n(w8_rst_n), .async_full(w8_af_full), .async_almost_full(w8_af_af), .async_wr_occupancy(w8_af_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(w8_rst_n), .async_empty(w8_af_empty), .async_almost_empty(w8_af_ae), .async_rd_occupancy(w8_af_rd_occ),
    .ctrl_reg(w8_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  // Scoreboards for W8
  bit          w8_sb_en = 1'b0;
  logic [31:0] w8_sf_q[$];
  logic        w8_sf_rd_d1 = 1'b0;
  logic [31:0] w8_sf_exp_d1 = 32'h0;
  logic [15:0] w8_af_q[$];
  logic        w8_af_rd_d1 = 1'b0;
  logic [15:0] w8_af_exp_d1 = 16'h0;

  always @(posedge pclk or negedge w8_rst_n) begin
    if (!w8_rst_n) begin
      w8_sf_rd_d1 <= 1'b0; w8_sf_exp_d1 <= 32'h0; w8_sf_q.delete();
    end else if (w8_sb_en) begin
      if (w8_sf_rd_d1) begin
        assert (w8_sf_dout === w8_sf_exp_d1) else begin
          $display("TEST FAILED: [T4_WL_08] sync_fifo mismatch got=0x%08h exp=0x%08h", w8_sf_dout, w8_sf_exp_d1);
          $fatal(1, "T4_WL_08 sync mismatch");
        end
      end
      if (w8_sf_rd && !w8_sf_empty) begin
        w8_sf_exp_d1 <= w8_sf_q.pop_front(); w8_sf_rd_d1 <= 1'b1;
      end else w8_sf_rd_d1 <= 1'b0;
      if (w8_sf_wr && !w8_sf_full) w8_sf_q.push_back(w8_sf_din);
    end
  end

  always @(posedge wr_clk or negedge w8_rst_n) begin
    if (!w8_rst_n) begin
    end else if (w8_sb_en && w8_af_wr && !w8_af_full) w8_af_q.push_back(w8_af_din);
  end

  always @(posedge rd_clk or negedge w8_rst_n) begin
    if (!w8_rst_n) begin
      w8_af_rd_d1 <= 1'b0; w8_af_exp_d1 <= 16'h0;
    end else if (w8_sb_en) begin
      if (w8_af_rd_d1) begin
        assert (w8_af_dout === w8_af_exp_d1) else begin
          $display("TEST FAILED: [T4_WL_08] async_fifo mismatch got=0x%04h exp=0x%04h", w8_af_dout, w8_af_exp_d1);
          $fatal(1, "T4_WL_08 async mismatch");
        end
      end
      if (w8_af_rd && !w8_af_empty) begin
        w8_af_exp_d1 <= w8_af_q.pop_front(); w8_af_rd_d1 <= 1'b1;
      end else w8_af_rd_d1 <= 1'b0;
    end
  end

  // Local APB helpers for W2 and W8
  task automatic w2_apb_read(input string tid, input logic [7:0] addr, output logic [31:0] rd);
    begin
      @(negedge pclk); w2_psel = 1'b1; w2_penable = 1'b0; w2_pwrite = 1'b0; w2_paddr = addr;
      @(posedge pclk); `E2E_CHECK_EQ(tid, w2_pslverr, 1'b0, "w2 SETUP PSLVERR")
      @(negedge pclk); w2_penable = 1'b1;
      @(posedge pclk); `E2E_CHECK_EQ(tid, w2_pready, 1'b1, "w2 PREADY")
      rd = w2_prdata;
      @(negedge pclk); w2_psel = 1'b0; w2_penable = 1'b0;
    end
  endtask

  task automatic w8_apb_txn(input string tid, input logic wr, input logic [7:0] addr, input logic [31:0] wd, output logic [31:0] rd, input logic exp_err);
    begin
      @(negedge pclk); w8_psel = 1'b1; w8_penable = 1'b0; w8_pwrite = wr; w8_paddr = addr; w8_pwdata = wd;
      @(posedge pclk); `E2E_CHECK_EQ(tid, w8_pslverr, 1'b0, "w8 SETUP PSLVERR")
      @(negedge pclk); w8_penable = 1'b1;
      @(posedge pclk);
      `E2E_CHECK_EQ(tid, w8_pready, 1'b1, "w8 PREADY")
      `E2E_CHECK_EQ(tid, w8_pslverr, exp_err, "w8 PSLVERR")
      rd = w8_prdata;
      if (exp_err) `E2E_CHECK_EQ(tid, rd, 32'h0, "w8 error PRDATA==0")
      @(negedge pclk); w8_psel = 1'b0; w8_penable = 1'b0; w8_pwrite = 1'b0;
    end
  endtask

  task automatic w8_apb_read_hold(input string tid, input logic [7:0] addr, output logic [31:0] rd, input logic hold_sel_next);
    begin
      @(negedge pclk); w8_psel = 1'b1; w8_penable = 1'b0; w8_pwrite = 1'b0; w8_paddr = addr; w8_pwdata = 32'h0;
      @(posedge pclk); `E2E_CHECK_EQ(tid, w8_pslverr, 1'b0, "w8 SETUP PSLVERR")
      @(negedge pclk); w8_penable = 1'b1;
      @(posedge pclk);
      `E2E_CHECK_EQ(tid, w8_pready, 1'b1, "w8 PREADY")
      `E2E_CHECK_EQ(tid, w8_pslverr, 1'b0, "w8 PSLVERR")
      rd = w8_prdata;
      if (!hold_sel_next) begin
        @(negedge pclk); w8_psel = 1'b0; w8_penable = 1'b0;
      end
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
    int i, j, dummy_seed, pkt, plen, total_bytes, burst, cyc;
    int wr_hb_tog, rd_hb_tog, hex_chg;
    logic [7:0]  w2_exp_q[$], sensor_b;
    logic [31:0] r0, r1, r2;
    logic [4:0]  hn2, hn3, hn6, hn7, prev_hn6;
    logic [6:0]  fh0, fh1, fh2, fh3, fh4, fh5, fh6, fh7;
    logic        prev_wr_hb, prev_rd_hb;
    bit          w1_tx_done;
    string       wave_path;

    if (!$value$plusargs("SEED=%d", g_seed)) g_seed = 20261125;
    dummy_seed = $urandom(g_seed);
    $display("TIER 4 E2E START (SEED=%0d)", g_seed);

    if ($test$plusargs("WAVE")) begin
      if (!$value$plusargs("WAVEFILE=%s", wave_path)) wave_path = "testbench/waves/tier4_workload_e2e.vcd";
      $dumpfile(wave_path);
      $dumpvars(0, tier4_workload_e2e);
    end

    // ======================== T4_WL_01: Burst Packet Streaming ========================
    w1_sb_en = 1'b0; w1_rst_n = 1'b0; w1_wr_en = 1'b0; w1_rd_en = 1'b0;
    w1_exp_q.delete(); w1_rx_cnt = 0;
    repeat (4) @(posedge wr_clk); repeat (4) @(posedge rd_clk);
    @(negedge wr_clk); w1_rst_n = 1'b1; w1_sb_en = 1'b1;
    total_bytes = 0; w1_tx_done = 1'b0;
    fork
      begin
        for (pkt = 0; pkt < 50; pkt = pkt + 1) begin
          plen = $urandom_range(32, 8);
          j = 0;
          while (j < plen) begin
            @(negedge wr_clk);
            if (!w1_full) begin
              w1_wr_en = 1'b1; w1_din = (pkt[7:0] ^ j[7:0]);
              j = j + 1; total_bytes = total_bytes + 1;
            end else w1_wr_en = 1'b0;
            @(posedge wr_clk);
          end
          @(negedge wr_clk); w1_wr_en = 1'b0;
          repeat ($urandom_range(10, 2)) @(posedge wr_clk);
        end
        w1_tx_done = 1'b1;
      end
      begin
        while (!w1_tx_done || (w1_exp_q.size() > 0) || !w1_empty) begin
          @(negedge rd_clk);
          w1_rd_en = !w1_empty;
          @(posedge rd_clk);
        end
        @(negedge rd_clk); w1_rd_en = 1'b0;
      end
    join
    repeat (5) @(posedge wr_clk);
    repeat (5) @(posedge rd_clk);
    `E2E_CHECK_EQ("T4_WL_01", w1_rx_cnt, total_bytes, "all packet bytes received")
    `E2E_CHECK_EQ("T4_WL_01", w1_wr_occ, 5'd0, "wr_occ==0")
    `E2E_CHECK_EQ("T4_WL_01", w1_rd_occ, 5'd0, "rd_occ==0")
    `E2E_PASS("T4_WL_01")

    // ======================== T4_WL_02: Sensor Burst + APB Polling ========================
    w2_rst_n = 1'b0; w2_wr_en = 1'b0; w2_rd_en = 1'b0; w2_exp_q.delete();
    repeat (4) @(posedge pclk);
    @(negedge pclk); w2_rst_n = 1'b1;
    sensor_b = 8'h10;
    for (burst = 0; burst < 10; burst = burst + 1) begin
      // Write until APB sees almost_full
      r0 = 32'h0;
      while (r0[2] == 1'b0) begin
        @(negedge pclk); w2_wr_en = 1'b1; w2_din = sensor_b;
        @(posedge pclk); #1;
        w2_exp_q.push_back(sensor_b);
        sensor_b = sensor_b + 8'd1;
        @(negedge pclk); w2_wr_en = 1'b0;
        w2_apb_read("T4_WL_02", 8'h00, r0);
      end
      w2_apb_read("T4_WL_02", 8'h04, r1);
      `E2E_CHECK_EQ("T4_WL_02", r1, w2_exp_q.size(), "0x04 matches sensor queue")
      // Drain until APB sees almost_empty
      while (r0[3] == 1'b0) begin
        @(negedge pclk); w2_rd_en = 1'b1;
        @(posedge pclk); #1;
        `E2E_CHECK_EQ("T4_WL_02", w2_dout, w2_exp_q.pop_front(), "sensor data order")
        @(negedge pclk); w2_rd_en = 1'b0;
        w2_apb_read("T4_WL_02", 8'h00, r0);
      end
    end
    while (!w2_empty) begin
      @(negedge pclk); w2_rd_en = 1'b1;
      @(posedge pclk); #1;
      `E2E_CHECK_EQ("T4_WL_02", w2_dout, w2_exp_q.pop_front(), "final drain")
      @(negedge pclk); w2_rd_en = 1'b0;
    end
    `E2E_PASS("T4_WL_02")

    // ======================== T4_WL_03: Throughput + Stall/Throttle + APB ========================
    w3_stall_rd = 1'b0; w3_throttle_wr = 1'b0; w3_fault_en = 1'b0;
    w3_psel = 1'b0; w3_penable = 1'b0; w3_pwrite = 1'b0;
    w3_rst_n = 1'b0;
    repeat (4) @(posedge pclk); repeat (4) @(posedge wr_clk); repeat (4) @(posedge rd_clk);
    @(negedge pclk); w3_rst_n = 1'b1;
    repeat (8) @(posedge pclk);
    apb_write("T4_WL_03", 8'h14, 32'h0000_0005, 1'b0); // Enable + LFSR
    // Phase A: free run >= 300 words
    for (i = 0; i < 450 && (w3_rd_cnt < 32'd300); i = i + 1) begin
      @(posedge rd_clk);
    end
    // Phase B: stall reads -> hits full
    w3_stall_rd = 1'b1;
    repeat (100) @(posedge wr_clk);
    repeat (10) @(posedge pclk);
    apb_read("T4_WL_03", 8'h08, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_03", r0[0], 1'b1, "Phase B full==1")
    apb_read("T4_WL_03", 8'h0C, r1, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_03", r1, 32'd16, "Phase B wr_occ==16")
    // Phase C: release read stall, throttle writes -> drains empty
    w3_stall_rd = 1'b0; w3_throttle_wr = 1'b1;
    repeat (100) @(posedge rd_clk);
    repeat (10) @(posedge pclk);
    apb_read("T4_WL_03", 8'h08, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_03", r0[1], 1'b1, "Phase C empty==1")
    apb_read("T4_WL_03", 8'h10, r1, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_03", r1, 32'd0, "Phase C rd_occ==0")
    // Phase D: free run + APB telemetry
    w3_throttle_wr = 1'b0;
    repeat (350) @(posedge rd_clk);
    repeat (10) @(posedge pclk);
    apb_read("T4_WL_03", 8'h18, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_03", r0, 32'd0, "Phase D err==0")
    apb_read("T4_WL_03", 8'h20, r1, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_03", r1[1], 1'b1, "Phase D test_pass==1")
    `E2E_PASS("T4_WL_03")

    // ======================== T4_WL_04: Fault Injection & Soft-Reset ========================
    w3_rst_n = 1'b0; w3_stall_rd = 1'b0; w3_throttle_wr = 1'b0; w3_fault_en = 1'b0;
    repeat (4) @(posedge pclk); repeat (4) @(posedge wr_clk); repeat (4) @(posedge rd_clk);
    @(negedge pclk); w3_rst_n = 1'b1;
    repeat (8) @(posedge pclk);
    apb_write("T4_WL_04", 8'h14, 32'h0000_0005, 1'b0);
    repeat (20) @(posedge rd_clk);
    // Inject exactly 3 bit-flips
    j = 0;
    while (j < 3) begin
      @(negedge rd_clk);
      if (w3_dc_rd_en && !w3_af_empty) begin
        @(posedge rd_clk); #1; // word accepted; wait past posedge before corrupting next dout
        w3_fault_en = 1'b1;
        j = j + 1;
        @(posedge rd_clk); #1;
        w3_fault_en = 1'b0;
      end else @(posedge rd_clk);
    end
    repeat (12) @(posedge pclk);
    apb_read("T4_WL_04", 8'h18, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_04", r0, 32'd3, "detected 3 faults")
    apb_read("T4_WL_04", 8'h20, r1, 1'b0, 1'b0); `E2E_CHECK_EQ("T4_WL_04", r1[2], 1'b1, "test_fail==1")
    // Soft-reset recovery
    apb_write("T4_WL_04", 8'h14, 32'h0000_0007, 1'b0);
    repeat (12) @(posedge pclk);
    apb_write("T4_WL_04", 8'h14, 32'h0000_0005, 1'b0);
    r1 = 32'h0;
    for (i = 0; i < 450 && (r1[1] !== 1'b1); i = i + 1) begin
      repeat (2) @(posedge pclk);
      apb_read("T4_WL_04", 8'h20, r1, 1'b0, 1'b0);
    end
    apb_read("T4_WL_04", 8'h18, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T4_WL_04", r0, 32'd0, "recovered error_count==0")
    `E2E_CHECK_EQ("T4_WL_04", r1[1], 1'b1, "recovered test_pass==1")
    `E2E_CHECK_EQ("T4_WL_04", r1[2], 1'b0, "recovered test_fail==0")
    `E2E_PASS("T4_WL_04")

    // ======================== T4_WL_05: DE2-115 Counter Mode ========================
    top_reset(18'h00001); // SW[0]=1, SW[1]=0
    wr_hb_tog = 0; rd_hb_tog = 0; hex_chg = 0;
    prev_wr_hb = LEDG[3]; prev_rd_hb = LEDG[4];
    prev_hn6 = hex7seg_to_nibble(HEX6);
    for (i = 0; i < 450 && !(LEDR[6] === 1'b1 && i > 400); i = i + 1) begin
      @(posedge CLOCK_50);
      `E2E_CHECK("T4_WL_05", LEDG[4] !== 1'bx && LEDG[3] !== 1'bx, "heartbeats known")
      if (LEDG[3] !== prev_wr_hb) begin wr_hb_tog = wr_hb_tog + 1; prev_wr_hb = LEDG[3]; end
      if (LEDG[4] !== prev_rd_hb) begin rd_hb_tog = rd_hb_tog + 1; prev_rd_hb = LEDG[4]; end
      hn6 = hex7seg_to_nibble(HEX6); hn7 = hex7seg_to_nibble(HEX7);
      `E2E_CHECK("T4_WL_05", hn6 != 5'h1F && hn7 != 5'h1F, "HEX7:6 valid")
      if (hn6 != prev_hn6) begin hex_chg = hex_chg + 1; prev_hn6 = hn6; end
    end
    repeat (8) @(posedge CLOCK_50);
    $display("INFO [T4_WL_05]: wr_hb_toggles=%0d rd_hb_toggles=%0d hex_changes=%0d", wr_hb_tog, rd_hb_tog, hex_chg);
    `E2E_CHECK_EQ("T4_WL_05", LEDR[6], 1'b1, "Counter test_pass==1")
    `E2E_CHECK_EQ("T4_WL_05", LEDG[1], 1'b1, "Counter LEDG[1]==1")
    `E2E_CHECK_EQ("T4_WL_05", LEDR[7], 1'b0, "Counter test_fail==0")
    `E2E_CHECK_EQ("T4_WL_05", LEDR[5], 1'b0, "Counter error_detected==0")
    `E2E_CHECK_EQ("T4_WL_05", LEDG[8:5], 4'b0000, "LEDG[8:5]==0")
    `E2E_CHECK_EQ("T4_WL_05", HEX1, 7'h40, "HEX1==0")
    `E2E_CHECK_EQ("T4_WL_05", HEX0, 7'h40, "HEX0==0")
    `E2E_CHECK("T4_WL_05", hex_chg > 10, "HEX7:6 advancing")
    `E2E_PASS("T4_WL_05")

    // ======================== T4_WL_06: DE2-115 LFSR + Stall/Throttle + KEY[3] Freeze ========================
    top_reset(18'h00003); // SW[0]=1, SW[1]=1 (LFSR)
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    `E2E_CHECK_EQ("T4_WL_06", LEDR[6], 1'b1, "LFSR pass==1")
    @(negedge CLOCK_50); SW = 18'h00007; // SW[2]=1 read-stall -> fill
    repeat (45) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T4_WL_06", LEDR[0], 1'b1, "filled LEDR[0]")
    `E2E_CHECK_EQ("T4_WL_06", LEDR[12:8], 5'd16, "filled wr_occ==16")
    hn3 = hex7seg_to_nibble(HEX3); hn2 = hex7seg_to_nibble(HEX2);
    `E2E_CHECK_EQ("T4_WL_06", {hn3[3:0], hn2[3:0]}, 8'h10, "HEX3:2=='10'")
    // Freeze HEX via KEY[3]=0
    @(negedge CLOCK_50); KEY = 4'b0111;
    repeat (4) @(posedge CLOCK_50);
    fh0 = HEX0; fh1 = HEX1; fh2 = HEX2; fh3 = HEX3; fh4 = HEX4; fh5 = HEX5; fh6 = HEX6; fh7 = HEX7;
    // Drain via SW[2]=0, SW[3]=1 while frozen
    @(negedge CLOCK_50); SW = 18'h0000B;
    repeat (45) begin
      @(posedge CLOCK_50);
      `E2E_CHECK_EQ("T4_WL_06", {HEX7,HEX6,HEX5,HEX4,HEX3,HEX2,HEX1,HEX0}, {fh7,fh6,fh5,fh4,fh3,fh2,fh1,fh0}, "HEX frozen on KEY[3]=0")
    end
    `E2E_CHECK_EQ("T4_WL_06", LEDR[1], 1'b1, "drained empty while HEX frozen")
    `E2E_CHECK_EQ("T4_WL_06", LEDR[17:13], 5'd0, "drained rd_occ==0 while HEX frozen")
    @(negedge CLOCK_50); KEY = 4'b1111; // unfreeze
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T4_WL_06", hex7seg_to_nibble(HEX3), 5'h00, "HEX3=='0' after unfreeze")
    `E2E_CHECK_EQ("T4_WL_06", hex7seg_to_nibble(HEX2), 5'h00, "HEX2=='0' after unfreeze")
    `E2E_CHECK_EQ("T4_WL_06", HEX1, 7'h40, "HEX1==0")
    `E2E_CHECK_EQ("T4_WL_06", HEX0, 7'h40, "HEX0==0")
    `E2E_PASS("T4_WL_06")

    // ======================== T4_WL_07: DE2-115 KEY[1] Soft-Clear Restart ========================
    top_reset(18'h00003);
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    `E2E_CHECK_EQ("T4_WL_07", LEDR[6], 1'b1, "1st pass==1")
    @(negedge CLOCK_50); KEY = 4'b1101; // KEY[1]=0
    repeat (20) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T4_WL_07", LEDR[6], 1'b0, "pass cleared on KEY[1]=0")
    @(negedge CLOCK_50); KEY = 4'b1111;
    repeat (12) @(posedge CLOCK_50);
    hn7 = hex7seg_to_nibble(HEX7); hn6 = hex7seg_to_nibble(HEX6);
    `E2E_CHECK("T4_WL_07", {hn7[3:0], hn6[3:0]} < 8'h40, "rd_count restarted near 0")
    for (i = 0; i < 600 && (LEDR[6] !== 1'b1); i = i + 1) begin
      @(posedge CLOCK_50);
    end
    repeat (8) @(posedge CLOCK_50);
    `E2E_CHECK_EQ("T4_WL_07", LEDR[6], 1'b1, "2nd pass==1")
    `E2E_CHECK_EQ("T4_WL_07", HEX1, 7'h40, "2nd pass HEX1==0")
    `E2E_CHECK_EQ("T4_WL_07", HEX0, 7'h40, "2nd pass HEX0==0")
    `E2E_PASS("T4_WL_07")

    // ======================== T4_WL_08: Multi-Config SoC Stress (5,000 PCLK cycles) ========================
    w8_sb_en = 1'b0; w8_rst_n = 1'b0;
    w8_sf_wr = 1'b0; w8_sf_rd = 1'b0; w8_af_wr = 1'b0; w8_af_rd = 1'b0;
    w8_psel = 1'b0; w8_penable = 1'b0; w8_pwrite = 1'b0;
    w8_sf_q.delete(); w8_af_q.delete();
    repeat (4) @(posedge pclk); repeat (4) @(posedge wr_clk); repeat (4) @(posedge rd_clk);
    @(negedge pclk); w8_rst_n = 1'b1; w8_sb_en = 1'b1;
    w8_apb_txn("T4_WL_08", 1'b0, 8'h1C, 32'h0, r0, 1'b0);
    `E2E_CHECK_EQ("T4_WL_08", r0, 32'h0701_2010, "W8 FIFO_INFO")

    cyc = 0;
    fork
      begin
        while (cyc < 5000) begin
          @(negedge pclk);
          w8_sf_wr  = ($urandom_range(99, 0) < 60);
          w8_sf_rd  = ($urandom_range(99, 0) < 60);
          w8_sf_din = $urandom();
          cyc = cyc + 1;
          @(posedge pclk);
        end
        @(negedge pclk); w8_sf_wr = 1'b0; w8_sf_rd = 1'b0;
      end
      begin
        while (cyc < 4950) begin
          @(negedge wr_clk);
          w8_af_wr  = ($urandom_range(99, 0) < 65);
          w8_af_din = $urandom() & 16'hFFFF;
          @(posedge wr_clk);
        end
        @(negedge wr_clk); w8_af_wr = 1'b0;
      end
      begin
        while (cyc < 4950) begin
          @(negedge rd_clk);
          w8_af_rd = ($urandom_range(99, 0) < 85);
          @(posedge rd_clk);
        end
        @(negedge rd_clk); w8_af_rd = 1'b0;
      end
      begin
        while (cyc < 4900) begin
          repeat (4) @(posedge pclk);
          case ($urandom_range(7, 0))
            0: w8_apb_txn("T4_WL_08", 1'b0, 8'h00, 32'h0, r0, 1'b0);
            1: w8_apb_txn("T4_WL_08", 1'b0, 8'h04, 32'h0, r0, 1'b0);
            2: begin
                 w8_apb_read_hold("T4_WL_08", 8'h08, r0, 1'b1);
                 w8_apb_read_hold("T4_WL_08", 8'h0C, r1, 1'b1);
                 w8_apb_read_hold("T4_WL_08", 8'h08, r2, 1'b0);
                 if (r0 == r2) `E2E_CHECK("T4_WL_08", r0[0] === (r1 == 32'd32), "W8 atomic full vs wr_occ")
               end
            3: w8_apb_txn("T4_WL_08", 1'b0, 8'h10, 32'h0, r0, 1'b0);
            4: w8_apb_txn("T4_WL_08", 1'b1, 8'h14, $urandom() & 32'h7, r0, 1'b0);
            5: w8_apb_txn("T4_WL_08", 1'b0, 8'h1C, 32'h0, r0, 1'b0);
            6: w8_apb_txn("T4_WL_08", 1'b0, 8'hFF, 32'h0, r0, 1'b1); // illegal addr
            default: w8_apb_txn("T4_WL_08", 1'b1, 8'h00, 32'hDEAD_BEEF, r0, 1'b1); // illegal RO write
          endcase
        end
      end
    join
    // Drain both FIFOs cleanly
    while (!w8_sf_empty) begin
      @(negedge pclk); w8_sf_rd = 1'b1; @(posedge pclk); #1;
    end
    @(negedge pclk); w8_sf_rd = 1'b0;
    while (!w8_af_empty) begin
      @(negedge rd_clk); w8_af_rd = 1'b1; @(posedge rd_clk); #1;
    end
    @(negedge rd_clk); w8_af_rd = 1'b0;
    repeat (2) @(posedge rd_clk);
    `E2E_CHECK_EQ("T4_WL_08", w8_sf_q.size(), 0, "W8 sync drained")
    `E2E_CHECK_EQ("T4_WL_08", w8_af_q.size(), 0, "W8 async drained")
    `E2E_PASS("T4_WL_08")

    `E2E_SUMMARY("Tier 4 Workload E2E", 8)
    $finish;
  end
endmodule
