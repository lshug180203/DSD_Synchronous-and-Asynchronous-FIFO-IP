# Deliverable D6: Presentation — Topic 7 Synchronous and Asynchronous FIFO IP (Terasic DE2-115)

**Project:** DSD Midterm Project — Topic 7: Synchronous & Asynchronous FIFO IP  
**Target Platform:** Terasic DE2-115 (`Intel/Altera Cyclone IV E`, `EP4CE115F29C7`)  
**Total Slides:** `18` (`Slide 1` – `Slide 18`, strictly within `15–20` slides)  
**Pacing:** **`14m 40s`** Talk/Walkthrough + **`5m 00s`** Q&A Preparation (**~20 minutes total**)  
**Verification Basis:** Icarus Verilog `12.0` (`4/4` Unit/Integ TBs + `190/190` E2E Tiers 1–5, `0` warnings), Quartus Prime `24.1std.0` Fit & STA (`timing_met = true`)  

---

## Presentation Time-Budget Summary

| Slide(s) | Topic | Time | Cumulative |
|---:|---|---:|---:|
| **1** | Title & Agenda | `0:30` | `0:30` |
| **2** | Problem Statement & Requirement Provenance | `0:45` | `1:15` |
| **3** | System Architecture & Clock Domains | `1:00` | `2:15` |
| **4** | Synchronous FIFO Microarchitecture (`sync_fifo.sv`) | `0:50` | `3:05` |
| **5** | Asynchronous FIFO & Gray-Code CDC (`async_fifo.sv`) | `1:15` | `4:20` |
| **6** | APB4 Status Slave & Register Map (`0x00`–`0x20`) | `0:50` | `5:10` |
| **7** | Safe APB CDC: 4-Phase Toggle-Handshake & Cycle-1 `0xA` Fix | `1:00` | `6:10` |
| **8** | DE2-115 Demo Chain (`pattern_generator`, `data_checker`, `top_module`) | `0:50` | `7:00` |
| **9** | Case Study: Fixing the `HEX6` LCM Harmonic Skip (`ISS-013`) | `0:45` | `7:45` |
| **10** | Verification Methodology & Tooling | `0:45` | `8:30` |
| **11** | Unit & Integration Testbench Results (`4/4` `TEST PASSED`) | `1:00` | `9:30` |
| **12** | 5-Tier Opaque-Box E2E & Adversarial Hardening (`190/190 PASS`) | `1:00` | `10:30` |
| **13** | DE2-115 Pin Engineering & `HEX3` Mixed-Bank Solution | `0:45` | `11:15` |
| **14** | Quartus Prime `24.1std.0` Fit & Targeted SDC Strategy | `0:55` | `12:10` |
| **15** | Multi-Corner STA & Metastability Results | `0:55` | `13:05` |
| **16** | Hardware Readiness & Honest Verification Boundaries | `0:45` | `13:50` |
| **17** | Interactive Demo Plan & Key Engineering Takeaways | `0:50` | `14:40` |
| **18** | Q&A Preparation Bank (8 Guide §16.1 + 6 Verifier Probes) | `5:00` Q&A | `19:40` |

---

## Slide 1 — Title & Agenda (0:30)

**Synchronous & Asynchronous FIFO IP with AMBA APB4 Interface and DE2-115 Implementation**

- **Three Core Deliverables:**
  1. **Synthesizable Original RTL (`rtl/*.sv`):** `sync_fifo`, `synchronizer`, `async_fifo`, `apb_fifo_slave`, plus DE2-115 demo chain (`pattern_generator`, `data_checker`, `top_module`).
  2. **Self-Checking Verification (`testbench/`):** `4` multi-config unit/integration testbenches + `5`-tier `190/190` opaque-box E2E suite (`0` warnings, Forensic Audit `CLEAN`).
  3. **DE2-115 FPGA Integration (`fpga/`):** Quartus Prime `24.1std.0` Fit (`389` LEs, `1` M9K, `1` PLL, `106/106` CSV pins) & multi-corner TimeQuest STA (`WNS = 5.202 ns`, `WHS = 0.164 ns`).
- **Agenda:** Architecture & CDC Theory -> APB4 & Demo RTL -> Multi-Tier Verification -> Quartus Closure & Hardware Boundaries -> Q&A.

### Speaker Notes (0:30)
> Welcome to our Topic 7 DSD Midterm presentation on Synchronous and Asynchronous FIFO IP. Our design delivers three pillars: original synthesizable SystemVerilog IP—zero vendor FIFO IP or open-source core copies—comprehensive self-checking verification with 190 opaque-box E2E tests, and full Quartus Prime synthesis, fitting, and multi-corner timing closure targeting the Terasic DE2-115 board. Let's start with requirement provenance.

---

## Slide 2 — Problem Statement & Requirement Provenance (0:45)

- **Engineering Challenge:** Absorb burst mismatches (`sync_fifo`), bridge unrelated clocks safely (`async_fifo` without metastability/pointer tearing), and expose live status to software (`apb_fifo_slave`).
- **Strict Governance Distinction (`R1` / Topic 7 Guide):**

