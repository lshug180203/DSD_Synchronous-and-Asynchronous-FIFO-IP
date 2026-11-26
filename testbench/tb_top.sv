// =============================================================================
// Testbench: tb_top
// Description:
//   Self-checking SystemVerilog integration testbench for DE2-115 top_module
//   (rtl/top_module.sv), integrating altpll_fifo, 3 reset synchronizers,
//   pattern_generator, async_fifo, data_checker, CDC display bridges, LEDs,
//   and 7-segment displays under Icarus Verilog (-g2012 -Wall).
//
// Test Plan Coverage:
//   TOP01 - PLL lock (< 200 CLOCK_50 cycles), reset release & idle defaults
//   TOP02 - Counter mode (SW[1]=0) >= 1,050 words with 0 scoreboard errors
//   TOP03 - KEY[1] soft-clear & LFSR mode (SW[1]=1) >= 1,050 words
//           (>= 2,100 total checked words across both modes)
//   TOP04 - Board controls: SW[2] read-stall, KEY[3] HEX freeze + SW[3] drain,
//           SW[2]&SW[3] hold, SW[0] pause/resume, KEY[0] reset override
// =============================================================================
`timescale 1ns/1ps

module tb_top;

    localparam int WORDS_PER_MODE = 1050; // >= 2,100 total words across Counter + LFSR

    // -------------------------------------------------------------------------
    // DE2-115 Board Signals
    // -------------------------------------------------------------------------
    logic        CLOCK_50;
    logic [3:0]  KEY;
    logic [17:0] SW;
    logic [17:0] LEDR;
    logic [8:0]  LEDG;
    logic [6:0]  HEX0;
    logic [6:0]  HEX1;
    logic [6:0]  HEX2;
    logic [6:0]  HEX3;
    logic [6:0]  HEX4;
    logic [6:0]  HEX5;
    logic [6:0]  HEX6;
    logic [6:0]  HEX7;

    // -------------------------------------------------------------------------
    // DUT Instantiation
    // -------------------------------------------------------------------------
    top_module dut (
        .CLOCK_50 (CLOCK_50),
        .KEY      (KEY),
        .SW       (SW),
        .LEDR     (LEDR),
        .LEDG     (LEDG),
        .HEX0     (HEX0),
        .HEX1     (HEX1),
        .HEX2     (HEX2),
        .HEX3     (HEX3),
        .HEX4     (HEX4),
        .HEX5     (HEX5),
        .HEX6     (HEX6),
        .HEX7     (HEX7)
    );

    // -------------------------------------------------------------------------
    // 50.000 MHz Reference Clock (20.0 ns period)
    // -------------------------------------------------------------------------
    initial begin
        CLOCK_50 = 1'b0;
        forever #10.0 CLOCK_50 = ~CLOCK_50;
    end

    // -------------------------------------------------------------------------
    // Active-Low 7-Segment Inverse Decoder Helper
    // -------------------------------------------------------------------------
    function automatic logic [4:0] hex7seg_to_nibble(input logic [6:0] seg);
        case (seg)
            7'h40:   hex7seg_to_nibble = 5'h00;
            7'h79:   hex7seg_to_nibble = 5'h01;
            7'h24:   hex7seg_to_nibble = 5'h02;
            7'h30:   hex7seg_to_nibble = 5'h03;
            7'h19:   hex7seg_to_nibble = 5'h04;
            7'h12:   hex7seg_to_nibble = 5'h05;
            7'h02:   hex7seg_to_nibble = 5'h06;
            7'h78:   hex7seg_to_nibble = 5'h07;
            7'h00:   hex7seg_to_nibble = 5'h08;
            7'h10:   hex7seg_to_nibble = 5'h09;
            7'h08:   hex7seg_to_nibble = 5'h0A;
            7'h03:   hex7seg_to_nibble = 5'h0B;
            7'h46:   hex7seg_to_nibble = 5'h0C;
            7'h21:   hex7seg_to_nibble = 5'h0D;
            7'h06:   hex7seg_to_nibble = 5'h0E;
            7'h0E:   hex7seg_to_nibble = 5'h0F;
            default: hex7seg_to_nibble = 5'h1F;
        endcase
    endfunction

    // -------------------------------------------------------------------------
    // Logging, Scoreboard, Assertion & Coverage State
    // -------------------------------------------------------------------------
    int              log_fd        = 0;
    int              base_seed     = 32'h2026_0501;
    int              err_cnt       = 0;
    bit              sb_enable     = 1'b0;
    bit              sys_mon_en    = 1'b0;

    logic [7:0]      expected_q[$];
    logic            rd_valid_d1   = 1'b0;
    longint unsigned sb_wr_total   = 0;
    longint unsigned sb_rd_total   = 0;
    longint unsigned sb_wr_phase   = 0;
    longint unsigned sb_rd_phase   = 0;
    longint unsigned sb_discarded  = 0;

    logic            prev_wr_hb    = 1'b0;
    logic            prev_rd_hb    = 1'b0;
    int              wr_hb_toggles = 0;
    int              rd_hb_toggles = 0;
    logic [15:0]     hex6_seen     = 16'h0000;

    // Coverage Bins
    int cov_pll_lock         = 0;
    int cov_counter_pass     = 0;
    int cov_lfsr_pass        = 0;
    int cov_fifo_full_sw2    = 0;
    int cov_fifo_empty_sw3   = 0;
    int cov_sw2_sw3_hold     = 0;
    int cov_sw0_pause_resume = 0;
    int cov_key3_hex_freeze  = 0;
    int cov_key1_soft_clear  = 0;
    int cov_key0_override    = 0;
    int cov_heartbeats       = 0;
    int cov_hex6_all_digits  = 0;

    task automatic write_both(input string msg);
        $display("%s", msg);
        if (log_fd != 0) begin
            $fdisplay(log_fd, "%s", msg);
        end
    endtask

    task automatic fail_msg(input string msg);
        err_cnt++;
        write_both($sformatf("ERROR [%0t]: %s", $time, msg));
    endtask

    task automatic check_eq_bit(input string tag, input logic act, input logic exp, input string desc);
        if (act !== exp) begin
            fail_msg($sformatf("[%s] %s: actual=%b expected=%b", tag, desc, act, exp));
        end
    endtask

    task automatic check_eq_vec(input string tag, input logic [31:0] act, input logic [31:0] exp, input string desc);
        if (act !== exp) begin
            fail_msg($sformatf("[%s] %s: actual=0x%0h expected=0x%0h", tag, desc, act, exp));
        end
    endtask

    task automatic check_eq_hex7(input string tag, input logic [6:0] act, input logic [6:0] exp, input string desc);
        if (act !== exp) begin
            fail_msg($sformatf("[%s] %s: actual=7'h%02h expected=7'h%02h", tag, desc, act, exp));
        end
    endtask

    // -------------------------------------------------------------------------
    // Independent SV Queue Scoreboard (dut.wr_clk -> dut.rd_clk)
    // -------------------------------------------------------------------------
    always @(posedge dut.wr_clk) begin
        if (sb_enable && dut.wr_demo_rst_n) begin
            if (dut.u_af.wr_en && !dut.u_af.full) begin
                expected_q.push_back(dut.u_af.din);
                sb_wr_total <= sb_wr_total + 1;
                sb_wr_phase <= sb_wr_phase + 1;
            end

            // Write-domain procedural assertions
            if (dut.af_wr_occ > 5'd16) begin
                fail_msg($sformatf("wr_occ out of bounds: %0d", dut.af_wr_occ));
            end
            if (dut.af_full !== (dut.af_wr_occ == 5'd16)) begin
                fail_msg($sformatf("af_full mismatch: full=%b wr_occ=%0d", dut.af_full, dut.af_wr_occ));
            end
            if (dut.af_almost_full !== (dut.af_wr_occ >= 5'd14)) begin
                fail_msg($sformatf("af_almost_full mismatch: af=%b wr_occ=%0d", dut.af_almost_full, dut.af_wr_occ));
            end
            if (dut.af_full && dut.pg_wr_en) begin
                fail_msg("pattern_generator asserted wr_en while async_fifo full");
            end
        end
    end

    always @(posedge dut.rd_clk) begin
        if (!sb_enable || !dut.rd_demo_rst_n) begin
            rd_valid_d1 <= 1'b0;
        end else begin
            if (rd_valid_d1) begin
                if (expected_q.size() == 0) begin
                    fail_msg($sformatf("Scoreboard underflow: dout=0x%02h with empty queue", dut.af_dout));
                end else begin
                    logic [7:0] exp_w;
                    exp_w = expected_q.pop_front();
                    sb_rd_total <= sb_rd_total + 1;
                    sb_rd_phase <= sb_rd_phase + 1;
                    if (dut.af_dout !== exp_w) begin
                        fail_msg($sformatf("Scoreboard data mismatch: got=0x%02h exp=0x%02h", dut.af_dout, exp_w));
                    end
                end
            end

            rd_valid_d1 <= (dut.u_af.rd_en && !dut.u_af.empty);

            // Read-domain procedural assertions
            if (dut.af_rd_occ > 5'd16) begin
                fail_msg($sformatf("rd_occ out of bounds: %0d", dut.af_rd_occ));
            end
            if (dut.af_empty !== (dut.af_rd_occ == 5'd0)) begin
                fail_msg($sformatf("af_empty mismatch: empty=%b rd_occ=%0d", dut.af_empty, dut.af_rd_occ));
            end
            if (dut.af_almost_empty !== (dut.af_rd_occ <= 5'd2)) begin
                fail_msg($sformatf("af_almost_empty mismatch: ae=%b rd_occ=%0d", dut.af_almost_empty, dut.af_rd_occ));
            end
            if (dut.dc_rd_en && dut.af_empty) begin
                fail_msg("data_checker asserted rd_en while async_fifo empty");
            end
        end
    end

    // -------------------------------------------------------------------------
    // CLOCK_50 Board Monitor & Procedural Clocked Assertions
    // -------------------------------------------------------------------------
    always @(posedge CLOCK_50) begin
        if (sys_mon_en) begin
            if (^LEDR === 1'bx || ^LEDG === 1'bx) begin
                fail_msg($sformatf("Unknown X/Z on LEDR/LEDG: LEDR=%b LEDG=%b", LEDR, LEDG));
            end
            if (LEDG[8:5] !== 4'b0000) begin
                fail_msg($sformatf("LEDG[8:5] non-zero: %b", LEDG[8:5]));
            end
            if (LEDG[1] !== LEDR[6]) begin
                fail_msg($sformatf("LEDG[1] (%b) != LEDR[6] (%b)", LEDG[1], LEDR[6]));
            end
            if (LEDG[2] !== LEDR[4]) begin
                fail_msg($sformatf("LEDG[2] (%b) != LEDR[4] (%b)", LEDG[2], LEDR[4]));
            end
            if (LEDR[12:8] > 5'd16 || LEDR[17:13] > 5'd16) begin
                fail_msg($sformatf("Displayed occupancy out of bounds: wr=%0d rd=%0d", LEDR[12:8], LEDR[17:13]));
            end
            if (LEDR[0] !== (LEDR[12:8] == 5'd16)) begin
                fail_msg($sformatf("Displayed full/wr_occ incoherent: full=%b wr_occ=%0d", LEDR[0], LEDR[12:8]));
            end
            if (LEDR[1] !== (LEDR[17:13] == 5'd0)) begin
                fail_msg($sformatf("Displayed empty/rd_occ incoherent: empty=%b rd_occ=%0d", LEDR[1], LEDR[17:13]));
            end

            // Verify all 8 7-segment displays produce valid hex codes
            if (hex7seg_to_nibble(HEX0) == 5'h1F || hex7seg_to_nibble(HEX1) == 5'h1F ||
                hex7seg_to_nibble(HEX2) == 5'h1F || hex7seg_to_nibble(HEX3) == 5'h1F ||
                hex7seg_to_nibble(HEX4) == 5'h1F || hex7seg_to_nibble(HEX5) == 5'h1F ||
                hex7seg_to_nibble(HEX6) == 5'h1F || hex7seg_to_nibble(HEX7) == 5'h1F) begin
                fail_msg("Invalid 7-segment output detected on HEX0..HEX7");
            end

            // Track heartbeat toggles & HEX6 digits seen
            if (LEDG[3] !== prev_wr_hb) begin
                wr_hb_toggles++;
                prev_wr_hb = LEDG[3];
            end
            if (LEDG[4] !== prev_rd_hb) begin
                rd_hb_toggles++;
                prev_rd_hb = LEDG[4];
            end
            begin
                logic [4:0] hn6;
                hn6 = hex7seg_to_nibble(HEX6);
                if (hn6 != 5'h1F) begin
                    hex6_seen[hn6[3:0]] = 1'b1;
                end
            end
        end
    end

    // Optional SVA block for simulators with SVA support
`ifdef SVA
    property p_ledg_reserved_zero;
        @(posedge CLOCK_50) sys_mon_en |-> (LEDG[8:5] == 4'b0000);
    endproperty
    assert property (p_ledg_reserved_zero);
`endif

    // -------------------------------------------------------------------------
    // Helper Tasks
    // -------------------------------------------------------------------------
    task automatic clear_scoreboard();
        #1;
        sb_discarded += longint'(expected_q.size());
        expected_q.delete();
        sb_wr_phase = 0;
        sb_rd_phase = 0;
        rd_valid_d1 = 1'b0;
    endtask

    task automatic flush_and_soft_clear(input logic [17:0] next_sw);
        // Pause scoreboard capture while KEY[1]=0 resets the demo chain
        @(negedge CLOCK_50);
        sb_enable = 1'b0;
        SW        = next_sw;
        KEY       = 4'b1101; // KEY[1]=0 soft-clear
        repeat (8) @(posedge CLOCK_50);
        clear_scoreboard();
        repeat (4) @(posedge CLOCK_50);
        check_eq_bit("SOFT_CLR", LEDR[6], 1'b0, "test_pass cleared on KEY[1]=0");
        @(negedge CLOCK_50);
        sb_enable = 1'b1;
        KEY       = 4'b1111;
        repeat (6) @(posedge CLOCK_50);
    endtask

    // -------------------------------------------------------------------------
    // Main Test Sequencer
    // -------------------------------------------------------------------------
    initial begin
        int lock_cycles;
        int cyc;
        int dummy_rng;
        int cov_hit;
        string bin_names [0:11];
        int    bin_vals  [0:11];
        logic [6:0] fh0, fh1, fh2, fh3, fh4, fh5, fh6, fh7;
        logic [4:0] held_wr_occ;

        if ($value$plusargs("SEED=%d", base_seed)) begin
            // Plusarg override applied
        end
        dummy_rng = $urandom(base_seed);
        if (dummy_rng == 0) begin
            // Seed initialized
        end

        log_fd = $fopen("testbench/logs/tb_top.log", "w");
        if (log_fd == 0) begin
            $fatal(1, "Unable to open testbench/logs/tb_top.log");
        end

        $dumpfile("testbench/waves/tb_top.vcd");
        $dumpvars(0, tb_top);

        write_both("====================================================================");
        write_both($sformatf("  Topic 7 DE2-115 Top-Level Integration TB (tb_top) SEED=%0d", base_seed));
        write_both("====================================================================");

        // Initialize inputs in global reset
        KEY        = 4'b1110; // KEY[0]=0 active-low reset
        SW         = 18'h00000;
        sb_enable  = 1'b0;
        sys_mon_en = 1'b0;

        repeat (2) @(posedge CLOCK_50);
        sys_mon_en = 1'b1;
        prev_wr_hb = LEDG[3];
        prev_rd_hb = LEDG[4];

        // ---------------------------------------------------------------------
        // TOP01: PLL Lock, Reset Release & Idle Defaults
        // ---------------------------------------------------------------------
        write_both("[TOP01] Checking reset defaults & PLL lock acquisition (< 200 cycles)...");
        repeat (10) @(posedge CLOCK_50);
        check_eq_bit("TOP01", LEDG[0], 1'b0, "pll_locked==0 during KEY[0]=0");
        check_eq_bit("TOP01", LEDR[1], 1'b1, "empty==1 during reset");
        check_eq_bit("TOP01", LEDR[3], 1'b1, "almost_empty==1 during reset");
        check_eq_bit("TOP01", LEDR[6], 1'b0, "test_pass==0 during reset");
        check_eq_bit("TOP01", LEDR[7], 1'b0, "test_fail==0 during reset");
        check_eq_hex7("TOP01", HEX0, 7'h40, "HEX0==0 during reset");
        check_eq_hex7("TOP01", HEX7, 7'h40, "HEX7==0 during reset");

        @(negedge CLOCK_50);
        KEY       = 4'b1111;
        sb_enable = 1'b1;

        lock_cycles = 0;
        while ((LEDG[0] !== 1'b1) && (lock_cycles < 200)) begin
            @(posedge CLOCK_50);
            lock_cycles++;
        end
        if (LEDG[0] !== 1'b1) begin
            fail_msg($sformatf("[TOP01] PLL failed to lock within 200 CLOCK_50 cycles"));
        end else begin
            cov_pll_lock++;
        end
        repeat (12) @(posedge CLOCK_50);
        check_eq_bit("TOP01", LEDG[0], 1'b1, "pll_locked==1 after release");
        check_eq_bit("TOP01", LEDR[0], 1'b0, "full==0 idle");
        check_eq_bit("TOP01", LEDR[1], 1'b1, "empty==1 idle");
        check_eq_bit("TOP01", LEDR[3], 1'b1, "almost_empty==1 idle");
        check_eq_bit("TOP01", LEDR[4], 1'b0, "test_running==0 idle");
        check_eq_bit("TOP01", LEDR[5], 1'b0, "error_detected==0 idle");
        check_eq_bit("TOP01", LEDR[6], 1'b0, "test_pass==0 idle");
        check_eq_bit("TOP01", LEDR[7], 1'b0, "test_fail==0 idle");
        write_both($sformatf("[TOP01] PASS (PLL locked in %0d CLOCK_50 cycles)", lock_cycles));

        // ---------------------------------------------------------------------
        // TOP02: Counter Mode (SW[0]=1, SW[1]=0) >= 1,050 words
        // ---------------------------------------------------------------------
        write_both($sformatf("[TOP02] Running Counter mode (target >= %0d checked words)...", WORDS_PER_MODE));
        @(negedge CLOCK_50);
        SW = 18'h00001; // enable=1, mode=0

        cyc = 0;
        while ((sb_rd_phase < WORDS_PER_MODE) && (cyc < 5000)) begin
            @(posedge CLOCK_50);
            cyc++;
        end
        repeat (12) @(posedge CLOCK_50);

        if (sb_rd_phase < WORDS_PER_MODE) begin
            fail_msg($sformatf("[TOP02] Timed out: sb_rd_phase=%0d < %0d", sb_rd_phase, WORDS_PER_MODE));
        end
        check_eq_bit("TOP02", LEDR[6], 1'b1, "Counter LEDR[6] test_pass");
        check_eq_bit("TOP02", LEDG[1], 1'b1, "Counter LEDG[1] test_pass");
        check_eq_bit("TOP02", LEDR[4], 1'b1, "Counter LEDR[4] test_running");
        check_eq_bit("TOP02", LEDR[5], 1'b0, "Counter error_detected==0");
        check_eq_bit("TOP02", LEDR[7], 1'b0, "Counter test_fail==0");
        check_eq_hex7("TOP02", HEX1, 7'h40, "Counter HEX1==0");
        check_eq_hex7("TOP02", HEX0, 7'h40, "Counter HEX0==0");
        check_eq_vec("TOP02", dut.dc_err_count, 32'd0, "data_checker error_count==0");
        if (LEDR[6] === 1'b1 && dut.dc_err_count == 32'd0) cov_counter_pass++;
        if (wr_hb_toggles > 0 && rd_hb_toggles > 0) cov_heartbeats++;
        if (hex6_seen == 16'hFFFF) cov_hex6_all_digits++;
        write_both($sformatf("[TOP02] PASS (checked=%0d words, dc_rd_count=%0d, wr_hb=%0d, rd_hb=%0d)",
                             sb_rd_phase, dut.dc_rd_count, wr_hb_toggles, rd_hb_toggles));

        // ---------------------------------------------------------------------
        // TOP03: KEY[1] Soft-Clear & LFSR Mode (SW[0]=1, SW[1]=1) >= 1,050 words
        // ---------------------------------------------------------------------
        write_both($sformatf("[TOP03] KEY[1]=0 soft-clear -> LFSR mode (target >= %0d checked words)...", WORDS_PER_MODE));
        flush_and_soft_clear(18'h00003); // enable=1, mode=1 (LFSR)
        cov_key1_soft_clear++;

        cyc = 0;
        while ((sb_rd_phase < WORDS_PER_MODE) && (cyc < 5000)) begin
            @(posedge CLOCK_50);
            cyc++;
        end
        repeat (12) @(posedge CLOCK_50);

        if (sb_rd_phase < WORDS_PER_MODE) begin
            fail_msg($sformatf("[TOP03] Timed out: sb_rd_phase=%0d < %0d", sb_rd_phase, WORDS_PER_MODE));
        end
        check_eq_bit("TOP03", LEDR[6], 1'b1, "LFSR LEDR[6] test_pass");
        check_eq_bit("TOP03", LEDG[1], 1'b1, "LFSR LEDG[1] test_pass");
        check_eq_bit("TOP03", LEDR[5], 1'b0, "LFSR error_detected==0");
        check_eq_bit("TOP03", LEDR[7], 1'b0, "LFSR test_fail==0");
        check_eq_hex7("TOP03", HEX1, 7'h40, "LFSR HEX1==0");
        check_eq_hex7("TOP03", HEX0, 7'h40, "LFSR HEX0==0");
        check_eq_vec("TOP03", dut.dc_err_count, 32'd0, "LFSR data_checker error_count==0");
        if (LEDR[6] === 1'b1 && dut.dc_err_count == 32'd0) cov_lfsr_pass++;
        write_both($sformatf("[TOP03] PASS (checked=%0d LFSR words, total_checked=%0d)",
                             sb_rd_phase, sb_rd_total));

        // ---------------------------------------------------------------------
        // TOP04: Board Controls (SW[2], KEY[3], SW[3], SW[2]&SW[3], SW[0], KEY[0])
        // ---------------------------------------------------------------------
        write_both("[TOP04] Exercising SW[2] stall, KEY[3] HEX freeze, SW[3] drain, SW[2]&SW[3] hold, SW[0] pause, KEY[0] override...");

        // TOP04a: SW[2]=1 read-stall -> fill to 16
        @(negedge CLOCK_50);
        SW = 18'h00007; // SW[0]=1, SW[1]=1, SW[2]=1
        repeat (45) @(posedge CLOCK_50);
        check_eq_bit("TOP04a", LEDR[0], 1'b1, "SW[2]=1 full==1");
        check_eq_bit("TOP04a", LEDR[2], 1'b1, "SW[2]=1 almost_full==1");
        check_eq_vec("TOP04a", {27'd0, LEDR[12:8]}, 32'd16, "SW[2]=1 wr_occ==16");
        check_eq_vec("TOP04a", {27'd0, hex7seg_to_nibble(HEX3)}, 32'h1, "SW[2]=1 HEX3=='1'");
        check_eq_vec("TOP04a", {27'd0, hex7seg_to_nibble(HEX2)}, 32'h0, "SW[2]=1 HEX2=='0'");
        if (LEDR[0] === 1'b1 && LEDR[12:8] === 5'd16) cov_fifo_full_sw2++;

        // TOP04b: KEY[3]=0 freeze HEX while SW[3]=1 drains FIFO live on LEDR
        @(negedge CLOCK_50);
        KEY = 4'b0111; // KEY[3]=0 freeze
        repeat (4) @(posedge CLOCK_50);
        fh0 = HEX0; fh1 = HEX1; fh2 = HEX2; fh3 = HEX3;
        fh4 = HEX4; fh5 = HEX5; fh6 = HEX6; fh7 = HEX7;

        @(negedge CLOCK_50);
        SW = 18'h0000B; // SW[0]=1, SW[1]=1, SW[2]=0, SW[3]=1 (write-throttle drain)
        for (cyc = 0; cyc < 45; cyc++) begin
            @(posedge CLOCK_50);
            if ({HEX7,HEX6,HEX5,HEX4,HEX3,HEX2,HEX1,HEX0} !== {fh7,fh6,fh5,fh4,fh3,fh2,fh1,fh0}) begin
                fail_msg("[TOP04b] HEX changed while KEY[3]=0 frozen");
            end
        end
        check_eq_bit("TOP04b", LEDR[1], 1'b1, "LEDR[1] empty updated live while HEX frozen");
        check_eq_bit("TOP04b", LEDR[3], 1'b1, "LEDR[3] almost_empty updated live while HEX frozen");
        check_eq_vec("TOP04b", {27'd0, LEDR[17:13]}, 32'd0, "LEDR[17:13] rd_occ==0 while HEX frozen");
        if (LEDR[1] === 1'b1 && LEDR[17:13] === 5'd0) cov_fifo_empty_sw3++;

        @(negedge CLOCK_50);
        KEY = 4'b1111; // Release KEY[3]
        repeat (8) @(posedge CLOCK_50);
        check_eq_vec("TOP04b", {27'd0, hex7seg_to_nibble(HEX3)}, 32'h0, "HEX3 snapped to 0 after unfreeze");
        check_eq_vec("TOP04b", {27'd0, hex7seg_to_nibble(HEX2)}, 32'h0, "HEX2 snapped to 0 after unfreeze");
        cov_key3_hex_freeze++;

        // TOP04c: Simultaneous SW[2]=1 & SW[3]=1 holds occupancy constant
        @(negedge CLOCK_50);
        SW = 18'h00007; // Fill partially
        repeat (10) @(posedge CLOCK_50);
        @(negedge CLOCK_50);
        SW = 18'h0000F; // SW[0]=1, SW[1]=1, SW[2]=1, SW[3]=1
        repeat (10) @(posedge CLOCK_50);
        held_wr_occ = LEDR[12:8];
        repeat (40) begin
            @(posedge CLOCK_50);
            check_eq_vec("TOP04c", {27'd0, LEDR[12:8]}, {27'd0, held_wr_occ}, "wr_occ constant under SW[2]&SW[3]");
        end
        cov_sw2_sw3_hold++;

        // TOP04d: SW[0]=0 pause -> test_running==0, then resume -> test_running==1
        @(negedge CLOCK_50);
        SW = 18'h00002; // SW[0]=0, SW[1]=1
        repeat (45) @(posedge CLOCK_50);
        check_eq_bit("TOP04d", LEDR[4], 1'b0, "SW[0]=0 test_running==0");
        @(negedge CLOCK_50);
        SW = 18'h00003; // SW[0]=1, SW[1]=1
        repeat (20) @(posedge CLOCK_50);
        check_eq_bit("TOP04d", LEDR[4], 1'b1, "SW[0]=1 test_running==1");
        cov_sw0_pause_resume++;

        // Drain gracefully before checking final scoreboard queue emptiness
        @(negedge CLOCK_50);
        SW = 18'h0000B; // write-throttle drain
        repeat (45) @(posedge CLOCK_50);
        @(negedge CLOCK_50);
        SW = 18'h00000;
        repeat (10) @(posedge CLOCK_50);
        check_eq_vec("TOP04d", expected_q.size(), 32'd0, "Scoreboard queue drained completely before KEY[0] override");

        // TOP04e: KEY[0]=0 global reset dominance over SW and KEY[3:1]
        @(negedge CLOCK_50);
        sb_enable = 1'b0;
        KEY       = 4'b0000;
        SW        = 18'h00003;
        repeat (20) @(posedge CLOCK_50);
        clear_scoreboard();
        check_eq_bit("TOP04e", LEDG[0], 1'b0, "KEY[0]=0 pll_locked==0");
        check_eq_bit("TOP04e", LEDR[1], 1'b1, "KEY[0]=0 empty==1");
        check_eq_bit("TOP04e", LEDR[3], 1'b1, "KEY[0]=0 almost_empty==1");
        check_eq_bit("TOP04e", LEDR[6], 1'b0, "KEY[0]=0 test_pass==0");
        check_eq_bit("TOP04e", LEDR[7], 1'b0, "KEY[0]=0 test_fail==0");
        check_eq_hex7("TOP04e", HEX0, 7'h40, "KEY[0]=0 overrides KEY[3] on HEX0");
        check_eq_hex7("TOP04e", HEX7, 7'h40, "KEY[0]=0 overrides KEY[3] on HEX7");
        cov_key0_override++;

        @(negedge CLOCK_50);
        KEY = 4'b1111;
        SW  = 18'h00000;
        repeat (30) @(posedge CLOCK_50);
        check_eq_bit("TOP04e", LEDG[0], 1'b1, "PLL relocked after KEY[0]=1");
        write_both("[TOP04] PASS");

        // ---------------------------------------------------------------------
        // Coverage Summary & Final Verdict
        // ---------------------------------------------------------------------
        bin_names[0]  = "pll_lock_achieved";     bin_vals[0]  = cov_pll_lock;
        bin_names[1]  = "counter_mode_pass";     bin_vals[1]  = cov_counter_pass;
        bin_names[2]  = "lfsr_mode_pass";        bin_vals[2]  = cov_lfsr_pass;
        bin_names[3]  = "fifo_full_via_sw2";     bin_vals[3]  = cov_fifo_full_sw2;
        bin_names[4]  = "fifo_empty_via_sw3";    bin_vals[4]  = cov_fifo_empty_sw3;
        bin_names[5]  = "sw2_sw3_hold";          bin_vals[5]  = cov_sw2_sw3_hold;
        bin_names[6]  = "sw0_pause_resume";      bin_vals[6]  = cov_sw0_pause_resume;
        bin_names[7]  = "key3_hex_freeze";       bin_vals[7]  = cov_key3_hex_freeze;
        bin_names[8]  = "key1_soft_clear";       bin_vals[8]  = cov_key1_soft_clear;
        bin_names[9]  = "key0_override";         bin_vals[9]  = cov_key0_override;
        bin_names[10] = "wr_rd_heartbeats";      bin_vals[10] = cov_heartbeats;
        bin_names[11] = "hex6_all_16_digits";    bin_vals[11] = cov_hex6_all_digits;

        cov_hit = 0;
        write_both("====================================================================");
        write_both("  Functional Coverage Summary (tb_top)");
        write_both("====================================================================");
        for (int b = 0; b < 12; b++) begin
            if (bin_vals[b] > 0) cov_hit++;
            write_both($sformatf("  [%02d] %-24s : %0d", b, bin_names[b], bin_vals[b]));
        end
        write_both($sformatf("  Coverage Bins Hit            : %0d / 12 (%.1f%%)",
                             cov_hit, (100.0 * cov_hit) / 12.0));
        write_both($sformatf("  Total Scoreboard Words       : wr=%0d rd=%0d (discarded_on_rst=%0d, q_rem=%0d)",
                             sb_wr_total, sb_rd_total, sb_discarded, expected_q.size()));
        write_both($sformatf("  Total Errors                 : %0d", err_cnt));
        write_both("====================================================================");

        if (err_cnt == 0 && cov_hit == 12 && sb_rd_total >= 2000 && expected_q.size() == 0) begin
            write_both("TEST PASSED");
            $fclose(log_fd);
            $finish(0);
        end else begin
            write_both("TEST FAILED");
            $fclose(log_fd);
            $fatal(1, "tb_top FAILED: err_cnt=%0d cov_hit=%0d/12 sb_rd_total=%0d",
                   err_cnt, cov_hit, sb_rd_total);
        end
    end

    // Global watchdog timeout (10 ms simulation time)
    initial begin
        #10_000_000;
        write_both($sformatf("TEST FAILED (WATCHDOG TIMEOUT at %0t)", $time));
        if (log_fd != 0) $fclose(log_fd);
        $fatal(1, "tb_top WATCHDOG TIMEOUT");
    end

endmodule
