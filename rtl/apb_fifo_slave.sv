// ============================================================================
// Module      : apb_fifo_slave
// Description : AMBA APB4-compatible status & control slave for Topic 7 FIFO
//               IP. Provides PCLK-domain read access to Sync FIFO status/count,
//               safe 4-phase toggle-handshake CDC read access to Async FIFO
//               wr_clk/rd_clk status, occupancy counters, and data_checker
//               status/error count, plus RW CONTROL register and static
//               FIFO_INFO readback. Zero wait states (PREADY = 1'b1) with
//               SETUP-registered PRDATA/PSLVERR and strict error reporting.
// Author      : M4 APB4 Slave Team
// Spec        : INTERFACE_SPEC.md (§§1, 2.2, 3.4, 4.6), docs/REGISTER_MAP.md
// ============================================================================

`timescale 1ns/1ps

module apb_fifo_slave #(
    parameter int ADDR_WIDTH       = 8,
    parameter int DATA_WIDTH       = 32,
    parameter int FIFO_DATA_WIDTH  = 8,
    parameter int FIFO_DEPTH       = 16,
    parameter bit [15:0] IP_ID_VER = 16'h0701
) (
    // APB4 Bus Interface (PCLK Domain)
    input  logic                        PCLK,
    input  logic                        PRESETn,
    input  logic                        PSEL,
    input  logic                        PENABLE,
    output logic                        PREADY,
    input  logic [ADDR_WIDTH-1:0]       PADDR,
    input  logic                        PWRITE,
    input  logic [DATA_WIDTH-1:0]       PWDATA,
    output logic [DATA_WIDTH-1:0]       PRDATA,
    output logic                        PSLVERR,

    // Synchronous FIFO Status Interface (PCLK Domain)
    input  logic                        sync_full,
    input  logic                        sync_empty,
    input  logic                        sync_almost_full,
    input  logic                        sync_almost_empty,
    input  logic [$clog2(FIFO_DEPTH):0] sync_occupancy,

    // Asynchronous FIFO Write-Domain Interface (wr_clk Domain)
    input  logic                        wr_clk,
    input  logic                        wr_rst_n,
    input  logic                        async_full,
    input  logic                        async_almost_full,
    input  logic [$clog2(FIFO_DEPTH):0] async_wr_occupancy,

    // Asynchronous FIFO Read-Domain & Checker Interface (rd_clk Domain)
    input  logic                        rd_clk,
    input  logic                        rd_rst_n,
    input  logic                        async_empty,
    input  logic                        async_almost_empty,
    input  logic [$clog2(FIFO_DEPTH):0] async_rd_occupancy,

    // Demo Control & Checker Status Interface
    output logic [31:0]                 ctrl_reg,
    input  logic [31:0]                 error_count,
    input  logic                        test_running,
    input  logic                        test_pass,
    input  logic                        test_fail
);

    // Internal derived parameters (kept out of #(...) for Quartus compatibility)
    localparam int FIFO_ADDR_WIDTH = $clog2(FIFO_DEPTH);
    localparam logic [7:0]  DEPTH_U8   = FIFO_DEPTH[7:0];
    localparam logic [7:0]  DWIDTH_U8  = FIFO_DATA_WIDTH[7:0];
    localparam logic [31:0] IP_VERSION = {IP_ID_VER, DEPTH_U8, DWIDTH_U8};

    // Register offset constants sized to ADDR_WIDTH
    localparam logic [ADDR_WIDTH-1:0] ADDR_SYNC_STATUS    = ADDR_WIDTH'(8'h00);
    localparam logic [ADDR_WIDTH-1:0] ADDR_SYNC_COUNT     = ADDR_WIDTH'(8'h04);
    localparam logic [ADDR_WIDTH-1:0] ADDR_ASYNC_STATUS   = ADDR_WIDTH'(8'h08);
    localparam logic [ADDR_WIDTH-1:0] ADDR_ASYNC_WR_COUNT = ADDR_WIDTH'(8'h0C);
    localparam logic [ADDR_WIDTH-1:0] ADDR_ASYNC_RD_COUNT = ADDR_WIDTH'(8'h10);
    localparam logic [ADDR_WIDTH-1:0] ADDR_CONTROL        = ADDR_WIDTH'(8'h14);
    localparam logic [ADDR_WIDTH-1:0] ADDR_ERROR_COUNT    = ADDR_WIDTH'(8'h18);
    localparam logic [ADDR_WIDTH-1:0] ADDR_FIFO_INFO      = ADDR_WIDTH'(8'h1C);
    localparam logic [ADDR_WIDTH-1:0] ADDR_DEMO_STATUS    = ADDR_WIDTH'(8'h20);

    // -------------------------------------------------------------------------
    // CDC 4-Phase Toggle-Handshake Signals (wr_clk <-> PCLK and rd_clk <-> PCLK)
    // -------------------------------------------------------------------------
    // Write-domain bridge
    logic                        wr_req_tgl_pclk;
    logic                        wr_req_synced_src;
    logic                        wr_ack_tgl_src;
    logic                        wr_ack_synced_pclk;
    logic                        wr_snap_full;
    logic                        wr_snap_af;
    logic [FIFO_ADDR_WIDTH:0]    wr_snap_occ;
    logic                        wr_sh_full;
    logic                        wr_sh_af;
    logic [FIFO_ADDR_WIDTH:0]    wr_sh_occ;

    // Read-domain bridge
    logic                        rd_req_tgl_pclk;
    logic                        rd_req_synced_src;
    logic                        rd_ack_tgl_src;
    logic                        rd_ack_synced_pclk;
    logic                        rd_snap_empty;
    logic                        rd_snap_ae;
    logic [FIFO_ADDR_WIDTH:0]    rd_snap_occ;
    logic [31:0]                 rd_snap_err_cnt;
    logic                        rd_snap_run;
    logic                        rd_snap_pass;
    logic                        rd_snap_fail;
    logic                        rd_sh_empty;
    logic                        rd_sh_ae;
    logic [FIFO_ADDR_WIDTH:0]    rd_sh_occ;
    logic [31:0]                 rd_sh_err_cnt;
    logic                        rd_sh_run;
    logic                        rd_sh_pass;
    logic                        rd_sh_fail;

    // -------------------------------------------------------------------------
    // APB4 Control & Decode Signals
    // -------------------------------------------------------------------------
    logic [2:0]                  ctrl_bits_q;
    logic                        paddr_aligned;
    logic [2:0]                  pwdata_ctrl;
    logic                        addr_valid;
    logic                        is_ro_addr;
    logic                        access_err;
    logic [DATA_WIDTH-1:0]       rdata_next;

    // Continuous assigns outside always_comb (0 iverilog -Wall warnings)
    assign PREADY        = 1'b1;
    assign paddr_aligned = (PADDR[1:0] == 2'b00);
    assign pwdata_ctrl   = PWDATA[2:0];
    assign ctrl_reg      = {29'b0, ctrl_bits_q};

    // -------------------------------------------------------------------------
    // 1-Bit Toggle Synchronizers (rtl/synchronizer.sv)
    // -------------------------------------------------------------------------
    synchronizer #(
        .WIDTH  (1),
        .STAGES (2)
    ) u_sync_wr_req (
        .clk   (wr_clk),
        .rst_n (wr_rst_n),
        .din   (wr_req_tgl_pclk),
        .dout  (wr_req_synced_src)
    );

    synchronizer #(
        .WIDTH  (1),
        .STAGES (2)
    ) u_sync_wr_ack (
        .clk   (PCLK),
        .rst_n (PRESETn),
        .din   (wr_ack_tgl_src),
        .dout  (wr_ack_synced_pclk)
    );

    synchronizer #(
        .WIDTH  (1),
        .STAGES (2)
    ) u_sync_rd_req (
        .clk   (rd_clk),
        .rst_n (rd_rst_n),
        .din   (rd_req_tgl_pclk),
        .dout  (rd_req_synced_src)
    );

    synchronizer #(
        .WIDTH  (1),
        .STAGES (2)
    ) u_sync_rd_ack (
        .clk   (PCLK),
        .rst_n (PRESETn),
        .din   (rd_ack_tgl_src),
        .dout  (rd_ack_synced_pclk)
    );

    // -------------------------------------------------------------------------
    // Source-Domain Atomic Snapshot Capture (wr_clk)
    // -------------------------------------------------------------------------
    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_ack_tgl_src <= 1'b0;
            wr_snap_full   <= 1'b0;
            wr_snap_af     <= 1'b0;
            wr_snap_occ    <= '0;
        end else if (wr_req_synced_src != wr_ack_tgl_src) begin
            wr_snap_full   <= async_full;
            wr_snap_af     <= async_almost_full;
            wr_snap_occ    <= async_wr_occupancy;
            wr_ack_tgl_src <= wr_req_synced_src;
        end
    end

    // -------------------------------------------------------------------------
    // Source-Domain Atomic Snapshot Capture (rd_clk)
    // -------------------------------------------------------------------------
    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_ack_tgl_src  <= 1'b0;
            rd_snap_empty   <= 1'b1;
            rd_snap_ae      <= 1'b1;
            rd_snap_occ     <= '0;
            rd_snap_err_cnt <= 32'h0;
            rd_snap_run     <= 1'b0;
            rd_snap_pass    <= 1'b0;
            rd_snap_fail    <= 1'b0;
        end else if (rd_req_synced_src != rd_ack_tgl_src) begin
            rd_snap_empty   <= async_empty;
            rd_snap_ae      <= async_almost_empty;
            rd_snap_occ     <= async_rd_occupancy;
            rd_snap_err_cnt <= error_count;
            rd_snap_run     <= test_running;
            rd_snap_pass    <= test_pass;
            rd_snap_fail    <= test_fail;
            rd_ack_tgl_src  <= rd_req_synced_src;
        end
    end

    // -------------------------------------------------------------------------
    // Destination-Domain Shadow Latch & Request Toggle (PCLK)
    // req_tgl_pclk resets to 1'b1 while ack_synced_pclk resets to 1'b0 so PCLK
    // waits for the first source handshake before latching, preventing Cycle-1
    // clobber of ASYNC_STATUS = 0x0000_000A if wr_clk/rd_clk is stopped/reset.
    // -------------------------------------------------------------------------
    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            wr_req_tgl_pclk <= 1'b1;
            wr_sh_full      <= 1'b0;
            wr_sh_af        <= 1'b0;
            wr_sh_occ       <= '0;

            rd_req_tgl_pclk <= 1'b1;
            rd_sh_empty     <= 1'b1;
            rd_sh_ae        <= 1'b1;
            rd_sh_occ       <= '0;
            rd_sh_err_cnt   <= 32'h0;
            rd_sh_run       <= 1'b0;
            rd_sh_pass      <= 1'b0;
            rd_sh_fail      <= 1'b0;
        end else begin
            if (wr_req_tgl_pclk == wr_ack_synced_pclk) begin
                wr_sh_full      <= wr_snap_full;
                wr_sh_af        <= wr_snap_af;
                wr_sh_occ       <= wr_snap_occ;
                wr_req_tgl_pclk <= ~wr_req_tgl_pclk;
            end

            if (rd_req_tgl_pclk == rd_ack_synced_pclk) begin
                rd_sh_empty     <= rd_snap_empty;
                rd_sh_ae        <= rd_snap_ae;
                rd_sh_occ       <= rd_snap_occ;
                rd_sh_err_cnt   <= rd_snap_err_cnt;
                rd_sh_run       <= rd_snap_run;
                rd_sh_pass      <= rd_snap_pass;
                rd_sh_fail      <= rd_snap_fail;
                rd_req_tgl_pclk <= ~rd_req_tgl_pclk;
            end
        end
    end

    // -------------------------------------------------------------------------
    // APB4 Combinational Address Decode & Read Data Mux
    // -------------------------------------------------------------------------
    always_comb begin
        addr_valid = 1'b1;
        is_ro_addr = 1'b1;
        rdata_next = '0;

        case (PADDR)
            ADDR_SYNC_STATUS: begin
                rdata_next[3:0] = {sync_almost_empty, sync_almost_full, sync_empty, sync_full};
            end
            ADDR_SYNC_COUNT: begin
                rdata_next[FIFO_ADDR_WIDTH:0] = sync_occupancy;
            end
            ADDR_ASYNC_STATUS: begin
                rdata_next[3:0] = {rd_sh_ae, wr_sh_af, rd_sh_empty, wr_sh_full};
            end
            ADDR_ASYNC_WR_COUNT: begin
                rdata_next[FIFO_ADDR_WIDTH:0] = wr_sh_occ;
            end
            ADDR_ASYNC_RD_COUNT: begin
                rdata_next[FIFO_ADDR_WIDTH:0] = rd_sh_occ;
            end
            ADDR_CONTROL: begin
                is_ro_addr      = 1'b0;
                rdata_next[2:0] = ctrl_bits_q;
            end
            ADDR_ERROR_COUNT: begin
                rdata_next = rd_sh_err_cnt;
            end
            ADDR_FIFO_INFO: begin
                rdata_next = IP_VERSION;
            end
            ADDR_DEMO_STATUS: begin
                rdata_next[2:0] = {rd_sh_fail, rd_sh_pass, rd_sh_run};
            end
            default: begin
                addr_valid = 1'b0;
            end
        endcase

        access_err = (!paddr_aligned) || (!addr_valid) || (PWRITE && is_ro_addr);

        if (access_err || PWRITE) begin
            rdata_next = '0;
        end
    end

    // -------------------------------------------------------------------------
    // APB4 Registered Outputs (Latched on SETUP, Cleared Otherwise) & CONTROL
    // -------------------------------------------------------------------------
    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            PRDATA      <= '0;
            PSLVERR     <= 1'b0;
            ctrl_bits_q <= 3'b000;
        end else begin
            if (PSEL && !PENABLE) begin
                PRDATA  <= rdata_next;
                PSLVERR <= access_err;
            end else begin
                PRDATA  <= '0;
                PSLVERR <= 1'b0;
            end

            if (PSEL && PENABLE && PWRITE && !access_err) begin
                ctrl_bits_q <= pwdata_ctrl;
            end
        end
    end

endmodule