| Category | Scope in Topic 7 Project |
|---|---|
| **Mandatory (`M-01`–`M-06`)** | Parameterized `sync_fifo` & `async_fifo` (Gray + 2-FF sync + isolated occupancies), APB4 slave with safe CDC, self-checking queue-scoreboard/assertion TBs, DE2-115 PLL demo + `.qpf`/`.qsf`/`.sdc`/CSV pins, English `D1`–`D6`. |
| **Guide Suggestions (`G-01`–`G-06`)** | `AF=14`/`AE=2` for `DEPTH=16`, `0x00`–`0x18` APB offsets, `LEDR[7:0]` layout, `TC01`–`TC10` + `100/~37 MHz` example, 10-phase workflow. |
| **Agent Improvements (`A-01`–`A-08`)** | Dual 4-phase toggle CDC + Cycle-1 `0xA` fix, `HEX6` Gray bridge, `0x1C FIFO_INFO`/`0x20 DEMO_STATUS`, modulo wrap (`>=2`), `rd_valid_d1` stall safety, targeted `set_max_skew` SDC, `HEX3` split-bank Tcl, Tier 5 adversarial E2E. |
| **Excluded Stretch (`R6`)** | FWFT mode & standalone MTBF report excluded per `R6` (Quartus STA MTBF cited factually only). |

### Speaker Notes (0:45)
> Following Requirement R1, we cleanly separate non-negotiable prompt requirements from Guide examples and our own engineering improvements. Every core FIFO requirement—from Gray-coded pointers and domain-isolated occupancies to APB4 safe CDC and self-checking queue scoreboards—is implemented in original RTL. Optional stretch goals like FWFT and a standalone MTBF report are explicitly excluded per R6, while our engineering enhancements harden CDC reset safety, display integrity, and timing closure.

---

## Slide 3 — System Architecture & Clock Domains (1:00)

```
                     CLOCK_50 (PIN_Y2, 50 MHz)
                                 |
                           [ altpll_fifo ] ---> pll_locked
                           /             \
              wr_clk (100.0 MHz)       rd_clk (37.037 MHz, 50*20/27)
                     |                           |
                     v                           v
          +-------------------+       +-------------------+       +------------------+
          | pattern_generator |------>|    async_fifo     |------>|   data_checker   |
          | Counter / 8'hA5   |       |  (1x M9K, 16x8)   |       | rd_valid_d1      |
          +-------------------+       +----+---------+----+       +--------+---------+
                                           |         |                     |
                                 wr_clk ---+         +--- rd_clk ----------+
                                           v         v
          +-------------------+       +-------------------+       +------------------+
          |     sync_fifo     |------>|  apb_fifo_slave   |       | top_module CDC   |
          |   (PCLK domain)   |       | (PCLK, 0x00..0x20)|       | LEDR, LEDG, HEX  |
          +-------------------+       +-------------------+       +------------------+
```

- **Frozen Global Defaults:** `DATA_WIDTH=8`, `FIFO_DEPTH=16`, `AF=14`, `AE=2`, `ADDR_WIDTH=4`, `PASS_MIN_COUNT=256`.
- **Reset Strategy:** Active-low async assert / sync deassert; 3 independent 2-FF reset syncs gated by `KEY[0] & pll_locked`.
- **Integration Boundary:** `top_module.sv` drives the DE2-115 demo chain; `sync_fifo` & `apb_fifo_slave` compile in `.qsf` and are verified standalone/integrated in Unit & E2E TBs.

### Speaker Notes (1:00)
> This diagram shows our four clock domains: CLOCK_50 at 50 MHz, ALTPLL-generated wr_clk at 100 MHz, rd_clk at 37.037 MHz via an exact 20/27 PLL ratio, and PCLK for the APB4 slave and synchronous FIFO. Every leaf module uses active-low asynchronous reset assertion with synchronous deassertion, and top_module passes KEY[0] AND pll_locked through three independent 2-FF reset synchronizers. Note that while the DE2-115 board demo instantiates the async demo chain, both sync_fifo and apb_fifo_slave are compiled in Quartus and thoroughly verified in unit and E2E simulation.

---

## Slide 4 — Synchronous FIFO Microarchitecture (`sync_fifo.sv`) (0:50)

- **Single-Clock Architecture (`clk`, `rst_n`):**
  - `mem[0:FIFO_DEPTH-1]` indexed by `[ADDR_WIDTH-1:0]`; extra MSB `[ADDR_WIDTH]` tracks wrap-around lap parity.
  - **Modulo-`FIFO_DEPTH` Wrap (`A-05` / `ISS-009`):** Wraps at `FIFO_DEPTH - 1`, supporting both power-of-2 and non-power-of-2 depths (`8x6`, `8x10`, `5x3`, `24x255`).
- **Accepted Operations & Protection:**
  - `write_accepted = wr_en && !full` | `read_accepted = rd_en && !empty`.
  - Overflow writes and underflow reads are blocked; `dout` registers `mem[rd_addr]` (1-cycle latency) and holds value when idle/empty.
- **Simultaneous R/W (`wr_en && rd_en`) Policy:**
  - `!full && !empty`: both execute, `occupancy` unchanged.
  - `empty == 1`: write accepted, read blocked, `occupancy -> 1`.
  - `full == 1`: conservative blocking (`write_accepted=0`, `read_accepted=1`), `occupancy -> FIFO_DEPTH - 1`.

