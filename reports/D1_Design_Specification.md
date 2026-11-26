# Deliverable D1: Design Specification — Topic 7 Synchronous and Asynchronous FIFO IP

**Project:** DSD Midterm Project — Topic 7: Synchronous and Asynchronous FIFO IP  
**Phase:** Phase 1 — Architecture & Interface Freeze (Pre-RTL Specification)  
**Target Simulation Tool:** Icarus Verilog 12.0 (`iverilog -g2012` + `vvp`)  
**Target FPGA Platform:** Terasic DE2-115 (`Cyclone IV E`, `EP4CE115F29C7`, Quartus Prime 24.1std.0 Lite)  

---

## 1. Topic Overview and Scope

First-In, First-Out (FIFO) buffers are fundamental elastic storage elements in digital systems and Systems-on-Chip (SoCs). A **Synchronous FIFO** decouples bursty producer and consumer pipelines sharing a single clock domain, while an **Asynchronous FIFO** provides safe Clock-Domain Crossing (CDC) between independent, plesiochronous, or unrelated clock domains without metastability-induced data corruption or pointer tearing.

This specification freezes the architecture, parameters, interfaces, behavioral rules, register map, verification plan, and Terasic DE2-115 FPGA demonstration plan prior to RTL implementation. In accordance with project governance rules, every decision explicitly distinguishes between:
- **Mandatory Requirements** (`ORIGINAL_REQUEST.md` R1–R6 and Topic 7 Guide §1.1): parameterized Synchronous FIFO, parameterized Asynchronous FIFO using Gray-code pointers and 2-flip-flop (2-FF) synchronizers, four status flags (`full`, `empty`, `almost_full`, `almost_empty`), domain-isolated occupancy counters, APB4 status slave with safe CDC, self-checking verification with queue scoreboards and assertions across unrelated clocks, and a DE2-115 Quartus FPGA demonstration using `ALTPLL`, pattern generator, and data checker.
- **Guide Suggestions** (`Topic7_Synchronous_and_Asynchronous_FIFO_IP_Guide.docx`): proposed APB offsets `0x00`–`0x18`, suggested LED0–LED7 assignments, and example threshold values (`14` and `2` for depth `16`).
- **Agent-Frozen Improvements**: unified parameter naming (`DATA_WIDTH=8`, `FIFO_DEPTH=16`), minimum power-of-2 depth `>= 4` for Async FIFO, strict APB4 `PSLVERR` handling for unmapped addresses and Read-Only (RO) writes, auxiliary APB registers (`0x1C` `FIFO_INFO`, `0x20` `DEMO_STATUS`), 4-phase toggle-handshake CDC snapshots inside `apb_fifo_slave`, and `TC11`–`TC12` directed test extensions.

Optional stretch goals (First-Word-Fall-Through mode and MTBF analysis report) are excluded per Requirement R6.

---

## 2. System Architecture and Block Diagram

The system comprises seven synthesizable SystemVerilog modules organized into three core IP blocks and a board-level FPGA demonstration harness:

1. **`sync_fifo` (`rtl/sync_fifo.sv`)**: Single-clock synchronous FIFO operating in `PCLK` (or standalone `clk`).
2. **`synchronizer` (`rtl/synchronizer.sv`)**: Parameterized multi-stage (`STAGES = 2`) CDC flip-flop synchronizer annotated with `ASYNC_REG` and Quartus `SYNCHRONIZER_IDENTIFICATION` attributes.
3. **`async_fifo` (`rtl/async_fifo.sv`)**: Dual-clock asynchronous FIFO instantiating two `synchronizer` blocks to cross `(ADDR_WIDTH+1)`-bit Gray-code write and read pointers between `wr_clk` and `rd_clk`.
4. **`apb_fifo_slave` (`rtl/apb_fifo_slave.sv`)**: AMBA APB4-compatible status and control slave running in `PCLK`, integrating two autonomous toggle-handshake CDC snapshot engines to read `wr_clk` and `rd_clk` flags/counters without torn multi-bit reads.
5. **`pattern_generator` (`rtl/pattern_generator.sv`)**: `wr_clk`-domain traffic generator supporting incrementing counter and LFSR pseudo-random sequences with full backpressure stall handling.
6. **`data_checker` (`rtl/data_checker.sv`)**: `rd_clk`-domain sequence verifier compensating for 1-cycle registered FIFO read latency, tracking verified word counts, mismatch errors, and PASS/FAIL status.
7. **`top_module` (`rtl/top_module.sv`)**: DE2-115 top-level integrating `ALTPLL` (`CLOCK_50` -> `100.0 MHz` + `37.037 MHz`), PLL-lock-gated per-domain reset synchronizers, `async_fifo`, `pattern_generator`, `data_checker`, and CDC-synchronized `LEDR`/`LEDG`/`HEX0`–`HEX7` drivers.

