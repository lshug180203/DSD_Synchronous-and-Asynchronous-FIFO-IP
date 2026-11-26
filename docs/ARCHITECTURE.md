# System Architecture (`docs/ARCHITECTURE.md`)

**Project:** DSD Midterm Project — Topic 7: Synchronous and Asynchronous FIFO IP  
**Author:** Agent 1 — Architecture & Specification Lead  
**Status:** Verified M1–M7 Baseline (Frozen Interfaces Preserved)

---

## 1. Architectural Overview

The Topic 7 FIFO IP system consists of three core IP blocks (`sync_fifo`, `async_fifo` with `synchronizer`, and `apb_fifo_slave`) plus a Terasic DE2-115 FPGA hardware demonstration wrapper (`pattern_generator`, `data_checker`, `top_module`, and `ALTPLL`).

```
                      +-----------------------------------+
                      |        DE2-115 CLOCK_50 (50MHz)   |
                      +-----------------+-----------------+
                                        |
                                  +-----v-----+
                                  |  ALTPLL   |---> locked
                                  +--+-----+--+
                        wr_clk (100MHz)    rd_clk (37.037MHz)
                               |                |
        +----------------------+                +----------------------+
        |   wr_rst_n (2FF sync)                 rd_rst_n (2FF sync)    |
        v                                                              v
+-------------------+    wr_en, din[7:0]     +--------------------+  dout[7:0]   +------------------+
| pattern_generator |----------------------->|     async_fifo     |------------->|   data_checker   |
+-------------------+  <--- full, almost_full|                    |<-------------| rd_en            |
                                             |  wr_gray -> 2FF -> rd_clk         | error_count[31:0]|
                                             |  rd_gray -> 2FF -> wr_clk         | pass/fail/run    |
                                             +---+------------+---+              +--------+---------+
                                                 |            |                           |
                    wr_clk domain flags/wr_occ --+            +-- rd_clk domain flags/occ-+
                                                 |            |
                                                 v            v
+-------------------+  sync flags/occ (PCLK) +--------------------+
|     sync_fifo     |----------------------->|   apb_fifo_slave   |<===> APB4 Bus (PCLK, PRESETn)
|   (PCLK domain)   |                        | (Toggle-Handshake  |      PSEL, PENABLE, PREADY,
+-------------------+                        |  CDC Snapshots)    |      PADDR, PWRITE, PRDATA, PSLVERR
                                             +--------------------+
```

> **Instantiation Boundary Note:** `rtl/top_module.sv` instantiates the FPGA hardware demonstration chain (`altpll_fifo -> pattern_generator -> async_fifo -> data_checker`) with DE2-115 I/O and display CDC bridges. `rtl/sync_fifo.sv` and `rtl/apb_fifo_slave.sv` are compiled cleanly in `fpga/topic7_fifo_de2_115.qsf` (`Found entity 1`) and are verified standalone and integrated in `testbench/tb_sync_fifo.sv`, `testbench/tb_apb_fifo_slave.sv`, and `testbench/e2e/` Tiers 1–5.

---

## 2. Core Component Breakdown

### 2.1 Synchronous FIFO (`rtl/sync_fifo.sv`)
- **Domain:** Single clock (`clk`), active-low reset (`rst_n`).
- **Storage & Pointers:** `logic [DATA_WIDTH-1:0] mem [0:FIFO_DEPTH-1]` indexed by `[ADDR_WIDTH-1:0]` of `(ADDR_WIDTH+1)`-bit `wr_ptr` and `rd_ptr`. For general `FIFO_DEPTH >= 2` (including non-power-of-2 depths), pointers use modulo-`FIFO_DEPTH` wrap (`ptr[ADDR_WIDTH-1:0] == FIFO_DEPTH - 1 ? {~ptr[ADDR_WIDTH], {ADDR_WIDTH{1'b0}}} : ptr + 1'b1`).
- **Operation Rules:**
  - `write_accepted = wr_en && !full`
  - `read_accepted  = rd_en && !empty`
  - 1-cycle registered `dout` (`dout <= mem[rd_addr]` on `read_accepted`; resets to `'0`; holds last value when idle or empty).
  - Simultaneous `write_accepted && read_accepted` updates both memory and pointers while preserving `occupancy`.
