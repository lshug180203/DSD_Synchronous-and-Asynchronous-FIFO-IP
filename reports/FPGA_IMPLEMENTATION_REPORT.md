# Deliverable D4 — FPGA Implementation Report: Terasic DE2-115 (`EP4CE115F29C7`)

**Project:** DSD Midterm Project — Topic 7: Synchronous and Asynchronous FIFO IP (Terasic DE2-115)  
**Deliverable:** D4 FPGA Implementation Report (`reports/FPGA_IMPLEMENTATION_REPORT.md`)  
**Target Board & Device:** Terasic DE2-115 (`Cyclone IV E`, `EP4CE115F29C7`, USB-Blaster JTAG)  
**Toolchain:** Intel/Altera Quartus Prime `24.1std.0 Build 1077 03/04/2025 SC Lite Edition` (via `quartus-fpga-assistant` MCP)  
**Verification Status:** Synthesis, Fitter (`389` LEs, `1` M9K, `1` PLL), `106/106` CSV Pinout & Multi-Corner STA (`timing_met: true`) **VERIFIED**; `.sof` Assembly & Physical Hardware Testing **UNVERIFIED WITHOUT HARDWARE**

---

## 1. Executive Summary & `AGENTS.md` Compliance Statement

The Topic 7 FIFO IP FPGA demonstration system (`top_module`) has been implemented, synthesized, fitted, pin-verified, and timing-closed for the **Terasic DE2-115** development board (`Cyclone IV E`, **`EP4CE115F29C7`**) using **Quartus Prime `24.1std.0 Build 1077 03/04/2025 SC Lite Edition`**. All Quartus operations were executed strictly through the `quartus-fpga-assistant` plugin MCP tools (`quartus_detect`, `quartus_fit`, `quartus_timing`) in full compliance with `AGENTS.md` Rules 1–9:
- **Device Name Resolution (`AGENTS.md` Rule 8):** Quartus does not accept the lead-free `N` ordering suffix (`EP4CE115F29C7N`); the project targets **`EP4CE115F29C7`** directly.
- **Original RTL & Zero Xilinx/Vendor-FIFO Policy (R5):** Zero Xilinx or Vivado project/constraint files (`.xdc`, `.xpr`, `xpm_fifo`, `fifo_generator`) exist in the repository. FIFO storage uses original `rtl/async_fifo.sv` logic (inferred by Quartus synthesis as an `altsyncram` M9K dual-port RAM block); `scfifo`/`dcfifo` vendor FIFO IP is never instantiated. `fpga/ip/altpll_fifo.v` uses `altpll` solely for dual-clock PLL synthesis per Requirement R5.
- **Pin Integrity (`AGENTS.md` Rule 6):** All **`106 / 106`** pin locations and I/O standards derive verbatim from `c:\Users\ADMIN\Documents\DSD\DSD_LAB1\DE2_115_pin_assignments.csv` with **`0` mismatches**.
- **MCP & Hardware Rules (`AGENTS.md` Rules 1 & 2):** Because `quartus_compile` and `quartus_program` are disabled (`"parameters": null`) in the active MCP schemas and `jtagconfig.exe` confirms `No JTAG hardware available` (exit code `4`), shell `quartus_asm` and `quartus_program` were not executed. Accordingly, `.sof` bitstream generation and physical board verification are explicitly marked unverified in Section 6.

| Stage / Tool | Tool / Source | Status | Return Code | Duration (`s`) | Err / Crit / Warn | Key Verified Result |
|---|---|---|---|---:|---|---|
| Environment Detect | `quartus_detect` | `"ok"` | — | — | — | `24.1std.0 Build 1077 SC Lite Edition` |
| Analysis & Synthesis | `quartus_map` (via `quartus_fit`) | `Successful` | `0` | `18` (elapsed) | `0` / `0` / `38` | `420` LEs, `318` regs, `128` mem bits, `1` PLL |
| Fitter (Place & Route) | `quartus_fit` (`run_prerequisites: true`) | `"success"` | `0` | `47.89` | `0` / `0` / `4` | `389` LEs (`<1%`), `1` M9K, `106` pins, `1` PLL |
| Timing Analyzer | `quartus_timing` (`quartus_sta`) | `"success"` | `0` | `2.68` (`5.53` M7) | `0` / `0` / `1` | `timing_met: true`, WNS `5.202 ns`, WHS `0.164 ns` |
| JTAG Hardware Check | `jtagconfig.exe` | No hardware | `4` | — | — | `No JTAG hardware available` |