```
                        +-----------------------------+
                        |  DE2-115 CLOCK_50 (50 MHz)  |
                        +--------------+--------------+
                                       |
                                 +-----v-----+
                                 |  ALTPLL   |---> pll_locked
                                 +--+-----+--+
                      wr_clk (100MHz)     rd_clk (37.037MHz)
                            |                   |
       +--------------------+                   +--------------------+
       | wr_rst_n (2FF sync)                     rd_rst_n (2FF sync) |
       v                                                             v
+---------------+  wr_en, din    +--------------------+  dout    +--------------+
| pattern_gen   |--------------->|     async_fifo     |--------->| data_checker |
| (wr_clk)      |<---------------|  wr_gray->2FF->rd  |<---------| (rd_clk)     |
+---------------+  full, a_full  |  rd_gray->2FF->wr  |  rd_en   | error_count  |
                                 +----+----------+----+          +------+-------+
                                      |          |                      |
                 wr_clk flags/wr_occ -+          +- rd_clk flags/rd_occ-+
                                      |          |
                                      v          v
+---------------+  sync flags (PCLK) +--------------------+
|   sync_fifo   |------------------->|   apb_fifo_slave   |<===> APB4 (PCLK, PRESETn)
| (PCLK domain) |                    | (4-Phase Toggle    |      PSEL, PENABLE, PREADY,
+---------------+                    |  CDC Snapshots)    |      PADDR, PWDATA, PRDATA, PSLVERR
                                     +--------------------+
```

---

## 3. Parameters, Interfaces, and Frozen FIFO Semantics

### 3.1 Parameters and Derived Widths
All FIFO modules expose unified parameterization with frozen defaults:
- `DATA_WIDTH = 8` (integer `>= 1`)
- `FIFO_DEPTH = 16` (**power of 2 `>= 4`** required for `async_fifo` to guarantee single-bit Gray wrap-around and valid `[ADDR_WIDTH-2:0]` slice widths; integer `>= 2` with modulo-`FIFO_DEPTH` pointer wrap for `sync_fifo`, power of 2 `>= 4` recommended; `<= 255` with `DATA_WIDTH <= 255` when reported via `0x1C`)
- `ALMOST_FULL_THRESHOLD = 14` (`1 <= ALMOST_FULL_THRESHOLD <= FIFO_DEPTH`)
- `ALMOST_EMPTY_THRESHOLD = 2` (`0 <= ALMOST_EMPTY_THRESHOLD < FIFO_DEPTH`, `<= ALMOST_FULL_THRESHOLD`)
- `ADDR_WIDTH = $clog2(FIFO_DEPTH)` (`4` at default depth `16`)
- Pointer and occupancy bus width: **`ADDR_WIDTH + 1`** (`5` bits `[4:0]`). Bits `[ADDR_WIDTH-1:0]` index the storage memory `mem[0:FIFO_DEPTH-1]`, while MSB `[ADDR_WIDTH]` tracks wrap-around phase parity.

### 3.2 Module Port Summary and Clock-Domain Ownership
- **`sync_fifo` (`clk`, `rst_n`):** Inputs `wr_en`, `rd_en`, `din[DATA_WIDTH-1:0]`; outputs `dout[DATA_WIDTH-1:0]`, `full`, `empty`, `almost_full`, `almost_empty`, `occupancy[ADDR_WIDTH:0]`.
- **`synchronizer` (`clk`, `rst_n`):** Parameterized `WIDTH=5`, `STAGES=2`. Inputs `din[WIDTH-1:0]`; output `dout[WIDTH-1:0]`, clocked solely in the destination clock domain.
- **`async_fifo`:**
  - `wr_clk` / `wr_rst_n` domain: `wr_en`, `din[DATA_WIDTH-1:0]`, `full`, `almost_full`, `wr_occupancy[ADDR_WIDTH:0]`.
  - `rd_clk` / `rd_rst_n` domain: `rd_en`, `dout[DATA_WIDTH-1:0]`, `empty`, `almost_empty`, `rd_occupancy[ADDR_WIDTH:0]`.
