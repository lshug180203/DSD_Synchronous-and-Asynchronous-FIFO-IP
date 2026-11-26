# Deliverable D3 — Verification Package Report: Synchronous & Asynchronous FIFO IP

**Project:** DSD Midterm Project — Topic 7: Synchronous and Asynchronous FIFO IP (Terasic DE2-115)  
**Deliverable:** D3 Verification Report (`reports/D3_Verification_Report.md`)  
**Status:** COMPLETE — 4/4 Unit & Integration Testbenches (`TEST PASSED`) and 190/190 E2E Tests (`TEST PASSED`, `0` Warnings, `0` Errors)

---

## 1. Executive Summary & Simulation Tooling

### 1.1 Verification Verdict
The Topic 7 FIFO IP verification suite validates all seven original SystemVerilog RTL modules (`sync_fifo.sv`, `synchronizer.sv`, `async_fifo.sv`, `apb_fifo_slave.sv`, `pattern_generator.sv`, `data_checker.sv`, `top_module.sv`) and the Quartus PLL wrapper (`fpga/ip/altpll_fifo.v`) across four self-checking unit/integration testbenches and a 5-tier, 190-test opaque-box End-to-End (E2E) suite. Executed against the frozen RTL (`RTL_MODIFIED: false` during M6 hardening), every simulation compiled with **0 warnings**, terminated automatically (`$finish`), exited with code **0**, and reported **`TEST PASSED`** with **0 scoreboard mismatches**.

| Layer | Suite / Tier | Configurations / Profiles | Transactions / Checks | Coverage | Verdict |
|---|---|---|---|---:|---|
| Unit | `tb_sync_fifo` | 4 configs (`8x16`, `8x6`, `8x10`, `32x8`) | `17,536` random txns (`27,554` cycles) | `16 / 16 (100.0%)` | `TEST PASSED` (`0` err) |
| Unit | `tb_async_fifo` | 4 clock profiles (`ATC01`–`ATC05`) | `40,130` wr / `40,126` rd (`q_rem=0`) | `4 x 10k` + resets | `TEST PASSED` (`0` err) |
| Unit | `tb_apb_fifo_slave` | 2 configs (`0x07011008`, `0x07012020`) | `17,352` FIFO + `4,250` APB4 txns | `20 / 20 (100.0%)` | `TEST PASSED` (`0` err) |
| Integration | `tb_top` | DE2-115 (`50 -> 100.0 / 37.037 MHz`) | `2,180` wr / `2,165` rd (`2,118` checked) | `12 / 12 (100.0%)` | `TEST PASSED` (`0` err) |
| Opaque-Box E2E | Tiers 1–5 (`run_e2e.ps1`) | `F02`–`F16` + `T5_ADV_01`–`14` | `190 / 190` (`661` `E2E_CHECK` + `66` `assert`) | `0` DUT probes | `TEST PASSED` (`0` fail) |

### 1.2 Simulation Tooling & Procedural vs. `` `ifdef SVA `` Assertions (`ISS-001`)
All logs and VCD waveforms in `testbench/logs/` and `testbench/waves/` were produced by **Icarus Verilog 12.0** (`iverilog -g2012 -Wall`) and **`vvp`**, linked with Quartus `altera_mf.v` (`C:\altera_lite\24.1std\quartus\eda\sim_lib\altera_mf.v`) for `altpll` behavioral modeling (`MF_cycloneiii_pll`).