### Speaker Notes (0:50)
> Our synchronous FIFO uses an explicit occupancy counter and modulo-FIFO_DEPTH pointer wrap so it works cleanly for any depth >= 2, including non-power-of-2 depths like 6, 10, 3, and 255. Reads have a clean 1-cycle registered latency. Under simultaneous read and write, mid-fill operations preserve occupancy, empty blocks the read, and full enforces a conservative policy that blocks the incoming write while draining one word. All four flags derive combinationally from the registered occupancy counter for glitch-free consistency.

---

## Slide 5 — Asynchronous FIFO & Gray-Code CDC (`async_fifo.sv`) (1:15)

- **Why Binary Fails:** Multi-bit transitions (e.g., `5'b01111 -> 5'b10000`) suffer routing skew -> **pointer tearing** and phantom full/empty states.
- **Gray-Code Single-Bit Invariant (`b ^ (b >> 1)`):**
  - Registered `wr_gray` / `rd_gray` flip **at most 1 bit** per step (requires power-of-2 `FIFO_DEPTH >= 4`).
  - Cross via two dedicated `synchronizer` instances (`STAGES=2`, `ALTERA_RESERVED_QIS` / `ASYNC_REG`, zero combo).
- **Cummings Flag Logic & Dual-Port M9K RAM:**
  - `full_next` (`wr_clk`): top 2 Gray bits inverted, lower `[ADDR_WIDTH-2:0]` equal vs. `rd_gray_sync`.
  - `empty_next` (`rd_clk`): `rd_gray_next == wr_gray_sync`.
  - Unreset `mem` infers `1` Cyclone IV E `M9K` block (`altsyncram`).
- **Domain-Isolated Occupancy Invariant:**
  - `wr_occ <= wr_bin_next - gray2bin(rd_gray_sync)` | `rd_occ <= gray2bin(wr_gray_sync) - rd_bin_next`.
  - Under active traffic: **`rd_occupancy <= true_occupancy <= wr_occupancy`** (converges to equality after 3 idle cycles).

### Speaker Notes (1:15)
> In async_fifo, passing binary pointers across unrelated clocks fails when multiple bits switch at once under routing skew. Instead, we register Gray-coded pointers in their source clock domains before crossing through two 2-FF synchronizers protected with Quartus synchronization attributes. Requiring power-of-2 depth >= 4 guarantees single-bit Gray wrap-around. Because a single counter cannot be clocked by two domains, wr_occupancy and rd_occupancy are computed locally from synchronized remote pointers. Since 2-FF syncs lag by 2 to 3 cycles, wr_occupancy is a conservative upper bound and rd_occupancy is a conservative lower bound—preventing both overflow and underflow.

---

## Slide 6 — APB4 Status Slave & Register Map (`0x00`–`0x20`) (0:50)

- **AMBA APB4 Protocol (`PCLK`, `PRESETn`):**
  - Zero-wait-state **`PREADY = 1'b1`** (deadlock-free via `PCLK` shadow registers).
  - `PRDATA` & `PSLVERR` latched on `SETUP` (`PSEL && !PENABLE`); **`PSLVERR = 0`** in `IDLE`/`SETUP`, **`PSLVERR = 1`** in `ACCESS` on unaligned `PADDR[1:0]!=0`, unmapped addresses, or writes to any of the 8 RO registers.

| Offset | Register | Access | Reset | Content / Improvement (`0x1C`, `0x20`) |
|---|---|---|---|---|
| `0x00` | `SYNC_STATUS` | RO | `0xA` | `{almost_empty, almost_full, empty, full}` (`PCLK`) |
| `0x04` | `SYNC_COUNT` | RO | `0x0` | `sync_occupancy[FIFO_ADDR_WIDTH:0]` (`PCLK`) |
| `0x08` | `ASYNC_STATUS` | RO | `0xA` | `{rd_ae, wr_af, rd_empty, wr_full}` (CDC shadows) |
| `0x0C` / `0x10` | `ASYNC_WR/RD_COUNT` | RO | `0x0` | Domain-local async occupancies (CDC snapshots) |
| `0x14` | `CONTROL` | RW | `0x0` | `[2:0] = {mode, soft_rst, enable}` (`[31:3]` masked `0`) |
| `0x18` | `ERROR_COUNT` | RO | `0x0` | 32-bit `data_checker` error count (CDC from `rd_clk`) |
| `0x1C` / `0x20` | `FIFO_INFO` / `DEMO_STATUS` | RO | `0x07011008` / `0` | `{IP_ID_VER, DEPTH, WIDTH}` & `{fail, pass, run}` |

### Speaker Notes (0:50)
> Our APB4 slave exposes nine 32-bit word-aligned registers from 0x00 to 0x20. Offsets 0x00 through 0x18 adopt the Guide's layout, while 0x1C FIFO_INFO and 0x20 DEMO_STATUS are agent improvements providing runtime parameter discovery—0x0701_1008 by default—and checker status. Because all asynchronous values reside in PCLK shadow registers, PREADY stays permanently high for zero-wait-state, deadlock-free reads. Any unaligned address, unmapped offset, or write to a read-only register asserts PSLVERR strictly during the ACCESS phase while returning zero on PRDATA.

---

## Slide 7 — Safe APB CDC: 4-Phase Toggle-Handshake & Cycle-1 `0xA` Fix (1:00)