- **`apb_fifo_slave` (`PCLK`, `PRESETn`):** Parameterized with `ADDR_WIDTH=8`, `DATA_WIDTH=32` (APB bus), `FIFO_DATA_WIDTH=8`, `FIFO_DEPTH=16`, `IP_ID_VER=16'h0701`, and `localparam FIFO_ADDR_WIDTH=$clog2(FIFO_DEPTH)`. Ports include APB4 (`PSEL`, `PENABLE`, `PREADY`, `PADDR[7:0]`, `PWRITE`, `PWDATA[31:0]`, `PRDATA[31:0]`, `PSLVERR`), `PCLK`-domain Sync FIFO status, `wr_clk`-domain Async write status, `rd_clk`-domain Async read status + checker ports, and `ctrl_reg[31:0]` (`PCLK`-synchronous; cross-domain consumers in `wr_clk`/`rd_clk` MUST 2-FF synchronize used control bits).

### 3.3 Reset Strategy
Every leaf module implements active-low asynchronous assertion and synchronous deassertion (`always_ff @(posedge clk or negedge rst_n)`). In `top_module`, `raw_rst_n = KEY[0] & pll_locked` feeds three independent 2-FF reset synchronizers generating `sys_rst_n` (`CLOCK_50`), `wr_rst_n` (`wr_clk`), and `rd_rst_n` (`rd_clk`). On reset, pointers and occupancy clear to `'0`, `dout` clears to `'0`, `empty` and `almost_empty` assert `1`, and `full` and `almost_full` clear to `0`. For `apb_fifo_slave`'s CDC snapshot bridge, `PRESETn`, `wr_rst_n`, and `rd_rst_n` MUST assert together whenever resetting the bridge.

### 3.4 Frozen Behavioral Rules
1. **Accepted Operations & Overflow/Underflow Protection:** `write_accepted = wr_en && !full`; `read_accepted = rd_en && !empty`. Writes when `full == 1` and reads when `empty == 1` are ignored without modifying pointers, memory, or occupancy; `dout` holds its previous value when idle or empty.
2. **Read Latency:** **1 clock cycle** synchronous registered `dout` (`dout <= mem[rd_addr]` on `read_accepted`). Downstream logic (`data_checker` and scoreboards) samples `dout` one cycle after `read_accepted`.
3. **Simultaneous Read/Write (`sync_fifo`):** When `!full && !empty`, both write and read execute and `occupancy` stays unchanged. When `empty == 1`, only write is accepted (`occupancy` becomes `1`). When `full == 1`, write is blocked (`!full` is false) and read drains one entry (`occupancy` becomes `FIFO_DEPTH - 1`).
4. **Threshold Comparisons:** `almost_full = (occ >= ALMOST_FULL_THRESHOLD)` and `almost_empty = (occ <= ALMOST_EMPTY_THRESHOLD)` consistently across Sync FIFO, Async FIFO, APB registers, assertions, and documentation.
5. **Async Gray Pointers & Occupancy Semantics:** Binary pointers convert via `gray = bin ^ (bin >> 1)` and are registered before crossing via `synchronizer`. In `wr_clk`, `full_next` checks inverted top two Gray bits and identical lower bits against `rd_gray_sync`, while `wr_occupancy <= wr_bin_next - gray2bin(rd_gray_sync)` (registered conservative upper bound). In `rd_clk`, `empty_next = (rd_gray_next == wr_gray_sync)` and `rd_occupancy <= gray2bin(wr_gray_sync) - rd_bin_next` (registered conservative lower bound). Thus, under active traffic, `rd_occupancy <= true_occupancy <= wr_occupancy` always holds without dual-clocked counters.

---

## 4. APB4 Register Map and Safe CDC Mechanism

### 4.1 Register Map (`PCLK` Domain, 8-Bit Byte Offsets)

