// =============================================================================
// Module: pattern_generator
// Description:
//   Write-domain deterministic data pattern generator for Topic 7 Async FIFO
//   DE2-115 hardware demo. Supports two modes:
//     mode = 1'b0 : Incrementing binary counter starting from 0
//     mode = 1'b1 : 8-bit Fibonacci LFSR (x^8 + x^6 + x^5 + x^4 + 1) with
//                   reset seed 8'hA5 emitted first, replicated/truncated to
//                   DATA_WIDTH for non-8-bit widths.
//   Freezes din and wr_count cleanly whenever full == 1'b1 (wr_en == 1'b0).
//
// Parameters:
//   DATA_WIDTH - Output word width (>= 1, default 8)
// =============================================================================
`timescale 1ns/1ps

module pattern_generator #(
    parameter int DATA_WIDTH = 8
) (
    input  logic                  wr_clk,
    input  logic                  wr_rst_n,
    input  logic                  enable,
    input  logic                  mode,
    input  logic                  full,
    output logic                  wr_en,
    output logic [DATA_WIDTH-1:0] din,
    output logic [31:0]           wr_count,
    output logic                  active
);

    localparam int LFSR_REP = (DATA_WIDTH + 7) / 8;

    typedef enum logic {
        PG_IDLE = 1'b0,
        PG_RUN  = 1'b1
    } pg_state_t;

    pg_state_t                 state_q;
    logic [DATA_WIDTH-1:0]     cnt_q;
    logic [7:0]                lfsr_q;
    logic [LFSR_REP*8-1:0]     lfsr_rep;
    logic                      write_accepted;

    assign lfsr_rep       = {LFSR_REP{lfsr_q}};
    assign active         = (state_q == PG_RUN);
    assign wr_en          = (state_q == PG_RUN) && enable && !full;
    assign write_accepted = wr_en && !full;
    assign din            = mode ? lfsr_rep[DATA_WIDTH-1:0] : cnt_q;

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            state_q  <= PG_IDLE;
            cnt_q    <= '0;
            lfsr_q   <= 8'hA5;
            wr_count <= 32'd0;
        end else begin
            state_q <= enable ? PG_RUN : PG_IDLE;

            if (write_accepted) begin
                cnt_q    <= cnt_q + DATA_WIDTH'(1);
                lfsr_q   <= {lfsr_q[6:0], lfsr_q[7] ^ lfsr_q[5] ^ lfsr_q[4] ^ lfsr_q[3]};
                wr_count <= wr_count + 32'd1;
            end
        end
    end

endmodule
