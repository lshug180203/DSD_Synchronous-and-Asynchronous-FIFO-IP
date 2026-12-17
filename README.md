# Topic 7: Synchronous and Asynchronous FIFO IP (Terasic DE2-115)

**Course:** Digital System Design (DSD) — Midterm Project (Topic 7)  
**Target FPGA Board:** Terasic DE2-115 (`Cyclone IV E`, device `EP4CE115F29C7`)  
**Primary Tools:** Icarus Verilog `12.0` (`-g2012 -Wall`), Intel Quartus Prime `24.1std.0 Build 1077 Lite Edition`  
**Status:** M1–M7 & Hardware Bring-Up Complete (`4/4` Unit/Integration TBs + `190/190` E2E PASS; Quartus Fit/ASM/STA `timing_met=true`, `.sof` assembled; **7 DE2-115 hardware scenarios verified on physical board** — see [Verified Results](#6-verified-kpis--hardware-verification))

---

## 1. Project Overview

This repository implements an original, synthesizable SystemVerilog IP suite for **Synchronous FIFO**, **Asynchronous CDC FIFO**, and an **AMBA APB4 Status/Control Slave**, integrated into an end-to-end **Terasic DE2-115** hardware demonstration system:

- **`sync_fifo` (`rtl/sync_fifo.sv`)**: Single-clock parameterized FIFO (`DATA_WIDTH=8`, `FIFO_DEPTH=16`, `ALMOST_FULL_THRESHOLD=14`, `ALMOST_EMPTY_THRESHOLD=2`) with modulo-`FIFO_DEPTH` pointer wrap (supporting both power-of-2 and non-power-of-2 depths `>= 2`), MSB phase bit, 1-cycle registered `dout`, conservative simultaneous read/write handling, and overflow/underflow protection.
- **`synchronizer` (`rtl/synchronizer.sv`)**: Parameterized (`WIDTH=5`, `STAGES=2`) 2-FF CDC synchronizer using `` `ifdef ALTERA_RESERVED_QIS `` Quartus `altera_attribute` directives and `ASYNC_REG = "TRUE"` for non-Quartus tools.
- **`async_fifo` (`rtl/async_fifo.sv`)**: Dual-clock (`wr_clk`/`rd_clk`, power-of-2 `FIFO_DEPTH >= 4`) FIFO with registered Gray-code pointers (`bin ^ (bin >> 1)`), bidirectional 2-FF `synchronizer` instances, Cummings full/empty detection, domain-isolated `wr_occupancy` and `rd_occupancy` counters (`rd_occ <= true_occ <= wr_occ`), and dual-port storage inferred as 1 `M9K` (`altsyncram`).
- **`apb_fifo_slave` (`rtl/apb_fifo_slave.sv`)**: Zero-wait-state (`PREADY=1`) AMBA APB4 slave (`0x00`–`0x20`) exposing Sync FIFO status/count and Async FIFO status/write-count/read-count/checker error & demo status via dual autonomous 4-phase toggle-handshake CDC snapshot bridges (with Cycle-1 `0xA` clobber prevention), `SETUP`-latched `PRDATA`/`PSLVERR`, and strict error reporting on unmapped, unaligned, or RO-write accesses.
- **DE2-115 Hardware Demo (`rtl/pattern_generator.sv`, `rtl/data_checker.sv`, `rtl/top_module.sv`, `fpga/ip/altpll_fifo.v`)**: `ALTPLL` (`50.0 MHz` -> `100.000 MHz` `wr_clk` and `37.037 MHz` `rd_clk`), 3 PLL-lock-gated domain reset synchronizers, incrementing & `8'hA5`-seeded Fibonacci LFSR pattern generator, stall-safe `rd_valid_d1` data checker (`PASS_MIN_COUNT=256`), dual 4-phase display CDC bridges, `HEX7:HEX6` Gray-code `rd_count` CDC bridge, and `106/106` CSV-verified DE2-115 board I/O pins.

---

## 2. Requirement Provenance (Mandatory vs. Guide vs. Improvements)

Per `ORIGINAL_REQUEST.md` (`R1`) and `Topic7_Synchronous_and_Asynchronous_FIFO_IP_Guide.docx`, this project explicitly distinguishes:

| Category | Scope | Examples in This Repository |
|---|---|---|
| **Mandatory Requirements** | Core prompt requirements (`R1`–`R6`, Guide `§1.1`, `§15` #1–#19) | Original `sync_fifo`, `async_fifo` (Gray + 2-FF syncs + domain-isolated occupancy), `apb_fifo_slave` (APB4 + safe CDC + invalid-addr error), self-checking unit/system TBs (unrelated clocks, queue scoreboards, assertions, coverage, logs/VCDs), DE2-115 Quartus project (`EP4CE115F29C7`, `ALTPLL`, `pattern_generator`, `data_checker`, CSV pins, zero Xilinx files), English deliverables `D1`–`D6`. *(Optional stretch goals FWFT & standalone MTBF report are excluded per `R6`.)* |
| **Guide Suggestions** | Non-binding conventions labeled *"đề xuất"*, *"ví dụ"*, *"gợi ý"* | `14`/`2` thresholds for `DEPTH=16`; `0x00`–`0x18` APB register offsets & `STATUS[3:0]` layout; `LEDR[7:0]` base bit mapping; `TC01`–`TC10`; `100 MHz` vs. `~37 MHz` (`37.037 MHz`) example; directory layout adapted to SystemVerilog + Quartus. |
| **Agent-Proposed Improvements** | Engineering enhancements verified across M1–M6 | Dual 4-phase toggle-handshake CDC bridges with Cycle-1 `0xA` clobber fix & Co-Reset Rule (`ISS-008`); `HEX7:HEX6` Gray-code `rd_count[7:0]` bridge (`ISS-013`); `0x1C FIFO_INFO` (`0x0701_1008`) & `0x20 DEMO_STATUS`; `KEY[1]` soft-clear, `KEY[3]` HEX freeze, `SW[2]`/`SW[3]` stall/throttle; modulo-`FIFO_DEPTH` `sync_fifo` wrap; stall-safe `rd_valid_d1`; `HEX3` mixed-bank per-pin `.tcl` & targeted `set_max_skew` SDC; `TC11`–`TC12` & 5-tier `190`-test opaque-box E2E suite (`$WarnCount -eq 0` gate). |

---

## 3. Repository Directory Layout

```text
Topic7_FIFO_IP/
├── rtl/                                  # Synthesizable SystemVerilog RTL (D2)
│   ├── sync_fifo.sv                      # Single-clock synchronous FIFO
│   ├── synchronizer.sv                   # Parameterized 2-FF CDC synchronizer
│   ├── async_fifo.sv                     # Dual-clock Gray-pointer async FIFO
│   ├── apb_fifo_slave.sv                 # AMBA APB4 status/control slave + CDC bridges
│   ├── pattern_generator.sv              # Counter / 8'hA5 LFSR pattern generator
│   ├── data_checker.sv                   # Stall-safe 1-cycle aligned pattern checker
│   └── top_module.sv                     # Terasic DE2-115 top-level integration
├── fpga/                                 # Quartus Prime 24.1std.0 DE2-115 Project (D4)
│   ├── topic7_fifo_de2_115.qpf           # Quartus project file
│   ├── topic7_fifo_de2_115.qsf           # Cyclone IV E EP4CE115F29C7 settings & sources
│   ├── topic7_fifo_de2_115.sdc           # Targeted TimeQuest CDC & I/O constraints
│   ├── constraints/DE2_115.qsf_assignments.tcl  # 106 per-pin CSV-matched assignments
│   ├── ip/altpll_fifo.{v,qip,_bb.v,.ppf} # qmegawiz ALTPLL (50 -> 100.0 + 37.037 MHz)
│   └── output_files/                     # .map/.fit/.asm/.sta.{rpt,summary}, .pin, .sof (0x005A11BF)
├── testbench/                            # Self-Checking Verification Suite (D3)
│   ├── tb_sync_fifo.sv                   # Unit TB (4 configs, TC01-12 + 17,536 random txns)
│   ├── tb_async_fifo.sv                  # Unit TB (4 clock profiles, 40,130 writes)
│   ├── tb_apb_fifo_slave.sv              # Unit TB (2 configs, 17,352 FIFO / 4,250 APB txns)
│   ├── tb_top.sv                         # DE2-115 top integration TB (2,118 checked words)
│   ├── e2e/                              # Opaque-box 5-tier E2E suite (190 tests)
│   │   ├── e2e_common.svh
│   │   ├── run_e2e.ps1
│   │   └── tier1_feature_e2e.sv .. tier5_adversarial_e2e.sv
│   ├── logs/                             # 9 fresh simulation .log files
│   └── waves/                            # 9 fresh .vcd waveform dumps
├── docs/                                 # Technical Reference Docs (D1)
│   ├── ARCHITECTURE.md
│   ├── INTERFACE_SPEC.md
│   ├── REGISTER_MAP.md
│   └── IMPLEMENTATION_NOTES.md
├── reports/                              # Formal Deliverables (D1, D3, D4, D5)
│   ├── D1_Design_Specification.md
│   ├── D3_Verification_Report.md
│   ├── FPGA_IMPLEMENTATION_REPORT.md
│   └── D5_Technical_Report.md
├── presentation/
│   ├── Topic7_Synchronous_and_Asynchronous_FIFO_IP_Presentation.pptx # 18-slide Widescreen Presentation (D6)
│   ├── D6_Presentation.pptx                                          # Presentation mirror
│   └── generate_pptx.py                                              # Automated PPTX slide generator
├── README.md                             # This file
├── WORKSPACE_ANALYSIS.md                 # Phase 0 tooling & pin findings + M5B/M7 addendum
├── IMPLEMENTATION_PLAN.md                # Phased M1-M7 plan + closure status
├── INTERFACE_SPEC.md                     # Authoritative frozen interface contract
├── REQUIREMENT_TRACEABILITY_MATRIX.md    # R1-R6 / F01-F18 / TC traceability
├── PROJECT_STATUS.md                     # Phase/deliverable status & verified KPIs
├── INTEGRATION_ISSUES.md                 # ISS-001..ISS-016 engineering log
├── FINAL_CHECKLIST.md                    # Requirement & acceptance sign-off checklist
└── FINAL_ENGINEERING_REVIEW.md           # End-to-end M1-M7 engineering review
```

---

## 4. Quick-Start Simulation Commands

All simulations run cleanly on **Icarus Verilog `12.0` (`-g2012 -Wall`) + `vvp`** from `c:\Users\ADMIN\Documents\DSD\Topic7_FIFO_IP` with **0 compile warnings** and **0 errors**:

### 4.1 Full 5-Tier Opaque-Box E2E Suite (`190/190` Tests)
```powershell
powershell -ExecutionPolicy Bypass -File testbench\e2e\run_e2e.ps1 -Wave
```
*(Enforces `$WarnCount -eq 0`, executes `tier1`–`tier5` at default seed `20261125`, writes `.log` and `.vcd` files to `testbench/logs/` and `testbench/waves/`, and cleans `.vvp` binaries.)*

### 4.2 Unit & Integration Testbenches
```powershell
iverilog -g2012 -Wall -s tb_sync_fifo -o tb_sync_fifo.vvp rtl/sync_fifo.sv testbench/tb_sync_fifo.sv
vvp tb_sync_fifo.vvp

iverilog -g2012 -Wall -s tb_async_fifo -o tb_async_fifo.vvp rtl/synchronizer.sv rtl/async_fifo.sv testbench/tb_async_fifo.sv
vvp tb_async_fifo.vvp

iverilog -g2012 -Wall -s tb_apb_fifo_slave -o tb_apb_fifo_slave.vvp rtl/synchronizer.sv rtl/sync_fifo.sv rtl/async_fifo.sv rtl/apb_fifo_slave.sv testbench/tb_apb_fifo_slave.sv
vvp tb_apb_fifo_slave.vvp

iverilog -g2012 -Wall -s tb_top -Y .sv -Y .v -y rtl -y fpga/ip -l "C:\altera_lite\24.1std\quartus\eda\sim_lib\altera_mf.v" -o tb_top.vvp testbench/tb_top.sv
vvp tb_top.vvp
```
*(Delete temporary `.vvp` binaries after execution to keep the workspace clean.)*

---

## 5. DE2-115 Board Mapping & Quartus Project

- **Project File:** `fpga/topic7_fifo_de2_115.qpf` (device `EP4CE115F29C7`, top entity `top_module`).
- **Quartus MCP Tools Executed (`quartus-fpga-assistant`):**
  - `quartus_detect({})` -> `Version 24.1std.0 Build 1077 03/04/2025 SC Lite Edition`
  - `quartus_fit({"project": ".../fpga/topic7_fifo_de2_115.qpf", "run_prerequisites": true})` -> `status="success"`, `return_code=0`
  - `quartus_timing({"project": ".../fpga/topic7_fifo_de2_115.qpf", "worst_paths": 10})` -> `status="success"`, `return_code=0`, `timing_met=true`
- **Controls & Displays (`106/106` pins verified against `DE2_115_pin_assignments.csv`):**
  - `KEY[0]` (`PIN_M23`, active-low): Global reset (`KEY[0] & pll_locked`)
  - `KEY[1]` (`PIN_M21`, active-low): Soft-clear / restart
  - `KEY[2]` (`PIN_N21`, active-low): Reserved / unused (pinned in `.qsf`)
  - `KEY[3]` (`PIN_R24`, active-low): Freeze `HEX0`–`HEX7` while `LEDR`/`LEDG` stay live
  - `SW[0]` enable, `SW[1]` mode (`0`=counter, `1`=LFSR `8'hA5`), `SW[2]` read-stall, `SW[3]` write-throttle (`SW[17:4]` reserved)
  - `LEDR[7:0]`: `{test_fail, test_pass, error_detected, test_running, almost_empty, almost_full, empty, full}`
  - `LEDR[12:8]` / `LEDR[17:13]`: `wr_occupancy[4:0]` / `rd_occupancy[4:0]`
  - `LEDG[8:0]`: `{4'b0000, rd_heartbeat, wr_heartbeat, test_running, test_pass, pll_locked}`
  - `HEX1:HEX0` = `error_count[7:0]`, `HEX3:HEX2` = `wr_occupancy`, `HEX5:HEX4` = `rd_occupancy`, `HEX7:HEX6` = `rd_count[7:0]` (active-low; `HEX3[1:0]` at `2.5 V` Bank 5 and `HEX3[6:2]` at `3.3-V LVTTL` Bank 4).

---

## 6. Verified KPIs & Hardware Verification

### Verified Results
- **Simulation (`4/4` Unit/Integration TBs + `190/190` E2E Tiers 1–5, `0` warnings, `0` errors):**
  - `tb_sync_fifo`: `16/16` cov bins, `17,536` random txns + `TC01`–`TC12` across 4 configs (`8x16`, `8x6`, `8x10`, `32x8`).
  - `tb_async_fifo`: `40,130` accepted writes / `40,126` reads (`reset_discarded=4`, `q_rem=0`) across 4 clock profiles (`100/37.037`, `37.037/100`, `100/97`, `100/100 +3.3ns`).
  - `tb_apb_fifo_slave`: `20/20` cov bins, `17,352` FIFO + `4,250` APB4 txns (`CFG0`+`CFG1`), 6/6 Challenger probes, Questa `vlog -sv +define+SVA` / `-lint` clean.
  - `tb_top`: `12/12` cov bins, `6`-cycle PLL lock, `2,118` checked Counter+LFSR words (`wr=2,180`, `rd=2,165`, `q_rem=0`).
  - `testbench/e2e/`: `75 + 75 + 18 + 8 + 14 = 190/190 PASS`, `661` `E2E_CHECK`s, `66` `assert()`s, `0` warnings, `9` fresh logs & `9` fresh VCDs, `0` `.vvp` leftovers, Whole-Project Forensic Auditor `CLEAN`.
- **Quartus Prime `24.1std.0` Full Compilation (`EP4CE115F29C7`):**
  - **Utilization:** `389 / 114,480 (<1%)` LEs (`420` map), `279` combinational functions, `318` registers, `106 / 529 (20%)` pins (`0` CSV mismatches), `128` memory bits (`1 / 432` M9K at `M9K_X78_Y23_N0`), `1 / 4 (25%)` PLLs (`PLL_1`), `0` errors, `0` critical warnings.
  - **Bitstream (`quartus_asm` / `.sof`):** Full Quartus compilation flow succeeded (`0` errors, `27 s` elapsed), generating `fpga/output_files/topic7_fifo_de2_115.sof` (`3,541,772` bytes, JTAG usercode/checksum `0x005A11BF`).
  - **TimeQuest STA (`timing_met=true`):** Worst setup slack `5.202 ns` (`Slow 1200mV 85C`), worst hold slack `0.164 ns` (`Fast 1200mV 0C`), all `TNS = 0.000 ns`, Fmax `222.87 MHz` (`wr_clk` 100 MHz) / `206.78 MHz` (`rd_clk` 37.037 MHz) / `311.14 MHz` (`CLOCK_50`, restricted `250.0 MHz`), `0` unconstrained paths, `20` synchronizer chains (`MTBF = 1e+09 years`).
- **Physical Terasic DE2-115 Hardware Verification (`7 / 7` Scenarios Verified on Silicon):**
  - Programmed onto physical DE2-115 (`EP4CE115F29C7`) via USB-Blaster and verified across all `7` demonstration scenarios (`../demo/kịch bản 1..7`): idle empty state (`LEDR[1,3]=1`, `LEDG[0,3,4]=1`), continuous Counter streaming (`LEDR[6]=1 PASS`, `HEX1:0=00`), `KEY[3]` HEX freeze (`55`/`04`/`E0`), `SW[1]=1` LFSR streaming (`LEDR[6]=1 PASS`, `HEX1:0=00`), `SW[2]=1` read-stall (`HEX7:6=A7`, `HEX5:4=10`, `HEX3:2=10`, `LEDR[0]=1 full`), `SW[3]=1` write-throttle (`LEDR[1]=1 empty`, `HEX5:4=00`, `HEX3:2=00`), and mid-run `SW[1]` fault injection (`LEDR[5,7]=1`, `HEX1:0=59`) with `KEY[1]` soft-clear recovery (`HEX1:0=00`). *(Optional SignalTap II on-chip logic analyzer capture was not performed.)*

---

## 7. Deliverables Index

| Deliverable | Path | Description |
|---|---|---|
| **D1** | `reports/D1_Design_Specification.md`, `docs/*.md` | Pre-RTL Design Specification & aligned Architecture/Interface/Register/Implementation docs |
| **D2** | `rtl/*.sv` | Complete original synthesizable RTL (`7` modules) |
| **D3** | `reports/D3_Verification_Report.md`, `testbench/` | Verification Report, 4 Unit/Integ TBs, 5-tier E2E suite, `9` logs, `9` VCDs |
| **D4** | `reports/FPGA_IMPLEMENTATION_REPORT.md`, `fpga/` | DE2-115 Quartus Prime Project, Pin Constraints, Fit/STA Reports & Hardware Plan |
| **D5** | `reports/D5_Technical_Report.md`, `reports/Topic7_Synchronous_and_Asynchronous_FIFO_IP_Report.pdf` | Comprehensive Technical Report (Markdown + Complete Illustrated PDF with Waveforms & 7 Hardware Demo Photos) |
| **D6** | `presentation/Topic7_Synchronous_and_Asynchronous_FIFO_IP_Presentation.pptx`, `presentation/generate_pptx.py` | Technical Presentation (`18` slides, 16:9 widescreen, embedded waveform diagrams, ~15-min talk + speaker notes) |
| **Closure** | `FINAL_CHECKLIST.md`, `FINAL_ENGINEERING_REVIEW.md` | Requirement/Guide checklist & end-to-end engineering sign-off |
