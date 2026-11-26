// =============================================================================
// Module: async_fifo
// Description:
//   Parameterized dual-clock Asynchronous FIFO IP using Gray-coded pointers,
//   bidirectional 2-FF synchronizers (rtl/synchronizer.sv), Cummings full/empty
//   detection, domain-isolated occupancy counters, and 1-cycle registered dout.
//
// Parameters:
//   DATA_WIDTH             - Data word width (>= 1, default 8)
//   FIFO_DEPTH             - Storage depth (must be power of 2 >= 4, default 16)
//   ALMOST_FULL_THRESHOLD  - Write-domain almost_full threshold (1..FIFO_DEPTH)
//   ALMOST_EMPTY_THRESHOLD - Read-domain almost_empty threshold (0..FIFO_DEPTH-1)
//
// Clock Domains:
//   wr_clk / wr_rst_n - Write port, wr_bin, wr_gray, full, almost_full, wr_occupancy
//   rd_clk / rd_rst_n - Read port, rd_bin, rd_gray, empty, almost_empty, rd_occupancy, dout
// =============================================================================
`timescale 1ns/1ps

module async_fifo #(
    parameter int DATA_WIDTH             = 8,
    parameter int FIFO_DEPTH             = 16,
    parameter int ALMOST_FULL_THRESHOLD  = 14,
    parameter int ALMOST_EMPTY_THRESHOLD = 2,
    parameter int ADDR_WIDTH             = $clog2(FIFO_DEPTH)
) (
    // Write Clock Domain
    input  logic                    wr_clk,
    input  logic                    wr_rst_n,
    input  logic                    wr_en,
    input  logic [DATA_WIDTH-1:0]   din,
    output logic                    full,
    output logic                    almost_full,
    output logic [ADDR_WIDTH:0]     wr_occupancy,

    // Read Clock Domain
    input  logic                    rd_clk,
    input  logic                    rd_rst_n,
    input  logic                    rd_en,
    output logic [DATA_WIDTH-1:0]   dout,
    output logic                    empty,
    output logic                    almost_empty,
    output logic [ADDR_WIDTH:0]     rd_occupancy
);

    localparam logic [ADDR_WIDTH:0] AF_THRESH = ALMOST_FULL_THRESHOLD[ADDR_WIDTH:0];
    localparam logic [ADDR_WIDTH:0] AE_THRESH = ALMOST_EMPTY_THRESHOLD[ADDR_WIDTH:0];

    // Dual-port storage array (unreset for Quartus dual-clock altsyncram inference)
    logic [DATA_WIDTH-1:0] mem [0:FIFO_DEPTH-1];

    // Write-domain pointers and combinational next-state signals
    logic [ADDR_WIDTH:0] wr_bin;
    logic [ADDR_WIDTH:0] wr_bin_next;
    logic [ADDR_WIDTH:0] wr_gray;
    logic [ADDR_WIDTH:0] wr_gray_next;
    logic [ADDR_WIDTH:0] rd_gray_sync;
    logic [ADDR_WIDTH:0] rd_bin_synced;
    logic [ADDR_WIDTH:0] wr_occ_next;
    logic                write_accepted;
    logic                full_next;
    logic                almost_full_next;

    // Read-domain pointers and combinational next-state signals
    logic [ADDR_WIDTH:0] rd_bin;
    logic [ADDR_WIDTH:0] rd_bin_next;
    logic [ADDR_WIDTH:0] rd_gray;
    logic [ADDR_WIDTH:0] rd_gray_next;
    logic [ADDR_WIDTH:0] wr_gray_sync;
    logic [ADDR_WIDTH:0] wr_bin_synced;
    logic [ADDR_WIDTH:0] rd_occ_next;
    logic                read_accepted;
    logic                empty_next;
    logic                almost_empty_next;

    // Gray code conversion helpers
    function automatic logic [ADDR_WIDTH:0] bin2gray(input logic [ADDR_WIDTH:0] bin);
        return bin ^ (bin >> 1);
    endfunction

    function automatic logic [ADDR_WIDTH:0] gray2bin(input logic [ADDR_WIDTH:0] gray);
        logic [ADDR_WIDTH:0] bin;
        bin[ADDR_WIDTH] = gray[ADDR_WIDTH];
        for (int i = ADDR_WIDTH - 1; i >= 0; i--) begin
            bin[i] = bin[i + 1] ^ gray[i];
        end
        return bin;
    endfunction

    // -------------------------------------------------------------------------
    // Write-Domain Combinational Next-State Logic
    // (Continuous assigns ensure zero iverilog -Wall constant-select warnings)
    // -------------------------------------------------------------------------
    assign write_accepted   = wr_en && !full;
    assign wr_bin_next      = wr_bin + {{ADDR_WIDTH{1'b0}}, write_accepted};
    assign wr_gray_next     = bin2gray(wr_bin_next);
    assign rd_bin_synced    = gray2bin(rd_gray_sync);
    assign wr_occ_next      = wr_bin_next - rd_bin_synced;
    assign full_next        = (wr_gray_next[ADDR_WIDTH]     != rd_gray_sync[ADDR_WIDTH])   &&
                              (wr_gray_next[ADDR_WIDTH-1]   != rd_gray_sync[ADDR_WIDTH-1]) &&
                              (wr_gray_next[ADDR_WIDTH-2:0] == rd_gray_sync[ADDR_WIDTH-2:0]);
    assign almost_full_next = (wr_occ_next >= AF_THRESH);

    // -------------------------------------------------------------------------
    // Read-Domain Combinational Next-State Logic
    // -------------------------------------------------------------------------
    assign read_accepted     = rd_en && !empty;
    assign rd_bin_next       = rd_bin + {{ADDR_WIDTH{1'b0}}, read_accepted};
    assign rd_gray_next      = bin2gray(rd_bin_next);
    assign wr_bin_synced     = gray2bin(wr_gray_sync);
    assign rd_occ_next       = wr_bin_synced - rd_bin_next;
    assign empty_next        = (rd_gray_next == wr_gray_sync);
    assign almost_empty_next = (rd_occ_next <= AE_THRESH);

    // -------------------------------------------------------------------------
    // Bidirectional 2-FF Gray-Pointer CDC Synchronizers
    // -------------------------------------------------------------------------
    synchronizer #(
        .WIDTH  (ADDR_WIDTH + 1),
        .STAGES (2)
    ) u_sync_r2w (
        .clk   (wr_clk),
        .rst_n (wr_rst_n),
        .din   (rd_gray),
        .dout  (rd_gray_sync)
    );

    synchronizer #(
        .WIDTH  (ADDR_WIDTH + 1),
        .STAGES (2)
    ) u_sync_w2r (
        .clk   (rd_clk),
        .rst_n (rd_rst_n),
        .din   (wr_gray),
        .dout  (wr_gray_sync)
    );

    // -------------------------------------------------------------------------
    // Dual-Port Storage Write (Write Clock Domain Only)
    // -------------------------------------------------------------------------
    always_ff @(posedge wr_clk) begin
        if (write_accepted) begin
            mem[wr_bin[ADDR_WIDTH-1:0]] <= din;
        end
    end

    // -------------------------------------------------------------------------
    // Write Clock Domain Registers
    // -------------------------------------------------------------------------
    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_bin       <= '0;
            wr_gray      <= '0;
            full         <= 1'b0;
            almost_full  <= 1'b0;
            wr_occupancy <= '0;
        end else begin
            wr_bin       <= wr_bin_next;
            wr_gray      <= wr_gray_next;
            full         <= full_next;
            almost_full  <= almost_full_next;
            wr_occupancy <= wr_occ_next;
        end
    end

    // -------------------------------------------------------------------------
    // Read Clock Domain Registers (1-Cycle Registered dout)
    // -------------------------------------------------------------------------
    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_bin       <= '0;
            rd_gray      <= '0;
            empty        <= 1'b1;
            almost_empty <= 1'b1;
            rd_occupancy <= '0;
            dout         <= '0;
        end else begin
            rd_bin       <= rd_bin_next;
            rd_gray      <= rd_gray_next;
            empty        <= empty_next;
            almost_empty <= almost_empty_next;
            rd_occupancy <= rd_occ_next;
            if (read_accepted) begin
                dout <= mem[rd_bin[ADDR_WIDTH-1:0]];
            end
        end
    end

endmodule
