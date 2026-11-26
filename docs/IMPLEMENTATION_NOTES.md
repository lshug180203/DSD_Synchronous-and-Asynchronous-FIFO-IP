# Implementation Notes (`docs/IMPLEMENTATION_NOTES.md`)

**Author:** Agent 1 — Architecture & Specification Lead  
**Target Tools:** Icarus Verilog 12.0 (`iverilog -g2012`), Quartus Prime 24.1std.0 Lite (`EP4CE115F29C7`)

---

## 1. Coding Standards for Dual Simulator & Quartus Compatibility

1. **Synthesizable SystemVerilog Subset:**
   - Use `always_ff @(posedge clk or negedge rst_n)` for sequential logic and `always_comb` for combinational logic.
   - Zero latches: assign default values at the top of `always_comb` blocks.
   - Zero `initial` blocks in `rtl/*.sv`.
2. **Icarus Verilog 12.0 (`-g2012`) Constraints:**
   - `iverilog 12.0` does **not** support concurrent SVA (`assert property`). Write all testbench protocol/invariant checks as procedural clocked assertions inside `always @(posedge clk)` blocks (`if (rst_n && <violation>) begin $error(...); err_cnt++; end`). Keep any optional SVA bind properties behind `` `ifdef SVA ``.
   - Avoid `$fatal` inside `always_ff` blocks (triggers an `iverilog` warning); use `always @(posedge clk)` in testbenches.
   - Avoid empty bit-slices `[ADDR_WIDTH-2:0]` when `ADDR_WIDTH < 2`; enforce `FIFO_DEPTH >= 4` (`ADDR_WIDTH >= 2`) for `async_fifo`.
3. **Quartus Prime & Synchronizer Attributes:**
   - Inside `rtl/synchronizer.sv`, apply Quartus and generic attributes directly on the synchronization stage registers, guarding `ASYNC_REG = "TRUE"` under `` `ifndef ALTERA_RESERVED_QIS `` to avoid Quartus attribute warnings while preserving Quartus `altera_attribute`:
     ```systemverilog
     `ifdef ALTERA_RESERVED_QIS
         (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name DONT_MERGE_REGISTER ON; -name PRESERVE_REGISTER ON" *)
     `else
         (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name DONT_MERGE_REGISTER ON; -name PRESERVE_REGISTER ON", ASYNC_REG = "TRUE" *)
     `endif
     ```
   - Ensure source-domain Gray pointers (`wr_gray`, `rd_gray`) and CDC toggle-handshake holding registers (`wr_snap_hold`, `rd_snap_hold`) are pure flip-flop outputs with **zero** combinational logic between the source register and destination synchronizer input.
   - **APB CDC Bridge Co-Reset & Output Timing:** Always co-assert `PRESETn`, `wr_rst_n`, and `rd_rst_n` when resetting `apb_fifo_slave`'s toggle-handshake bridge (never pulse one side independently mid-flight). Initialize `req_tgl_pclk <= 1'b1` vs. `ack_tgl_src <= 1'b0` and reset `rd_snap_hold` to the empty vector (`async_empty=1, async_almost_empty=1`). Register APB `PRDATA`/`PSLVERR` in `SETUP` (`PSEL && !PENABLE`) or drive combinationally in `ACCESS` (`PSEL && PENABLE`), with `PSLVERR = 1'b0` in `IDLE`/`SETUP`.
   - **Cross-Domain `ctrl_reg` Sync:** Any consumer of `apb_fifo_slave.ctrl_reg` operating outside `PCLK` (`pattern_generator` in `wr_clk`, `data_checker` in `rd_clk`) MUST pass control bits through a 2-FF `synchronizer`.

---

## 2. ALTPLL Frequency & SDC Timing Constraints (DE2-115)

- `CLOCK_50` (`PIN_Y2`, `20.000 ns`) drives `ALTPLL`:
  - `c0` (`wr_clk`): `100.000 MHz` (`10.000 ns`, multiply `2`, divide `1`).
  - `c1` (`rd_clk`): `37.037 MHz` (`27.000 ns`, multiply `20`, divide `27` -> closest integer `M/N` ratio to `37 MHz` on Cyclone IV E; `0.10%` delta).
- **SDC Rules (`fpga/topic7_fifo_de2_115.sdc`):**
  - `create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]`
  - `derive_pll_clocks` and `derive_clock_uncertainty`
  - **Targeted CDC Constraints (No Blanket `set_clock_groups -asynchronous`):** Rather than declaring `CLOCK_50`, `wr_clk`, and `rd_clk` globally asynchronous with `set_clock_groups -asynchronous` (which would suppress TimeQuest checking of intra-domain and `sync_pipe[0] -> sync_pipe[1]` metastability-settling paths), `fpga/topic7_fifo_de2_115.sdc` applies targeted stage-0 `set_max_delay` (`10.000 ns` / `20.000 ns`), `set_false_path -hold`, and `set_max_skew` (`4.000 ns` on `wr_gray`/`rd_gray` crossings; `6.000 ns` on `rd_cnt_gray_q`) on Gray-code synchronizers; targeted `set_max_delay`/`set_false_path -hold` on single-bit synchronizers; `set_false_path` on `u_af|*mem* -> u_af|dout[*]`, 4-phase hold-stable `wr_snap_*/rd_snap_* -> disp_*` display buses, async-clear reset sources (`KEY[0]` and `*u_pll*pll_lock_sync* -> *u_rst_*|sync_pipe*`), and board I/O ports. TimeQuest STA verified `0` unconstrained paths, `0` ignored filters, and `20` recognized synchronizer chains (`Typical MTBF = 1e+09 years`). *(Note: pre-fit `quartus_map` emits benign `Warning (332182)` on `set_max_skew`, which `quartus_fit` and `quartus_sta` resolve cleanly.)*

---

## 3. DE2-115 Pin Voltage & Polarity Reminders

- **Active-Low Inputs/Outputs:** `KEY[3:0]` (`1`=idle, `0`=pressed) and `HEX0`–`HEX7` (`0`=segment lit, `1`=off).
- **Mixed-Bank `HEX3`:** `HEX3[1:0]` = `2.5 V` (Bank 5); `HEX3[6:2]` = `3.3-V LVTTL` (Bank 4). Never apply a single global I/O standard across `HEX3`.
- **Cross-Domain Display Sync:** `top_module.sv` must synchronize `wr_clk` and `rd_clk` flags/counters into `CLOCK_50` before driving `LEDR`, `LEDG`, and `HEX0`–`HEX7`.