```
  Source Domain (wr_clk / rd_clk)                  PCLK Domain (apb_fifo_slave)
  -------------------------------                  ----------------------------
  Reset: ack_tgl_src <= 0                          Reset: req_tgl_pclk <= 1  <-- Cycle-1 Guard!
         rd_snap_hold <= {empty=1, ae=1, 0...}            rd_shadow <= {empty=1, ae=1, 0...}
                                                   Wait until (req_tgl_pclk == ack_synced_pclk)
  If (req_synced_src != ack_tgl_src):
    1. Atomically register *_snap_hold
    2. ack_tgl_src <= req_synced_src
                                                   When (req_tgl_pclk == ack_synced_pclk):
                                                     3. Latch stable *_snap_hold -> *_shadow
                                                     4. req_tgl_pclk <= ~req_tgl_pclk
```

- **Why Toggle-Handshake Instead of Direct Sampling?** Bundles multi-bit occupancies + `32`-bit `ERROR_COUNT` + flags atomically (`0` torn reads, `0` flag-to-count skew).
- **The Cycle-1 `0xA` Bug Prevented (`ISS-008`):**
  - If `req` and `ack` both reset to `0`, `req == ack_sync` on Cycle 1 clobbers `ASYNC_STATUS` (`0xA -> 0x0`) when `rd_clk` is slow, stopped, or in reset.
  - Asymmetric reset (`req=1, ack=0`) + empty-initialized `rd_snap_hold` + **Co-Reset Rule** preserves `0xA` cleanly (`APB-TC07`, `Probe 3`).

### Speaker Notes (1:00)
> A key architectural challenge is reading multi-bit asynchronous counters and a 32-bit error count over APB without data tearing. Two autonomous 4-phase toggle-handshake bridges continuously capture coherent snapshots from wr_clk and rd_clk into PCLK shadow registers. Crucially, we solved a subtle Cycle-1 clobber hazard: if req and ack both reset to 0, PCLK immediately latches a stale or zeroed holding register on Cycle 1, overwriting ASYNC_STATUS from 0xA to 0x0 if rd_clk is stopped or in reset. Resetting req to 1 against ack=0 forces PCLK to wait for a real source handshake, preserving 0xA under all clock conditions.

---

## Slide 8 — DE2-115 Hardware Demo Chain (`pattern_generator`, `data_checker`, `top_module`) (0:50)

- **`pattern_generator.sv` (`wr_clk`):**
  - `PG_IDLE`/`PG_RUN` FSM; `mode=0` counter from `0`; `mode=1` `8'hA5`-seeded Fibonacci LFSR ($x^8+x^6+x^5+x^4+1$, replicated/truncated for `DATA_WIDTH != 8`).
  - Freezes `din` and `wr_count` cleanly whenever `full == 1` (`wr_en = ... && !full`).
- **`data_checker.sv` (`rd_clk`, `PASS_MIN_COUNT = 256`):**
  - Combinational `rd_en = enable && !empty`; stall-safe **`rd_valid_d1`** evaluates `dout` even when `enable` drops mid-flight (`T2_F15_04`).
  - Sticky `test_fail`, 32-bit `error_count`, combinational `test_pass`.
- **`top_module.sv` DE2-115 Controls & Displays:**
  - `KEY[0]` global reset (`& pll_locked`), `KEY[1]` soft-clear/restart, `KEY[3]` HEX freeze (`LEDR`/`LEDG` live), `KEY[2]` reserved.
  - `SW[0]` enable, `SW[1]` mode, `SW[2]` read-stall (shows `full`), `SW[3]` write-throttle (shows `empty`).
  - `LEDR[17:0]` (flags + occupancies), `LEDG[4:0]` (`locked, pass, run, wr_hb, rd_hb`), `HEX0`–`HEX7`.

### Speaker Notes (0:50)
> On the DE2-115 demo pipeline, pattern_generator produces either an incrementing counter or an 8'hA5-seeded Fibonacci LFSR, holding its state cleanly whenever full is high. On the read side, data_checker compensates for async_fifo's 1-cycle registered dout using rd_valid_d1, which retires in-flight words even if SW[0] deasserts mid-cycle. top_module maps interactive switches and keys so users can stall reads with SW[2] to demonstrate full, throttle writes with SW[3] to demonstrate empty, freeze 7-segment digits with KEY[3] while LEDs update live, and soft-clear with KEY[1].

---

## Slide 9 — Case Study: Fixing the `HEX6` LCM Harmonic Skip (`ISS-013`) (0:45)

- **Observed Symptom (M5A `tb_top`):**
  - When `dc_rd_count[7:0]` crossed from `rd_clk` (`27.0 ns`) to `CLOCK_50` (`20.0 ns`) via a 4-phase toggle-handshake, `HEX6` skipped hex digit `0x8` (`seen_mask = 0xfeff`, `11/12` coverage).
- **Root Cause:**
  - Handshake round-trip latency ($\approx 4$–$6$ cycles) beat harmonically against $\text{LCM}(20, 27) = 540\text{ ns}$, sampling `dc_rd_count` at periodic multi-word strides that missed specific nibbles.
