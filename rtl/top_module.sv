// =============================================================================
// Module: top_module
// Description:
//   Terasic DE2-115 FPGA Top-Level for Topic 7 Asynchronous FIFO IP Demo.
//   Integrates:
//     - Cyclone IV E ALTPLL (fpga/ip/altpll_fifo.v): 50 MHz -> 100.0 MHz
//       (wr_clk) and 37.037 MHz (rd_clk) + pll_locked
//     - 3 independent 2-FF reset synchronizers gated by KEY[0] & pll_locked
//     - KEY[1] soft-clear pulse synchronized to wr_clk / rd_clk
//     - SW[3:0] control synchronizers into wr_clk / rd_clk
//     - pattern_generator (wr_clk) -> async_fifo (16x8) -> data_checker (rd_clk)
//     - Two autonomous 4-phase toggle-handshake CDC snapshot bridges
//       (wr_clk -> CLOCK_50 and rd_clk -> CLOCK_50) with Cycle-1 clobber
//       prevention for tear-free LEDR, LEDG, and HEX0..HEX7 display updates
//     - KEY[3] active-low HEX freeze (LEDR/LEDG continue live updates)
// =============================================================================
`timescale 1ns/1ps

module top_module (
    input  logic        CLOCK_50,
    input  logic [3:0]  KEY,
    input  logic [17:0] SW,
    output logic [17:0] LEDR,
    output logic [8:0]  LEDG,
    output logic [6:0]  HEX0,
    output logic [6:0]  HEX1,
    output logic [6:0]  HEX2,
    output logic [6:0]  HEX3,
    output logic [6:0]  HEX4,
    output logic [6:0]  HEX5,
    output logic [6:0]  HEX6,
    output logic [6:0]  HEX7
);

    localparam int HB_BIT = 4;

    // -------------------------------------------------------------------------
    // Active-Low 7-Segment Hex Decoder (0 = lit, 1 = off)
    // -------------------------------------------------------------------------
    function automatic logic [6:0] seg7_encode(input logic [3:0] nib);
        case (nib)
            4'h0:    seg7_encode = 7'h40;
            4'h1:    seg7_encode = 7'h79;
            4'h2:    seg7_encode = 7'h24;
            4'h3:    seg7_encode = 7'h30;
            4'h4:    seg7_encode = 7'h19;
            4'h5:    seg7_encode = 7'h12;
            4'h6:    seg7_encode = 7'h02;
            4'h7:    seg7_encode = 7'h78;
            4'h8:    seg7_encode = 7'h00;
            4'h9:    seg7_encode = 7'h10;
            4'hA:    seg7_encode = 7'h08;
            4'hB:    seg7_encode = 7'h03;
            4'hC:    seg7_encode = 7'h46;
            4'hD:    seg7_encode = 7'h21;
            4'hE:    seg7_encode = 7'h06;
            4'hF:    seg7_encode = 7'h0E;
            default: seg7_encode = 7'h7F;
        endcase
    endfunction

    // -------------------------------------------------------------------------
    // PLL Clocks & PLL-Lock-Gated Domain-Aligned Reset Synchronizers
    // -------------------------------------------------------------------------
    logic pll_areset;
    logic wr_clk;
    logic rd_clk;
    logic pll_locked;
    logic raw_rst_n;
    logic sys_rst_n;
    logic wr_rst_n;
    logic rd_rst_n;

    assign pll_areset = ~KEY[0];
    assign raw_rst_n  = KEY[0] & pll_locked;

    altpll_fifo u_pll (
        .areset (pll_areset),
        .inclk0 (CLOCK_50),
        .c0     (wr_clk),
        .c1     (rd_clk),
        .locked (pll_locked)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_rst_sys (
        .clk   (CLOCK_50),
        .rst_n (raw_rst_n),
        .din   (1'b1),
        .dout  (sys_rst_n)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_rst_wr (
        .clk   (wr_clk),
        .rst_n (raw_rst_n),
        .din   (1'b1),
        .dout  (wr_rst_n)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_rst_rd (
        .clk   (rd_clk),
        .rst_n (raw_rst_n),
        .din   (1'b1),
        .dout  (rd_rst_n)
    );

    // -------------------------------------------------------------------------
    // Board Control Synchronizers & Glitch-Free Demo Soft-Clear
    // -------------------------------------------------------------------------
    logic [2:0] sw_wr_sync; // {SW[3]=wr_throttle, SW[1]=mode, SW[0]=enable}
    logic [2:0] sw_rd_sync; // {SW[2]=rd_stall,    SW[1]=mode, SW[0]=enable}
    logic       soft_clr_wr_req;
    logic       soft_clr_rd_req;
    logic       soft_clr_wr;
    logic       soft_clr_rd;
    logic       hex_freeze_req;
    logic       hex_freeze_sync;
    logic       wr_demo_rst_n;
    logic       rd_demo_rst_n;

    assign soft_clr_wr_req = ~KEY[1];
    assign soft_clr_rd_req = ~KEY[1];
    assign hex_freeze_req  = ~KEY[3];

    synchronizer #(.WIDTH(3), .STAGES(2)) u_sw_wr_sync (
        .clk   (wr_clk),
        .rst_n (wr_rst_n),
        .din   ({SW[3], SW[1], SW[0]}),
        .dout  (sw_wr_sync)
    );

    synchronizer #(.WIDTH(3), .STAGES(2)) u_sw_rd_sync (
        .clk   (rd_clk),
        .rst_n (rd_rst_n),
        .din   ({SW[2], SW[1], SW[0]}),
        .dout  (sw_rd_sync)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_soft_clr_wr (
        .clk   (wr_clk),
        .rst_n (wr_rst_n),
        .din   (soft_clr_wr_req),
        .dout  (soft_clr_wr)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_soft_clr_rd (
        .clk   (rd_clk),
        .rst_n (rd_rst_n),
        .din   (soft_clr_rd_req),
        .dout  (soft_clr_rd)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_freeze_sync (
        .clk   (CLOCK_50),
        .rst_n (sys_rst_n),
        .din   (hex_freeze_req),
        .dout  (hex_freeze_sync)
    );

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_demo_rst_n <= 1'b0;
        end else begin
            wr_demo_rst_n <= ~soft_clr_wr;
        end
    end

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_demo_rst_n <= 1'b0;
        end else begin
            rd_demo_rst_n <= ~soft_clr_rd;
        end
    end

    // -------------------------------------------------------------------------
    // Demo Core Chain: pattern_generator -> async_fifo -> data_checker
    // -------------------------------------------------------------------------
    logic        pg_enable;
    logic        pg_mode;
    logic        pg_wr_en;
    logic [7:0]  pg_din;
    logic [31:0] pg_wr_count;
    logic        pg_active;

    logic        af_full;
    logic        af_almost_full;
    logic [4:0]  af_wr_occ;
    logic [7:0]  af_dout;
    logic        af_empty;
    logic        af_almost_empty;
    logic [4:0]  af_rd_occ;

    logic        dc_enable;
    logic        dc_mode;
    logic        dc_rd_en;
    logic [31:0] dc_rd_count;
    logic [31:0] dc_err_count;
    logic        dc_running;
    logic        dc_pass;
    logic        dc_fail;
    logic        dc_err_det;

    assign pg_enable  = sw_wr_sync[0] & ~sw_wr_sync[2]; // SW[0] & ~SW[3]
    assign pg_mode    = sw_wr_sync[1];                  // SW[1]
    assign dc_enable  = sw_rd_sync[0] & ~sw_rd_sync[2]; // SW[0] & ~SW[2]
    assign dc_mode    = sw_rd_sync[1];                  // SW[1]
    assign dc_err_det = (dc_err_count != 32'd0) || dc_fail;

    pattern_generator #(
        .DATA_WIDTH (8)
    ) u_pg (
        .wr_clk   (wr_clk),
        .wr_rst_n (wr_demo_rst_n),
        .enable   (pg_enable),
        .mode     (pg_mode),
        .full     (af_full),
        .wr_en    (pg_wr_en),
        .din      (pg_din),
        .wr_count (pg_wr_count),
        .active   (pg_active)
    );

    async_fifo #(
        .DATA_WIDTH             (8),
        .FIFO_DEPTH             (16),
        .ALMOST_FULL_THRESHOLD  (14),
        .ALMOST_EMPTY_THRESHOLD (2)
    ) u_af (
        .wr_clk       (wr_clk),
        .wr_rst_n     (wr_demo_rst_n),
        .wr_en        (pg_wr_en),
        .din          (pg_din),
        .full         (af_full),
        .almost_full  (af_almost_full),
        .wr_occupancy (af_wr_occ),
        .rd_clk       (rd_clk),
        .rd_rst_n     (rd_demo_rst_n),
        .rd_en        (dc_rd_en),
        .dout         (af_dout),
        .empty        (af_empty),
        .almost_empty (af_almost_empty),
        .rd_occupancy (af_rd_occ)
    );

    data_checker #(
        .DATA_WIDTH     (8),
        .PASS_MIN_COUNT (256)
    ) u_dc (
        .rd_clk       (rd_clk),
        .rd_rst_n     (rd_demo_rst_n),
        .enable       (dc_enable),
        .mode         (dc_mode),
        .empty        (af_empty),
        .dout         (af_dout),
        .rd_en        (dc_rd_en),
        .rd_count     (dc_rd_count),
        .error_count  (dc_err_count),
        .test_running (dc_running),
        .test_pass    (dc_pass),
        .test_fail    (dc_fail)
    );

    // -------------------------------------------------------------------------
    // Clock Heartbeats (wr_clk / rd_clk -> CLOCK_50)
    // -------------------------------------------------------------------------
    logic [HB_BIT:0] wr_hb_cnt;
    logic [HB_BIT:0] rd_hb_cnt;
    logic            wr_hb_bit;
    logic            rd_hb_bit;
    logic            wr_hb_sync;
    logic            rd_hb_sync;

    assign wr_hb_bit = wr_hb_cnt[HB_BIT];
    assign rd_hb_bit = rd_hb_cnt[HB_BIT];

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_hb_cnt <= '0;
        end else begin
            wr_hb_cnt <= wr_hb_cnt + {{HB_BIT{1'b0}}, 1'b1};
        end
    end

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_hb_cnt <= '0;
        end else begin
            rd_hb_cnt <= rd_hb_cnt + {{HB_BIT{1'b0}}, 1'b1};
        end
    end

    synchronizer #(.WIDTH(1), .STAGES(2)) u_wr_hb_sync (
        .clk   (CLOCK_50),
        .rst_n (sys_rst_n),
        .din   (wr_hb_bit),
        .dout  (wr_hb_sync)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_rd_hb_sync (
        .clk   (CLOCK_50),
        .rst_n (sys_rst_n),
        .din   (rd_hb_bit),
        .dout  (rd_hb_sync)
    );

    // -------------------------------------------------------------------------
    // Gray-Code 2-FF CDC for rd_count[7:0] (rd_clk -> CLOCK_50)
    // Guarantees oversampling (20 ns < 27 ns) without harmonic skipping on HEX7:6
    // -------------------------------------------------------------------------
    function automatic logic [7:0] bin2gray8(input logic [7:0] bin);
        return bin ^ {1'b0, bin[7:1]};
    endfunction

    function automatic logic [7:0] gray2bin8(input logic [7:0] gray);
        logic [7:0] bin;
        bin[7] = gray[7];
        for (int i = 6; i >= 0; i--) begin
            bin[i] = bin[i + 1] ^ gray[i];
        end
        return bin;
    endfunction

    logic [7:0] rd_cnt_gray_q;
    logic [7:0] rd_cnt_gray_sync;
    logic [7:0] disp_rd_cnt;

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_cnt_gray_q <= 8'h00;
        end else if (!rd_demo_rst_n) begin
            rd_cnt_gray_q <= 8'h00;
        end else begin
            rd_cnt_gray_q <= bin2gray8(dc_rd_count[7:0]);
        end
    end

    synchronizer #(.WIDTH(8), .STAGES(2)) u_rd_cnt_sync (
        .clk   (CLOCK_50),
        .rst_n (sys_rst_n),
        .din   (rd_cnt_gray_q),
        .dout  (rd_cnt_gray_sync)
    );

    assign disp_rd_cnt = gray2bin8(rd_cnt_gray_sync);

    // -------------------------------------------------------------------------
    // 4-Phase Toggle-Handshake CDC Display Bridges (wr_clk/rd_clk -> CLOCK_50)
    // Co-reset via raw_rst_n; req resets to 1 vs ack=0 for Cycle-1 safety.
    // -------------------------------------------------------------------------
    // Write-domain snapshot bridge
    logic       wr_req_tgl_sys;
    logic       wr_req_synced_src;
    logic       wr_ack_tgl_src;
    logic       wr_ack_synced_sys;
    logic       wr_snap_full;
    logic       wr_snap_af;
    logic [4:0] wr_snap_occ;
    logic       disp_full;
    logic       disp_af;
    logic [4:0] disp_wr_occ;

    // Read-domain snapshot bridge
    logic       rd_req_tgl_sys;
    logic       rd_req_synced_src;
    logic       rd_ack_tgl_src;
    logic       rd_ack_synced_sys;
    logic       rd_snap_empty;
    logic       rd_snap_ae;
    logic [4:0] rd_snap_occ;
    logic       rd_snap_run;
    logic       rd_snap_pass;
    logic       rd_snap_fail;
    logic       rd_snap_err_det;
    logic [7:0] rd_snap_err_cnt;
    logic       disp_empty;
    logic       disp_ae;
    logic [4:0] disp_rd_occ;
    logic       disp_run;
    logic       disp_pass;
    logic       disp_fail;
    logic       disp_err_det;
    logic [7:0] disp_err_cnt;

    synchronizer #(.WIDTH(1), .STAGES(2)) u_disp_wr_req (
        .clk   (wr_clk),
        .rst_n (wr_rst_n),
        .din   (wr_req_tgl_sys),
        .dout  (wr_req_synced_src)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_disp_wr_ack (
        .clk   (CLOCK_50),
        .rst_n (sys_rst_n),
        .din   (wr_ack_tgl_src),
        .dout  (wr_ack_synced_sys)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_disp_rd_req (
        .clk   (rd_clk),
        .rst_n (rd_rst_n),
        .din   (rd_req_tgl_sys),
        .dout  (rd_req_synced_src)
    );

    synchronizer #(.WIDTH(1), .STAGES(2)) u_disp_rd_ack (
        .clk   (CLOCK_50),
        .rst_n (sys_rst_n),
        .din   (rd_ack_tgl_src),
        .dout  (rd_ack_synced_sys)
    );

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_ack_tgl_src <= 1'b0;
            wr_snap_full   <= 1'b0;
            wr_snap_af     <= 1'b0;
            wr_snap_occ    <= 5'd0;
        end else if (wr_req_synced_src != wr_ack_tgl_src) begin
            wr_snap_full   <= af_full;
            wr_snap_af     <= af_almost_full;
            wr_snap_occ    <= af_wr_occ;
            wr_ack_tgl_src <= wr_req_synced_src;
        end
    end

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_ack_tgl_src  <= 1'b0;
            rd_snap_empty   <= 1'b1;
            rd_snap_ae      <= 1'b1;
            rd_snap_occ     <= 5'd0;
            rd_snap_run     <= 1'b0;
            rd_snap_pass    <= 1'b0;
            rd_snap_fail    <= 1'b0;
            rd_snap_err_det <= 1'b0;
            rd_snap_err_cnt <= 8'h00;
        end else if (rd_req_synced_src != rd_ack_tgl_src) begin
            rd_snap_empty   <= af_empty;
            rd_snap_ae      <= af_almost_empty;
            rd_snap_occ     <= af_rd_occ;
            rd_snap_run     <= dc_running;
            rd_snap_pass    <= dc_pass;
            rd_snap_fail    <= dc_fail;
            rd_snap_err_det <= dc_err_det;
            rd_snap_err_cnt <= dc_err_count[7:0];
            rd_ack_tgl_src  <= rd_req_synced_src;
        end
    end

    always_ff @(posedge CLOCK_50 or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            wr_req_tgl_sys <= 1'b1;
            disp_full      <= 1'b0;
            disp_af        <= 1'b0;
            disp_wr_occ    <= 5'd0;

            rd_req_tgl_sys <= 1'b1;
            disp_empty     <= 1'b1;
            disp_ae        <= 1'b1;
            disp_rd_occ    <= 5'd0;
            disp_run       <= 1'b0;
            disp_pass      <= 1'b0;
            disp_fail      <= 1'b0;
            disp_err_det   <= 1'b0;
            disp_err_cnt   <= 8'h00;
        end else begin
            if (wr_req_tgl_sys == wr_ack_synced_sys) begin
                disp_full      <= wr_snap_full;
                disp_af        <= wr_snap_af;
                disp_wr_occ    <= wr_snap_occ;
                wr_req_tgl_sys <= ~wr_req_tgl_sys;
            end

            if (rd_req_tgl_sys == rd_ack_synced_sys) begin
                disp_empty     <= rd_snap_empty;
                disp_ae        <= rd_snap_ae;
                disp_rd_occ    <= rd_snap_occ;
                disp_run       <= rd_snap_run;
                disp_pass      <= rd_snap_pass;
                disp_fail      <= rd_snap_fail;
                disp_err_det   <= rd_snap_err_det;
                disp_err_cnt   <= rd_snap_err_cnt;
                rd_req_tgl_sys <= ~rd_req_tgl_sys;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Board LEDR / LEDG / HEX0..HEX7 Output Mapping (CLOCK_50 Display Domain)
    // -------------------------------------------------------------------------
    logic [7:0] hex_err_cnt_q;
    logic [4:0] hex_wr_occ_q;
    logic [4:0] hex_rd_occ_q;
    logic [7:0] hex_rd_cnt_q;

    always_ff @(posedge CLOCK_50 or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            hex_err_cnt_q <= 8'h00;
            hex_wr_occ_q  <= 5'd0;
            hex_rd_occ_q  <= 5'd0;
            hex_rd_cnt_q  <= 8'h00;
        end else if (!hex_freeze_sync) begin
            hex_err_cnt_q <= disp_err_cnt;
            hex_wr_occ_q  <= disp_wr_occ;
            hex_rd_occ_q  <= disp_rd_occ;
            hex_rd_cnt_q  <= disp_rd_cnt;
        end
    end

    assign LEDR[0]     = disp_full;
    assign LEDR[1]     = disp_empty;
    assign LEDR[2]     = disp_af;
    assign LEDR[3]     = disp_ae;
    assign LEDR[4]     = disp_run;
    assign LEDR[5]     = disp_err_det;
    assign LEDR[6]     = disp_pass;
    assign LEDR[7]     = disp_fail;
    assign LEDR[12:8]  = disp_wr_occ;
    assign LEDR[17:13] = disp_rd_occ;

    assign LEDG[0]     = pll_locked;
    assign LEDG[1]     = disp_pass;
    assign LEDG[2]     = disp_run;
    assign LEDG[3]     = wr_hb_sync;
    assign LEDG[4]     = rd_hb_sync;
    assign LEDG[8:5]   = 4'b0000;

    assign HEX0 = seg7_encode(hex_err_cnt_q[3:0]);
    assign HEX1 = seg7_encode(hex_err_cnt_q[7:4]);
    assign HEX2 = seg7_encode(hex_wr_occ_q[3:0]);
    assign HEX3 = seg7_encode({3'b000, hex_wr_occ_q[4]});
    assign HEX4 = seg7_encode(hex_rd_occ_q[3:0]);
    assign HEX5 = seg7_encode({3'b000, hex_rd_occ_q[4]});
    assign HEX6 = seg7_encode(hex_rd_cnt_q[3:0]);
    assign HEX7 = seg7_encode(hex_rd_cnt_q[7:4]);

endmodule
