`timescale 1ns/1ps

// ============================================================================
// Tier 3: Pairwise Cross-Feature Integration Suite (18 Tests: T3_PW_01..18)
// Opaque-Box E2E Suite compliant with INTERFACE_SPEC.md & REGISTER_MAP.md.
// ============================================================================

module tier3_pairwise_e2e;
`include "e2e_common.svh"
  int g_pass_cnt = 0;
  int g_fail_cnt = 0;
  int g_seed     = 20261125;

  // Programmable clocks
  real  pclk_hp   = 10.0;  // 50 MHz
  real  wr_clk_hp = 5.0;   // 100 MHz
  real  rd_clk_hp = 13.5;  // 37.037 MHz
  logic pclk = 1'b0, wr_clk = 1'b0, rd_clk = 1'b0;
  initial begin pclk   = 1'b0; forever #(pclk_hp)   pclk   = ~pclk;   end
  initial begin wr_clk = 1'b0; forever #(wr_clk_hp) wr_clk = ~wr_clk; end
  initial begin rd_clk = 1'b0; forever #(rd_clk_hp) rd_clk = ~rd_clk; end

  // --------------------------------------------------------------------------
  // Subsystem A: Default sync_fifo + async_fifo + apb_fifo_slave + pg + dc
  // --------------------------------------------------------------------------
  logic        presetn = 1'b0, wr_rst_n = 1'b0, rd_rst_n = 1'b0;
  logic        psel = 1'b0, penable = 1'b0, pwrite = 1'b0;
  logic [7:0]  paddr = 8'h0;
  logic [31:0] pwdata = 32'h0, prdata, ctrl_reg;
  logic        pready, pslverr;

  // Sync FIFO (8x16)
  logic        sf_wr_en = 1'b0, sf_rd_en = 1'b0;
  logic [7:0]  sf_din = 8'h0, sf_dout;
  logic        sf_full, sf_empty, sf_af, sf_ae;
  logic [4:0]  sf_occ;
  sync_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_sf (
    .clk(pclk), .rst_n(presetn), .wr_en(sf_wr_en), .rd_en(sf_rd_en), .din(sf_din),
    .dout(sf_dout), .full(sf_full), .empty(sf_empty), .almost_full(sf_af), .almost_empty(sf_ae), .occupancy(sf_occ)
  );

  // Async FIFO (8x16) with muxable manual vs pattern_gen/data_checker drive
  bit          use_demo_chain = 1'b0;
  bit          inject_dc_fault = 1'b0;
  bit          use_ext_dc_only = 1'b0;
  logic        man_af_wr_en = 1'b0, man_af_rd_en = 1'b0;
  logic [7:0]  man_af_din = 8'h0;
  logic        ext_dc_en = 1'b0, ext_dc_mode = 1'b0, ext_dc_empty = 1'b1;
  logic [7:0]  ext_dc_dout = 8'h0;

  // Synced ctrl_reg[2:0] into wr_clk & rd_clk
  logic [2:0]  ctrl_wr_sync, ctrl_rd_sync;
  synchronizer #(.WIDTH(3), .STAGES(2)) u_ctrl_wr_sync (.clk(wr_clk), .rst_n(wr_rst_n), .din(ctrl_reg[2:0]), .dout(ctrl_wr_sync));
  synchronizer #(.WIDTH(3), .STAGES(2)) u_ctrl_rd_sync (.clk(rd_clk), .rst_n(rd_rst_n), .din(ctrl_reg[2:0]), .dout(ctrl_rd_sync));

  // Optional direct override for PG/DC enable (for T3_PW_07..11)
  bit          pg_dc_direct = 1'b0;
  logic        dir_en = 1'b0, dir_mode = 1'b0, dir_soft_rst = 1'b0;

  logic        pg_en_eff, pg_mode_eff, pg_rst_eff;
  logic        dc_en_eff, dc_mode_eff, dc_rst_eff;
  assign pg_en_eff   = pg_dc_direct ? dir_en       : ctrl_wr_sync[0];
  assign pg_mode_eff = pg_dc_direct ? dir_mode     : ctrl_wr_sync[2];
  assign pg_rst_eff  = wr_rst_n & ~(pg_dc_direct ? dir_soft_rst : ctrl_wr_sync[1]);
  assign dc_en_eff   = use_ext_dc_only ? ext_dc_en   : (pg_dc_direct ? dir_en   : ctrl_rd_sync[0]);
  assign dc_mode_eff = use_ext_dc_only ? ext_dc_mode : (pg_dc_direct ? dir_mode : ctrl_rd_sync[2]);
  assign dc_rst_eff  = rd_rst_n & ~(pg_dc_direct ? dir_soft_rst : ctrl_rd_sync[1]);

  logic        af_wr_en, af_rd_en, af_full, af_af, af_empty, af_ae;
  logic [7:0]  af_din, af_dout;
  logic [4:0]  af_wr_occ, af_rd_occ;

  logic        pg_wr_en, pg_active;
  logic [7:0]  pg_din;
  logic [31:0] pg_wr_count;
  pattern_generator #(.DATA_WIDTH(8)) u_pg (
    .wr_clk(wr_clk), .wr_rst_n(pg_rst_eff), .enable(pg_en_eff), .mode(pg_mode_eff),
    .full(af_full), .wr_en(pg_wr_en), .din(pg_din), .wr_count(pg_wr_count), .active(pg_active)
  );

  logic        dc_rd_en, dc_running, dc_pass, dc_fail;
  logic [31:0] dc_rd_count, dc_err_count;
  logic        dc_empty_in;
  logic [7:0]  dc_dout_in;
  assign dc_empty_in = use_ext_dc_only ? ext_dc_empty : af_empty;
  assign dc_dout_in  = use_ext_dc_only ? ext_dc_dout  : (inject_dc_fault ? (af_dout ^ 8'h01) : af_dout);

  data_checker #(.DATA_WIDTH(8), .PASS_MIN_COUNT(256)) u_dc (
    .rd_clk(rd_clk), .rd_rst_n(dc_rst_eff), .enable(dc_en_eff), .mode(dc_mode_eff),
    .empty(dc_empty_in), .dout(dc_dout_in), .rd_en(dc_rd_en),
    .rd_count(dc_rd_count), .error_count(dc_err_count),
    .test_running(dc_running), .test_pass(dc_pass), .test_fail(dc_fail)
  );

  assign af_wr_en = use_demo_chain ? pg_wr_en : man_af_wr_en;
  assign af_din   = use_demo_chain ? pg_din   : man_af_din;
  assign af_rd_en = use_demo_chain ? dc_rd_en : man_af_rd_en;

  async_fifo #(.DATA_WIDTH(8), .FIFO_DEPTH(16), .ALMOST_FULL_THRESHOLD(14), .ALMOST_EMPTY_THRESHOLD(2)) u_af (
    .wr_clk(wr_clk), .wr_rst_n(pg_rst_eff), .wr_en(af_wr_en), .din(af_din),
    .full(af_full), .almost_full(af_af), .wr_occupancy(af_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(dc_rst_eff), .rd_en(af_rd_en), .dout(af_dout),
    .empty(af_empty), .almost_empty(af_ae), .rd_occupancy(af_rd_occ)
  );

  apb_fifo_slave #(.FIFO_DATA_WIDTH(8), .FIFO_DEPTH(16)) u_apb (
    .PCLK(pclk), .PRESETn(presetn), .PSEL(psel), .PENABLE(penable), .PREADY(pready),
    .PADDR(paddr), .PWRITE(pwrite), .PWDATA(pwdata), .PRDATA(prdata), .PSLVERR(pslverr),
    .sync_full(sf_full), .sync_empty(sf_empty), .sync_almost_full(sf_af), .sync_almost_empty(sf_ae), .sync_occupancy(sf_occ),
    .wr_clk(wr_clk), .wr_rst_n(wr_rst_n), .async_full(af_full), .async_almost_full(af_af), .async_wr_occupancy(af_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(rd_rst_n), .async_empty(af_empty), .async_almost_empty(af_ae), .async_rd_occupancy(af_rd_occ),
    .ctrl_reg(ctrl_reg), .error_count(dc_err_count), .test_running(dc_running), .test_pass(dc_pass), .test_fail(dc_fail)
  );

  `E2E_APB_BFM_TASKS(pclk, psel, penable, pready, paddr, pwrite, pwdata, prdata, pslverr)

  // --------------------------------------------------------------------------
  // Subsystem B: Non-pow2 sync_fifo(16,10) + apb_fifo_slave(16,10) (T3_PW_02)
  // --------------------------------------------------------------------------
  logic        s10_rst_n = 1'b0, s10_wr_en = 1'b0, s10_rd_en = 1'b0;
  logic [15:0] s10_din = 16'h0, s10_dout;
  logic        s10_full, s10_empty, s10_af, s10_ae;
  logic [4:0]  s10_occ;
  sync_fifo #(.DATA_WIDTH(16), .FIFO_DEPTH(10), .ALMOST_FULL_THRESHOLD(8), .ALMOST_EMPTY_THRESHOLD(2)) u_sf10 (
    .clk(pclk), .rst_n(s10_rst_n), .wr_en(s10_wr_en), .rd_en(s10_rd_en), .din(s10_din),
    .dout(s10_dout), .full(s10_full), .empty(s10_empty), .almost_full(s10_af), .almost_empty(s10_ae), .occupancy(s10_occ)
  );
  logic        ap10_psel = 1'b0, ap10_penable = 1'b0, ap10_pwrite = 1'b0;
  logic [7:0]  ap10_paddr = 8'h0;
  logic [31:0] ap10_pwdata = 32'h0, ap10_prdata, ap10_ctrl;
  logic        ap10_pready, ap10_pslverr;
  apb_fifo_slave #(.FIFO_DATA_WIDTH(16), .FIFO_DEPTH(10)) u_apb10 (
    .PCLK(pclk), .PRESETn(s10_rst_n), .PSEL(ap10_psel), .PENABLE(ap10_penable), .PREADY(ap10_pready),
    .PADDR(ap10_paddr), .PWRITE(ap10_pwrite), .PWDATA(ap10_pwdata), .PRDATA(ap10_prdata), .PSLVERR(ap10_pslverr),
    .sync_full(s10_full), .sync_empty(s10_empty), .sync_almost_full(s10_af), .sync_almost_empty(s10_ae), .sync_occupancy(s10_occ),
    .wr_clk(pclk), .wr_rst_n(s10_rst_n), .async_full(1'b0), .async_almost_full(1'b0), .async_wr_occupancy(5'd0),
    .rd_clk(pclk), .rd_rst_n(s10_rst_n), .async_empty(1'b1), .async_almost_empty(1'b1), .async_rd_occupancy(5'd0),
    .ctrl_reg(ap10_ctrl), .error_count(32'd0), .test_running(1'b0), .test_pass(1'b0), .test_fail(1'b0)
  );

  // --------------------------------------------------------------------------
  // Subsystem C: 16x32 pattern_generator + async_fifo + data_checker (T3_PW_10)
  // --------------------------------------------------------------------------
  logic        c16_rst_n = 1'b0, c16_en = 1'b0;
  logic        c16_pg_wr, c16_pg_act, c16_af_full, c16_af_af, c16_af_empty, c16_af_ae, c16_dc_rd, c16_run, c16_pass, c16_fail;
  logic [15:0] c16_din, c16_dout;
  logic [5:0]  c16_wr_occ, c16_rd_occ;
  logic [31:0] c16_wcnt, c16_rcnt, c16_ecnt;

  pattern_generator #(.DATA_WIDTH(16)) u_pg16 (
    .wr_clk(wr_clk), .wr_rst_n(c16_rst_n), .enable(c16_en), .mode(1'b1), .full(c16_af_full),
    .wr_en(c16_pg_wr), .din(c16_din), .wr_count(c16_wcnt), .active(c16_pg_act)
  );
  async_fifo #(.DATA_WIDTH(16), .FIFO_DEPTH(32), .ALMOST_FULL_THRESHOLD(28), .ALMOST_EMPTY_THRESHOLD(4)) u_af16 (
    .wr_clk(wr_clk), .wr_rst_n(c16_rst_n), .wr_en(c16_pg_wr), .din(c16_din),
    .full(c16_af_full), .almost_full(c16_af_af), .wr_occupancy(c16_wr_occ),
    .rd_clk(rd_clk), .rd_rst_n(c16_rst_n), .rd_en(c16_dc_rd), .dout(c16_dout),
    .empty(c16_af_empty), .almost_empty(c16_af_ae), .rd_occupancy(c16_rd_occ)
  );
  data_checker #(.DATA_WIDTH(16), .PASS_MIN_COUNT(256)) u_dc16 (
    .rd_clk(rd_clk), .rd_rst_n(c16_rst_n), .enable(c16_en), .mode(1'b1), .empty(c16_af_empty), .dout(c16_dout),
    .rd_en(c16_dc_rd), .rd_count(c16_rcnt), .error_count(c16_ecnt), .test_running(c16_run), .test_pass(c16_pass), .test_fail(c16_fail)
  );

  // --------------------------------------------------------------------------
  // Subsystem D: Standalone 2-FF synchronizer vs async_fifo (T3_PW_15)
  // --------------------------------------------------------------------------
  logic [4:0]  sy_din = 5'h0, sy_dout;
  synchronizer #(.WIDTH(5), .STAGES(2)) u_sy_d (.clk(rd_clk), .rst_n(rd_rst_n), .din(sy_din), .dout(sy_dout));

  // Helper Tasks
  task automatic reset_subsys_a(input real php, input real whp, input real rhp);
    begin
      use_demo_chain = 1'b0; inject_dc_fault = 1'b0; use_ext_dc_only = 1'b0;
      pg_dc_direct = 1'b0; dir_en = 1'b0; dir_mode = 1'b0; dir_soft_rst = 1'b0;
      sf_wr_en = 1'b0; sf_rd_en = 1'b0; sf_din = 8'h0;
      man_af_wr_en = 1'b0; man_af_rd_en = 1'b0; man_af_din = 8'h0;
      ext_dc_en = 1'b0; ext_dc_empty = 1'b1; ext_dc_dout = 8'h0;
      psel = 1'b0; penable = 1'b0; pwrite = 1'b0; paddr = 8'h0; pwdata = 32'h0;
      pclk_hp = php; wr_clk_hp = whp; rd_clk_hp = rhp;
      presetn = 1'b0; wr_rst_n = 1'b0; rd_rst_n = 1'b0;
      repeat (4) @(posedge pclk);
      repeat (4) @(posedge wr_clk);
      repeat (4) @(posedge rd_clk);
      @(negedge pclk);   presetn  = 1'b1;
      @(negedge wr_clk); wr_rst_n = 1'b1;
      @(negedge rd_clk); rd_rst_n = 1'b1;
      repeat (6) @(posedge pclk);
      repeat (6) @(posedge wr_clk);
      repeat (6) @(posedge rd_clk);
    end
  endtask

  task automatic ap10_txn(input string tid, input logic wr, input logic [7:0] addr, input logic [31:0] wdata, output logic [31:0] rdata, input logic exp_err);
    begin
      @(negedge pclk); ap10_psel = 1'b1; ap10_penable = 1'b0; ap10_pwrite = wr; ap10_paddr = addr; ap10_pwdata = wdata;
      @(posedge pclk); `E2E_CHECK_EQ(tid, ap10_pslverr, 1'b0, "ap10 SETUP PSLVERR")
      @(negedge pclk); ap10_penable = 1'b1;
      @(posedge pclk);
      `E2E_CHECK_EQ(tid, ap10_pready, 1'b1, "ap10 PREADY")
      `E2E_CHECK_EQ(tid, ap10_pslverr, exp_err, "ap10 PSLVERR")
      rdata = ap10_prdata;
      @(negedge pclk); ap10_psel = 1'b0; ap10_penable = 1'b0; ap10_pwrite = 1'b0;
    end
  endtask

  initial begin
    int i, j, dummy_seed, sent, wc, rc, skew;
    logic [31:0] r0, r1, r2, r3, r_stat2;
    logic [7:0]  sf_q[$], af_q[$], bval;
    string       wave_path;

    if (!$value$plusargs("SEED=%d", g_seed)) g_seed = 20261125;
    dummy_seed = $urandom(g_seed);
    $display("TIER 3 E2E START (SEED=%0d)", g_seed);

    if ($test$plusargs("WAVE")) begin
      if (!$value$plusargs("WAVEFILE=%s", wave_path)) wave_path = "testbench/waves/tier3_pairwise_e2e.vcd";
      $dumpfile(wave_path);
      $dumpvars(0, tier3_pairwise_e2e);
    end

    // T3_PW_01: sync_fifo(8,16) + apb_fifo_slave live flags/occ
    reset_subsys_a(10.0, 5.0, 13.5);
    for (i = 1; i <= 16; i = i + 1) begin
      @(negedge pclk); sf_wr_en = 1'b1; sf_din = i[7:0];
      @(posedge pclk); #1;
      @(negedge pclk); sf_wr_en = 1'b0;
      apb_read("T3_PW_01", 8'h04, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_01", r0, i, "0x04 fill")
      apb_read("T3_PW_01", 8'h00, r1, 1'b0, 1'b0);
      `E2E_CHECK_EQ("T3_PW_01", r1[0], (i == 16), "0x00 full")
      `E2E_CHECK_EQ("T3_PW_01", r1[1], 1'b0, "0x00 empty==0")
      `E2E_CHECK_EQ("T3_PW_01", r1[2], (i >= 14), "0x00 af")
      `E2E_CHECK_EQ("T3_PW_01", r1[3], (i <= 2), "0x00 ae")
    end
    for (i = 15; i >= 0; i = i - 1) begin
      @(negedge pclk); sf_rd_en = 1'b1;
      @(posedge pclk); #1;
      @(negedge pclk); sf_rd_en = 1'b0;
      apb_read("T3_PW_01", 8'h04, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_01", r0, i, "0x04 drain")
    end
    `E2E_PASS("T3_PW_01")

    // T3_PW_02: non-pow2 sync_fifo(16,10) + apb + RO write errors
    s10_rst_n = 1'b0; s10_wr_en = 1'b0; s10_rd_en = 1'b0; s10_din = 16'h0;
    repeat (3) @(posedge pclk);
    @(negedge pclk); s10_rst_n = 1'b1;
    for (i = 0; i < 10; i = i + 1) begin
      @(negedge pclk); s10_wr_en = 1'b1; s10_din = 16'h1000 + i[15:0];
      @(posedge pclk); #1;
    end
    @(negedge pclk); s10_wr_en = 1'b0;
    ap10_txn("T3_PW_02", 1'b1, 8'h04, 32'h99, r0, 1'b1); // illegal RO write
    ap10_txn("T3_PW_02", 1'b0, 8'h04, 32'h0,  r0, 1'b0); `E2E_CHECK_EQ("T3_PW_02", r0, 32'd10, "s10 occ==10")
    for (i = 0; i < 6; i = i + 1) begin
      @(negedge pclk); s10_wr_en = 1'b1; s10_rd_en = 1'b1; s10_din = 16'h2000 + i[15:0];
      @(posedge pclk); #1;
    end
    @(negedge pclk); s10_wr_en = 1'b0; s10_rd_en = 1'b0;
    ap10_txn("T3_PW_02", 1'b0, 8'h04, 32'h0, r0, 1'b0); `E2E_CHECK_EQ("T3_PW_02", r0, 32'd9, "s10 occ==9 after full simRW")
    `E2E_PASS("T3_PW_02")

    // T3_PW_03: async_fifo + apb (100M <-> 37.037M, PCLK=50M)
    reset_subsys_a(10.0, 5.0, 13.5);
    fork
      begin
        for (i = 0; i < 60; i = i + 1) begin
          @(negedge wr_clk); man_af_wr_en = 1'b1; man_af_din = i[7:0];
          @(posedge wr_clk);
        end
        @(negedge wr_clk); man_af_wr_en = 1'b0;
      end
      begin
        for (j = 0; j < 40; j = j + 1) begin
          @(negedge rd_clk); man_af_rd_en = (j >= 10) && !af_empty;
          @(posedge rd_clk);
        end
        @(negedge rd_clk); man_af_rd_en = 1'b0;
      end
      begin
        for (sent = 0; sent < 12; sent = sent + 1) begin
          repeat (7) @(posedge pclk);
          apb_read("T3_PW_03", 8'h08, r0, 1'b0, 1'b1);
          apb_read("T3_PW_03", 8'h0C, r1, 1'b0, 1'b1);
          apb_read("T3_PW_03", 8'h10, r2, 1'b0, 1'b1);
          apb_read("T3_PW_03", 8'h08, r_stat2, 1'b0, 1'b0);
          if (r0 == r_stat2) begin
            `E2E_CHECK("T3_PW_03", r0[0] === (r1 == 32'd16), "0x08[0] full == (0x0C==16)")
            `E2E_CHECK("T3_PW_03", r0[1] === (r2 == 32'd0),  "0x08[1] empty == (0x10==0)")
          end
        end
      end
    join
    `E2E_PASS("T3_PW_03")

    // T3_PW_04: async_fifo + apb reverse clock ratio (37.037M <-> 100M, PCLK=50M)
    reset_subsys_a(10.0, 13.5, 5.0);
    fork
      begin
        for (i = 0; i < 32; i = i + 1) begin
          @(negedge wr_clk); man_af_wr_en = 1'b1; man_af_din = i[7:0];
          @(posedge wr_clk);
        end
        @(negedge wr_clk); man_af_wr_en = 1'b0;
      end
      begin
        for (j = 0; j < 100; j = j + 1) begin
          @(negedge rd_clk); man_af_rd_en = !af_empty;
          @(posedge rd_clk);
        end
        @(negedge rd_clk); man_af_rd_en = 1'b0;
      end
    join
    repeat (12) @(posedge pclk);
    apb_read("T3_PW_04", 8'h08, r0, 1'b0, 1'b0);
    apb_read("T3_PW_04", 8'h0C, r1, 1'b0, 1'b0);
    apb_read("T3_PW_04", 8'h10, r2, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T3_PW_04", r0[1], 1'b1, "reverse drained empty")
    `E2E_CHECK_EQ("T3_PW_04", r1, 32'd0, "reverse wr_occ==0")
    `E2E_CHECK_EQ("T3_PW_04", r2, 32'd0, "reverse rd_occ==0")
    `E2E_PASS("T3_PW_04")

    // T3_PW_05: Co-clocked PCLK = wr_clk = 100M, rd_clk = 37.037M
    reset_subsys_a(5.0, 5.0, 13.5);
    for (i = 0; i < 10; i = i + 1) begin
      @(negedge wr_clk); man_af_wr_en = 1'b1; man_af_din = i[7:0];
      @(posedge wr_clk);
    end
    @(negedge wr_clk); man_af_wr_en = 1'b0;
    repeat (12) @(posedge pclk);
    apb_read("T3_PW_05", 8'h0C, r1, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_05", r1, 32'd10, "co-clocked wr_occ==10")
    apb_read("T3_PW_05", 8'h10, r2, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_05", r2, 32'd10, "co-clocked rd_occ==10")
    `E2E_PASS("T3_PW_05")

    // T3_PW_06: Slow PCLK = 20 MHz (hp=25.0) vs 100M / 37.037M
    reset_subsys_a(25.0, 5.0, 13.5);
    for (i = 0; i < 12; i = i + 1) begin
      @(negedge wr_clk); man_af_wr_en = 1'b1; man_af_din = i[7:0];
      @(posedge wr_clk);
    end
    @(negedge wr_clk); man_af_wr_en = 1'b0;
    repeat (6) @(posedge pclk);
    apb_read("T3_PW_06", 8'h0C, r1, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_06", r1, 32'd12, "slow PCLK wr_occ==12")
    apb_read("T3_PW_06", 8'h10, r2, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_06", r2, 32'd12, "slow PCLK rd_occ==12")
    `E2E_PASS("T3_PW_06")

    // T3_PW_07: pattern_generator + async_fifo + data_checker (100M->37M, mode=0, 512 words)
    reset_subsys_a(10.0, 5.0, 13.5);
    use_demo_chain = 1'b1; pg_dc_direct = 1'b1; dir_mode = 1'b0; dir_en = 1'b1;
    for (i = 0; i < 700 && (dc_rd_count < 32'd512); i = i + 1) begin
      @(posedge rd_clk);
    end
    `E2E_CHECK_EQ("T3_PW_07", dc_err_count, 32'd0, "512 inc err==0")
    `E2E_CHECK("T3_PW_07", dc_rd_count >= 32'd512, "512 inc rd_count>=512")
    `E2E_CHECK_EQ("T3_PW_07", dc_pass, 1'b1, "512 inc pass==1")
    `E2E_PASS("T3_PW_07")

    // T3_PW_08: pattern_generator + async_fifo + data_checker (100M->37M, mode=1 LFSR, 512 words)
    reset_subsys_a(10.0, 5.0, 13.5);
    use_demo_chain = 1'b1; pg_dc_direct = 1'b1; dir_mode = 1'b1; dir_en = 1'b1;
    for (i = 0; i < 700 && (dc_rd_count < 32'd512); i = i + 1) begin
      @(posedge rd_clk);
    end
    `E2E_CHECK_EQ("T3_PW_08", dc_err_count, 32'd0, "512 LFSR err==0")
    `E2E_CHECK("T3_PW_08", dc_rd_count >= 32'd512, "512 LFSR rd_count>=512")
    `E2E_CHECK_EQ("T3_PW_08", dc_pass, 1'b1, "512 LFSR pass==1")
    `E2E_PASS("T3_PW_08")

    // T3_PW_09: Reverse ratio (37.037M -> 100M, mode=1 LFSR, >= 300 words)
    reset_subsys_a(10.0, 13.5, 5.0);
    use_demo_chain = 1'b1; pg_dc_direct = 1'b1; dir_mode = 1'b1; dir_en = 1'b1;
    for (i = 0; i < 1200 && (dc_rd_count < 32'd300); i = i + 1) begin
      @(posedge rd_clk);
    end
    `E2E_CHECK_EQ("T3_PW_09", dc_err_count, 32'd0, "reverse LFSR err==0")
    `E2E_CHECK("T3_PW_09", dc_rd_count >= 32'd300, "reverse LFSR rd_count>=300")
    `E2E_CHECK_EQ("T3_PW_09", dc_pass, 1'b1, "reverse LFSR pass==1")
    `E2E_PASS("T3_PW_09")

    // T3_PW_10: Parameterized 16x32 LFSR chain
    wr_clk_hp = 5.0; rd_clk_hp = 13.5;
    c16_rst_n = 1'b0; c16_en = 1'b0;
    repeat (4) @(posedge wr_clk); repeat (4) @(posedge rd_clk);
    @(negedge wr_clk); c16_rst_n = 1'b1; c16_en = 1'b1;
    for (i = 0; i < 500 && (c16_pass !== 1'b1); i = i + 1) begin
      @(posedge rd_clk);
    end
    `E2E_CHECK_EQ("T3_PW_10", c16_ecnt, 32'd0, "16x32 LFSR err==0")
    `E2E_CHECK_EQ("T3_PW_10", c16_pass, 1'b1, "16x32 LFSR pass==1")
    c16_en = 1'b0;
    `E2E_PASS("T3_PW_10")

    // T3_PW_11: Enable random ON/OFF across 50 transitions (stall-safety)
    reset_subsys_a(10.0, 5.0, 13.5);
    use_demo_chain = 1'b1; pg_dc_direct = 1'b1; dir_mode = 1'b0;
    for (j = 0; j < 50; j = j + 1) begin
      @(negedge rd_clk); dir_en = 1'b1;
      repeat ($urandom_range(15, 5)) @(posedge rd_clk);
      @(negedge rd_clk); dir_en = 1'b0;
      repeat ($urandom_range(8, 2)) @(posedge rd_clk);
    end
    @(negedge rd_clk); dir_en = 1'b1;
    repeat (30) @(posedge rd_clk);
    `E2E_CHECK_EQ("T3_PW_11", dc_err_count, 32'd0, "50 pause/resume transitions err==0")
    `E2E_PASS("T3_PW_11")

    // T3_PW_12: apb.ctrl_reg -> 2-FF sync -> PG/DC -> ERROR_COUNT/DEMO_STATUS (Counter)
    reset_subsys_a(10.0, 5.0, 13.5);
    use_demo_chain = 1'b1; pg_dc_direct = 1'b0;
    apb_write("T3_PW_12", 8'h14, 32'h0000_0001, 1'b0);
    repeat (12) @(posedge pclk);
    apb_read("T3_PW_12", 8'h20, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T3_PW_12", r0[0], 1'b1, "0x20[0] test_running==1")
    r0 = 32'h0;
    for (i = 0; i < 600 && (r0[1] !== 1'b1); i = i + 1) begin
      repeat (5) @(posedge pclk);
      apb_read("T3_PW_12", 8'h20, r0, 1'b0, 1'b0);
    end
    apb_read("T3_PW_12", 8'h18, r1, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T3_PW_12", r0[1], 1'b1, "APB test_pass==1")
    `E2E_CHECK_EQ("T3_PW_12", r1, 32'd0, "APB err_count==0")
    `E2E_PASS("T3_PW_12")

    // T3_PW_13: apb.ctrl_reg LFSR + soft_reset pulse + second pass
    reset_subsys_a(10.0, 5.0, 13.5);
    use_demo_chain = 1'b1; pg_dc_direct = 1'b0;
    apb_write("T3_PW_13", 8'h14, 32'h0000_0005, 1'b0); // enable + LFSR
    r0 = 32'h0;
    for (i = 0; i < 600 && (r0[1] !== 1'b1); i = i + 1) begin
      repeat (5) @(posedge pclk);
      apb_read("T3_PW_13", 8'h20, r0, 1'b0, 1'b0);
    end
    `E2E_CHECK_EQ("T3_PW_13", r0[1], 1'b1, "LFSR 1st pass==1")
    apb_write("T3_PW_13", 8'h14, 32'h0000_0007, 1'b0); // assert soft_reset
    repeat (12) @(posedge pclk);
    apb_read("T3_PW_13", 8'h20, r0, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T3_PW_13", r0[1], 1'b0, "soft_reset cleared pass")
    apb_write("T3_PW_13", 8'h14, 32'h0000_0005, 1'b0); // release soft_reset
    r0 = 32'h0;
    for (i = 0; i < 600 && (r0[1] !== 1'b1); i = i + 1) begin
      repeat (5) @(posedge pclk);
      apb_read("T3_PW_13", 8'h20, r0, 1'b0, 1'b0);
    end
    apb_read("T3_PW_13", 8'h18, r1, 1'b0, 1'b0);
    `E2E_CHECK_EQ("T3_PW_13", r0[1], 1'b1, "LFSR 2nd pass==1")
    `E2E_CHECK_EQ("T3_PW_13", r1, 32'd0, "LFSR 2nd err==0")
    `E2E_PASS("T3_PW_13")

    // T3_PW_14: sync_fifo vs async_fifo output parity at equal 100M clocks
    reset_subsys_a(5.0, 5.0, 5.0);
    sf_q.delete(); af_q.delete();
    for (i = 0; i < 128; i = i + 1) begin
      bval = $urandom() & 8'hFF;
      fork
        begin
          @(negedge pclk); sf_wr_en = 1'b1; sf_din = bval;
          @(posedge pclk); #1;
          @(negedge pclk); sf_wr_en = 1'b0;
        end
        begin
          @(negedge wr_clk); man_af_wr_en = 1'b1; man_af_din = bval;
          @(posedge wr_clk); #1;
          @(negedge wr_clk); man_af_wr_en = 1'b0;
        end
      join
      if (((i % 8) == 7) || sf_full) begin
        while (!sf_empty) begin
          @(negedge pclk); sf_rd_en = 1'b1;
          @(posedge pclk); #1; sf_q.push_back(sf_dout);
          @(negedge pclk); sf_rd_en = 1'b0;
        end
        repeat (5) @(posedge rd_clk);
        while (!af_empty) begin
          @(negedge rd_clk); man_af_rd_en = 1'b1;
          @(posedge rd_clk); #1; af_q.push_back(af_dout);
          @(negedge rd_clk); man_af_rd_en = 1'b0;
        end
        repeat (5) @(posedge wr_clk);
      end
    end
    `E2E_CHECK_EQ("T3_PW_14", sf_q.size(), 128, "sync collected 128")
    `E2E_CHECK_EQ("T3_PW_14", af_q.size(), 128, "async collected 128")
    for (i = 0; i < 128; i = i + 1) begin
      `E2E_CHECK_EQ("T3_PW_14", af_q[i], sf_q[i], "sync vs async parity")
    end
    `E2E_PASS("T3_PW_14")

    // T3_PW_15: synchronizer 2-FF latency vs async_fifo wr_occ/rd_occ skew
    reset_subsys_a(10.0, 5.0, 13.5);
    @(negedge wr_clk); sy_din = 5'h1A;
    repeat (2) @(posedge rd_clk); #1;
    `E2E_CHECK_EQ("T3_PW_15", sy_dout, 5'h1A, "2-FF sync settled")
    wc = 0; rc = 0;
    for (i = 0; i < 100; i = i + 1) begin
      @(negedge wr_clk);
      man_af_wr_en = !af_full;
      man_af_din   = i[7:0];
      @(negedge rd_clk);
      man_af_rd_en = !af_empty;
      skew = int'(af_wr_occ) - int'(af_rd_occ);
      `E2E_CHECK("T3_PW_15", skew >= 0 && skew <= 16, "wr_occ - rd_occ bounded")
    end
    @(negedge wr_clk); man_af_wr_en = 1'b0;
    @(negedge rd_clk); man_af_rd_en = 1'b0;
    `E2E_PASS("T3_PW_15")

    // T3_PW_16: Concurrent dual-FIFO + APB polling (zero cross-channel interference)
    reset_subsys_a(10.0, 5.0, 13.5);
    fork
      begin
        for (i = 0; i < 80; i = i + 1) begin
          @(negedge pclk);
          sf_wr_en = !sf_full && ($urandom_range(99, 0) < 60);
          sf_rd_en = !sf_empty && ($urandom_range(99, 0) < 55);
          sf_din   = i[7:0];
          @(posedge pclk);
        end
        @(negedge pclk); sf_wr_en = 1'b0; sf_rd_en = 1'b0;
      end
      begin
        for (j = 0; j < 80; j = j + 1) begin
          @(negedge wr_clk); man_af_wr_en = !af_full && ($urandom_range(99, 0) < 60); man_af_din = j[7:0];
          @(posedge wr_clk);
        end
        @(negedge wr_clk); man_af_wr_en = 1'b0;
      end
      begin
        for (sent = 0; sent < 40; sent = sent + 1) begin
          @(negedge rd_clk); man_af_rd_en = !af_empty;
          @(posedge rd_clk);
        end
        @(negedge rd_clk); man_af_rd_en = 1'b0;
      end
      begin
        for (wc = 0; wc < 10; wc = wc + 1) begin
          repeat (4) @(posedge pclk);
          apb_read("T3_PW_16", 8'h00, r0, 1'b0, 1'b0);
          apb_read("T3_PW_16", 8'h04, r1, 1'b0, 1'b0);
          apb_read("T3_PW_16", 8'h08, r2, 1'b0, 1'b0);
          apb_read("T3_PW_16", 8'h0C, r3, 1'b0, 1'b0);
          `E2E_CHECK("T3_PW_16", r1 <= 32'd16 && r3 <= 32'd16, "dual FIFO counts valid")
        end
      end
    join
    `E2E_PASS("T3_PW_16")

    // T3_PW_17: data_checker 5 injected bit-errors -> APB 0x18==5 & 0x20[2]==1
    reset_subsys_a(10.0, 5.0, 13.5);
    use_ext_dc_only = 1'b1;
    @(negedge rd_clk); ext_dc_en = 1'b1; ext_dc_mode = 1'b0; ext_dc_empty = 1'b0;
    sent = 0;
    while (sent < 10) begin
      @(posedge rd_clk);
      if (dc_rd_en && !ext_dc_empty) begin
        @(negedge rd_clk);
        ext_dc_dout = (sent < 5) ? (sent[7:0] ^ 8'h01) : sent[7:0];
        sent = sent + 1;
        if (sent == 10) begin ext_dc_en = 1'b0; ext_dc_empty = 1'b1; end
      end
    end
    @(posedge rd_clk); #1;
    repeat (12) @(posedge pclk);
    apb_read("T3_PW_17", 8'h18, r0, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_17", r0, 32'd5, "0x18 ERROR_COUNT==5")
    apb_read("T3_PW_17", 8'h20, r1, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_17", r1[2], 1'b1, "0x20[2] test_fail==1")
    `E2E_PASS("T3_PW_17")

    // T3_PW_18: CDC co-reset mid-run while ERROR_COUNT==5 & ASYNC_WR_COUNT==12 -> Cycle 1 readback
    for (i = 0; i < 12; i = i + 1) begin
      @(negedge wr_clk); man_af_wr_en = 1'b1; man_af_din = i[7:0];
      @(posedge wr_clk);
    end
    @(negedge wr_clk); man_af_wr_en = 1'b0;
    repeat (10) @(posedge pclk);
    // Co-assert all 3 resets together
    presetn = 1'b0; wr_rst_n = 1'b0; rd_rst_n = 1'b0;
    use_ext_dc_only = 1'b0;
    repeat (4) @(posedge pclk);
    repeat (4) @(posedge wr_clk);
    repeat (4) @(posedge rd_clk);
    @(negedge pclk);
    presetn  = 1'b1;
    wr_rst_n = 1'b1;
    rd_rst_n = 1'b1;
    // Immediate read on Cycle 1 post-reset
    apb_read("T3_PW_18", 8'h08, r0, 1'b0, 1'b1); `E2E_CHECK_EQ("T3_PW_18", r0, 32'h0000_000A, "Cycle-1 0x08==0xA")
    apb_read("T3_PW_18", 8'h0C, r1, 1'b0, 1'b1); `E2E_CHECK_EQ("T3_PW_18", r1, 32'd0, "Cycle-1 0x0C==0")
    apb_read("T3_PW_18", 8'h10, r2, 1'b0, 1'b1); `E2E_CHECK_EQ("T3_PW_18", r2, 32'd0, "Cycle-1 0x10==0")
    apb_read("T3_PW_18", 8'h18, r3, 1'b0, 1'b1); `E2E_CHECK_EQ("T3_PW_18", r3, 32'd0, "Cycle-1 0x18==0")
    apb_read("T3_PW_18", 8'h20, r_stat2, 1'b0, 1'b0); `E2E_CHECK_EQ("T3_PW_18", r_stat2, 32'd0, "Cycle-1 0x20==0")
    `E2E_PASS("T3_PW_18")

    `E2E_SUMMARY("Tier 3 Pairwise E2E", 18)
    $finish;
  end
endmodule