---

## 2. Quartus Project Structure, ALTPLL & DE2-115 Architecture

### 2.1 Quartus Project Files (`fpga/`)
- **`fpga/topic7_fifo_de2_115.qpf`** (`6` lines): Specifies `QUARTUS_VERSION = "24.1"` and `PROJECT_REVISION = "topic7_fifo_de2_115"`.
- **`fpga/topic7_fifo_de2_115.qsf`** (`41` lines): Configures `FAMILY "Cyclone IV E"`, `DEVICE EP4CE115F29C7`, `TOP_LEVEL_ENTITY top_module`, `PROJECT_OUTPUT_DIRECTORY output_files`, `MIN_CORE_JUNCTION_TEMP 0`, `MAX_CORE_JUNCTION_TEMP 85`, `NOMINAL_CORE_SUPPLY_VOLTAGE 1.2V`, and Questa SystemVerilog simulation metadata. It registers all seven `../rtl/*.sv` files (`synchronizer.sv`, `sync_fifo.sv`, `async_fifo.sv`, `apb_fifo_slave.sv`, `pattern_generator.sv`, `data_checker.sv`, `top_module.sv`), `ip/altpll_fifo.qip`, `SDC_FILE topic7_fifo_de2_115.sdc`, and `source constraints/DE2_115.qsf_assignments.tcl`. While `sync_fifo.sv` and `apb_fifo_slave.sv` compile cleanly in the Quartus work library (`Found entity 1`), `top_module.sv` instantiates the FPGA hardware demonstration chain (`altpll_fifo -> pattern_generator -> async_fifo -> data_checker`).
- **`fpga/topic7_fifo_de2_115.sdc`** (`80` lines) & **`fpga/constraints/DE2_115.qsf_assignments.tcl`** (`244` lines): Provide targeted TimeQuest CDC timing constraints and all 106 pin/standard rules.

### 2.2 `altpll_fifo` Configuration (`fpga/ip/altpll_fifo.v`)
Generated via Quartus `qmegawiz` (`24.1std.0 Build 1077`), `altpll_fifo` (`NORMAL` operation mode, `CLK0` compensation) synthesizes two unrelated clocks from the DE2-115 `50.000 MHz` oscillator (`inclk0_input_frequency = 20000 ps`):
- **`c0` (`wr_clk`):** `clk0_multiply_by = 2`, `clk0_divide_by = 1`, `duty_cycle = 50`, `phase_shift = 0` -> **`100.000000 MHz`** (`10.000 ns` period), promoted to Global Clock `CLKCTRL_G3`.
- **`c1` (`rd_clk`):** `clk1_multiply_by = 20`, `clk1_divide_by = 27`, `duty_cycle = 50`, `phase_shift = 0` -> **`37.037037 MHz`** (`27.000 ns` period; `50 * 20 / 27`, the closest exact integer PLL ratio to the `~37 MHz` target), promoted to Global Clock `CLKCTRL_G4`.
- **Reset & Lock Interface:** Active-high `areset = ~KEY[0]` (`self_reset_on_loss_lock = "OFF"`) and `locked` (`pll_locked`), with `port_* = "PORT_USED"` explicitly enabled for Quartus synthesis and `altera_mf.v` behavioral simulation.