| Offset | Register | Access | Origin | Reset Value | Description |
|---|---|---|---|---|---|
| `0x00` | `SYNC_STATUS` | RO | Guide §7.3 / R3 | `0x0000_000A` | `[0]=full, [1]=empty, [2]=almost_full, [3]=almost_empty` |
| `0x04` | `SYNC_COUNT` | RO | Guide §7.3 / R3 | `0x0000_0000` | `[ADDR_WIDTH:0]=sync_occupancy` |
| `0x08` | `ASYNC_STATUS` | RO | Guide §7.3 / R3 | `0x0000_000A` | `[0]=wr_full, [1]=rd_empty, [2]=wr_almost_full, [3]=rd_almost_empty` (CDC) |
| `0x0C` | `ASYNC_WR_COUNT` | RO | Guide §7.3 / R3 | `0x0000_0000` | `[ADDR_WIDTH:0]=wr_occupancy` (CDC from `wr_clk`) |
| `0x10` | `ASYNC_RD_COUNT` | RO | Guide §7.3 / R3 | `0x0000_0000` | `[ADDR_WIDTH:0]=rd_occupancy` (CDC from `rd_clk`) |
| `0x14` | `CONTROL` | RW | Guide §7.3 | `0x0000_0000` | `[0]=demo_enable, [1]=soft_reset, [2]=pattern_mode` |
| `0x18` | `ERROR_COUNT` | RO | Guide §7.3 | `0x0000_0000` | `[31:0]=checker error_count` (CDC from `rd_clk`) |
| `0x1C` | `FIFO_INFO` | RO | Agent Addition | `{IP_ID_VER, FIFO_DEPTH[7:0], FIFO_DATA_WIDTH[7:0]}` | Static IP ID (`0x0701`) & configured dimensions (`0x0701_1008` default) |
| `0x20` | `DEMO_STATUS` | RO | Agent Addition | `0x0000_0000` | `[0]=test_running, [1]=test_pass, [2]=test_fail` (CDC from `rd_clk`) |

### 4.2 Toggle-Handshake CDC Snapshot & Error Policy
To prevent torn multi-bit reads when `PCLK` reads `wr_occupancy`, `rd_occupancy`, `ASYNC_STATUS`, or `ERROR_COUNT`, `apb_fifo_slave` implements two autonomous 4-phase toggle-handshake bridges (`PCLK <-> wr_clk` and `PCLK <-> rd_clk`) using `rtl/synchronizer.sv` for single-bit `req`/`ack` signals. To prevent Cycle-1 clobber of `ASYNC_STATUS = 0xA` when `rd_clk` is slow, stopped, or still in reset, `req_tgl_pclk` resets to `1'b1` while `ack_tgl_src`/`ack_synced_pclk` reset to `1'b0`, `rd_snap_hold` resets to the empty state (`async_empty=1, async_almost_empty=1, async_rd_occupancy=0, test_*=0, error_count=0`), and `wr_snap_hold` resets to `0`. Each source domain captures its local bundle when `req_sync != ack` and toggles `ack`; `PCLK` latches `*_snap_hold` into `*_shadow` once `req == ack_sync` before flipping `req`. `PRESETn`, `wr_rst_n`, and `rd_rst_n` MUST co-assert when resetting the bridge. `PREADY` stays `1'b1` (zero wait states, deadlock-free). `PSLVERR = 1'b0` in `IDLE`/`SETUP`; unmapped/unaligned `PADDR` or RO writes assert `PSLVERR = 1'b1` during `ACCESS` (`PSEL && PENABLE`), return `PRDATA = 32'h0`, and protect all registers.

---

## 5. Control Flows and FSM Architecture

1. **APB4 Slave FSM (`PCLK`):** Transitions `IDLE` (`PSEL=0`) -> `SETUP` (`PSEL=1, PENABLE=0`) -> `ACCESS` (`PSEL=1, PENABLE=1`, completing in 1 cycle with `PREADY=1`). `PSLVERR = 1'b0` during `IDLE` and `SETUP`; `PRDATA` and `PSLVERR` are registered during `SETUP` (`PSEL && !PENABLE`) or driven combinationally during `ACCESS` (`PSEL && PENABLE`), never registered on `PSEL && PENABLE`.
2. **Pattern Generator FSM (`wr_clk`):** `PG_IDLE` waits for 2-FF synchronized `enable`. In `PG_RUN`, `wr_en = !full` (unless write-throttle `SW[3]` is active). Mode `0` outputs an incrementing counter; mode `1` emits seed `8'hA5` first and advances on each accepted write via 8-bit Fibonacci LFSR (`fb = lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]; lfsr_next = {lfsr[6:0], fb}`, replicated/truncated if `DATA_WIDTH != 8`). `din` and `wr_count` advance **exclusively** on `wr_en && !full`.
3. **Data Checker Pipeline (`rd_clk`):** Drives `rd_en = enable && !empty` (unless read-stall `SW[2]` is active) and registers `rd_valid_d1 <= rd_en && !empty` to match 1-cycle `dout` latency. Whenever `rd_valid_d1 == 1` — **regardless of `enable` deassertion on that cycle** — `dout` is checked against the mirrored sequence so no in-flight word is ever dropped; mismatches increment `error_count` and latch `test_fail`, whereas `rd_count >= PASS_MIN_COUNT` with `error_count == 0` asserts `test_pass`.

---

