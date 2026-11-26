`ifndef E2E_COMMON_SVH
`define E2E_COMMON_SVH

// ============================================================================
// Shared Opaque-Box E2E Verification Helpers (iverilog 12.0 -g2012 -Wall)
// Derived strictly from INTERFACE_SPEC.md & docs/REGISTER_MAP.md.
// ============================================================================

// Active-low 7-segment inverse decoder ({g,f,e,d,c,b,a}, 0=lit, 1=off).
// Returns {1'b0, nibble[3:0]} for valid 0..F, or 5'h1F on invalid segment code.
function automatic logic [4:0] hex7seg_to_nibble(input logic [6:0] seg);
  case (seg)
    7'h40: hex7seg_to_nibble = 5'h00; // 0
    7'h79: hex7seg_to_nibble = 5'h01; // 1
    7'h24: hex7seg_to_nibble = 5'h02; // 2
    7'h30: hex7seg_to_nibble = 5'h03; // 3
    7'h19: hex7seg_to_nibble = 5'h04; // 4
    7'h12: hex7seg_to_nibble = 5'h05; // 5
    7'h02: hex7seg_to_nibble = 5'h06; // 6
    7'h78: hex7seg_to_nibble = 5'h07; // 7
    7'h00: hex7seg_to_nibble = 5'h08; // 8
    7'h10: hex7seg_to_nibble = 5'h09; // 9
    7'h08: hex7seg_to_nibble = 5'h0A; // A
    7'h03: hex7seg_to_nibble = 5'h0B; // b
    7'h46: hex7seg_to_nibble = 5'h0C; // C
    7'h21: hex7seg_to_nibble = 5'h0D; // d
    7'h06: hex7seg_to_nibble = 5'h0E; // E
    7'h0E: hex7seg_to_nibble = 5'h0F; // F
    default: hex7seg_to_nibble = 5'h1F;
  endcase
endfunction

// Golden 8-bit Fibonacci LFSR: x^8 + x^6 + x^5 + x^4 + 1 (reset seed 8'hA5)
function automatic logic [7:0] lfsr_step(input logic [7:0] s);
  logic fb;
  begin
    fb = s[7] ^ s[5] ^ s[4] ^ s[3];
    lfsr_step = {s[6:0], fb};
  end
endfunction