- **Flags:** Combinational/registered-derived consistency from `occupancy`: `full = (occupancy == FIFO_DEPTH)`, `empty = (occupancy == 0)`, `almost_full = (occupancy >= ALMOST_FULL_THRESHOLD)`, `almost_empty = (occupancy <= ALMOST_EMPTY_THRESHOLD)`.

### 2.2 2-FF Synchronizer (`rtl/synchronizer.sv`) & Asynchronous FIFO (`rtl/async_fifo.sv`)
- **Clock Domain Isolation:** Strict separation into `wr_clk` (`wr_rst_n`) and `rd_clk` (`rd_rst_n`) domains. Storage array is dual-port (written exclusively on `posedge wr_clk`, read exclusively on `posedge rd_clk`).
- **Gray-Code Pointer Crossing:**
  - `wr_bin` (`ADDR_WIDTH+1` bits) converts to `wr_gray = wr_bin ^ (wr_bin >> 1)` and is registered in `wr_clk` before crossing to `rd_clk` via a 2-FF `synchronizer`.
  - `rd_bin` (`ADDR_WIDTH+1` bits) converts to `rd_gray = rd_bin ^ (rd_bin >> 1)` and is registered in `rd_clk` before crossing to `wr_clk` via a 2-FF `synchronizer`.
  - Because adjacent Gray codes differ by at most 1 bit (including wrap-around for power-of-2 `FIFO_DEPTH`), metastability on a single changing bit resolves cleanly to either the old pointer or the new pointer—never a corrupt hybrid address.
- **Full & Empty Detection:**
  - `full` (`wr_clk`): `(wr_gray_next[ADDR_WIDTH:ADDR_WIDTH-1] == ~rd_gray_sync[ADDR_WIDTH:ADDR_WIDTH-1]) && (wr_gray_next[ADDR_WIDTH-2:0] == rd_gray_sync[ADDR_WIDTH-2:0])`.
  - `empty` (`rd_clk`): `(rd_gray_next == wr_gray_sync)`.
- **Domain-Local Occupancy Counters:**
  - `wr_occupancy` (`wr_clk`): registered `wr_occupancy <= wr_bin_next - gray2bin(rd_gray_sync)` on `posedge wr_clk` -> drives `almost_full = (wr_occupancy >= ALMOST_FULL_THRESHOLD)` and preserves cycle-exact `full == (wr_occupancy == FIFO_DEPTH)`.
  - `rd_occupancy` (`rd_clk`): registered `rd_occupancy <= gray2bin(wr_gray_sync) - rd_bin_next` on `posedge rd_clk` -> drives `almost_empty = (rd_occupancy <= ALMOST_EMPTY_THRESHOLD)` and preserves cycle-exact `empty == (rd_occupancy == 0)`.

### 2.3 APB4 Status Slave & Safe CDC (`rtl/apb_fifo_slave.sv`)
- **APB4 State Machine (`PCLK`, `PRESETn`):**
  - `IDLE` (`PSEL=0, PENABLE=0`) -> `SETUP` (`PSEL=1, PENABLE=0`) -> `ACCESS` (`PSEL=1, PENABLE=1`).
  - Zero-wait-state completion (`PREADY = 1'b1`) backed by `PCLK`-domain shadow registers. `PSLVERR = 1'b0` during `IDLE` and `SETUP`; `PRDATA` and `PSLVERR` are registered during `SETUP` (`PSEL && !PENABLE`) or driven combinationally during `ACCESS` (`PSEL && PENABLE`), never registered on `PSEL && PENABLE`.