### 2.3 Domain Reset Synchronizers & `top_module` Display CDC
1. **3 PLL-Lock-Gated Domain Reset Synchronizers:** `raw_rst_n = KEY[0] & pll_locked` feeds three independent 2-FF `synchronizer` instances (`u_rst_sys` on `CLOCK_50`, `u_rst_wr` on `wr_clk`, `u_rst_rd` on `rd_clk`) with `din = 1'b1`. Reset asserts asynchronously when `KEY[0]=0` or PLL lock is lost, and releases synchronously two clock cycles after lock stabilizes in each domain.
2. **Input Conditioning & Demo Chain:** `u_sw_wr_sync` (`{SW[3], SW[1], SW[0]}`), `u_sw_rd_sync` (`{SW[2], SW[1], SW[0]}`), `u_soft_clr_wr`/`u_soft_clr_rd` (`~KEY[1]`), and `u_freeze_sync` (`~KEY[3]`) prevent metastability from asynchronous slide switches and push-buttons. `pattern_generator` (`u_pg`, counter / `8'hA5` Fibonacci LFSR) feeds `async_fifo` (`u_af`, `8x16, AF=14, AE=2`), and `data_checker` (`u_dc`, `PASS_MIN_COUNT=256`, stall-safe `rd_valid_d1`) checks every output word.
3. **Dual-Mechanism Display CDC (`wr_clk`/`rd_clk` -> `CLOCK_50`):**
   - **Dual 4-Phase Toggle-Handshake Bridges (`u_disp_wr_req`/`ack`, `u_disp_rd_req`/`ack`):** Sample coherent status flags, `wr_occupancy[4:0]`, `rd_occupancy[4:0]`, and `error_count[7:0]` into `CLOCK_50`, initialized with `req=1` vs `ack=0` to prevent Cycle-1 reset-value clobbering.
   - **Gray-Code 2-FF Bridge (`u_rd_cnt_sync`):** Transfers `dc_rd_count[7:0]` via `bin2gray8 -> u_rd_cnt_sync -> gray2bin8` into `CLOCK_50`, eliminating the `20 ns / 27 ns` LCM beat skip observed on `HEX7:HEX6` under toggle-handshake sampling (`ISS-013`).
   - **Heartbeats & HEX Freeze:** `HB_BIT = 4` counters (`wr_hb_cnt[4]`, `rd_hb_cnt[4]`) toggle every 16 cycles and synchronize via `u_wr_hb_sync`/`u_rd_hb_sync` to `LEDG[3:4]`. Holding `KEY[3]=0` freezes `HEX0`–`HEX7` shadow registers while `LEDR` and `LEDG` update live; `KEY[0]=0` overrides freeze.

### 2.4 DE2-115 Board I/O Mapping
| Board Signal | Width | Function in `top_module` |
|---|---:|---|
| `CLOCK_50` | 1 | `50.000 MHz` board oscillator input (`PIN_Y2`) driving `altpll_fifo` and display domain (`CLKCTRL_G1`) |
| `KEY[0]` / `KEY[1]` / `KEY[3]` | 3 | Active-low buttons: `KEY[0]` hard async reset; `KEY[1]` soft-clear/restart; `KEY[3]` HEX freeze (`KEY[2]` reserved) |
| `SW[3:0]` | 4 | `SW[0]` global enable; `SW[1]` mode (`0`=counter, `1`=`8'hA5` LFSR); `SW[2]` read-stall; `SW[3]` write-throttle (`SW[17:4]` reserved) |
| `LEDR[7:0]` | 8 | `[0]=full`, `[1]=empty`, `[2]=almost_full`, `[3]=almost_empty`, `[4]=test_running`, `[5]=error_det`, `[6]=test_pass`, `[7]=test_fail` |
| `LEDR[17:8]` | 10 | `LEDR[12:8] = wr_occupancy[4:0]`, `LEDR[17:13] = rd_occupancy[4:0]` |
| `LEDG[8:0]` | 9 | `[0]=pll_locked`, `[1]=test_pass`, `[2]=test_running`, `[3]=wr_hb`, `[4]=rd_hb`, `[8:5]=4'b0000` |
| `HEX1:HEX0` / `HEX3:HEX2` | 28 | Active-low 7-seg: `HEX1:HEX0 = error_count[7:0]`, `HEX3:HEX2 = {3'b000, wr_occupancy[4:0]}` |
| `HEX5:HEX4` / `HEX7:HEX6` | 28 | Active-low 7-seg: `HEX5:HEX4 = {3'b000, rd_occupancy[4:0]}`, `HEX7:HEX6 = rd_count[7:0]` |

---

## 3. DE2-115 Pin Assignments & I/O Bank Verification

Automated cross-checking of `fpga/constraints/DE2_115.qsf_assignments.tcl` (`106` `set_location_assignment` + `106` `IO_STANDARD` statements) and Fitter-generated `fpga/output_files/topic7_fifo_de2_115.pin` against `c:\Users\ADMIN\Documents\DSD\DSD_LAB1\DE2_115_pin_assignments.csv` confirmed **`106 / 106` assigned user pins** (`23` input pins, `83` output pins) with **`0` mismatches**:
- **`34` pins at `3.3-V LVTTL`:** `CLOCK_50`, `HEX3[6:2]`, `HEX4[6:0]`, `HEX5[6:0]`, `HEX6[6:0]`, and `HEX7[6:0]`.
- **`72` pins at `2.5 V`:** `KEY[3:0]`, `SW[17:0]`, `LEDR[17:0]`, `LEDG[8:0]`, `HEX0[6:0]`, `HEX1[6:0]`, `HEX2[6:0]`, and `HEX3[1:0]`.

