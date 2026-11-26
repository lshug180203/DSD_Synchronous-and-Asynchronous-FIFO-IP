// =============================================================================
// Module: synchronizer
// Description:
//   Parameterized multi-stage (default 2-FF) destination-clocked CDC
//   synchronizer for single-bit or Gray-coded multi-bit signals.
//   Features active-low asynchronous reset and synthesis preservation
//   attributes for Intel/Altera Quartus Prime and generic EDA tools.
//   Zero combinational logic on input or output paths.
//
// Parameters:
//   WIDTH  - Bus width (>= 1, default 5 for 16-deep FIFO Gray pointers)
//   STAGES - Number of flip-flop synchronization stages (>= 2, default 2)
// =============================================================================
`timescale 1ns/1ps

module synchronizer #(
    parameter int WIDTH  = 5,
    parameter int STAGES = 2
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic [WIDTH-1:0] din,
    output logic [WIDTH-1:0] dout
);

`ifdef ALTERA_RESERVED_QIS
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name DONT_MERGE_REGISTER ON; -name PRESERVE_REGISTER ON" *)
`else
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name DONT_MERGE_REGISTER ON; -name PRESERVE_REGISTER ON", ASYNC_REG = "TRUE" *)
`endif
    logic [WIDTH-1:0] sync_pipe [0:STAGES-1];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < STAGES; i++) begin
                sync_pipe[i] <= '0;
            end
        end else begin
            sync_pipe[0] <= din;
            for (int i = 1; i < STAGES; i++) begin
                sync_pipe[i] <= sync_pipe[i - 1];
            end
        end
    end

    assign dout = sync_pipe[STAGES - 1];

endmodule
