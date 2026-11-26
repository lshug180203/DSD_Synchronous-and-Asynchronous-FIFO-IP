// =============================================================================
// Module: data_checker
// Description:
//   Read-domain deterministic pattern verifier for Topic 7 Async FIFO DE2-115
//   hardware demo. Aligns comparison to 1-cycle registered FIFO dout via
//   rd_valid_d1 <= rd_en && !empty and evaluates in-flight dout unconditionally
//   even if enable deasserts on the arrival cycle (stall-safe per ISS-012).
//   Supports mode = 1'b0 (counter from 0) and mode = 1'b1 (8-bit Fibonacci
//   LFSR x^8 + x^6 + x^5 + x^4 + 1, seed 8'hA5 first, replicated/truncated to
//   DATA_WIDTH).
//
// Parameters:
//   DATA_WIDTH     - Input word width (>= 1, default 8)
//   PASS_MIN_COUNT - Minimum error-free checked words for test_pass (default 256)
// =============================================================================
`timescale 1ns/1ps

module data_checker #(
    parameter int DATA_WIDTH     = 8,
    parameter int PASS_MIN_COUNT = 256
) (
    input  logic                  rd_clk,
    input  logic                  rd_rst_n,
    input  logic                  enable,
    input  logic                  mode,
    input  logic                  empty,
    input  logic [DATA_WIDTH-1:0] dout,
    output logic                  rd_en,
    output logic [31:0]           rd_count,
    output logic [31:0]           error_count,
    output logic                  test_running,
    output logic                  test_pass,
    output logic                  test_fail
);

    localparam int          LFSR_REP     = (DATA_WIDTH + 7) / 8;
    localparam logic [31:0] PASS_MIN_U32 = 32'(PASS_MIN_COUNT);

    logic                  rd_valid_d1;
    logic [DATA_WIDTH-1:0] exp_cnt_q;
    logic [7:0]            exp_lfsr_q;
    logic [LFSR_REP*8-1:0] exp_lfsr_rep;
    logic [DATA_WIDTH-1:0] exp_word;

    assign rd_en        = enable && !empty;
    assign exp_lfsr_rep = {LFSR_REP{exp_lfsr_q}};
    assign exp_word     = mode ? exp_lfsr_rep[DATA_WIDTH-1:0] : exp_cnt_q;
    assign test_pass    = (rd_count >= PASS_MIN_U32) && (error_count == 32'd0) && !test_fail;

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_valid_d1  <= 1'b0;
            exp_cnt_q    <= '0;
            exp_lfsr_q   <= 8'hA5;
            rd_count     <= 32'd0;
            error_count  <= 32'd0;
            test_running <= 1'b0;
            test_fail    <= 1'b0;
        end else begin
            rd_valid_d1  <= rd_en && !empty;
            test_running <= enable || rd_valid_d1;

            // Unconditional in-flight evaluation so enable=0 never drops a word
            if (rd_valid_d1) begin
                rd_count   <= rd_count + 32'd1;
                exp_cnt_q  <= exp_cnt_q + DATA_WIDTH'(1);
                exp_lfsr_q <= {exp_lfsr_q[6:0], exp_lfsr_q[7] ^ exp_lfsr_q[5] ^ exp_lfsr_q[4] ^ exp_lfsr_q[3]};

                if (dout != exp_word) begin
                    error_count <= error_count + 32'd1;
                    test_fail   <= 1'b1;
                end
            end
        end
    end

endmodule