- **Targeted Engineering Fix (`top_module.sv:306–345`):**
  - Replaced `HEX7:HEX6` toggle-handshake with an oversampled **registered Gray-code 2-FF bridge**:
    `dc_rd_count[7:0] -> bin2gray8 (rd_clk) -> u_rd_cnt_sync (2-FF, CLOCK_50) -> gray2bin8 -> HEX7:HEX6`.
  - Result: Zero skipped digits (`12/12` `tb_top`, `T2_F16_01`, `T5_ADV_13` `0x7F->0x80` & `0xFF->0x00` rollover).

### Speaker Notes (0:45)
> A great lesson from integration testing was ISS-013. Originally, dc_rd_count crossed to HEX7:HEX6 via a toggle-handshake, and tb_top caught that HEX6 skipped digit 0x8. Why? The multi-cycle handshake period aligned with the 540 ns LCM beat of 20 ns and 27 ns, sampling the counter at regular multi-word jumps. Because dc_rd_count only increments by +1 per 27 ns read clock and CLOCK_50 oversamples it at 20 ns, switching that channel to a registered Gray-code 2-FF bridge guarantees every step crosses tear-free without harmonic skipping.

---

## Slide 10 — Verification Methodology & Tooling (0:45)

- **Simulation Stack (`ISS-001` Toolchain Adaptation):**
  - **Primary Simulator:** `iverilog 12.0 -g2012 -Wall` + `vvp` + Quartus `altera_mf.v` (`0` warnings enforced).
  - **SVA / Lint Check:** Questa `vlog.exe -sv +define+SVA` & `vlog.exe -sv -lint` (`0` errors/warnings; `vsim` blocked by local host license NIC mismatch).
- **Self-Checking Verification Pillars:**
  1. **Expected-Data Queue Scoreboards (`expected_q[$]`):** Aligned to 1-cycle `dout` (`rd_valid_d1`); checks zero loss, duplication, reordering, and `q_rem == 0`.
  2. **Clock-Domain-Aware Assertions:** Never forbid `wr_en` when `full` or `rd_en` when `empty`; check accepted ops, occupancy bounds, Gray 1-bit transitions, `rd_occ <= true_occ <= wr_occ`, and `PSLVERR`.
  3. **Opaque-Box E2E Harness (`run_e2e.ps1`):** `0` hierarchical DUT probes, `$WarnCount -eq 0` hard gate, automatic `.log`/`.vcd` archival and `.vvp` cleanup.

### Speaker Notes (0:45)
> Because Questa's vsim failed local host license checkout, we used Questa vlog exclusively for SystemVerilog lint and SVA syntax checks while executing all dynamic simulations in Icarus Verilog 12.0 with -Wall zero-warning gating and procedural clocked assertions. Every testbench uses independent queue scoreboards aligned to 1-cycle registered dout, ensuring zero data loss, duplication, or reordering, while our E2E suite uses strictly opaque-box port-level checks with zero internal hierarchical probes.

---

## Slide 11 — Unit & Integration Testbench Results (`4/4 TEST PASSED`) (1:00)

| Testbench | Configurations / Profiles | Verified Volume & Coverage | Errors |
|---|---|---|---:|
| **`tb_sync_fifo.sv`** | `4` configs: `8x16`, `8x6` (NPOT), `8x10` (NPOT), `32x8` | `48/48` directed (`TC01`–`TC12` x4) + **`17,536`** random txns (`27,554` cyc); **`16/16 (100%)`** cov bins | **`0`** |
| **`tb_async_fifo.sv`** | `ATC01`–`04` + `4` clock profiles (`100/37`, `37/100`, `100/97`, `100/100+3.3ns`) | **`40,130`** accepted wr / **`40,126`** checked rd (`4` reset-discarded, `q_rem=0`), `2,507` MSB wraps | **`0`** |
| **`tb_apb_fifo_slave.sv`** | `2` configs: `8x16` (`0x07011008`), `32x32` (`0x07012020`) | **`17,352`** FIFO txns + **`4,250`** APB4 txns (`943` B2B, `2` abort, RO/unmap/unalign); **`20/20 (100%)`** cov bins | **`0`** |
| **`tb_top.sv`** | DE2-115 Top + `altera_mf.v` (`TOP01`–`TOP04`) | PLL lock in `6` cyc; **`2,118`** Counter+LFSR checked (`wr=2,180`/`rd=2,165`); **`12/12 (100%)`** cov bins | **`0`** |

- **M4 Challenger (`6/6` Isolated Probes):** Exhaustive `256`-addr R/W sweep, `1..20`-cycle reset skew, `200/11 MHz` handshake coherence — **`0` RTL defects**.

### Speaker Notes (1:00)
> All four unit and integration testbenches pass with zero warnings and zero errors. tb_sync_fifo covers 100% of its 16 functional bins across both power-of-2 and non-power-of-2 depths. tb_async_fifo drives over 40,000 accepted writes across four unrelated clock profiles—including fast-to-slow, slow-to-fast, 100 vs 97 MHz drift, and phase-shifted 100 MHz—draining to an empty scoreboard queue. tb_apb_fifo_slave achieves 20/20 coverage bins across 4,250 APB4 transactions, and tb_top verifies PLL locking in 6 cycles plus 2,118 pattern words end-to-end.

---