### 3.1 `HEX3` Mixed-Bank Voltage Split (`ISS-003`)
On the Terasic DE2-115 PCB, `HEX3[1:0]` connect to FPGA I/O Bank 5 (`VCCIO = 2.5V`), whereas `HEX3[6:2]` connect to Bank 4 (`VCCIO = 3.3V`). Assigning a single `IO_STANDARD` to `HEX3[*]` fails Quartus Fitter bank compatibility checks. `DE2_115.qsf_assignments.tcl` assigns each segment individually, verified verbatim in `topic7_fifo_de2_115.pin`:

| Signal | FPGA Pin | Direction | `IO_STANDARD` | I/O Bank |
|---|---|---|---|---:|
| `HEX3[0]` | `PIN_V21` | `output` | `2.5 V` | `5` |
| `HEX3[1]` | `PIN_U21` | `output` | `2.5 V` | `5` |
| `HEX3[2]` | `PIN_AB20` | `output` | `3.3-V LVTTL` | `4` |
| `HEX3[3]` | `PIN_AA21` | `output` | `3.3-V LVTTL` | `4` |
| `HEX3[4]` | `PIN_AD24` | `output` | `3.3-V LVTTL` | `4` |
| `HEX3[5]` | `PIN_AF23` | `output` | `3.3-V LVTTL` | `4` |
| `HEX3[6]` | `PIN_Y19` | `output` | `3.3-V LVTTL` | `4` |

### 3.2 Benign Synthesis Pin Warnings (`.map.rpt`)
- **`Warning (21074)` / `Warning (15610)` (1 + 15 messages):** `KEY[2]` and `SW[17:4]` are reserved/unused DE2-115 inputs retained in `top_module` port declarations and `.qsf` pin constraints for complete board compatibility.
- **`Warning (13024)` / `Warning (13410)` (1 + 10 messages):** `LEDG[8:5]` are intentionally tied to `4'b0000` (GND). In addition, `FIFO_DEPTH = 16` bounds `wr_occupancy[4:0]` and `rd_occupancy[4:0]` to `0..16`, so the upper hexadecimal nibble of `HEX3:HEX2` (`HEX3`) and `HEX5:HEX4` (`HEX5`) only takes values `4'h0` (`7'h40`) or `4'h1` (`7'h79`). Because segments `b` (`[1]`) and `c` (`[2]`) are `0` and segment `g` (`[6]`) is `1` in both digits, Quartus optimizes `HEX3[1,2]`/`HEX5[1,2]` to GND and `HEX3[6]`/`HEX5[6]` to VCC.

---

## 4. Synthesis & Fitter Resource Utilization

### 4.1 `quartus_detect` & `quartus_fit` Tool Outputs
- **`quartus_detect({})`:** `status: "ok"`, `install_root: "C:\\altera_lite\\24.1std"`, `version: "24.1std.0"`, `build: "1077"`, `edition: "Lite"`, `banner: "Version 24.1std.0 Build 1077 03/04/2025 SC Lite Edition"`, `missing_tools: ["quartus_ipgenerate"]`.
- **`quartus_fit` (`20261126-010644-quartus_fit-13128.log`):** `status: "success"`, `return_code: 0`, `duration_s: 47.89` (Quartus elapsed `00:00:48`, total CPU `00:01:31`), `error_count: 0`, `critical_warning_count: 0`, **`warning_count: 4`**:
  1. `Warning (18236)`: `NUM_PARALLEL_PROCESSORS` not set in `.qsf` (parallel compilation still used 16 detected processors).
  2. `Warning (292013)`: Feature LogicLock requires a subscription license (informational Lite Edition notice).
  3. `Warning (15714)`: Output pins lack explicit drive strength/slew rate assignments and use Quartus defaults.
  4. `Warning (169177)`: AN 447 `3.3-V LVTTL` interfacing notice on `CLOCK_50` (`PIN_Y2`).