- **Toggle-Handshake Snapshot CDC:**
  - Independent `PCLK <-> wr_clk` and `PCLK <-> rd_clk` 4-phase toggle-handshakes transfer multi-bit status/occupancy bundles atomically into `PCLK` shadow registers without ever sampling asynchronous multi-bit buses directly.
  - To prevent Cycle-1 clobber of `ASYNC_STATUS = 0xA` if `rd_clk` is slow, stopped, or still in reset, `req_tgl_pclk` resets to `1'b1` (while `ack_tgl_src <= 1'b0` and `ack_synced_pclk <= 1'b0`), `rd_snap_hold` resets to the empty vector (`async_empty=1, async_almost_empty=1, async_rd_occupancy=0, test_*=0, error_count=0`), and `wr_snap_hold` resets to (`async_full=0, async_almost_full=0, async_wr_occupancy=0`).
  - **CDC Bridge Co-Reset Rule:** `PRESETn`, `wr_rst_n`, and `rd_rst_n` into `apb_fifo_slave` MUST assert together whenever resetting the CDC snapshot bridge.
- **Error Handling:** Unmapped `PADDR`, unaligned `PADDR[1:0] != 2'b00`, or `PWRITE=1` targeting RO registers asserts `PSLVERR = 1'b1` in `ACCESS`, drives `PRDATA = 32'h0`, and leaves all state unaltered. (`PSLVERR = 1'b0` in `IDLE` and `SETUP`.)

### 2.4 Terasic DE2-115 FPGA Demo (`rtl/pattern_generator.sv`, `data_checker.sv`, `top_module.sv`)
- `ALTPLL` (`fpga/ip/altpll_fifo.v`) converts `CLOCK_50` (`PIN_Y2`, 50 MHz) into `wr_clk` (`100.000 MHz`) and `rd_clk` (`37.037 MHz`) + `pll_locked`.
- Three independent 2-FF reset synchronizers gate release on `KEY[0] & pll_locked` per domain (`sys_rst_n`, `wr_rst_n`, `rd_rst_n`), alongside synchronized soft-clear (`KEY[1]`), HEX freeze (`KEY[3]`), and control switches (`SW[3:0]`; `KEY[2]` and `SW[17:4]` are pinned/reserved).
- `pattern_generator` (`wr_clk`) feeds incrementing or `8'hA5`-seeded Fibonacci LFSR test patterns into `async_fifo`; `data_checker` (`rd_clk`) pipelines `rd_valid_d1` to match 1-cycle `dout` latency, counts verified words (`rd_count`) and mismatches (`error_count`), and outputs `test_running`/`test_pass`/`test_fail`.
- `top_module.sv` implements a verified dual-mechanism CDC architecture into `CLOCK_50` before driving `LEDR[17:0]`, `LEDG[8:0]`, and active-low `HEX0`–`HEX7`:
  1. **Dual 4-phase toggle-handshake display bridges** (`wr_clk -> CLOCK_50` and `rd_clk -> CLOCK_50`, using Cycle-1 `req=1` vs. `ack=0` clobber prevention and empty-initialized reset vectors) transfer `full`, `almost_full`, `wr_occupancy`, `empty`, `almost_empty`, `rd_occupancy`, `error_count`, `test_running`, `test_pass`, and `test_fail` atomically to `LEDR[17:0]`, `LEDG[2:1]`, and `HEX0`–`HEX5`.
  2. **Gray-code 2-FF `synchronizer` bridge (`bin2gray8 -> u_rd_cnt_sync -> gray2bin8`)** transfers `dc_rd_count[7:0]` into `CLOCK_50` for `HEX7:HEX6`, eliminating `20 ns / 27 ns` LCM harmonic digit skips (`ISS-013`).
  3. **Single-bit 2-FF `synchronizer`s** transfer `wr_clk`/`rd_clk` heartbeat toggles (`HB_BIT=4`) to `LEDG[3:4]` (`LEDG[8:5] = 4'b0000`) and synchronize `SW[3:0]`, `KEY[1]`, and `KEY[3]` (`KEY[3]=0` freezes `HEX0`–`HEX7` while `LEDR`/`LEDG` update live; `KEY[0]=0` overrides all).