## Slide 12 — 5-Tier Opaque-Box E2E & Adversarial Hardening (`190/190 PASS`) (1:00)

| E2E Tier | File | Tests Passed | Checks / `assert()` | Key Verification Focus |
|---:|---|---:|---:|---|
| **1** | `tier1_feature_e2e.sv` | **`75 / 75`** | `212` / `18` | Happy-path across `F02`–`F16`; hardened `T1_F15_03` (`pg_wr_en===0` on `full=1`) |
| **2** | `tier2_boundary_e2e.sv` | **`75 / 75`** | `167` / `20` | Corner boundaries, negative rejection, 1,500-cyc `HEX6`, mid-flight `enable=0` |
| **3** | `tier3_pairwise_e2e.sv` | **`18 / 18`** | `52` / `0` | Pairwise combinatorial interactions (`T3_PW_01`–`18`) |
| **4** | `tier4_workload_e2e.sv` | **`8 / 8`** | `58` / `3` | Real-world bursts, live APB polling, fault recovery, 5k-cyc SoC |
| **5** | `tier5_adversarial_e2e.sv` | **`14 / 14`** | `172` / `25` | `20:1`/`1:20`/`5.0 vs 5.03 ns` beat, `0`-ps edges, `1b`/`32b`, `KEY[2]` invariance |
| **Total** | **`run_e2e.ps1 -Wave`** | **`190 / 190`** | **`661` / `66`** | **`0` warnings, `9` logs + `9` VCDs, `0` `.vvp` leftovers, Auditor `CLEAN`** |

- **Multi-Seed Robustness:** Tier 5 `14/14` across `SEED=1, 42, 999999, 20261125`; Tiers 1–4 `528/528` across `SEED=1, 42, 999999`.

### Speaker Notes (1:00)
> Beyond white-box unit tests, our 5-tier opaque-box E2E suite checks all 15 requirement groups using only module ports and bus/board I/O, with zero hierarchical probes. Tiers 1 through 4 execute 176 feature, boundary, pairwise, and workload tests, while Tier 5 adds 14 white-box-informed adversarial scenarios—stressing 20:1 clock ratios, 5.0 vs 5.03 ns beat drift, coincident clock edges, mid-ACCESS resets, and DE2-115 HEX rollover. All 190 tests pass across multiple seeds with zero warnings, and our Whole-Project Forensic Auditor issued a CLEAN verdict.

---

## Slide 13 — DE2-115 Pin Engineering & `HEX3` Mixed-Bank Solution (0:45)

- **100% CSV-Verified Pinout (`106 / 106` Pins, `0` Mismatches):**
  - Programmatically extracted from `DE2_115_pin_assignments.csv` into `fpga/constraints/DE2_115.qsf_assignments.tcl` (`23` inputs, `83` outputs).
  - Verified in Fitter output `topic7_fifo_de2_115.pin`: **`34` pins at `3.3-V LVTTL`** and **`72` pins at `2.5 V`**.
- **Solving the `HEX3` Mixed-Bank Split (`ISS-003`):**
  - `HEX3[0]` (`PIN_V21`) & `HEX3[1]` (`PIN_U21`) reside on **Bank 5 (`2.5 V`)**.
  - `HEX3[2..6]` (`PIN_AB20, AA21, AD24, AF23, Y19`) reside on **Bank 4 (`3.3-V LVTTL`)**.
  - Per-pin `IO_STANDARD` assignments prevent Quartus Fitter bank voltage conflicts.
- **Clean Synthesis Diagnostics:** Unused `KEY[2]`/`SW[17:4]` (`Warning 15610`) and fixed-zero `LEDG[8:5]` (`Warning 13410`) are documented and benign.

### Speaker Notes (0:45)
> Moving to FPGA integration, every single pin location and I/O standard was derived programmatically from the official DE2-115 CSV file, yielding 106 matched pins with zero mismatches. A crucial hardware catch was HEX3: segments 0 and 1 sit on Cyclone IV Bank 5 at 2.5 V, while segments 2 through 6 sit on Bank 4 at 3.3-V LVTTL. Assigning per-pin standards in our Tcl script eliminates bank voltage conflicts cleanly.

---

## Slide 14 — Quartus Prime `24.1std.0` Fit & Targeted SDC Strategy (0:55)

- **Quartus Fit Results (`EP4CE115F29C7`, `status="success"`, `return_code=0`, `duration=47.89s`):**
  - **`0` Errors, `0` Critical Warnings**, `4` benign warnings (`18236, 292013, 15714, 169177`).
  - **Logic Elements:** **`389 / 114,480 (< 1%)`** (`279` combinational, `318` registers; pre-fit Map `420`).
  - **Memory & PLL:** **`1 / 432` M9K** (`128` memory bits, `M9K_X78_Y23_N0`), **`1 / 4` PLL** (`PLL_1`, `25%`), `0` DSPs.
- **Targeted CDC SDC (`topic7_fifo_de2_115.sdc`) vs. Blanket `set_clock_groups -asynchronous`:**
  - Blanket `set_clock_groups` blinds TimeQuest to Gray-code routing skew.
  - Our SDC applies **targeted stage-0 `set_max_delay` (`10/20 ns`), `set_false_path -hold`, and `set_max_skew` (`4.0/4.0/6.0 ns`)** (`0.320 ns` observed `wr_gray` data-delay spread) plus explicit M9K/handshake/I/O false paths.
  - **`0` ignored SDC filters** in Fitter and STA; all `sync_pipe[0]->sync_pipe[1]` chains remain timed.