- **Synthesis (`.map.summary` / `.map.rpt`):** `0` errors, `38` warnings (`18236`, `276027` dual-clock RAM inference on `async_fifo:u_af|mem_rtl_0`, `13024`/`13410` constant pins, `21074`/`15610` unused pins, and `9` pre-fit `332182` `set_max_skew` notices prior to Fitter placement).

### 4.2 Device Utilization (`map.summary` vs `fit.summary` / `fit.rpt`)
| Resource (`EP4CE115F29C7`) | Synthesis (`.map.summary`) | Fitter (`.fit.summary` / `.fit.rpt`) | Available | % Used |
|---|---:|---:|---:|---:|
| Total logic elements | 420 | **389** | 114,480 | `< 1 %` |
| Total combinational functions | 273 | **279** (`71` comb-only, `208` comb+reg) | 114,480 | `< 1 %` |
| Dedicated / Total logic registers | 318 / 318 | **318** / **318** (`110` reg-only, `208` comb+reg) | 114,480 / 117,053 | `< 1 %` |
| Total pins | 106 | **106** (`23` in, `83` out) | 529 | `20 %` |
| Total virtual pins | 0 | **0** | — | `0 %` |
| Total memory bits / M9K blocks | 128 / — | **128** (`9,216` impl bits) / **1** (`M9K_X78_Y23_N0`) | 3,981,312 / 432 | `< 1 %` |
| Embedded Multipliers / PLLs | 0 / 1 | **0** / **1** (`altpll_fifo:u_pll` at `PLL_1`) | 532 / 4 | `0 %` / `25 %` |
| Global clocks / signals | — | **4** (`CLKCTRL_G1, G3, G4` + `raw_rst_n`) | 20 | `20 %` |

### 4.3 Per-Entity Utilization Breakdown (`topic7_fifo_de2_115.fit.rpt`)
| Hierarchy Node | Logic Cells `Total (Self)` | Dedicated Regs `Total (Self)` | Mem Bits / M9K | Role |
|---|---:|---:|---:|---|
| `\|top_module` | `389 (134)` | `318 (102)` | `128 / 1` | Top-level control, display CDC & 7-seg |
| `\|top_module\|async_fifo:u_af` | `83 (63)` | `71 (51)` | `128 / 1` | `altsyncram` (`16x8`) + `u_sync_r2w`/`w2r` (`20` FFs) |
| `\|top_module\|data_checker:u_dc` | `111 (111)` | `75 (75)` | `0 / 0` | `rd_valid_d1`, counters, LFSR/counter verify |
| `\|top_module\|pattern_generator:u_pg` | `26 (26)` | `17 (17)` | `0 / 0` | `PG_IDLE`/`PG_RUN`, counter + `8'hA5` LFSR |
| `\|top_module\|altpll_fifo:u_pll` | `2 (0)` | `1 (0)` | `0 / 0` | `altpll_fifo_altpll:auto_generated` (`PLL_1`) |
| `\|top_module\|synchronizer:u_rd_cnt_sync` | `16 (16)` | `16 (16)` | `0 / 0` | `8`-bit x `2`-stage Gray `dc_rd_count` bridge |
| `u_sw_wr_sync` + `u_sw_rd_sync` (`3`b x 2) | `6 + 6` | `6 + 6` | `0 / 0` | Switch synchronizers (`12` FFs) |
| `12` x `1`-bit `synchronizer` instances | `24` (`2` each) | `24` (`2` each) | `0 / 0` | Reset (`3`), soft-clear (`2`), freeze (`1`), HB (`2`), handshake (`2` pairs=`4`) |

---

## 5. TimeQuest `.sdc` & Multi-Corner STA Results

