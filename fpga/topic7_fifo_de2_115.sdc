# =============================================================================
# TimeQuest SDC Constraints: Topic 7 Async FIFO DE2-115 Demo
# Clocks:
#   CLOCK_50 : 50.000 MHz (20.000 ns) external oscillator (PIN_Y2)
#   wr_clk   : 100.000 MHz (10.000 ns) ALTPLL c0
#   rd_clk   :  37.037 MHz (27.000 ns) ALTPLL c1
# Policy: Targeted CDC constraints on verified 2-FF stage-0 / handshake /
#         Gray-code paths (no blanket set_clock_groups -asynchronous), so all
#         intra-domain paths and sync stage-0 -> stage-1 remain fully timed.
# =============================================================================

# 1. Base & Derived PLL Clocks
create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]
derive_pll_clocks
derive_clock_uncertainty

# 2. Async FIFO Gray-Code Pointer CDC (stage-0 only; bounded <= 1 fast period)
#    wr_clk (10 ns) -> rd_clk (27 ns)
set_max_delay -from [get_registers {*u_af|wr_gray[*]}] \
              -to   [get_registers {*u_af|u_sync_w2r|sync_pipe[0]*}] 10.000
set_false_path -hold \
              -from [get_registers {*u_af|wr_gray[*]}] \
              -to   [get_registers {*u_af|u_sync_w2r|sync_pipe[0]*}]
set_max_skew -from [get_registers {*u_af|wr_gray[*]}] \
             -to   [get_registers {*u_af|u_sync_w2r|sync_pipe[0]*}] 4.000

#    rd_clk (27 ns) -> wr_clk (10 ns)
set_max_delay -from [get_registers {*u_af|rd_gray[*]}] \
              -to   [get_registers {*u_af|u_sync_r2w|sync_pipe[0]*}] 10.000
set_false_path -hold \
              -from [get_registers {*u_af|rd_gray[*]}] \
              -to   [get_registers {*u_af|u_sync_r2w|sync_pipe[0]*}]
set_max_skew -from [get_registers {*u_af|rd_gray[*]}] \
             -to   [get_registers {*u_af|u_sync_r2w|sync_pipe[0]*}] 4.000

#    Gray-coded rd_count[7:0]: rd_clk (27 ns) -> CLOCK_50 (20 ns)
set_max_delay -from [get_registers {rd_cnt_gray_q[*]}] \
              -to   [get_registers {*u_rd_cnt_sync|sync_pipe[0]*}] 20.000
set_false_path -hold \
              -from [get_registers {rd_cnt_gray_q[*]}] \
              -to   [get_registers {*u_rd_cnt_sync|sync_pipe[0]*}]
set_max_skew -from [get_registers {rd_cnt_gray_q[*]}] \
             -to   [get_registers {*u_rd_cnt_sync|sync_pipe[0]*}] 6.000

# 3. Async FIFO Dual-Port Storage CDC (mem_rtl_0 M9K written on wr_clk, read to dout on rd_clk)
#    Guarded by Gray-pointer empty/full protocol
set_false_path -from [get_keepers {*u_af|*mem*}] \
               -to   [get_registers {*u_af|dout[*]}]

# 4. Single-Bit CDC Synchronizers (stage-0 only; bounded delay, hold false-pathed)
set_max_delay -from [get_registers {wr_hb_cnt[*]}] -to [get_registers {*u_wr_hb_sync|sync_pipe[0]*}] 10.000
set_false_path -hold -from [get_registers {wr_hb_cnt[*]}] -to [get_registers {*u_wr_hb_sync|sync_pipe[0]*}]

set_max_delay -from [get_registers {rd_hb_cnt[*]}] -to [get_registers {*u_rd_hb_sync|sync_pipe[0]*}] 20.000
set_false_path -hold -from [get_registers {rd_hb_cnt[*]}] -to [get_registers {*u_rd_hb_sync|sync_pipe[0]*}]

set_max_delay -from [get_registers {wr_req_tgl_sys}] -to [get_registers {*u_disp_wr_req|sync_pipe[0]*}] 10.000
set_false_path -hold -from [get_registers {wr_req_tgl_sys}] -to [get_registers {*u_disp_wr_req|sync_pipe[0]*}]

set_max_delay -from [get_registers {wr_ack_tgl_src}] -to [get_registers {*u_disp_wr_ack|sync_pipe[0]*}] 10.000
set_false_path -hold -from [get_registers {wr_ack_tgl_src}] -to [get_registers {*u_disp_wr_ack|sync_pipe[0]*}]

set_max_delay -from [get_registers {rd_req_tgl_sys}] -to [get_registers {*u_disp_rd_req|sync_pipe[0]*}] 20.000
set_false_path -hold -from [get_registers {rd_req_tgl_sys}] -to [get_registers {*u_disp_rd_req|sync_pipe[0]*}]

set_max_delay -from [get_registers {rd_ack_tgl_src}] -to [get_registers {*u_disp_rd_ack|sync_pipe[0]*}] 20.000
set_false_path -hold -from [get_registers {rd_ack_tgl_src}] -to [get_registers {*u_disp_rd_ack|sync_pipe[0]*}]

# 5. 4-Phase Toggle-Handshake Hold-Stable Display Buses (wr_clk/rd_clk -> CLOCK_50)
set_false_path -from [get_registers {wr_snap_*}] -to [get_registers {disp_*}]
set_false_path -from [get_registers {rd_snap_*}] -to [get_registers {disp_*}]

# 6. Asynchronous Reset Synchronizers (PLL-lock-gated KEY[0] async clear only;
#    preserve intra-domain sync_pipe[0] -> sync_pipe[1] timing)
set_false_path -from [get_ports {KEY[0]}] -to [get_registers {*u_rst_*|sync_pipe*}]
set_false_path -from [get_keepers {*u_pll*pll_lock_sync*}] -to [get_registers {*u_rst_*|sync_pipe*}]

# 7. Asynchronous Board I/O (do NOT false-path CLOCK_50)
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to   [get_ports {LEDR[*] LEDG[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*] HEX6[*] HEX7[*]}]