### Speaker Notes (0:55)
> Quartus Prime 24.1 Lite fitted top_module cleanly in under 48 seconds with zero errors and zero critical warnings, consuming just 389 logic elements (<1%), one M9K block RAM, and one PLL. Crucially, our SDC file avoids a blanket set_clock_groups -asynchronous constraint, which would leave Gray-code bus skew unconstrained. Instead, we apply targeted stage-0 max_delay and max_skew bounds—keeping wr_gray spread at 0.320 ns against a 4.0 ns budget—while keeping all intra-domain and 2-FF stage-0 to stage-1 paths fully timed with zero ignored filters.

---

## Slide 15 — Multi-Corner STA & Metastability Results (0:55)

- **`quartus_timing` (`status="success"`, `return_code=0`, `0` Errors, `1` Warning `18236`, `timing_met=true`):**

| Clock Domain | Target | Fmax (`Slow 85C` / `0C`) | Worst Setup (`Slow 85C`) | Worst Hold (`Fast 0C`) |
|---|---|---:|---:|---:|
| `CLOCK_50` | `50.000 MHz` (`20 ns`) | `311.14` / `342.11 MHz` (`250.0` restr.) | `11.301 ns` | `0.183 ns` |
| `wr_clk` (`clk[0]`) | `100.000 MHz` (`10 ns`) | **`222.87`** / `248.51 MHz` | **`5.202 ns`** | **`0.164 ns`** |
| `rd_clk` (`clk[1]`) | `37.037 MHz` (`27 ns`) | **`206.78`** / `228.26 MHz` | `8.342 ns` | `0.175 ns` |

- **Zero Violations Across All 3 PVT Corners (`Slow 85C`, `Slow 0C`, `Fast 0C`):**
  - **All `TNS = 0.000 ns`** across Setup, Hold, Recovery (`>= 7.103 ns`), Removal (`>= 0.470 ns`), and Min Pulse Width (`>= 4.690 ns`).
  - **Unconstrained Paths:** **`0` Setup / `0` Hold** across all `6` TimeQuest categories.
  - **Observed STA Metastability Output:** `20` synchronizer chains found, shortest `2` registers, Typical MTBF `1e+09 years` (`3.15e+16 s`), worst-case settling `9.116 ns` (`Slow 85C`).

### Speaker Notes (0:55)
> TimeQuest static timing analysis reports timing_met = true across all three Cyclone IV E PVT corners with zero Total Negative Slack. Worst-case setup slack is 5.202 ns on the 100 MHz wr_clk domain, worst hold slack is 0.164 ns at Fast 0C, and both PLL domains achieve over 206 MHz Fmax—more than double our 100 MHz target. All six unconstrained-path categories report zero, and TimeQuest natively identifies all 20 2-FF synchronizer chains with a typical design MTBF of 10^9 years.

---

## Slide 16 — Hardware Readiness & Honest Verification Boundaries (0:45)

- **What Is 100% Verified Today:**
  - All `7` RTL modules + `altpll_fifo.v` (`0`-warning compilation & `190/190` E2E + `4/4` Unit/Integ TBs).
  - Quartus `map`, `fit`, `.pin` (`106/106` CSV match), and multi-corner `sta` (`timing_met = true`).
- **What Remains Unverified Without Physical Hardware (`AGENTS.md` Rules 1–3):**
  1. **`.sof` Bitstream Not Generated:** MCP `quartus_compile`, `quartus_device_check`, `quartus_ip_check`, and `quartus_program` have `"parameters": null` (disabled in server config). Per `AGENTS.md` Rule 1, shell `quartus_asm` was **not** run manually.
  2. **No Physical DE2-115 / USB-Blaster:** `jtagconfig.exe` returned `No JTAG hardware available` (exit code `4`); `quartus_program` was **not** executed (`AGENTS.md` Rule 2). On-board LED/HEX inspection and SignalTap II capture remain unverified.

### Speaker Notes (0:45)
> In keeping with strict engineering integrity and AGENTS.md Rules 1 through 3, we explicitly delineate our verification boundary. Functional RTL simulation, multi-corner TimeQuest timing closure, and 106-pin placement on EP4CE115F29C7 are 100% verified. However, because quartus_compile and quartus_program are disabled in the MCP server and Rule 1 prohibits bypassing MCP tools with manual shell commands, no .sof file was generated, and jtagconfig confirms no physical DE2-115 hardware is attached—so board programming and SignalTap capture remain unverified.

---

## Slide 17 — Interactive Demo Plan & Key Engineering Takeaways (0:50)

- **User-Confirmed Board Bring-Up & Demo Sequence (Once Board Attached):**
  1. Generate `.sof` (`quartus_compile`/`quartus_asm`) -> `quartus_program(plan)` -> explicit user confirmation -> `quartus_program(program)`.
  2. **`KEY[0]` release:** `LEDG[0]=1` (`pll_locked`), `LEDG[3:4]` heartbeats blink.
  3. **`SW[0]=1, SW[1]=0/1`:** Counter or `8'hA5` LFSR runs -> `HEX7:6` increments, `HEX1:0 = 00`, `LEDR[6]/LEDG[1] = 1` (`PASS` after `256` words).
  4. **`SW[2]=1` (read stall) -> `SW[3]=1` (write throttle) -> `KEY[3]=0` (HEX freeze) -> `KEY[1]=0` (soft-clear).**