### 5.1 Targeted CDC Constraint Philosophy (`fpga/topic7_fifo_de2_115.sdc`)
Rather than applying a blanket `set_clock_groups -asynchronous` directive—which would disable skew checks on multi-bit Gray-code buses and leave synchronizer boundaries unchecked—`topic7_fifo_de2_115.sdc` uses targeted CDC constraints so all intra-domain paths and `sync_pipe[0] -> sync_pipe[1]` registers remain fully timed:
- **Clocks:** `create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]`, `derive_pll_clocks`, `derive_clock_uncertainty`.
- **Gray-Code Pointer CDC (`stage-0`):** `set_max_delay` (`10.000 ns` on `u_af|wr_gray -> u_sync_w2r` and `u_af|rd_gray -> u_sync_r2w`; `20.000 ns` on `rd_cnt_gray_q -> u_rd_cnt_sync`), `set_false_path -hold`, and **`set_max_skew`** (`4.000 ns` / `4.000 ns` / `6.000 ns`). While pre-fit synthesis emits `Warning (332182)` before placement, **`quartus_fit` and `quartus_sta` resolve every constraint with `0` ignored SDC filters**.
- **Storage, Handshakes, Resets & I/O:** `set_false_path` on `*u_af|*mem* -> *u_af|dout[*]` and hold-stable `wr_snap_*`/`rd_snap_* -> disp_*`; `set_max_delay` (`10/20 ns`) + `set_false_path -hold` on heartbeat and req/ack toggle inputs; `set_false_path` on async reset clear sources (`KEY[0]`, `*u_pll*pll_lock_sync* -> *u_rst_*|sync_pipe*`) and async board I/O (`KEY[*]`, `SW[*]`, `LEDR[*]`, `LEDG[*]`, `HEX0..7[*]`).

### 5.2 `quartus_timing` Execution, Fmax & Multi-Corner Slacks
Both M5B (`20261126-010652-quartus_sta-13128.log`, `duration_s: 2.68`) and M7 read-only re-verification (`20261126-102404-quartus_sta-17988.log`, `duration_s: 5.53`) returned `status: "success"`, `return_code: 0`, `error_count: 0`, `critical_warning_count: 0`, `warning_count: 1` (`18236`), **`timing_met: true`**, **`worst_setup_slack_ns: 5.202`**, **`worst_hold_slack_ns: 0.164`**, with **`TNS = 0.000 ns`** across every corner:

| Clock Domain | Target | `Slow 1200mV 85C` Fmax (Restricted) | `Slow 1200mV 0C` Fmax (Restricted) |
|---|---|---|---|
| `CLOCK_50` | `20.000 ns` (`50.0 MHz`) | `311.14 MHz` (`250.0 MHz` max I/O toggle) | `342.11 MHz` (`250.0 MHz` max I/O toggle) |
| `u_pll\|...\|clk[0]` (`wr_clk`) | `10.000 ns` (`100.0 MHz`) | `222.87 MHz` (`222.87 MHz`) | `248.51 MHz` (`248.51 MHz`) |
| `u_pll\|...\|clk[1]` (`rd_clk`) | `27.000 ns` (`37.04 MHz`) | `206.78 MHz` (`206.78 MHz`) | `228.26 MHz` (`228.26 MHz`) |

| Corner Model | Setup (`clk[0]` / `clk[1]` / `CLOCK_50`) | Hold (`clk[0]` / `clk[1]` / `CLOCK_50`) | Recovery (`clk[0]` / `CLOCK_50` / `clk[1]`) | Removal (`CLOCK_50` / `clk[1]` / `clk[0]`) | Min Pulse Width (`clk[0]` / `CLOCK_50` / `clk[1]`) |
|---|---:|---:|---:|---:|---:|
| `Slow 1200mV 85C` | `5.202` / `8.342` / `11.301` | `0.360` / `0.387` / `0.415` | `7.103` / `17.193` / `23.445` | `1.018` / `1.194` / `1.205` | `4.699` / `9.678` / `13.193` |
| `Slow 1200mV 0C` | `5.754` / `8.471` / `11.063` | `0.315` / `0.340` / `0.384` | `7.317` / `17.446` / `23.733` | `0.919` / `1.100` / `1.111` | `4.690` / `9.688` / `13.186` |
| `Fast 1200mV 0C` | `7.377` / `9.138` / `10.752` | `0.164` / `0.175` / `0.183` | `8.526` / `18.500` / `25.106` | `0.470` / `0.558` / `0.564` | `4.752` / `9.242` / `13.256` |

- **Worst Paths (`.sta.rpt`):**
  - Worst Setup (`Slow 1200mV 85C`, **`5.202 ns`**): `wr_req_tgl_sys` (`CLOCK_50`) -> `synchronizer:u_disp_wr_req|sync_pipe[0][0]` (`clk[0]`), `Relationship = 10.000 ns`, `Clock Skew = -3.300 ns`, `Data Delay = 1.446 ns`. Worst intra-domain `clk[0]` setup path is **`5.513 ns`** (`u_af|u_sync_r2w|sync_pipe[1][4]` -> `u_af|almost_full`).
  - Worst Hold (`Fast 1200mV 0C`, **`0.164 ns`**): `synchronizer:u_sw_wr_sync|sync_pipe[1][2]` -> `async_fifo:u_af|wr_bin[0]` (`clk[0]`), `Clock Skew = 0.244 ns`, `Data Delay = 0.492 ns`.
