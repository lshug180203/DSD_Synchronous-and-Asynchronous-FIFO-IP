// ============================================================================
// Module      : sync_fifo
// Description : Parameterized single-clock synchronous FIFO IP core with
//               active-low asynchronous reset, modulo-FIFO_DEPTH wrap-around
//               pointers (with MSB phase bit), 1-cycle registered read data,
//               explicit occupancy counter, and conservative simultaneous R/W.
// Author      : M2 Sync FIFO Team
// Spec        : INTERFACE_SPEC.md (§§1, 2.1, 3.1, 4.1-4.4)
// ============================================================================

`timescale 1ns/1ps

module sync_fifo #(
    parameter int DATA_WIDTH             = 8,
    parameter int FIFO_DEPTH             = 16,
    parameter int ALMOST_FULL_THRESHOLD  = 14,
    parameter int ALMOST_EMPTY_THRESHOLD = 2
) (
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic                        wr_en,
    input  logic                        rd_en,
    input  logic [DATA_WIDTH-1:0]       din,
    output logic [DATA_WIDTH-1:0]       dout,
    output logic                        full,
    output logic                        empty,
    output logic                        almost_full,
    output logic                        almost_empty,
    output logic [$clog2(FIFO_DEPTH):0] occupancy
);

    localparam int ADDR_WIDTH = $clog2(FIFO_DEPTH);
    localparam logic [ADDR_WIDTH-1:0] LAST_ADDR = ADDR_WIDTH'(FIFO_DEPTH - 1);
    localparam logic [ADDR_WIDTH:0]   DEPTH_U   = (ADDR_WIDTH + 1)'(FIFO_DEPTH);
    localparam logic [ADDR_WIDTH:0]   AF_TH     = (ADDR_WIDTH + 1)'(ALMOST_FULL_THRESHOLD);
    localparam logic [ADDR_WIDTH:0]   AE_TH     = (ADDR_WIDTH + 1)'(ALMOST_EMPTY_THRESHOLD);
    localparam logic [ADDR_WIDTH:0]   ONE_PTR   = {{ADDR_WIDTH{1'b0}}, 1'b1};

    // Storage array (not reset on !rst_n to permit clean RAM/MLAB inference)
    logic [DATA_WIDTH-1:0] mem [0:FIFO_DEPTH-1];

    // Pointers with extra MSB wrap-around phase bit: [ADDR_WIDTH]
    logic [ADDR_WIDTH:0]   wr_ptr, wr_ptr_next;
    logic [ADDR_WIDTH:0]   rd_ptr, rd_ptr_next;
    logic [ADDR_WIDTH-1:0] wr_addr, rd_addr;
    logic                  wr_phase, rd_phase;

    logic [ADDR_WIDTH:0]   occ_next;
    logic                  write_accepted;
    logic                  read_accepted;

    // Continuous slices outside always_comb (avoids iverilog 12.0 constant-select warnings)
    assign wr_addr  = wr_ptr[ADDR_WIDTH-1:0];
    assign wr_phase = wr_ptr[ADDR_WIDTH];
    assign rd_addr  = rd_ptr[ADDR_WIDTH-1:0];
    assign rd_phase = rd_ptr[ADDR_WIDTH];

    // Accepted operation gating (overflow/underflow ignored, conservative full R/W)
    assign write_accepted = wr_en && !full;
    assign read_accepted  = rd_en && !empty;

    // Status flags derived combinationally from registered occupancy
    assign full         = (occupancy == DEPTH_U);
    assign empty        = (occupancy == '0);
    assign almost_full  = (occupancy >= AF_TH);
    assign almost_empty = (occupancy <= AE_TH);

    // Next-state logic for modulo-FIFO_DEPTH wrap pointers and occupancy
    always_comb begin
        wr_ptr_next = wr_ptr;
        if (write_accepted) begin
            if (wr_addr == LAST_ADDR) begin
                wr_ptr_next = {~wr_phase, {ADDR_WIDTH{1'b0}}};
            end else begin
                wr_ptr_next = wr_ptr + ONE_PTR;
            end
        end

        rd_ptr_next = rd_ptr;
        if (read_accepted) begin
            if (rd_addr == LAST_ADDR) begin
                rd_ptr_next = {~rd_phase, {ADDR_WIDTH{1'b0}}};
            end else begin
                rd_ptr_next = rd_ptr + ONE_PTR;
            end
        end

        case ({write_accepted, read_accepted})
            2'b10:   occ_next = occupancy + ONE_PTR;
            2'b01:   occ_next = occupancy - ONE_PTR;
            default: occ_next = occupancy;
        endcase
    end

    // Sequential state, memory write, and 1-cycle registered read output
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr    <= '0;
            rd_ptr    <= '0;
            occupancy <= '0;
            dout      <= '0;
        end else begin
            wr_ptr    <= wr_ptr_next;
            rd_ptr    <= rd_ptr_next;
            occupancy <= occ_next;
            if (write_accepted) begin
                mem[wr_addr] <= din;
            end
            if (read_accepted) begin
                dout <= mem[rd_addr];
            end
        end
    end

endmodule