Because Icarus Verilog 12.0 executes procedural `assert(...)` statements inside clocked `always` blocks and tasks but does not elaborate IEEE 1800 concurrent SVA `property` blocks (`|->`), the testbenches employ a dual-layer assertion architecture:
1. **Procedural Clocked Assertions (Executed in Icarus Verilog 12.0):** Every unit/integration TB runs cycle-accurate checks inside `always @(posedge clk ...)` / `wr_clk` / `rd_clk` / `PCLK` blocks (`42`, `41`, `55`, and `26` procedural error checks across `tb_sync_fifo`, `tb_async_fifo`, `tb_apb_fifo_slave`, and `tb_top`), alongside `66` `assert(...)` and `661` `E2E_CHECK*` checks in E2E Tiers 1–5.
2. **Concurrent SVA Blocks (`` `ifdef SVA `` — Verified via Questa `vlog.exe`):** `tb_sync_fifo.sv` (7 properties, lines 464–512), `tb_apb_fifo_slave.sv` (7 properties, lines 1516–1560), and `tb_top.sv` (`p_ledg_reserved_zero`, lines 277–282) guard concurrent SVA with `` `ifdef SVA ``. Questa **`vlog.exe -sv +define+SVA`** and **`vlog.exe -sv -lint`** compiled all RTL and SVA blocks with **0 errors and 0 warnings**. Under **`ISS-001`**, Questa **`vsim.exe`** could not run locally due to license checkout failure (`intelqsimstarter` exit code `12`), so runtime sign-off uses the equivalent procedural clocked assertions in Icarus Verilog 12.0.

---

## 2. Verification Methodology & Infrastructure

- **Independent Queue Scoreboards & 1-Cycle `dout` Alignment:** Each FIFO scoreboard pushes on **`write_accepted = wr_en && !full`** and pops on **`read_accepted = rd_en && !empty`**. Because `sync_fifo` and `async_fifo` register `dout` with 1-cycle latency, scoreboards pipeline **`rd_valid_d1 <= read_accepted`** (clearing to `0` on reset) and compare `dout` on the following clock edge. Mid-operation resets flush the queue and track `reset_discarded`, verifying `q_rem = 0` after drain.
- **Clock-Domain-Aware Assertions:** Assertions **never** prohibit `wr_en` when `full` or `rd_en` when `empty`. Instead, overflow/underflow attempts verify pointer and occupancy invariance (`overflow_blocked`, `underflow_blocked`). Simultaneous `wr_en && rd_en` checks confirm mid-fill occupancy hold, write-only `0 -> 1` on `empty`, and read-only `DEPTH -> DEPTH - 1` on `full`. APB4 assertions enforce `PREADY === 1'b1`, `PSLVERR === 1'b0` in `IDLE`/`SETUP`, `PWDATA[31:3]` masking, and `LEDG[8:5] === 4'b0000`.
- **APB4 BFM Tasks:** `tb_apb_fifo_slave.sv` and `E2E_APB_BFM_TASKS` (`testbench/e2e/e2e_common.svh`) drive `PSEL`, `PENABLE`, `PADDR`, `PWRITE`, and `PWDATA` on `negedge PCLK` and sample on `posedge PCLK`, exercising `IDLE`-gap R/W, zero-gap back-to-back transfers (`PSEL` held), and aborted `SETUP` cycles (`PSEL=1` dropped without `PENABLE`).
- **Opaque-Box 5-Tier E2E Harness (`testbench/e2e/`):** Enforces **`0` hierarchical DUT probes** across `tier1`–`tier5` (observing only ports, APB4 cycles, and `LEDR`/`LEDG`/`HEX0`–`HEX7`). `e2e_common.svh` (232 lines) provides golden `8'hA5` LFSR (`lfsr_expand32`), `bin2gray32`/`gray2bin32`, inverse 7-segment decoder (`hex7seg_to_nibble`), `E2E_*` macros, and `E2E_APB_BFM_TASKS`. `run_e2e.ps1` (232 lines) defaults to `-Tier @(1,2,3,4,5)` and `-Seed 20261125`, enforces **`$WarnCount -eq 0`** in both `-CompileOnly` and run modes, deletes `.vvp` binaries (`0` leftovers), and requires `TEST PASSED` with zero `TEST FAILED`/`FATAL:` lines.

---

## 3. Unit & Integration Testbench Results

### 3.1 `tb_sync_fifo` (`testbench/tb_sync_fifo.sv`, 1,304 lines -> `testbench/logs/tb_sync_fifo.log`)
```powershell
iverilog -g2012 -Wall -s tb_sync_fifo -o tb_sync_fifo.vvp rtl/sync_fifo.sv testbench/tb_sync_fifo.sv
vvp tb_sync_fifo.vvp
```
Executed directed tests `TC01`–`TC12` (Reset, Single Write, Write to Full, Single Read, Read to Empty, Overflow, Underflow, Simultaneous R/W, Write Bursts, Read Bursts, Thresholds, Wrap & Mid-Reset) plus constrained random stress across four configurations (`Total Errors: 0 (cfg0=0, cfg1=0, cfg2=0, cfg3=0)`, **`TEST PASSED`**):
- `CFG0_DEFAULT_8x16` (`8x16, AF=14, AE=2, SEED=0x20260701`): `acc_wr=5008, acc_rd=5008, total_acc=10016, cycles=15590`, `err=0`
- `CFG1_NPOT_8x6` (`8x6, AF=5, AE=1, SEED=0x20271610`): `acc_wr=1251, acc_rd=1251, total_acc=2502, cycles=4201`, `err=0`
- `CFG2_NPOT_8x10` (`8x10, AF=8, AE=2, SEED=0x20242523`): `acc_wr=1255, acc_rd=1255, total_acc=2510, cycles=3971`, `err=0`
- `CFG3_WIDE_32x8` (`32x8, AF=6, AE=2, SEED=0x20253432`): `acc_wr=1254, acc_rd=1254, total_acc=2508, cycles=3792`, `err=0`
- **Total Random Stress:** **`17,536`** accepted transactions across **`27,554`** cycles.

| Bin | Coverage Item | Hits | `cfg0` | `cfg1` | `cfg2` | `cfg3` |
|---|---|---:|---:|---:|---:|---:|
| `[00]` | `wr_accepted` | 9,493 | 5,287 | 1,367 | 1,434 | 1,405 |
| `[01]` | `rd_accepted` | 9,477 | 5,280 | 1,365 | 1,430 | 1,402 |
| `[02]` | `sim_rw_mid` | 4,822 | 2,610 | 747 | 741 | 724 |
| `[03]` | `sim_rw_empty` | 810 | 519 | 84 | 100 | 107 |
| `[04]` | `sim_rw_full` | 711 | 392 | 117 | 101 | 101 |
| `[05]` | `overflow_blocked` | 4,455 | 2,508 | 672 | 723 | 552 |
| `[06]` | `underflow_blocked` | 4,123 | 2,278 | 718 | 604 | 523 |
| `[07]` | `full_hit` | 7,377 | 4,030 | 1,205 | 1,131 | 1,011 |
| `[08]` | `empty_hit` | 6,777 | 3,630 | 1,212 | 951 | 984 |
| `[09]` | `almost_full_rise` | 325 | 136 | 79 | 56 | 54 |
| `[10]` | `almost_full_fall` | 325 | 136 | 79 | 56 | 54 |
| `[11]` | `almost_empty_rise` | 262 | 82 | 82 | 40 | 58 |
| `[12]` | `almost_empty_fall` | 266 | 83 | 83 | 41 | 59 |
| `[13]` | `wr_ptr_wrap` | 865 | 328 | 224 | 140 | 173 |
| `[14]` | `rd_ptr_wrap` | 865 | 328 | 224 | 140 | 173 |
| `[15]` | `mid_op_reset_recovery` | 4 | 1 | 1 | 1 | 1 |
| **Total** | **Coverage Bins Hit** | **16 / 16 (100.0%)** | — | — | — | — |

### 3.2 `tb_async_fifo` (`testbench/tb_async_fifo.sv`, 973 lines -> `testbench/logs/tb_async_fifo.log`)
```powershell
iverilog -g2012 -Wall -s tb_async_fifo -o tb_async_fifo.vvp rtl/synchronizer.sv rtl/async_fifo.sv testbench/tb_async_fifo.sv
vvp tb_async_fifo.vvp | Tee-Object -FilePath testbench/logs/tb_async_fifo.log
```
Configured as `DATA_WIDTH=8, FIFO_DEPTH=16, AF=14, AE=2`, `$finish` at `1,944,183,035 ps`:
- `ATC01` (reset defaults, staggered `wr_rst_n` / `rd_rst_n` first, mid-op dual reset): `PASS (err_cnt=0)`
- `ATC02` (fill, thresholds, 1-cycle `dout` latency, drain): `PASS (err_cnt=0)`
- `ATC03` (overflow & underflow protection): `PASS (err_cnt=0)`
- `ATC04` (multi-cycle pointer wrap-around): `PASS (80 wrap-around txns, err_cnt=0)`
- `ATC05-P0` (`100 MHz wr / 37.037 MHz rd`): `PASS: wr_txns=10000 rd_txns=10000 err_cnt=0`
- `ATC05-P1` (`37.037 MHz wr / 100 MHz rd`): `PASS: wr_txns=10000 rd_txns=10000 err_cnt=0`
- `ATC05-P2` (`100 MHz wr / 97 MHz rd` beat drift): `PASS: wr_txns=10000 rd_txns=10000 err_cnt=0`
- `ATC05-P3` (`100 MHz wr / 100 MHz rd +3.3ns` phase shift): `PASS: wr_txns=10000 rd_txns=10000 err_cnt=0`
- **Totals & Coverage:** `Total accepted writes/reads: 40130 / 40126 (reset_discarded=4, dout_checked=40126)`, `Remaining scoreboard queue: 0`, `Total error count: 0`, **`TEST PASSED`**. Tracked coverage: `full=62495`, `empty=60861`, `almost_full=84545`, `almost_empty=82371`, `overflow_blocked=50618`, `underflow_blocked=49275`, `wr_bin MSB wraps=2507`, `rd_bin MSB wraps=2507`, `staggered wr_rst_n first=1`, `staggered rd_rst_n first=1`, `mid-op dual reset=1`.

### 3.3 `tb_apb_fifo_slave` (`testbench/tb_apb_fifo_slave.sv`, 1,728 lines -> `testbench/logs/tb_apb_fifo_slave.log`)
```powershell
iverilog -g2012 -Wall -s tb_apb_fifo_slave -o tb_apb_fifo_slave.vvp rtl/synchronizer.sv rtl/sync_fifo.sv rtl/async_fifo.sv rtl/apb_fifo_slave.sv testbench/tb_apb_fifo_slave.sv
vvp tb_apb_fifo_slave.vvp
```
Run at `SEED=0x20261125` across two parameterizations:
- `CFG0_DEFAULT_8x16` (`FIFO_INFO=0x07011008`): `APB-TC01`..`TC08` + random stress (`sync_txns=6722, async_txns=6002, apb_txns=2866`) -> `total_fifo=12808, total_apb=3067, errors=0`.
- `CFG1_PARAM_32x32` (`FIFO_INFO=0x07012020`): `APB-TC01`..`TC06` + random stress (`sync_txns=2410, async_txns=2000, apb_txns=950`) -> `total_fifo=4544, total_apb=1183, errors=0`.
- **Totals:** `Total FIFO Txns: 17352`, `Total APB4 Txns: 4250`, `Total Errors: 0`, **`TEST PASSED`**.

| Bin | Coverage Item | Hits | `cfg0` | `cfg1` |
|---|---|---:|---:|---:|
| `[00]` | Reset defaults & co-reset (`0x00`/`0x08=0xA`, `0x1C`) | 2 | 1 | 1 |
| `[01]` | APB4 IDLE-gap reads and writes | 3,305 | 2,372 | 933 |
| `[02]` | APB4 back-to-back transfers (`PSEL` held) | 943 | 694 | 249 |
| `[03]` | APB4 aborted SETUP (no write, `PSLVERR=0`) | 2 | 1 | 1 |
| `[04]` | All 9 registers read (`0x00..0x20`) | 3,228 | 2,327 | 901 |
| `[05]` | `0x14 CONTROL` RW & `[31:3]` zero masking | 2 | 1 | 1 |
| `[06]` | Unaligned `PADDR[1:0]!=0` `PSLVERR` & `PRDATA=0` | 10 | 5 | 5 |
| `[07]` | Unmapped `PADDR` `PSLVERR` & `PRDATA=0` | 10 | 5 | 5 |
| `[08]` | Illegal `PWRITE=1` to all 8 RO registers | 2 | 1 | 1 |
| `[09]` | Live `sync_fifo` flags & count via APB | 20 | 8 | 12 |
| `[10]` | `sync_fifo` overflow/underflow/sim R/W | 4,737 | 3,601 | 1,136 |
| `[11]` | Live `async_fifo` CDC fill monotonicity | 12 | 4 | 8 |
| `[12]` | Live `async_fifo` CDC drain & `RD<=WR` | 8 | 3 | 5 |
| `[13]` | `async_fifo` overflow/underflow/wrap-around | 7,657 | 5,846 | 1,811 |
| `[14]` | Cycle-1 `ASYNC_STATUS=0xA` with `rd_clk` stopped | 1 | 1 | 0 |
| `[15]` | `rd_rst_n=0` held while `rd_clk` toggles | 1 | 1 | 0 |
| `[16]` | `wr_clk` stopped / `wr_rst_n=0` no-hang recovery | 1 | 1 | 0 |
| `[17]` | `0x18 ERROR_COUNT` & `0x20 DEMO_STATUS` CDC | 1 | 1 | 0 |
| `[18]` | Concurrent randomized Sync+Async+APB stress | 2 | 1 | 1 |
| `[19]` | Parameterized `32x32` `FIFO_INFO=0x07012020` & depth | 2 | 0 | 2 |
| **Total** | **Coverage Bins Hit** | **20 / 20 (100.0%)** | — | — |

### 3.4 `tb_top` (`testbench/tb_top.sv`, 604 lines -> `testbench/logs/tb_top.log`)
```powershell
iverilog -g2012 -Wall -s tb_top -Y .sv -Y .v -y rtl -y fpga/ip -l C:\altera_lite\24.1std\quartus\eda\sim_lib\altera_mf.v -o tb_top.vvp testbench/tb_top.sv
vvp tb_top.vvp
```
Run with `SEED=-1313599794` logged in header:
- `TOP01`: `PASS (PLL locked in 6 CLOCK_50 cycles)`
- `TOP02` (Counter mode): `PASS (checked=1059 words, dc_rd_count=1059, wr_hb=180, rd_hb=66)`
- `TOP03` (`KEY[1]=0` soft-clear -> LFSR mode): `PASS (checked=1059 LFSR words, total_checked=2118)`
- `TOP04` (`SW[2]` stall, `KEY[3]` HEX freeze, `SW[3]` drain, `SW[2]&SW[3]` hold, `SW[0]` pause, `KEY[0]` override): `PASS`
- **Scoreboard & Coverage:** `wr=2180 rd=2165 (discarded_on_rst=15, q_rem=0)`, `Total Errors: 0`, **`12 / 12 (100.0%)`** bins (`[00] pll_lock_achieved=1`, `[01] counter_mode_pass=1`, `[02] lfsr_mode_pass=1`, `[03] fifo_full_via_sw2=1`, `[04] fifo_empty_via_sw3=1`, `[05] sw2_sw3_hold=1`, `[06] sw0_pause_resume=1`, `[07] key3_hex_freeze=1`, `[08] key1_soft_clear=1`, `[09] key0_override=1`, `[10] wr_rd_heartbeats=1`, `[11] hex6_all_16_digits=1`), **`TEST PASSED`**.

---

## 4. Opaque-Box 5-Tier E2E Verification (`190 / 190 PASS`)

The E2E suite covers 15 requirement groups (`F02`–`F16`) plus Tier 5 adversarial stress (`190 >= 173` minimum threshold). When invoked with `+SEED=20261125`, Icarus Verilog 12.0's signed `%d` formatting logs `SEED=-743695870` across `tier1`–`tier5`.

| Tier | File | Lines | Passed | `E2E_CHECK` / `assert()` | End Time (`ps`) | Scope & Key Log Output |
|---:|---|---:|---|---:|---:|---|
| 1 | `tier1_feature_e2e.sv` | 1,937 | `75 / 75` (`T1_F02_01..T1_F16_05`) | `212` / `18` | `128,670,000` | Feature happy paths (`5`/group); `COVERAGE SUMMARY: full=10 empty=4 af=22 ae=16 sim_rw=1 wrap=1`; hardened `T1_F15_03` (`pg_wr_en === 1'b0` on `full=1`, lines 1793–1818). |
| 2 | `tier2_boundary_e2e.sv` | 1,697 | `75 / 75` (`T2_F02_01..T2_F16_05`) | `167` / `20` | `659,930,000` | Boundaries, negative APB rejection, `HEX6` 1,500-cycle sweep, `data_checker` mid-flight disable (`rd_valid_d1`), reverse asymmetric resets. |
| 3 | `tier3_pairwise_e2e.sv` | 595 | `18 / 18` (`T3_PW_01..T3_PW_18`) | `52` / `0` | `124,525,000` | Pairwise interactions across FIFOs, APB4 CDC bridges, demo generators/checkers, and parameter overrides. |
| 4 | `tier4_workload_e2e.sv` | 620 | `8 / 8` (`T4_WL_01..T4_WL_08`) | `58` / `3` | `242,392,500` | 50-pkt burst (`01`), 16b sensor+APB (`02`), demo+APB (`03`), 3-fault recovery (`04`), DE2-115 `top_module` (`05..07`: `wr_hb_toggles=50 rd_hb_toggles=19 hex_changes=297`), 5k-cyc SoC stress (`08`). |
| 5 | `tier5_adversarial_e2e.sv` | 1,613 | `14 / 14` (`T5_ADV_01..T5_ADV_14`) | `172` / `25` | `279,970,000` | Opaque-box adversarial stress (`0` DUT probes). |
| **Total** | **Tiers 1–5 + `e2e_common` + `run_e2e`** | **6,926** | **`190 / 190` (`0` failed)** | **`661` / `66`** | — | **All 5 tiers: `COMPILE EXIT: 0 (Warnings: 0)`, `SIM EXIT: 0`, `TEST PASSED`** |

### 4.1 Tier 5 Adversarial Scenarios (`T5_ADV_01`–`T5_ADV_14`) & Multi-Seed Robustness
| ID | Target | Adversarial Stress Scenario |
|---|---|---|
| `T5_ADV_01` | `sync_fifo` | Odd `(5,3,3,0)` & `(24,255,250,5)`: full, overflow, sim R/W, drain, underflow, `650+700`-cyc random stress. |
| `T5_ADV_02` | `async_fifo` | `(8,4,4,0)` under `20:1`, `1:20`, `5.0/5.03 ns` beat drift, `0 ps` coincident clocks (`>= 1,000` txns). |
| `T5_ADV_03` | `async_fifo` | Mid-op dual reset (`wr_en=1, rd_en=1`) + both 15-cyc staggered releases + `200` post-recovery words each. |
| `T5_ADV_04` | `synchronizer` | `(64,5)` walking-1/checkerboard exact 5-cyc latency, async reset zero-leakage, `(1,2)`. |
| `T5_ADV_05` | `apb_fifo_slave` | `ADDR_WIDTH=12, FIFO_DEPTH=2` (`0x01C=0x0701_0208`, `12'h100`/`12'h114` non-aliasing, 256B R/W sweep). |
| `T5_ADV_06` | `apb_fifo_slave` | Continuous `PSEL=1` zero-IDLE, aborted SETUP, mid-SETUP/mid-ACCESS `PRESETn=0` recovery. |
| `T5_ADV_07` | `apb_fifo_slave` | Staggered `PRESETn -> wr_rst_n -> rd_rst_n` under continuous polling (`0x08=0xA`) + `wr_clk`/`rd_clk` freeze. |
| `T5_ADV_08` | `apb_fifo_slave` | Slow `PCLK` (`10 MHz`) vs fast `rd_clk` (`100 MHz`) `0x20->0x18->0x20` coherence across `error_count` `1..300`. |
| `T5_ADV_09` | `PG->AF->DC` | `1-bit` (`DEPTH=4`) & `32-bit` (`DEPTH=16`) chains + `[31]` MSB & `[0]` LSB fault injection. |
| `T5_ADV_10` | `PG`, `DC` | 1-cyc `enable` (`wr_count==0`), alternating `full`, `enable` drop on `rd_valid_d1==1`, `PASS_MIN_COUNT=16` (`15/16`), late fault at `20`. |
| `T5_ADV_11` | `PG->AF->DC+APB` | `PASS_MIN_COUNT=256` -> `0x20[1]=1` -> 2 late bit-flips -> `soft_reset` (`3'h7 -> 3'h5`) recovery. |
| `T5_ADV_12` | `top_module` | Opaque-box `SW[1]` fault (`LEDR[5]=1, LEDR[7]=1, LEDR[6]=0, LEDG[1]=0`, non-zero `HEX1:HEX0`) + `KEY[1]=0` recovery. |
| `T5_ADV_13` | `top_module` | `750`-cyc run with `SW[17:4]=14'h3FFF, KEY[2]=0` invariance verifying `HEX7:HEX6` `0x7F->0x80` & `0xFF->0x00` rollover. |
| `T5_ADV_14` | `top_module` | Simultaneous `KEY[3]=0 + KEY[1]=0` (HEX frozen, `LEDR` live, snap to `00` on release) + `SW[1]` fault + 2-cyc `KEY[0]=0` relock. |

**Multi-Seed Verification:** Tiers 1–4 passed across `Seed = 1, 42, 999999` (`528/528` PASS, `0` warnings); Tier 5 passed across `Seed = 1, 42, 999999, 20261125` (`14/14` on all 4 seeds, plus `Seed = 42` on Tier 1 `75/75`); `tb_apb_fifo_slave` passed dual-seed isolated runs (`0x20261125` and `+SEED=987654321`).

---

## 5. Challenger Probes & Forensic Auditor Verdicts

- **M4 Challenger (`6/6` Probes, `0` RTL Defects):** Proved 0-gap mixed APB4 transfers, exhaustive 256-address R/W sweep, Cycle-1 `ASYNC_STATUS=0xA` preservation under `1/2/5/20`-cycle reset skew and stopped clocks, `200/11 MHz` & `11/133 MHz` CDC coherence (`1,031` wr / `747` rd snapshots), non-default parameterizations (`1/4` to `24/128`), consecutive error chains, and Questa `vlog.exe -sv -lint` (`0` errors/warnings).
- **M5A Challenger (`3/3` Probes, `CONFIRMED`):** Proved `pattern_generator` (`DATA_WIDTH=4..32`, `255`-state LFSR), `data_checker` (mid-flight disable + sticky fail across `350+` clean words), and `top_module` (`100.000/37.037 MHz` PLL lock in 6 cycles, hostile `KEY`/`SW` override).
- **M6 Inverted Hardening Challenger:** Round 1 confirmed `RTL_BUGS_FOUND: no` and defined `16` test/gating items (`T5_ADV_01..14`, `T1_F15_03` `pg_wr_en === 1'b0`, `run_e2e.ps1` Tier 5 + `$WarnCount -eq 0`); Round 2 verified **`REMAINING_GAPS: 0`**, **`CONVERGED: yes`**.
- **Forensic Auditor (`CLEAN`):** Independent audits at M4, M5A, M5B, E2E, and Whole-Project M6 (`400d2330`) returned **`CLEAN`** (`0` open-source/vendor FIFO IP, `0` hardcoded outputs, `0` hierarchical DUT probes in `tier1..5`, `0` `.vvp` leftovers).

---

## 6. Artifact Inventory & Reproduction Commands

All `9` fresh logs and `9` fresh VCDs reside under `c:\Users\ADMIN\Documents\DSD\Topic7_FIFO_IP\testbench\`, with **`0` `.vvp` leftovers**:

| Suite / Tier | Log Path | Log (B) | Wave Path | Wave (B) | Timestamp (Local) |
|---|---|---:|---|---:|---|
| `tb_sync_fifo` | `testbench/logs/tb_sync_fifo.log` | 5,071 | `testbench/waves/tb_sync_fifo.vcd` | 31,016,797 | `2026-11-26 10:12:52` |
| `tb_async_fifo` | `testbench/logs/tb_async_fifo.log` | 2,408 | `testbench/waves/tb_async_fifo.vcd` | 42,741,403 | `2026-11-26 10:13:00` |
| `tb_apb_fifo_slave` | `testbench/logs/tb_apb_fifo_slave.log` | 4,209 | `testbench/waves/tb_apb_fifo_slave.vcd` | 28,247,364 | `2026-11-26 10:13:02` |
| `tb_top` | `testbench/logs/tb_top.log` | 1,610 | `testbench/waves/tb_top.vcd` | 62,248,883 | `2026-11-26 10:13:13` |
| E2E Tier 1 | `testbench/logs/tier1_feature_e2e.log` | 4,506 | `testbench/waves/tier1_feature_e2e.vcd` | 42,478,206 | `2026-11-26 10:13:29` |
| E2E Tier 2 | `testbench/logs/tier2_boundary_e2e.log` | 4,763 | `testbench/waves/tier2_boundary_e2e.vcd` | 153,532,487 | `2026-11-26 10:13:58` |
| E2E Tier 3 | `testbench/logs/tier3_pairwise_e2e.log` | 1,743 | `testbench/waves/tier3_pairwise_e2e.vcd` | 4,009,594 | `2026-11-26 10:13:59` |
| E2E Tier 4 | `testbench/logs/tier4_workload_e2e.log` | 2,320 | `testbench/waves/tier4_workload_e2e.vcd` | 142,540,638 | `2026-11-26 10:14:26` |
| E2E Tier 5 | `testbench/logs/tier5_adversarial_e2e.log` | 2,808 | `testbench/waves/tier5_adversarial_e2e.vcd` | 72,349,710 | `2026-11-26 10:14:39` |

**Full E2E Reproduction (from `c:\Users\ADMIN\Documents\DSD\Topic7_FIFO_IP`):**
```powershell
powershell -ExecutionPolicy Bypass -File testbench\e2e\run_e2e.ps1 -Wave
```
Unit/integration TBs reproduce via the Section 3 `iverilog -g2012 -Wall` and `vvp` commands (deleting temporary `.vvp` files afterward).