## 6. Verification Plan

All testbenches compile and run on **Icarus Verilog 12.0 (`iverilog -g2012` + `vvp`)** with procedural clocked assertions (`always @(posedge clk)`), independent SystemVerilog queue scoreboards (`expected_q[$]`), functional coverage summaries, logs (`testbench/logs/`), VCD waveforms (`testbench/waves/`), and automatic `TEST PASSED` / `TEST FAILED` exit codes.

| Testbench | Directed Coverage | Randomized & Stress Target | Key Assertions |
|---|---|---|---|
| `tb_sync_fifo.sv` | `TC01`–`TC12` (reset, 1-write, fill, 1-read, drain, overflow, underflow, simultaneous R/W, random wr/rd bursts, exact `almost_full`/`almost_empty` boundaries, multi-wrap + mid-op reset) | **>= 10,000** cycles across 80/20, 50/50, and 20/80 R/W duty ratios | No write-when-full acceptance, no read-when-empty acceptance, `0 <= occ <= DEPTH`, exact flag equivalence |
| `tb_async_fifo.sv` | Full/empty/almost transitions, overflow/underflow, multi-wraparound, reset recovery | **>= 10,000** accepted txns **per clock profile**: `100 -> 37.037 MHz`, `37.037 -> 100 MHz`, `100 -> 100 MHz` phase-shifted | Gray 1-bit transition invariant, `rd_occ <= true_occ <= wr_occ`, zero scoreboard loss/dup/reorder |
| `tb_apb_fifo_slave.sv` | Reset values, SETUP/ACCESS timing, `0x00`–`0x20` readback, `CONTROL` RW, invalid addr & RO-write `PSLVERR` | **>= 2,000** APB txns concurrent with active Sync & Async FIFO traffic | Exact APB4 protocol timing, coherent CDC snapshots, `PSLVERR=1` & `PRDATA=0` on errors |
| `tb_top.sv` | PLL-lock reset release, counter/LFSR modes, read-stall (`SW[2]`) & write-throttle (`SW[3]`) flag observation | **>= 2,000** end-to-end pattern words | `data_checker` `error_count == 0`, `test_pass == 1` |
| `testbench/e2e/` | Opaque-box Tiers 1–4 (smoke, multi-parameter `DATA_WIDTH=16/32`, `FIFO_DEPTH=8/32`, system integration, stress) + Tier 5 adversarial corner cases | Multi-config stress suite | 100% contract compliance |

---

## 7. DE2-115 FPGA Demonstration Plan

Target device is Intel/Altera **Cyclone IV E `EP4CE115F29C7`** under `fpga/` (`topic7_fifo_de2_115.qpf`, `.qsf`, `.sdc`, `constraints/DE2_115.qsf_assignments.tcl`). `CLOCK_50` (`PIN_Y2`, `3.3-V LVTTL`) feeds `ALTPLL` (`c0 = 100.000 MHz`, `c1 = 37.037 MHz`). All pin locations and I/O standards derive strictly from `DE2_115_pin_assignments.csv`, explicitly preserving the mixed-bank boundary on `HEX3` (`HEX3[1:0]` at `2.5 V`, `HEX3[6:2]` at `3.3-V LVTTL`).

- **Controls:** `KEY[0]` global reset, `KEY[1]` demo restart, `KEY[3]` display freeze; `SW[0]` run enable, `SW[1]` counter/LFSR mode, `SW[2]` read stall (demonstrates `full`/`almost_full`), `SW[3]` write throttle (demonstrates `empty`/`almost_empty`).
- **Indicators (CDC-synced to `CLOCK_50`):** `LEDR[7:0]` maps `full`, `empty`, `almost_full`, `almost_empty`, `test_running`, `error_detected`, `test_pass`, `test_fail`; `LEDR[17:8]` displays `rd_occupancy` and `wr_occupancy`; `LEDG[4:0]` displays `pll_locked`, `test_pass`, `test_running`, and domain heartbeats; `HEX1:0` shows `error_count[7:0]`, `HEX3:2` shows `wr_occupancy`, `HEX5:4` shows `rd_occupancy`, and `HEX7:6` shows `rd_count[7:0]`.

Because Phase 0 workspace inspection (`jtagconfig`) confirmed no physical DE2-115 hardware is connected, full Quartus Prime 24.1std.0 compilation, TimeQuest timing analysis, `.sof` generation, and `tb_top.sv` simulation will be executed and verified, while live JTAG programming and SignalTap capture will be explicitly documented as unverified without attached hardware unless a board is connected later.