- **Key Engineering Takeaways:**
  - Freeze CDC invariants (`req=1` vs `ack=0`, `rd_valid_d1`, Co-Reset) in spec **before** RTL coding.
  - Pair targeted `set_max_skew` SDC with oversampled Gray bridges to eliminate both skew and harmonic skips.

### Speaker Notes (0:50)
> Once a DE2-115 board is connected and the user approves programming, the live demo takes less than a minute: releasing KEY[0] locks the PLL and starts domain heartbeats; SW[0] and SW[1] run Counter or LFSR verification until LEDR[6] and LEDG[1] light for PASS; SW[2] stalls reads to showcase almost-full and full on LEDR and HEX3:2; SW[3] throttles writes to drain to empty; KEY[3] freezes HEX while LEDs stay live; and KEY[1] soft-clears the demo. Thank you—we are ready for your questions.

---

## Slide 18 — Q&A Preparation Bank (5:00 Q&A)

### Part A — Guide §16.1 Core Technical Questions (8/8)
1. **Why not pass Binary Pointers directly across clocks?** Multi-bit transitions (e.g., `01111->10000`) experience bit skew -> **pointer tearing**, latching bogus addresses and phantom full/empty states.
2. **How does Gray Code reduce CDC risk?** `G(b)=b^(b>>1)` toggles **at most 1 bit** per step (with power-of-2 depth & registered source Gray); metastability resolves cleanly to old $G(b)$ or new $G(b+1)$.
3. **Why synchronize `wr_ptr` to `rd_clk` AND `rd_ptr` to `wr_clk`?** `rd_clk` needs `wr_gray_sync` to detect `empty`/`rd_occupancy`; `wr_clk` needs `rd_gray_sync` to detect `full`/`wr_occupancy`.
4. **Which domain determines `full` vs. `empty`?** `full` & `almost_full` in **`wr_clk`** (immediately stops writes); `empty` & `almost_empty` in **`rd_clk`** (immediately stops reads).
5. **Why not one shared occupancy counter for two clocks?** Flip-flops cannot safely update from two unrelated clocks; separate domain counters avoid dual-clock races and preserve `rd_occ <= true_occ <= wr_occ`.
6. **How does FIFO handle write-when-full & read-when-empty?** Blocked via `write_accepted = wr_en && !full` and `read_accepted = rd_en && !empty`; pointers/memory freeze, `dout` holds prior value.
7. **How does APB read async occupancy consistently?** Two autonomous **4-phase toggle-handshake CDC bridges** latch domain bundles into `PCLK` shadow registers (`PREADY=1`, zero torn reads).
8. **How does the scoreboard prove zero loss, duplication, or reordering?** Push on `wr_en && !full`, pop/compare in FIFO order on `rd_valid_d1`, verify `0` mismatches and `queue.size() == 0` on drain.

### Part B — Verifier & Grader Probes (6 Tough Questions)
9. **Why `37.037 MHz` instead of `37.000 MHz`?** `50 MHz` cannot divide cleanly to `37.000 MHz` within Cyclone IV PLL integer bounds; `50 * 20 / 27 = 37.037037 MHz` (`+0.10%`).
10. **How was Cycle-1 `0xA` clobber fixed in `apb_fifo_slave`?** Reset `req_tgl_pclk <= 1'b1` vs. `ack_tgl_src <= 1'b0` + empty-initialized `rd_snap_hold` + Co-Reset Rule (`PCLK` waits for first handshake).
11. **Why does `rd_occ <= true_occ <= wr_occ` hold?** 2-FF syncs lag true pointers by 2–3 cycles, so `wr_occ` subtracts an older `rd_ptr` (upper bound) and `rd_occ` uses an older `wr_ptr` (lower bound).
12. **Why `set_max_skew` SDC instead of `set_clock_groups -asynchronous`?** `set_clock_groups` disables Gray skew checks; targeted `set_max_delay`/`set_max_skew` bounds bus skew (`0.320 ns` observed) while keeping `sync_pipe[0]->[1]` timed.
13. **How did you handle `HEX3` mixed bank voltages?** `DE2_115.qsf_assignments.tcl` sets `2.5 V` on `HEX3[1:0]` (Bank 5) and `3.3-V LVTTL` on `HEX3[6:2]` (Bank 4) per CSV.
14. **Why was `.sof` not generated?** `quartus_compile`/`quartus_program` are disabled in MCP (`AGENTS.md` Rule 1 forbids manual shell bypass) and `jtagconfig` shows `No JTAG hardware available`.

### Speaker Notes (5:00 Q&A)
> Keep this slide as a rapid-reference Q&A bank during the 5-minute defense. Every answer pairs the exact architectural reason with concrete RTL or Quartus verification evidence (e.g., 0.320 ns wr_gray spread, 50*20/27 PLL ratio, req=1 vs ack=0 reset guard, and exact jtagconfig / MCP boundary).