- **Unconstrained Paths:** **`0` Setup / `0` Hold** across all six TimeQuest categories (`Illegal Clocks`, `Unconstrained Clocks`, `Unconstrained Input Ports`, `Unconstrained Input Port Paths`, `Unconstrained Output Ports`, `Unconstrained Output Port Paths`).
- **Metastability Summary:** `Number of Synchronizer Chains Found: 20`, `Shortest Synchronizer Chain: 2 Registers`, `Typical MTBF of Design is 1e+09 years or 3.15e+16 seconds`, `Fraction of Chains for which MTBFs Could Not be Calculated: 0.400`, `Worst Case Available Settling Time`: `9.116 ns` (`Slow 85C`), `9.204 ns` (`Slow 0C`), `9.569 ns` (`Fast 0C`).

---

## 6. Hardware Status, Unverified Scope & Step-by-Step Programming Plan

### 6.1 Disabled MCP Tools & Absence of `.sof` Bitstream
Inspection of `C:\Users\ADMIN\.gemini\antigravity\mcp\quartus-fpga-assistant_quartus-fpga-assistant\*.json` confirms that `quartus_device_check`, `quartus_ip_check`, `quartus_project_create`, `quartus_compile`, and `quartus_program` all define `"parameters": null` (disabled in the active MCP config). Because `AGENTS.md` Rule 1 prohibits bypassing MCP tools with manual shell `quartus_asm` or `quartus_sh --flow compile` commands, `fpga/output_files/topic7_fifo_de2_115.sof` was **not** generated (`fpga/output_files/` contains `.map.*`, `.fit.*`, `.sta.*`, `.flow.rpt`, and `.pin`).

### 6.2 Physical Hardware Detection & Explicitly Unverified Scope
Direct execution of `C:\altera_lite\24.1std\quartus\bin64\jtagconfig.exe` returned `No JTAG hardware available` (exit code `4`), and `quartus_program` was not invoked (`AGENTS.md` Rule 2). Therefore, the following remain **UNVERIFIED WITHOUT HARDWARE**:
1. **`.sof` Bitstream Assembly (`quartus_asm`):** Not generated under current MCP configuration.
2. **USB-Blaster JTAG Programming:** No DE2-115 hardware connected.
3. **SignalTap II Logic Analyzer Capture:** No on-chip waveform capture performed.
4. **Physical On-Board DE2-115 LED / 7-Segment Verification:** Visual silicon verification of `LEDR[17:0]`, `LEDG[8:0]`, and `HEX0`–`HEX7` remains pending hardware availability.

### 6.3 Step-by-Step Programming & Hardware Verification Plan (Requires Explicit User Approval)
1. Enable `quartus_compile` / `quartus_program` MCP tools and run `quartus_compile` on `fpga/topic7_fifo_de2_115.qpf` to assemble `fpga/output_files/topic7_fifo_de2_115.sof` (`0` errors).
2. Connect the DE2-115 board via USB-Blaster and run `quartus_program(action="detect")` to verify `EP4CE115F29` (`0x020F70DD`) on the JTAG chain.
3. Execute `quartus_program(action="plan", sof="fpga/output_files/topic7_fifo_de2_115.sof")`, present the confirmation plan to the user, wait for explicit `"yes"`, and then execute `quartus_program(action="program", user_confirmed=true, ...)`.
4. Verify on board: `LEDG[0]=1` (`pll_locked`) and `LEDG[3:4]` heartbeats; `SW[0]=1` counter & `SW[1]=1` LFSR (`LEDR[6]=1`, `HEX1:0=00`, `HEX7:6` counting); `SW[2]=1` full (`LEDR[0]=1`, `HEX3:2=10`); `SW[3]=1` empty (`LEDR[1]=1`, `HEX5:4=00`); `KEY[3]=0` HEX freeze; mid-run `SW[1]` fault (`LEDR[5]=1, LEDR[7]=1`) and `KEY[1]=0` recovery.