// Replicate/truncate 8-bit LFSR state to arbitrary DATA_WIDTH (1..32)
function automatic logic [31:0] lfsr_expand32(input logic [7:0] s, input int width);
  logic [31:0] rep32;
  logic [31:0] mask;
  begin
    rep32 = {s, s, s, s};
    if (width >= 32) mask = 32'hFFFF_FFFF;
    else mask = (32'h1 << width) - 32'h1;
    lfsr_expand32 = rep32 & mask;
  end
endfunction

function automatic logic [31:0] bin2gray32(input logic [31:0] b);
  bin2gray32 = b ^ (b >> 1);
endfunction

function automatic logic [31:0] gray2bin32(input logic [31:0] g, input int msb);
  logic [31:0] b;
  int idx;
  begin
    b = 32'h0;
    b[msb] = g[msb];
    for (idx = msb - 1; idx >= 0; idx = idx - 1) begin
      b[idx] = b[idx + 1] ^ g[idx];
    end
    gray2bin32 = b;
  end
endfunction

// Reporting macros (require local int g_pass_cnt, g_fail_cnt in enclosing module)
`define E2E_PASS(TEST_ID) \
  begin \
    g_pass_cnt = g_pass_cnt + 1; \
    $display("PASS: %s (time=%0t)", TEST_ID, $time); \
  end

`define E2E_FAIL(TEST_ID, MSG) \
  begin \
    g_fail_cnt = g_fail_cnt + 1; \
    $display("TEST FAILED: [%s] %s (time=%0t)", TEST_ID, MSG, $time); \
    $fatal(1, "E2E failure in %s", TEST_ID); \
  end

`define E2E_CHECK(TEST_ID, COND, MSG) \
  begin \
    if (!(COND)) begin \
      g_fail_cnt = g_fail_cnt + 1; \
      $display("TEST FAILED: [%s] %s (time=%0t)", TEST_ID, MSG, $time); \
      $fatal(1, "E2E assertion failed in %s", TEST_ID); \
    end \
  end

`define E2E_CHECK_EQ(TEST_ID, ACT, EXP, MSG) \
  begin \
    if ((ACT) !== (EXP)) begin \
      g_fail_cnt = g_fail_cnt + 1; \
      $display("TEST FAILED: [%s] %s | actual=0x%0h expected=0x%0h (time=%0t)", TEST_ID, MSG, ACT, EXP, $time); \
      $fatal(1, "E2E equality failed in %s", TEST_ID); \
    end \
  end

`define E2E_SUMMARY(TIER_NAME, EXP_COUNT) \
  begin \
    $display("------------------------------------------------------------"); \
    $display("%s Summary: %0d/%0d passed, %0d failed", TIER_NAME, g_pass_cnt, EXP_COUNT, g_fail_cnt); \
    if (g_fail_cnt == 0 && g_pass_cnt == (EXP_COUNT)) begin \
      $display("TEST PASSED"); \
    end else begin \
      $display("TEST FAILED: %s expected %0d passes, got %0d (fail=%0d)", TIER_NAME, EXP_COUNT, g_pass_cnt, g_fail_cnt); \
      $fatal(1, "E2E suite incomplete or failed"); \
    end \
  end

// Reusable APB4 BFM task generator macro (zero-wait-state & SETUP/ACCESS compliant)
`define E2E_APB_BFM_TASKS(CLK_SIG, PSEL_SIG, PENABLE_SIG, PREADY_SIG, PADDR_SIG, PWRITE_SIG, PWDATA_SIG, PRDATA_SIG, PSLVERR_SIG) \
  task automatic apb_idle(); \
    begin \
      @(negedge CLK_SIG); \
      PSEL_SIG    = 1'b0; \
      PENABLE_SIG = 1'b0; \
      PWRITE_SIG  = 1'b0; \
      PADDR_SIG   = 8'h00; \
      PWDATA_SIG  = 32'h0; \
    end \
  endtask \
  task automatic apb_write(input string tid, input logic [7:0] addr, input logic [31:0] wdata, input logic exp_err); \
    begin \
      @(negedge CLK_SIG); \
      PSEL_SIG    = 1'b1; \
      PENABLE_SIG = 1'b0; \
      PWRITE_SIG  = 1'b1; \
      PADDR_SIG   = addr; \
      PWDATA_SIG  = wdata; \
      @(posedge CLK_SIG); \
      if (PSLVERR_SIG !== 1'b0) begin \
        $display("TEST FAILED: [%s] APB SETUP PSLVERR!=0 on write addr=0x%02h", tid, addr); \
        $fatal(1, "APB SETUP protocol error"); \
      end \
      @(negedge CLK_SIG); \
      PENABLE_SIG = 1'b1; \
      @(posedge CLK_SIG); \
      if (PREADY_SIG !== 1'b1) begin \
        $display("TEST FAILED: [%s] APB ACCESS PREADY!=1 on write addr=0x%02h", tid, addr); \
        $fatal(1, "APB PREADY error"); \
      end \
      if (PSLVERR_SIG !== exp_err) begin \
        $display("TEST FAILED: [%s] APB ACCESS write addr=0x%02h PSLVERR=%b exp=%b", tid, addr, PSLVERR_SIG, exp_err); \
        $fatal(1, "APB PSLVERR mismatch"); \
      end \
      if (exp_err && PRDATA_SIG !== 32'h0) begin \
        $display("TEST FAILED: [%s] APB error write addr=0x%02h PRDATA=0x%08h exp=0", tid, addr, PRDATA_SIG); \
        $fatal(1, "APB error PRDATA non-zero"); \
      end \
      @(negedge CLK_SIG); \
      PSEL_SIG    = 1'b0; \
      PENABLE_SIG = 1'b0; \
      PWRITE_SIG  = 1'b0; \
      @(posedge CLK_SIG); \
      if (PSLVERR_SIG !== 1'b0) begin \
        $display("TEST FAILED: [%s] APB IDLE PSLVERR!=0 after write addr=0x%02h", tid, addr); \
        $fatal(1, "APB IDLE PSLVERR error"); \
      end \
    end \
  endtask \
  task automatic apb_read(input string tid, input logic [7:0] addr, output logic [31:0] rdata, input logic exp_err, input logic hold_sel_next); \
    begin \
      @(negedge CLK_SIG); \
      PSEL_SIG    = 1'b1; \
      PENABLE_SIG = 1'b0; \
      PWRITE_SIG  = 1'b0; \
      PADDR_SIG   = addr; \
      PWDATA_SIG  = 32'h0; \
      @(posedge CLK_SIG); \
      if (PSLVERR_SIG !== 1'b0) begin \
        $display("TEST FAILED: [%s] APB SETUP PSLVERR!=0 on read addr=0x%02h", tid, addr); \
        $fatal(1, "APB SETUP protocol error"); \
      end \
      @(negedge CLK_SIG); \
      PENABLE_SIG = 1'b1; \
      @(posedge CLK_SIG); \
      if (PREADY_SIG !== 1'b1) begin \
        $display("TEST FAILED: [%s] APB ACCESS PREADY!=1 on read addr=0x%02h", tid, addr); \
        $fatal(1, "APB PREADY error"); \
      end \
      if (PSLVERR_SIG !== exp_err) begin \
        $display("TEST FAILED: [%s] APB ACCESS read addr=0x%02h PSLVERR=%b exp=%b", tid, addr, PSLVERR_SIG, exp_err); \
        $fatal(1, "APB PSLVERR mismatch"); \
      end \
      rdata = PRDATA_SIG; \
      if (exp_err && rdata !== 32'h0) begin \
        $display("TEST FAILED: [%s] APB error read addr=0x%02h PRDATA=0x%08h exp=0", tid, addr, rdata); \
        $fatal(1, "APB error PRDATA non-zero"); \
      end \
      if (!hold_sel_next) begin \
        @(negedge CLK_SIG); \
        PSEL_SIG    = 1'b0; \
        PENABLE_SIG = 1'b0; \
        @(posedge CLK_SIG); \
        if (PSLVERR_SIG !== 1'b0) begin \
          $display("TEST FAILED: [%s] APB IDLE PSLVERR!=0 after read addr=0x%02h", tid, addr); \
          $fatal(1, "APB IDLE PSLVERR error"); \
        end \
      end \
    end \
  endtask \
  task automatic apb_aborted_setup(input string tid, input logic [7:0] addr, input logic wr, input logic [31:0] wdata); \
    begin \
      @(negedge CLK_SIG); \
      PSEL_SIG    = 1'b1; \
      PENABLE_SIG = 1'b0; \
      PWRITE_SIG  = wr; \
      PADDR_SIG   = addr; \
      PWDATA_SIG  = wdata; \
      @(posedge CLK_SIG); \
      if (PSLVERR_SIG !== 1'b0) begin \
        $display("TEST FAILED: [%s] APB aborted SETUP PSLVERR!=0", tid); \
        $fatal(1, "APB aborted SETUP error"); \
      end \
      @(negedge CLK_SIG); \
      PSEL_SIG    = 1'b0; \
      PENABLE_SIG = 1'b0; \
      PWRITE_SIG  = 1'b0; \
      @(posedge CLK_SIG); \
      if (PSLVERR_SIG !== 1'b0) begin \
        $display("TEST FAILED: [%s] APB post-abort IDLE PSLVERR!=0", tid); \
        $fatal(1, "APB post-abort error"); \
      end \
    end \
  endtask

`endif
