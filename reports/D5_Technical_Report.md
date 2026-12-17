# Deliverable D5: Technical Report — Topic 7 Synchronous and Asynchronous FIFO IP with AMBA APB4 Interface and Terasic DE2-115 Implementation

**Project:** Digital System Design (DSD) Midterm Project — Topic 7  
**Target FPGA Platform:** Terasic DE2-115 (`Intel/Altera Cyclone IV E`, `EP4CE115F29C7`)  
**EDA Toolchain:** Icarus Verilog `12.0` (`iverilog -g2012 -Wall` + `vvp`), Questa `vlog` `2024.3` (lint/SVA syntax check), Intel Quartus Prime `24.1std.0 Build 1077` Lite Edition  
**Report Classification:** Deliverable D5 (Mandatory Engineering Report, 12–20 Pages Equivalent)  
**Date:** 2026-11-26  

---

## Table of Contents

1. [Executive Summary & Requirement Provenance](#1-executive-summary--requirement-provenance)
2. [FIFO Fundamentals & Clock-Domain Crossing Theory](#2-fifo-fundamentals--clock-domain-crossing-theory)
3. [AMBA APB4 Protocol & System Architecture](#3-amba-apb4-protocol--system-architecture)
4. [RTL Microarchitecture & Design Decisions](#4-rtl-microarchitecture--design-decisions)
5. [Verification Strategy & Simulation Results](#5-verification-strategy--simulation-results)
6. [Terasic DE2-115 FPGA Implementation & Timing Closure](#6-terasic-de2-115-fpga-implementation--timing-closure)
7. [Engineering Challenges, Root-Cause Fixes & Lessons Learned](#7-engineering-challenges-root-cause-fixes--lessons-learned)
8. [Conclusion, Compliance Matrix & References](#8-conclusion-compliance-matrix--references)

---

## 1. Executive Summary & Requirement Provenance

Digital Systems-on-Chip (SoCs) require elastic FIFO buffering both within a single clock domain and across unrelated clock domains, paired with a standard AMBA APB4 status/control bus interface. This report documents the architecture, RTL microarchitecture, multi-tier verification, and Intel Quartus Prime `24.1std.0` Terasic DE2-115 (`EP4CE115F29C7`) FPGA implementation of **Topic 7: Synchronous and Asynchronous FIFO IP**. All FIFO and APB4 RTL (`rtl/*.sv`) was written from scratch without open-source core copies or vendor FIFO megafunctions (`scfifo`, `dcfifo`, `fifo_generator`, `xpm_fifo`); vendor IP is limited strictly to clock synthesis (`fpga/ip/altpll_fifo.v`).

### 1.1 Requirement Provenance Classification

Per Requirement `R1` and `Topic7_Synchronous_and_Asynchronous_FIFO_IP_Guide.docx`, Table 1-1 distinguishes **Mandatory Requirements** (`M-01`–`M-06`), **Guide Suggestions** (`G-01`–`G-06`), and **Agent-Proposed Improvements** (`A-01`–`A-08`). Stretch goals (Guide §11, §15 #20–#21: FWFT mode and standalone MTBF report) are **explicitly excluded** per `ORIGINAL_REQUEST.md` `R6`; Quartus STA's native MTBF metric is cited solely as observed tool output.

| Class | ID | Source | Summary | Artifact(s) |
|---|---|---|---|---|
| **Mandatory** | **M-01** | Guide §1.1, §3.1, §15; `R2` | Parameterized `sync_fifo`, single clock, active-low reset, accepted R/W gating, sim R/W occupancy hold, overflow/underflow protection, 4 flags, `occupancy`. | `rtl/sync_fifo.sv` |
| **Mandatory** | **M-02** | Guide §1.1, §3.2, §4, §15; `R2` | Parameterized `async_fifo` (`wr_clk`/`rd_clk`), Gray pointers (`b^(b>>1)`), two 2-FF synchronizers, domain-local flags, domain-isolated `wr_occupancy`/`rd_occupancy`. | `rtl/synchronizer.sv`, `rtl/async_fifo.sv` |
| **Mandatory** | **M-03** | Guide §1.1, §7, §15 #11; `R3` | APB4 slave (`PCLK`/`PRESETn`, `PSEL`, `PENABLE`, `PREADY`, `PADDR`, `PWRITE`, `PWDATA`, `PRDATA`, `PSLVERR`), safe CDC, defined `PCLK` ownership & invalid-address response. | `rtl/apb_fifo_slave.sv` |
| **Mandatory** | **M-04** | Guide §1.1, §9, §15 #12–14; `R4` | Self-checking unit/system TBs, `TC01`–`TC12`, random unrelated-clock traffic, queue scoreboards (`0` loss/dup/reorder), assertions, coverage, logs, VCDs. | `testbench/tb_*.sv`, `testbench/e2e/*` |
| **Mandatory** | **M-05** | Guide §1.1, §10, §15 #15–19; `R5` | DE2-115 Quartus project (`EP4CE115F29C7`, 0 Xilinx files, CSV pins): `ALTPLL` (`100`/`~37 MHz`), `pattern_generator`, `data_checker`, LEDs/HEX, `.qpf`/`.qsf`/`.sdc`, timing closure or honest hardware caveats. | `rtl/pattern_generator.sv`, `rtl/data_checker.sv`, `rtl/top_module.sv`, `fpga/*` |
| **Mandatory** | **M-06** | Guide §12; `R1`, `R6` | Original RTL (no vendor FIFO IP) and English deliverables `D1`–`D6` citing verified results only. | `docs/*`, `reports/*`, `presentation/*` |
| **Guide** | **G-01** | Guide §5.3 | Default thresholds `14` (`almost_full`) and `2` (`almost_empty`) for `FIFO_DEPTH=16`, `DATA_WIDTH=8`. | `INTERFACE_SPEC.md`, `rtl/*.sv` |
| **Guide** | **G-02** | Guide §7.3 | Proposed APB offsets `0x00`–`0x18` and `STATUS[3:0]` bit layout (`{ae, af, empty, full}`). | `rtl/apb_fifo_slave.sv` |
| **Guide** | **G-03** | Guide §10.3 | Suggested `LED0`–`LED7` mapping adopted verbatim on `LEDR[7:0]`, extended to `LEDR[17:8]`, `LEDG`, `HEX0`–`HEX7`. | `rtl/top_module.sv` |
| **Guide** | **G-04** | Guide §8.1 | Example layout adapted to SystemVerilog (`rtl/*.sv`), Quartus (`fpga/constraints/*.tcl`, no `.xdc`), `docs/`, `presentation/`, `testbench/e2e/`. | Workspace tree |
| **Guide** | **G-05** | Guide §9.2–9.3 | `TC01`–`TC10` extended with `TC11`–`TC12` (`ISS-004`); `~37 MHz` realized as exact `50*20/27 = 37.037 MHz`. | `tb_sync_fifo.sv`, `altpll_fifo.v` |
| **Guide** | **G-06** | Guide §§13–14 | 3-week/2-person schedule mapped to 10-phase Multi-Agent workflow (`M1`–`M7` + `E2E`). | Governance docs |
| **Agent** | **A-01** | M1/M4 (`ISS-008`) | Dual 4-phase toggle-handshake CDC bridges with Cycle-1 `0xA` clobber fix (`req=1` vs. `ack=0` + empty `rd_snap_hold`) & Co-Reset Rule. | `apb_fifo_slave.sv`, `top_module.sv` |
| **Agent** | **A-02** | M5A (`ISS-013`) | `HEX7:HEX6` Gray-code `dc_rd_count[7:0]` 2-FF bridge (`u_rd_cnt_sync`), eliminating `20/27 ns` LCM harmonic skip. | `rtl/top_module.sv` |
| **Agent** | **A-03** | M1/M4 (`ISS-007`, `ISS-011`) | Auxiliary `0x1C FIFO_INFO` (`0x0701_1008`) & `0x20 DEMO_STATUS`, strict RO/unmapped/unaligned `PSLVERR`, `SETUP`-registered timing. | `rtl/apb_fifo_slave.sv` |
| **Agent** | **A-04** | M1/M5A | Interactive `KEY[1]` soft-clear, `KEY[3]` HEX freeze, `SW[2]` read-stall, `SW[3]` write-throttle, `LEDG[3:4]` heartbeats, `HEX0`–`HEX7`. | `rtl/top_module.sv` |
| **Agent** | **A-05** | M1 (`ISS-009`, `ISS-011`) | Modulo-`FIFO_DEPTH` wrap (`>=2`) in `sync_fifo`, pow2 `>=4` in `async_fifo`, registered `_next` async occupancies. | `sync_fifo.sv`, `async_fifo.sv` |
| **Agent** | **A-06** | M1/M5A (`ISS-006`, `ISS-012`) | Stall-safe `rd_valid_d1` in `data_checker` and multi-width `8'hA5` LFSR replication in `pattern_generator`. | `pattern_generator.sv`, `data_checker.sv` |
| **Agent** | **A-07** | M5B (`ISS-003`) | Per-pin `DE2_115.qsf_assignments.tcl` preserving `HEX3` Bank 5 (`2.5 V`) / Bank 4 (`3.3-V LVTTL`) split & targeted `set_max_skew` SDC. | `fpga/constraints/`, `fpga/*.sdc` |
| **Agent** | **A-08** | E2E/M6 (`ISS-016`) | 5-tier opaque-box E2E suite (`190/190`, `0` DUT probes, `$WarnCount -eq 0`) + multi-config unit TBs. | `testbench/` |

### 1.2 Verified Key Performance Indicators (KPIs)

All metrics below were freshly verified with `RTL_MODIFIED = false` across M6 and M7:
- **RTL:** `7` original SystemVerilog modules (`1,365` lines) + `qmegawiz` `altpll_fifo.v` (`348` lines).
- **Unit & Integration Simulation (`iverilog 12.0 -g2012 -Wall` + `vvp`):** `4/4` `TEST PASSED`, `0` warnings, `0` errors: `tb_sync_fifo` (`16/16` cov, `4` configs, `17,536` random txns), `tb_async_fifo` (`40,130` wr / `40,126` rd across `4` clock profiles), `tb_apb_fifo_slave` (`20/20` cov, `17,352` FIFO / `4,250` APB4 txns + Questa `vlog` clean), and `tb_top` (`12/12` cov, `6`-cycle PLL lock, `2,118` checked words).
- **Opaque-Box E2E (`run_e2e.ps1 -Wave`, `Seed=20261125`):** `190/190 PASS` (`75+75+18+8+14`), `0` warnings, `0` DUT probes, `9` `.log` + `9` `.vcd`, `0` `.vvp` leftovers, Forensic Auditor **`CLEAN`**.
- **Quartus Prime `24.1std.0` (`EP4CE115F29C7`):** Full compilation flow (`map`, `fit`, `asm`, `sta`, `eda`) succeeded with `0` errors (`27 s` elapsed): `389` LEs (`<1%`), `279` comb, `318` regs, `1` M9K (`128` bits), `1` PLL, `106/106` CSV pins; `topic7_fifo_de2_115.sof` (`3,541,772` bytes, JTAG checksum `0x005A11BF`); `timing_met=true`, `WNS=5.202 ns`, `WHS=0.164 ns`, `TNS=0.000 ns`, `Fmax=222.87/206.78 MHz`, `0` unconstrained paths, `20` sync chains.
- **Physical DE2-115 Silicon Verification (`7/7` Scenarios):** Programmed via USB-Blaster JTAG and photo-verified across all `7` live scenarios (`demo/kịch bản 1..7`): idle empty, Counter streaming (`PASS`), `KEY[3]` HEX freeze (`55`/`04`/`E0`), LFSR mode (`PASS`), `SW[2]` read-stall full (`A7`, `10`/`10`), `SW[3]` write-throttle empty (`00`/`00`), and `SW[1]` fault injection (`HEX1:0=59`, `LEDR[5,7]=1`) + `KEY[1]` soft-clear recovery. *(Optional SignalTap II logic analyzer capture not performed.)*

---

## 2. FIFO Fundamentals & Clock-Domain Crossing Theory

### 2.1 Synchronous vs. Asynchronous Elastic Buffering

A FIFO stores $D$ words of width $W$ in $\text{mem}[0:D-1]$ and guarantees strict ordering without loss, duplication, or reordering. To distinguish empty ($\text{occ}=0$) from full ($\text{occ}=D$) when memory indices `ptr[ADDR_WIDTH-1:0]` coincide, each pointer carries an extra MSB wrap-around phase bit at index $\text{ADDR\_WIDTH} = \lceil\log_2 D\rceil$, giving $(\text{ADDR\_WIDTH}+1)$ bits total. Wrapping `addr` from $D-1 \to 0$ toggles `phase`: pointers are **empty** when `wr_ptr == rd_ptr` (same phase and address) and **full** when `wr_ptr[ADDR_WIDTH] != rd_ptr[ADDR_WIDTH]` with identical lower bits. In a synchronous FIFO, a single `clk` governs both pointers, making `occupancy` exact on every cycle. In an asynchronous FIFO, `wr_clk` and `rd_clk` are unrelated, so direct cross-domain pointer comparison violates setup/hold windows.

### 2.2 Metastability Physics and 2-FF Synchronization

When a flip-flop samples an asynchronous signal inside its setup/hold aperture $T_w$, its internal node enters an unstable metastable equilibrium that resolves exponentially slowly with silicon time constant $\tau$. For a single flip-flop clocked at $f_{clk}$ with asynchronous edge rate $f_{data}$ and settling slack $t_{res}$, $\text{MTBF}_1 = e^{t_{res}/\tau} / (T_0 \cdot f_{clk} \cdot f_{data})$. Placing two flip-flops in series (`sync_pipe[0] -> sync_pipe[1]`, `STAGES = 2`) isolates downstream combinational logic from `sync_pipe[0]` and grants nearly a full destination period for resolution, multiplying MTBF exponentially—provided synthesis preserves both registers with zero intermediate combinational logic (`rtl/synchronizer.sv`).

### 2.3 Binary Pointer Tearing vs. Gray Coding

Passing multi-bit binary pointers across clocks fails due to **pointer tearing**: at `5'b01111 -> 5'b10000`, all five bits toggle simultaneously, so minor routing skew lets a destination clock edge latch hybrid values (e.g., `5'b11111` or `5'b00000`), causing phantom full/empty flags. Reflected binary **Gray coding**, $G(b) = b \oplus (b \gg 1)$, ensures consecutive increments flip **at most one bit**. A destination edge near a transition resolves cleanly to either $G(b)$ or $G(b+1)$, never an unrelated count. Source Gray pointers (`wr_gray`, `rd_gray`) must be registered in the source domain to prevent combinational static hazards, and `async_fifo` requires power-of-2 depth $D \ge 4$ so wrap-around ($2D-1 \to 0$) toggles only the MSB and `[ADDR_WIDTH-2:0]` remains non-empty. The destination domain recovers binary magnitude via prefix XOR (`gray2bin`): $b_{\text{MSB}} = g_{\text{MSB}}$, $b_i = b_{i+1} \oplus g_i$.

### 2.4 Conservative Occupancy Invariant Across Unrelated Clocks

Because one counter cannot be safely clocked by two unrelated clocks, `async_fifo` maintains `wr_occupancy = wr_bin - gray2bin(rd_gray_sync)` in `wr_clk` and `rd_occupancy = gray2bin(wr_gray_sync) - rd_bin` in `rd_clk`. Because 2-FF synchronization lags true remote pointer updates by 2–3 destination cycles ($\text{rd\_ptr}_{\text{sync}} \le \text{rd\_bin}$ and $\text{wr\_ptr}_{\text{sync}} \le \text{wr\_bin}$), `wr_occupancy` acts as a conservative upper bound (preventing overflow) while `rd_occupancy` acts as a conservative lower bound (preventing underflow):

$$
\text{rd\_occupancy}(t) \le \text{true\_occupancy}(t) \le \text{wr\_occupancy}(t)
$$

After $\ge 3$ idle cycles in both domains, the synchronizers settle and both local counters converge exactly to $\text{true\_occupancy}$.

---

## 3. AMBA APB4 Protocol & System Architecture

### 3.1 System Architecture and Integration Boundary

The Topic 7 system is organized into three reusable RTL IP modules (`sync_fifo`, `async_fifo` with `synchronizer`, and `apb_fifo_slave`) plus a Terasic DE2-115 FPGA demonstration harness (`altpll_fifo`, `pattern_generator`, `data_checker`, and `top_module`). Figure 3-1 illustrates the complete system architecture and clock-domain partitioning.

```
                        +-------------------------------------+
                        |  DE2-115 CLOCK_50 (PIN_Y2, 50 MHz)  |
                        +------------------+------------------+
                                           |
                                     +-----v-----+
                                     |  ALTPLL   |---> pll_locked
                                     | (PLL_1)   |
                                     +--+-----+--+
                        c0: wr_clk      |     |      c1: rd_clk
                        (100.000 MHz)   |     |      (37.037 MHz)
                                        |     |
        +-------------------------------+     +-------------------------------+
        | wr_rst_n (2-FF sync of KEY[0]&lock)   rd_rst_n (2-FF sync)          |
        v                                                                     v
+-------------------+   wr_en, din[7:0]   +------------------+  dout[7:0]   +-----------------+
| pattern_generator |-------------------->|    async_fifo    |------------->|  data_checker   |
| (wr_clk)          |<--------------------| (1x M9K RAM)     |<-------------| (rd_clk)        |
| Mode 0: Counter   |  full, almost_full  |                  |  rd_en       | rd_valid_d1     |
| Mode 1: 8'hA5 LFSR|                     | wr_gray->2FF->rd |              | error_count[31:0|
+-------------------+                     | rd_gray->2FF->wr |              | run/pass/fail   |
                                          +----+---------+---+              +--------+--------+
                                               |         |                           |
                  wr_clk flags & wr_occ -------+         +---- rd_clk flags & rd_occ-+
                        |                                              |
                        +-----> [4-Phase Toggle-Handshake Bridges] <---+
                        |          (or Gray-code HEX7:6 bridge)        |
                        v                                              v
+-------------------+   sync flags/occ    +------------------------+   +----------------------+
|    sync_fifo      |-------------------->|     apb_fifo_slave     |   |  top_module Display  |
|   (PCLK domain)   |   (PCLK)            |  (PCLK / PRESETn)      |   |  (CLOCK_50 domain)   |
| Modulo wrap >=2   |                     |  0x00..0x20 Registers  |   |  LEDR[17:0], LEDG,   |
+-------------------+                     |  PREADY=1, PSLVERR     |   |  HEX0..HEX7, KEY[3]  |
                                          +-----------^------------+   +----------------------+
                                                      |
                                        AMBA APB4 Bus (PSEL, PENABLE, PADDR, PWDATA, PRDATA)
```
**Figure 3-1:** Topic 7 System Architecture and Clock-Domain Partitioning.

**Architectural Integration Boundary Clarification:** On the Terasic DE2-115 demonstration board (`rtl/top_module.sv`), there is no external microprocessor or HPS bus master driving AMBA APB4 pins; therefore, `top_module.sv` instantiates the live FPGA demo chain (`altpll_fifo -> pattern_generator -> async_fifo -> data_checker`) along with board-level CDC display bridges into `CLOCK_50`. Meanwhile, `rtl/sync_fifo.sv` and `rtl/apb_fifo_slave.sv` are included in the Quartus project (`fpga/topic7_fifo_de2_115.qsf`, both compiled cleanly as entities during `quartus_map`) and are thoroughly verified standalone and system-integrated in `tb_sync_fifo.sv`, `tb_apb_fifo_slave.sv`, and all five tiers of `testbench/e2e/`.

### 3.2 AMBA APB4 Protocol Timing & Error Semantics

`apb_fifo_slave` implements a compliant AMBA APB4 slave operating strictly on the rising edge of `PCLK` with active-low `PRESETn`. Every bus transaction follows the standard three-state sequence:

1. **`IDLE` (`PSEL=0, PENABLE=0`):** No transfer active. `PRDATA` and `PSLVERR` remain `0`.
2. **`SETUP` (`PSEL=1, PENABLE=0`, 1 cycle):** Bus master presents `PADDR`, `PWRITE`, and (if write) `PWDATA`. On the rising `PCLK` edge concluding `SETUP`, `apb_fifo_slave` decodes `PADDR`, checks word alignment and RO-write protection, and **registers `PRDATA` and `PSLVERR`** so both outputs are valid and glitch-free throughout the entire `ACCESS` phase.
3. **`ACCESS` (`PSEL=1, PENABLE=1`, 1 cycle):** Because all asynchronous status values are pre-captured into `PCLK`-local shadow registers, **`PREADY` is tied permanently to `1'b1`** (zero wait states, completely immune to bus deadlock even if `wr_clk` or `rd_clk` is stopped). On the `ACCESS` rising edge, valid writes to `0x14 CONTROL` commit `PWDATA[2:0]`, and reads complete immediately. If another transfer immediately follows (`PSEL=1, PENABLE=0` on the next cycle), zero-gap back-to-back transfers execute seamlessly; if `PSEL` deasserts or a `SETUP` phase aborts without entering `ACCESS`, no write occurs and `PRDATA`/`PSLVERR` clear back to `0`.

```
PCLK     __|‾‾|__|‾‾|__|‾‾|__|‾‾|__|‾‾|__|‾‾|__
Phase      IDLE   SETUP  ACCESS SETUP  ACCESS IDLE
PSEL     ________|‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|____
PENABLE  ______________|‾‾‾‾‾‾|_______|‾‾‾‾‾‾|____
PADDR    --------< 0x1C >-----< 0x24 >------------
PWRITE   _____________________|‾‾‾‾‾‾‾‾‾‾‾‾‾‾|____
PREADY   ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
PRDATA   --------<0000>|<07011008>----|<00000000>-
PSLVERR  _____________________|‾‾‾‾‾‾‾‾‾‾‾‾‾‾|____  <-- 0 in IDLE/SETUP; 1 in ACCESS on error!
                       ^              ^
                       Valid Read     Unmapped Write Error
```
**Figure 3-2:** Zero-Wait-State APB4 Timing Showing `SETUP`-Registered `PRDATA` and `ACCESS`-Only `PSLVERR`.

Crucially, `PSLVERR` is guaranteed to be **`1'b0` during `IDLE` and `SETUP`** and asserts `1'b1` during `ACCESS` (returning `PRDATA = 32'h0000_0000` and protecting all registers) under any of three error conditions:
- Unaligned byte address (`PADDR[1:0] != 2'b00`)
- Unmapped address (anything outside `0x00, 0x04, 0x08, 0x0C, 0x10, 0x14, 0x18, 0x1C, 0x20`)
- Illegal write (`PWRITE == 1`) targeting any of the 8 Read-Only registers (`PADDR != 0x14`)

### 3.3 Frozen Global Parameters and Clock-Domain Ownership

All parameter defaults, validity bounds, reset behaviors, and clock-domain ownership rules were frozen in `INTERFACE_SPEC.md` prior to RTL coding and enforced uniformly across `rtl/`, `testbench/`, and `fpga/`.

| Parameter | Default | Allowed Range / Constraint | Scope & Rationale |
|---|---|---|---|
| `DATA_WIDTH` | `8` | Integer `>= 1` (`<= 255` when reported via `0x1C`) | FIFO payload word width (`din`/`dout`). |
| `FIFO_DEPTH` | `16` | Power of 2 `>= 4` (`async_fifo`); integer `>= 2` (`sync_fifo`); `<= 255` for `0x1C` | Storage depth. Power-of-2 `>= 4` guarantees 1-bit Gray wrap and non-empty `[ADDR_WIDTH-2:0]` slice. |
| `ALMOST_FULL_THRESHOLD` | `14` | `1 <= AF <= FIFO_DEPTH` | Triggers `almost_full` when `occupancy >= AF` (`G-01`). |
| `ALMOST_EMPTY_THRESHOLD` | `2` | `0 <= AE < FIFO_DEPTH`, `AE <= AF` | Triggers `almost_empty` when `occupancy <= AE` (`G-01`). |
| `ADDR_WIDTH` | `4` | `$clog2(FIFO_DEPTH)` | Memory index bits `[ADDR_WIDTH-1:0]`; pointer/occupancy width is `ADDR_WIDTH+1`. |
| `PASS_MIN_COUNT` | `256` | Integer `>= 1` | Minimum error-free words checked before `data_checker` asserts `test_pass`. |
| `IP_ID_VER` | `16'h0701` | 16-bit constant | Identifies Topic 7 IP v1.0 in `0x1C FIFO_INFO`. |

**Reset Strategy & Clock-Domain Ownership:** Every leaf RTL module implements active-low asynchronous reset assertion with synchronous deassertion (`always_ff @(posedge clk or negedge rst_n)`). Storage arrays (`mem[0:FIFO_DEPTH-1]`) are intentionally left unreset so synthesis tools can map `async_fifo` storage onto dedicated FPGA block RAM (`M9K`), whereas all pointers, flags, occupancy registers, and `dout` reset deterministically (`empty=1, almost_empty=1, full=0, almost_full=0, occ=0, dout=0`). In `top_module`, `raw_rst_n = KEY[0] & pll_locked` drives three independent 2-FF reset synchronizers (`u_rst_sys`, `u_rst_wr`, `u_rst_rd`) so each clock domain exits reset synchronously to its own clock only after the PLL has locked. For `apb_fifo_slave`, the **CDC Bridge Co-Reset Rule** mandates that `PRESETn`, `wr_rst_n`, and `rd_rst_n` assert together whenever resetting the CDC snapshot bridge.

---

## 4. RTL Microarchitecture & Design Decisions

### 4.1 `rtl/sync_fifo.sv` (115 lines)

`sync_fifo` (`DATA_WIDTH=8, FIFO_DEPTH=16, ALMOST_FULL_THRESHOLD=14, ALMOST_EMPTY_THRESHOLD=2`) implements a single-clock elastic buffer with exact behavioral guarantees:

- **Modulo-`FIFO_DEPTH` Pointer Wrap (`A-05` / `ISS-009`):** Rather than relying on unconstrained binary overflow `ptr + 1'b1` (which fails when `FIFO_DEPTH` is not a power of 2), a helper function `next_ptr(ptr)` compares `ptr[ADDR_WIDTH-1:0] == LAST_ADDR` (`FIFO_DEPTH - 1`): when equal, it wraps the address bits to `'0` and inverts the MSB phase bit `~ptr[ADDR_WIDTH]`; otherwise it increments `ptr` by `1`. For power-of-2 depths this synthesizes identically to binary increment, while safely enabling non-power-of-2 configurations such as `8x6`, `8x10`, `5x3`, and `24x255`.
- **Accepted Operations & Conservative Simultaneous R/W:** `write_accepted = wr_en && !full` and `read_accepted = rd_en && !empty`. Overflow writes and underflow reads are silently ignored without altering pointers, memory, or `dout`. When both `wr_en` and `rd_en` assert simultaneously:
  - At mid-fill (`!full && !empty`), both `write_accepted` and `read_accepted` fire, both pointers advance, and `occ_next` holds `occupancy` constant (`case ({write_accepted, read_accepted}) 2'b10: +1; 2'b01: -1; default: hold`).
  - At `empty == 1`, `read_accepted` is `0` (no combinational bypass/FWFT), so `write_accepted = 1` increments `occupancy` to `1`.
  - At `full == 1`, conservative gating blocks `write_accepted = 0` (`!full` is false) while `read_accepted = 1` drains one word, decrementing `occupancy` to `FIFO_DEPTH - 1`.
- **1-Cycle Registered Read & Flag Consistency:** On `posedge clk`, `if (read_accepted) dout <= mem[rd_addr];` yields a deterministic 1-cycle synchronous read latency. All four flags (`full`, `empty`, `almost_full`, `almost_empty`) are derived combinationally from the registered `occupancy` counter, guaranteeing zero flag glitches and strict mutual consistency (`full == (occupancy == DEPTH_U)`, `empty == (occupancy == 0)`).

### 4.2 `rtl/synchronizer.sv` (48 lines)

`synchronizer` (`WIDTH=5, STAGES=2`) encapsulates a parameterized multi-stage flip-flop chain clocked exclusively in the destination domain (`clk`, `rst_n`). To ensure clean cross-tool compatibility between Intel Quartus Prime and simulators/other flows (`ISS-014`), synthesis attributes are guarded by `` `ifdef ALTERA_RESERVED_QIS ``:

- Under Quartus (`ALTERA_RESERVED_QIS` defined): applies `(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS; -name DONT_MERGE_REGISTER ON; -name PRESERVE_REGISTER ON" *)`.
- Under non-Quartus tools: additionally attaches `ASYNC_REG = "TRUE"`.

Inside the `always_ff @(posedge clk or negedge rst_n)` block, `sync_pipe[0] <= din` and `sync_pipe[i] <= sync_pipe[i-1]` shift the bus with zero combinational logic on either input or output (`assign dout = sync_pipe[STAGES - 1]`).

### 4.3 `rtl/async_fifo.sv` (189 lines)

`async_fifo` (`DATA_WIDTH=8, FIFO_DEPTH=16` pow2 `>= 4`, `AF=14, AE=2`) cleanly partitions storage, pointer generation, synchronization, and flag/occupancy calculation across `wr_clk` and `rd_clk`:

- **Dual-Port Memory & 1-Cycle `dout`:** `mem [0:FIFO_DEPTH-1]` is written on `posedge wr_clk` when `write_accepted = wr_en && !full` and read into registered `dout` on `posedge rd_clk` when `read_accepted = rd_en && !empty`. Omitting reset on `mem` allows Quartus Analysis & Synthesis to infer an `altsyncram` M9K block (`Warning (276027)`).
- **Registered Gray Pointers & Bidirectional 2-FF Sync:** `wr_bin_next` and `rd_bin_next` convert via `bin2gray(b) = b ^ (b >> 1)` into `wr_gray_next` / `rd_gray_next` and register into `wr_gray` / `rd_gray` in their native clock domains before crossing via `u_sync_w2r` (`rd_clk`) and `u_sync_r2w` (`wr_clk`).
- **Cummings Full/Empty & Cycle-Aligned Registered Occupancy (`A-05` / `ISS-011`):**
  - In `wr_clk`: `wr_occ_next = wr_bin_next - gray2bin(rd_gray_sync)` feeds `wr_occupancy`, `full_next = (wr_gray_next[ADDR_WIDTH] != rd_gray_sync[ADDR_WIDTH]) && (wr_gray_next[ADDR_WIDTH-1] != rd_gray_sync[ADDR_WIDTH-1]) && (wr_gray_next[ADDR_WIDTH-2:0] == rd_gray_sync[ADDR_WIDTH-2:0])` feeds `full`, and `almost_full_next = (wr_occ_next >= AF_THRESH)` feeds `almost_full`.
  - In `rd_clk`: `rd_occ_next = gray2bin(wr_gray_sync) - rd_bin_next` feeds `rd_occupancy`, `empty_next = (rd_gray_next == wr_gray_sync)` feeds `empty`, and `almost_empty_next = (rd_occ_next <= AE_THRESH)` feeds `almost_empty`.
  - Registering `_next` values into `wr_occupancy`/`almost_full`/`full` (and `rd_occupancy`/`almost_empty`/`empty`) keeps threshold flags cycle-exact with `full`/`empty` (`full == (wr_occupancy == FIFO_DEPTH)`, `empty == (rd_occupancy == 0)`) and eliminates combinational glitching on downstream CDC consumers.

### 4.4 `rtl/apb_fifo_slave.sv` (332 lines)

`apb_fifo_slave` (`ADDR_WIDTH=8, DATA_WIDTH=32, FIFO_DATA_WIDTH=8, FIFO_DEPTH=16, IP_ID_VER=16'h0701`) provides a 29-port AMBA APB4 status and control interface spanning `PCLK`, `wr_clk`, and `rd_clk`.

#### Register Map (`0x00`–`0x20`)

| Offset | Name | Access | Origin | Reset Value | Bit Fields & Clock Source |
|---|---|---|---|---|---|
| `0x00` | `SYNC_STATUS` | RO | `G-02` / `M-03` | `0x0000_000A` | `[3:0] = {sync_almost_empty, sync_almost_full, sync_empty, sync_full}` (`PCLK`) |
| `0x04` | `SYNC_COUNT` | RO | `G-02` / `M-03` | `0x0000_0000` | `[FIFO_ADDR_WIDTH:0] = sync_occupancy` (`PCLK`) |
| `0x08` | `ASYNC_STATUS` | RO | `G-02` / `M-03` | `0x0000_000A` | `[3:0] = {rd_sh_ae, wr_sh_af, rd_sh_empty, wr_sh_full}` (CDC shadows) |
| `0x0C` | `ASYNC_WR_COUNT` | RO | `G-02` / `M-03` | `0x0000_0000` | `[FIFO_ADDR_WIDTH:0] = wr_sh_occ` (`wr_clk` snapshot) |
| `0x10` | `ASYNC_RD_COUNT` | RO | `G-02` / `M-03` | `0x0000_0000` | `[FIFO_ADDR_WIDTH:0] = rd_sh_occ` (`rd_clk` snapshot) |
| `0x14` | `CONTROL` | RW | `G-02` | `0x0000_0000` | `[2:0] = {pattern_mode, soft_reset, demo_enable}` (`PCLK`; `[31:3]` masked to `0`) |
| `0x18` | `ERROR_COUNT` | RO | `G-02` | `0x0000_0000` | `[31:0] = rd_sh_err_cnt` (`rd_clk` snapshot) |
| `0x1C` | `FIFO_INFO` | RO | `A-03` | `0x0701_1008` | `{IP_ID_VER[15:0], FIFO_DEPTH[7:0], FIFO_DATA_WIDTH[7:0]}` (static) |
| `0x20` | `DEMO_STATUS` | RO | `A-03` | `0x0000_0000` | `[2:0] = {rd_sh_fail, rd_sh_pass, rd_sh_run}` (`rd_clk` snapshot) |

#### Dual 4-Phase Toggle-Handshake CDC Bridges & Cycle-1 `0xA` Clobber Fix (`A-01` / `ISS-008`)

Because `async_wr_occupancy`, `async_rd_occupancy`, `error_count`, and their associated status flags change arbitrarily relative to `PCLK`—and because binary counters and `32`-bit error counts cannot be Gray-coded when jumping by $>1$ or combined atomically with flags—direct sampling by `PCLK` would produce torn multi-bit reads. Instead, `apb_fifo_slave` implements two autonomous closed-loop 4-phase toggle-handshake bridges (`PCLK <-> wr_clk` and `PCLK <-> rd_clk`) using four 1-bit `synchronizer` instances (`u_sync_wr_req`, `u_sync_wr_ack`, `u_sync_rd_req`, `u_sync_rd_ack`).

```
   Source Domain (wr_clk / rd_clk)                PCLK Domain (APB4)
   -------------------------------                ------------------
   Reset: ack_tgl_src = 0                         Reset: req_tgl_pclk = 1 (Cycle-1 Guard!)
          rd_snap_hold = {empty=1, ae=1, 0...}           rd_shadow = {empty=1, ae=1, 0...}
                                                  Wait while (req_tgl_pclk != ack_synced_pclk)
   req_synced_src becomes 1 (!= ack_tgl_src):
     1) Capture atomic bundle -> *_snap_hold
     2) Flip ack_tgl_src <= req_synced_src (1)
                                                  ack_synced_pclk becomes 1 (== req_tgl_pclk):
                                                    3) Latch hold-stable *_snap_hold -> *_shadow
                                                    4) Toggle req_tgl_pclk <= ~req_tgl_pclk (0)
```
**Figure 4-1:** 4-Phase Toggle-Handshake Snapshot Bridge with Asymmetric `req=1`/`ack=0` Reset Guard.

**Why Cycle-1 Clobber Happened & How It Was Fixed:** If both `req_tgl_pclk` and `ack_synced_pclk` reset to `1'b0`, then on Cycle 1 after `PRESETn` release (`req == ack_sync == 0`), `PCLK` would immediately latch whatever uninitialized or stale value sat in `rd_snap_hold` (e.g., `0` if `rd_clk` was stopped or held in reset), clobbering `ASYNC_STATUS` from `0x0000_000A` (`empty=1, almost_empty=1`) to `0x0000_0000`. Initializing `wr_req_tgl_pclk <= 1'b1` and `rd_req_tgl_pclk <= 1'b1` against `ack_tgl_src <= 1'b0` / `ack_synced_pclk <= 1'b0` forces `PCLK` to **wait for a confirmed source-domain handshake** before overwriting `wr_shadow` / `rd_shadow`, while empty-initializing `rd_snap_hold` guarantees safe capture on the very first handshake. Every bundle (`{async_full, async_almost_full, async_wr_occupancy}` and `{test_fail, test_pass, test_running, error_count, async_empty, async_almost_empty, async_rd_occupancy}`) is latched while the source holding register is guaranteed quiescent, ensuring zero torn reads and atomic flag-to-count coherence per clock domain.

### 4.5 `rtl/pattern_generator.sv` (67 lines)

Operating in `wr_clk` (`wr_rst_n`), `pattern_generator` (`DATA_WIDTH=8`) uses a 2-state FSM (`PG_IDLE=1'b0`, `PG_RUN=1'b1`). When `enable == 1`, `state_q` transitions to `PG_RUN` (`active = 1`), and `wr_en = (state_q == PG_RUN) && enable && !full` prevents writes during FIFO full backpressure. In `mode = 0`, `din` outputs an incrementing counter `cnt_q` starting at `'0`. In `mode = 1`, `lfsr_q` resets to `8'hA5` (emitted as the very first word) and advances via the primitive polynomial $x^8 + x^6 + x^5 + x^4 + 1$:

$$
\text{fb} = \text{lfsr}[7] \oplus \text{lfsr}[5] \oplus \text{lfsr}[4] \oplus \text{lfsr}[3], \qquad \text{lfsr}_{\text{next}} = \{\text{lfsr}[6:0],\, \text{fb}\}
$$

To support arbitrary `DATA_WIDTH` (`1..32+` bits), `lfsr_rep = {LFSR_REP{lfsr_q}}` replicates `lfsr_q` and slices `[DATA_WIDTH-1:0]`. Crucially, `cnt_q`, `lfsr_q`, and `wr_count` update **only** on `write_accepted = wr_en && !full`, ensuring zero sequence skips or word loss under arbitrary `full` stalls (`T1_F15_03`).

### 4.6 `rtl/data_checker.sv` (77 lines)

Operating in `rd_clk` (`rd_rst_n`), `data_checker` (`DATA_WIDTH=8, PASS_MIN_COUNT=256`) mirrors the counter and `8'hA5` Fibonacci LFSR sequences of `pattern_generator`. Because `async_fifo.dout` exhibits 1-cycle synchronous read latency, `data_checker` drives combinational `rd_en = enable && !empty` and registers `rd_valid_d1 <= rd_en && !empty`.

**Stall-Safe In-Flight Evaluation (`A-06` / `ISS-012`):** On each `posedge rd_clk`, `if (rd_valid_d1)` compares `dout` against `expected_word` **unconditionally—even if `enable` deasserted on that cycle**. Thus, a word popped on cycle $T$ while `enable=1` is never dropped or mis-sequenced if `enable` drops to `0` at cycle $T+1$ (`T2_F15_04`). On mismatch, `error_count` increments and `test_fail` latches sticky high (`1'b1`) until reset. `test_running <= enable || rd_valid_d1` stays high until the pipeline drains, and combinational `test_pass = (rd_count >= PASS_MIN_U32) && (error_count == 32'd0) && !test_fail` asserts once at least `256` clean words have been verified.

### 4.7 `rtl/top_module.sv` (537 lines) & `fpga/ip/altpll_fifo.v` (348 lines)

`top_module` integrates the Terasic DE2-115 hardware demonstration system across `106` board pins:

- **Clocking & Reset Syncs:** `altpll_fifo` (generated by `qmegawiz 24.1std.0`) takes `CLOCK_50` (`50.000 MHz`, `20,000 ps`) with `.areset(~KEY[0])` and produces `c0 = 100.000 MHz` (`2/1` ratio, `wr_clk`), `c1 = 37.037037 MHz` (`20/27` ratio, `rd_clk`), and `locked` (`pll_locked`). Three independent 2-FF `synchronizer` instances (`u_rst_sys`, `u_rst_wr`, `u_rst_rd`) synchronize `raw_rst_n = KEY[0] & pll_locked` into `sys_rst_n`, `wr_rst_n`, and `rd_rst_n`.
- **Input Synchronization & Controls:** `SW[0]` (enable), `SW[1]` (mode), `SW[2]` (read-stall), `SW[3]` (write-throttle), `~KEY[1]` (soft-clear), and `~KEY[3]` (HEX freeze) pass through 2-FF synchronizers in their consumer domains (`u_sw_wr_sync`, `u_sw_rd_sync`, `u_soft_clr_wr`, `u_soft_clr_rd`, `u_freeze_sync`). `KEY[2]` is pinned in `.qsf` and intentionally left reserved/unused.
- **Dual Display CDC Strategy (`A-01`, `A-02`):**
  1. Two 4-phase toggle-handshake bridges (`wr_clk -> CLOCK_50` and `rd_clk -> CLOCK_50`, using the same Cycle-1 `req=1`/`ack=0` guard) transfer `full`, `almost_full`, `wr_occupancy`, `empty`, `almost_empty`, `rd_occupancy`, `error_count`, `test_running`, `test_pass`, and `test_fail` atomically into `CLOCK_50` (`LEDR[17:0]`, `LEDG[2:1]`, `HEX0`–`HEX5`).
  2. **Gray-Code `HEX7:HEX6` Bridge (`ISS-013`):** During M5A `tb_top` verification, transferring `dc_rd_count[7:0]` via a toggle-handshake skipped `HEX6` digit `0x8` (`seen_mask = 0xfeff`) due to a `20 ns / 27 ns` LCM harmonic beat between `CLOCK_50` and `rd_clk` sampling. Replacing that channel with `rd_cnt_gray_q <= bin2gray8(dc_rd_count[7:0])` -> 2-FF `synchronizer` (`u_rd_cnt_sync`, `WIDTH=8`) -> `gray2bin8(rd_cnt_gray_sync)` eliminated harmonic skipping completely.
- **Board Indicators:** `LEDR[7:0]` maps `{fail, pass, err_det, run, ae, af, empty, full}`; `LEDR[12:8]` / `LEDR[17:13]` map `wr_occupancy` / `rd_occupancy`; `LEDG[0]` shows `pll_locked`, `LEDG[1]` `test_pass`, `LEDG[2]` `test_running`, `LEDG[3..4]` `HB_BIT=4` clock heartbeats (toggling every `16` cycles of `wr_clk`/`rd_clk`), and `LEDG[8:5] = 4'b0000`. Active-low `seg7_encode` drives `HEX1:HEX0` (`error_count[7:0]`), `HEX3:HEX2` (`wr_occupancy`), `HEX5:HEX4` (`rd_occupancy`), and `HEX7:HEX6` (`rd_count[7:0]`), frozen cleanly on `KEY[3]=0` (overridden by `KEY[0]=0`) while `LEDR`/`LEDG` update live.

---

## 5. Verification Strategy & Simulation Results

### 5.1 Toolchain, Methodology & Integrity Controls

All functional simulations were executed in **Icarus Verilog `12.0` (`iverilog -g2012 -Wall` + `vvp`)** linked against Quartus's official simulation model library (`C:\altera_lite\24.1std\quartus\eda\sim_lib\altera_mf.v`) for `altpll` behavioral modeling. Because `Questa Intel Starter FPGA Edition 2024.3` failed `vsim` license checkout (`ISS-001`, host NIC mismatch), Questa `vlog.exe -sv +define+SVA` and `vlog.exe -sv -lint` were additionally executed on `apb_fifo_slave` / `tb_apb_fifo_slave` (`0` errors, `0` warnings) to validate SystemVerilog compliance and concurrent SVA syntax, while Icarus Verilog executed the full procedural equivalents on every rising clock edge.

Every testbench implements:
1. **Independent Reference Queue Scoreboards (`expected_q[$]`):** Captures every accepted write (`wr_en && !full`) and pops/compares on `rd_valid_d1` (`rd_en && !empty` delayed 1 cycle), verifying zero data loss, zero duplication, zero reordering, and `q.size() == 0` upon drain.
2. **Clock-Domain-Aware Procedural Assertions:** Never prohibit `wr_en == 1` when `full == 1` or `rd_en == 1` when `empty == 1`; instead verify accepted-operation invariants, `0 <= occ <= FIFO_DEPTH`, flag equivalences, Gray single-bit transitions, `rd_occ <= true_occ <= wr_occ`, and `PSLVERR`/`PREADY`/`PRDATA` bus rules.
3. **Opaque-Box E2E Harness & Zero-Warning Gate:** `testbench/e2e/run_e2e.ps1` enforces `$WarnCount -eq 0` during compilation and non-empty `.vcd` waveform generation across all five E2E tiers, while cleaning up temporary `.vvp` binaries (`0` `.vvp` files left in the repository).

### 5.2 Unit & Integration Testbench Results (`4 / 4 TEST PASSED`, `0` Errors)

#### 5.2.1 `testbench/tb_sync_fifo.sv` (1,304 lines, 42 Error Checks)

`tb_sync_fifo` executes directed tests `TC01`–`TC12` followed by constrained-random 80/20, 50/50, and 20/80 R/W stress across **four distinct parameterizations**, achieving **`16 / 16 (100.0%)`** functional coverage bins with `0` errors:

| Config | Parameters (`DW x DEPTH`, `AF/AE`) | Seed | Directed (`TC01`–`TC12`) | Random `acc_wr` / `acc_rd` | Total Random Txns | Sim Cycles | Errors |
|---|---|---|---|---:|---:|---:|---:|
| `CFG0_DEFAULT_8x16` | `8 x 16`, `AF=14, AE=2` | `0x20260701` | `12 / 12 PASS` | `5,008 / 5,008` | `10,016` | `15,590` | `0` |
| `CFG1_NPOT_8x6` | `8 x 6`, `AF=5, AE=1` | `0x20271610` | `12 / 12 PASS` | `1,251 / 1,251` | `2,502` | `4,201` | `0` |
| `CFG2_NPOT_8x10` | `8 x 10`, `AF=8, AE=2` | `0x20242523` | `12 / 12 PASS` | `1,255 / 1,255` | `2,510` | `3,971` | `0` |
| `CFG3_WIDE_32x8` | `32 x 8`, `AF=6, AE=2` | `0x20253432` | `12 / 12 PASS` | `1,254 / 1,254` | `2,508` | `3,792` | `0` |
| **Total** | **4 Configurations** | — | **`48 / 48 PASS`** | **`8,768 / 8,768`** | **`17,536`** | **`27,554`** | **`0`** |

Aggregated across all 4 configurations, the 16 coverage bins hit exact counts: `[00] wr_accepted = 9,493`, `[01] rd_accepted = 9,477`, `[02] sim_rw_mid = 4,822`, `[03] sim_rw_empty = 810`, `[04] sim_rw_full = 711`, `[05] overflow_blocked = 4,455`, `[06] underflow_blocked = 4,123`, `[07] full_hit = 7,377`, `[08] empty_hit = 6,777`, `[09] almost_full_rise = 325`, `[10] almost_full_fall = 325`, `[11] almost_empty_rise = 262`, `[12] almost_empty_fall = 266`, `[13] wr_ptr_wrap = 865`, `[14] rd_ptr_wrap = 865`, `[15] mid_op_reset_recovery = 4`.

#### 5.2.2 `testbench/tb_async_fifo.sv` (973 lines, 41 Error Checks)

`tb_async_fifo` validates `DATA_WIDTH=8, FIFO_DEPTH=16, AF=14, AE=2` through directed tests `ATC01`–`ATC04` (reset defaults, staggered `wr_rst_n`-first and `rd_rst_n`-first release, mid-op dual reset recovery, 1-cycle `dout`, overflow/underflow blocking, `80` wrap-around txns) plus **4 high-volume unrelated-clock profiles (`ATC05-P0..P3`)** totaling **`40,130` accepted writes** and **`40,126` checked reads** (`4` words cleanly discarded during `ATC01` mid-op reset, scoreboard remainder `0`, `$finish` at `1,944,183,035 ps`, `0` errors):

| Test / Profile | Clock Configuration (`wr_clk` vs. `rd_clk`) | Accepted Writes | Accepted Reads | Result |
|---|---|---:|---:|---|
| `ATC01`–`ATC04` | Directed reset, thresholds, overflow/underflow, 80-txn wrap | `130` | `126` (`4` reset-discarded) | `PASS (err=0)` |
| `ATC05-P0` | `100.0 MHz` wr vs. `37.037 MHz` rd (fast wr / slow rd) | `10,000` | `10,000` | `PASS (err=0)` |
| `ATC05-P1` | `37.037 MHz` wr vs. `100.0 MHz` rd (slow wr / fast rd) | `10,000` | `10,000` | `PASS (err=0)` |
| `ATC05-P2` | `100.0 MHz` wr vs. `97.0 MHz` rd (near-equal plesiochronous drift) | `10,000` | `10,000` | `PASS (err=0)` |
| `ATC05-P3` | `100.0 MHz` wr vs. `100.0 MHz` rd (`+3.3 ns` phase shift) | `10,000` | `10,000` | `PASS (err=0)` |
| **Total / Coverage** | `full=62,495` cyc, `empty=60,861`, `af=84,545`, `ae=82,371`, `ovf=50,618`, `udf=49,275`, `wr/rd MSB wraps=2,507` | **`40,130`** | **`40,126`** | **`TEST PASSED`** |

#### 5.2.3 `testbench/tb_apb_fifo_slave.sv` (1,728 lines, 55 Error Checks)

`tb_apb_fifo_slave` (`SEED=0x20261125`) exercises `APB-TC01`–`APB-TC08` plus concurrent Sync+Async+APB random stress across two parameterizations (`CFG0_DEFAULT_8x16` with `FIFO_INFO=0x07011008` and `CFG1_PARAM_32x32` with `FIFO_INFO=0x07012020`), hitting **`20 / 20 (100.0%)`** coverage bins with `0` errors:

- `CFG0_DEFAULT_8x16`: `12,808` FIFO txns (`6,722` sync + `6,002` async random + directed), `3,067` APB4 txns (`2,866` random + directed), `0` errors.
- `CFG1_PARAM_32x32`: `4,544` FIFO txns (`2,410` sync + `2,000` async random + directed), `1,183` APB4 txns (`950` random + directed), `0` errors.
- **Total:** `17,352` FIFO transactions and `4,250` APB4 transactions (`3,305` IDLE-gap, `943` zero-gap back-to-back, `2` aborted SETUP, `10` unaligned + `10` unmapped + `2` full 8-RO-write `PSLVERR` checks, Cycle-1 `0xA` with stopped/in-reset async clocks, and `0x18`/`0x20` CDC checks).
- Additionally, during M4 gating, an independent Challenger executed **6 isolated adversarial SystemVerilog probes** (exhaustive 256-address `0x00`–`0xFF` R/W sweep, Cycle-1 reset skew `1/2/5/20` cycles, extreme `200/11 MHz` & `11/133 MHz` CDC coherence, non-default `DW/DEPTH` builds) with `0` defects, and an independent Forensic Auditor confirmed multi-seed passes (`0x20261125` and `+SEED=987654321`).

#### 5.2.4 `testbench/tb_top.sv` (604 lines, 26 Error Checks)

`tb_top` instantiates `top_module` with `altera_mf.v` and verifies the entire DE2-115 hardware demo pipeline end-to-end (`TOP01`–`TOP04`), hitting **`12 / 12 (100.0%)`** coverage bins (`SEED=-1313599794` logged):
- `TOP01`: `altpll_fifo` locked in **`6` `CLOCK_50` cycles**.
- `TOP02`: Counter mode checked **`1,059` words** (`dc_rd_count=1,059`, `wr_hb=180`, `rd_hb=66`).
- `TOP03`: `KEY[1]=0` soft-clear followed by LFSR mode checked **`1,059` LFSR words** (`total_checked = 2,118`).
- `TOP04`: Verified `SW[2]` read-stall (`full=1`, `almost_full=1`), `KEY[3]=0` HEX freeze (live `LEDR`/`LEDG`), `SW[3]` write-throttle drain (`empty=1`), `SW[2]&SW[3]` simultaneous hold, `SW[0]` pause/resume, `KEY[0]=0` override, and all `16` hexadecimal digits `0..F` on `HEX6`.
- **Total Scoreboard:** `wr=2,180`, `rd=2,165` (`discarded_on_rst=15`, `q_rem=0`, `0` errors).

### 5.3 Opaque-Box 5-Tier E2E Suite (`190 / 190 PASS`, `0` Warnings)

Complementing unit and white-box tests, `testbench/e2e/` implements an **opaque-box, zero-hierarchical-probe** End-to-End suite (`0` internal DUT signal references across `tier1..tier5`) executed via `powershell -ExecutionPolicy Bypass -File testbench\e2e\run_e2e.ps1 -Wave` (`Seed=20261125`, logged as `SEED=-743695870` by `iverilog` `%d` signed display):

| Tier | File | Lines | Tests Passed | Checks (`E2E_CHECK`) | `assert()` | Scope & Highlights |
|---:|---|---:|---:|---:|---:|---|
| **1** | `tier1_feature_e2e.sv` | `1,937` | `75 / 75` | `212` | `18` | Happy-path coverage across all 15 requirement groups `F02`–`F16` (`5` per group), including hardened `T1_F15_03` (`pg_wr_en === 1'b0` on `full=1`). |
| **2** | `tier2_boundary_e2e.sv` | `1,697` | `75 / 75` | `167` | `20` | Boundary, corner, and negative rejection across `F02`–`F16` (1,500-cycle `HEX6` sweep, mid-flight `data_checker` `enable=0` drop, reverse asymmetric resets, APB error rejection). |
| **3** | `tier3_pairwise_e2e.sv` | `595` | `18 / 18` | `52` | `0` | Pairwise combinatorial interactions (`T3_PW_01`–`T3_PW_18`) across widths, depths, thresholds, clock ratios, and APB polling. |
| **4** | `tier4_workload_e2e.sv` | `620` | `8 / 8` | `58` | `3` | Application scenarios (`T4_WL_01`–`T4_WL_08`): 50-packet bursts, live APB sensor polling, fault injection + `CONTROL[1]` recovery, DE2-115 Counter/LFSR/`KEY[1]`/`KEY[3]`/`SW[2..3]` demos, 5,000-cycle multi-config SoC (`wr_hb=50, rd_hb=19, hex_changes=297`). |
| **5** | `tier5_adversarial_e2e.sv` | `1,613` | `14 / 14` | `172` | `25` | White-box-informed adversarial scenarios (`T5_ADV_01`–`T5_ADV_14`): odd `sync_fifo(5,3)`/`(24,255)`, `async_fifo(8,4)` `20:1`/`1:20`/`5.0 vs 5.03 ns` beat drift/`0`-ps coincident edges, `synchronizer(64,5)` walking-1, `apb(12,2)` 256-byte sweep, aborted SETUP/`PRESETn=0` mid-ACCESS, slow-`PCLK` `0x20->0x18->0x20` coherence, `1`-bit/`32`-bit chains, `PASS_MIN_COUNT=16` off-by-one, `HEX7:6` `0x7F->0x80` & `0xFF->0x00` rollover, `KEY[2]`/`SW[17:4]` invariance, simultaneous `KEY[3]+KEY[1]` + `KEY[0]` relock. |
| **Total** | **5 Tiers + `e2e_common.svh` + `run_e2e.ps1`** | **`6,926`** | **`190 / 190`** | **`661`** | **`66`** | **`0` warnings, `0` failures, `TEST PASSED`** |

Multi-seed robustness of Tier 5 was additionally confirmed across `SEED = 1, 42, 999999, 20261125` (`14/14 PASS` on every seed), and Tiers 1–4 across `SEED = 1, 42, 999999` (`528/528 PASS`). All `9` logs (`testbench/logs/*.log`) and `9` VCD waveforms (`testbench/waves/*.vcd`) were freshly regenerated on `2026-11-26` (`10:12:52`–`10:14:39`), with `0` leftover `.vvp` binaries and a final Whole-Project Forensic Auditor verdict of **`CLEAN`**.

| Suite / Tier | Log File | Log Bytes | VCD File | VCD Bytes | Timestamp |
|---|---|---:|---|---:|---|
| Unit: `tb_sync_fifo` | `testbench/logs/tb_sync_fifo.log` | `5,071` | `testbench/waves/tb_sync_fifo.vcd` | `31,016,797` | `2026-11-26 10:12:52` |
| Unit: `tb_async_fifo` | `testbench/logs/tb_async_fifo.log` | `2,408` | `testbench/waves/tb_async_fifo.vcd` | `42,741,403` | `2026-11-26 10:13:00` |
| Unit: `tb_apb_fifo_slave` | `testbench/logs/tb_apb_fifo_slave.log` | `4,209` | `testbench/waves/tb_apb_fifo_slave.vcd` | `28,247,364` | `2026-11-26 10:13:02` |
| Integ: `tb_top` | `testbench/logs/tb_top.log` | `1,610` | `testbench/waves/tb_top.vcd` | `62,248,883` | `2026-11-26 10:13:13` |
| E2E Tier 1 | `testbench/logs/tier1_feature_e2e.log` | `4,506` | `testbench/waves/tier1_feature_e2e.vcd` | `42,478,206` | `2026-11-26 10:13:29` |
| E2E Tier 2 | `testbench/logs/tier2_boundary_e2e.log` | `4,763` | `testbench/waves/tier2_boundary_e2e.vcd` | `153,532,487` | `2026-11-26 10:13:58` |
| E2E Tier 3 | `testbench/logs/tier3_pairwise_e2e.log` | `1,743` | `testbench/waves/tier3_pairwise_e2e.vcd` | `4,009,594` | `2026-11-26 10:13:59` |
| E2E Tier 4 | `testbench/logs/tier4_workload_e2e.log` | `2,320` | `testbench/waves/tier4_workload_e2e.vcd` | `142,540,638` | `2026-11-26 10:14:26` |
| E2E Tier 5 | `testbench/logs/tier5_adversarial_e2e.log` | `2,808` | `testbench/waves/tier5_adversarial_e2e.vcd` | `72,349,710` | `2026-11-26 10:14:39` |

---

## 6. Terasic DE2-115 FPGA Implementation & Timing Closure

### 6.1 Quartus Prime Project, ALTPLL & DE2-115 Pin/Bank Engineering

The Quartus Prime project under `fpga/` (`topic7_fifo_de2_115.qpf`, `topic7_fifo_de2_115.qsf`, `topic7_fifo_de2_115.sdc`, `constraints/DE2_115.qsf_assignments.tcl`, `ip/altpll_fifo.v` + `.qip`) targets `Cyclone IV E` device `EP4CE115F29C7` with `top_module` as the top-level entity. Live inspection via `quartus_detect` returned `status = "ok"` (`C:\altera_lite\24.1std`, `Version 24.1std.0 Build 1077 03/04/2025 SC Lite Edition`). Zero Xilinx or Vivado constraint files exist in the project.

A critical hardware engineering detail uncovered during Phase 0 inspection (`ISS-003`) was the **mixed I/O bank voltage split across `HEX3`** on the Terasic DE2-115 PCB:
- **`34` pins at `3.3-V LVTTL`:** `CLOCK_50` (`PIN_Y2`), **`HEX3[6:2]`** (`PIN_Y19`, `PIN_AF23`, `PIN_AD24`, `PIN_AA21`, `PIN_AB20` on Bank 4), plus all of `HEX4[6:0]`, `HEX5[6:0]`, `HEX6[6:0]`, and `HEX7[6:0]`.
- **`72` pins at `2.5 V`:** `KEY[3:0]`, `SW[17:0]`, `LEDR[17:0]`, `LEDG[8:0]`, `HEX0[6:0]`, `HEX1[6:0]`, `HEX2[6:0]`, and **`HEX3[1:0]`** (`PIN_V21`, `PIN_U21` on Bank 5).

Had a naive global `IO_STANDARD` been set in `.qsf`, the Quartus Fitter would have failed with illegal bank-voltage mixing errors on Bank 4 or Bank 5. Generating per-pin `set_location_assignment` and `set_instance_assignment -name IO_STANDARD` statements programmatically in `DE2_115.qsf_assignments.tcl` from `DE2_115_pin_assignments.csv` resulted in **`106 / 106` assigned user pins (`23` inputs, `83` outputs) with `0` mismatches** verified in `fpga/output_files/topic7_fifo_de2_115.pin`.

Because `50.000 MHz` cannot synthesize an exact `37.000 MHz` frequency via integer `M/N` counters within Cyclone IV E PLL VCO bounds, `altpll_fifo` configures `c0` with `M=2, N=1` (`100.000000 MHz`, `10.000 ns`) and `c1` with `M=20, N=27` (`37.037037 MHz`, `27.000 ns`, within `+0.10%` of the Guide's `~37 MHz` target).

### 6.2 Synthesis & Fitter Resource Utilization

Executing `quartus_fit` (`run_prerequisites: true`) completed with **`status = "success"`, `return_code = 0`**, `duration_s = 47.89`, **`0` errors**, **`0` critical warnings**, and only `4` benign informational warnings (`18236` unset `NUM_PARALLEL_PROCESSORS`, `292013` LogicLock license notice, `15714` default output drive/slew, and `169177` AN 447 `3.3-V LVTTL` notice on `CLOCK_50` `PIN_Y2`). Synthesis (`map.rpt`, `0` errors) emitted `38` expected informational warnings (`276027` M9K dual-clock RAM inference, `13024`/`13410` constant output bits on `LEDG[8:5]=0` and fixed upper occupancy hex digits `HEX3`/`HEX5`, `21074`/`15610` unused `KEY[2]`/`SW[17:4]`, and `332182` pre-fit `set_max_skew` notice).

| Resource (`EP4CE115F29C7`) | Synthesis (`map.summary`) | Fitter (`fit.summary` / `.fit.rpt`) | Utilization (%) | Physical Assignment / Notes |
|---|---:|---:|---:|---|
| **Total Logic Elements** | `420` | **`389 / 114,480`** | `< 1%` | `async_fifo:u_af` (`83` LCs), `data_checker:u_dc` (`111`), `pattern_generator:u_pg` (`26`), `top_module` self (`134`) |
| **Combinational Functions** | `273` | **`279 / 114,480`** | `< 1%` | Includes `seg7_encode`, `gray2bin`/`bin2gray`, LFSR/ALU |
| **Dedicated Logic Registers** | `318` | **`318 / 114,480`** | `< 1%` | `u_af` (`71` FFs), `u_dc` (`75`), `u_pg` (`17`), `top_module` self (`102`), sync chains (`52`), `u_pll` (`1`) |
| **Total User I/O Pins** | `106` | **`106 / 529`** | `20%` | `23` input + `83` output (`106/106` CSV-verified) |
| **Total Memory Bits / M9K** | `128` | **`128 / 3,981,312` (`1 / 432` M9K)** | `< 1%` | `u_af\|altsyncram` (`16x8` at `M9K_X78_Y23_N0`, `9,216` impl bits) |
| **Embedded Multipliers (9-bit)** | `0` | **`0 / 532`** | `0%` | None required |
| **Total PLLs** | `1` | **`1 / 4`** | `25%` | `altpll_fifo:u_pll` at `PLL_1` (`CLKCTRL_G1, G3, G4` + `raw_rst_n`) |

### 6.3 Targeted SDC Policy & Multi-Corner Static Timing Closure

A common pitfall in multi-clock FPGA designs is applying a blanket `set_clock_groups -asynchronous` constraint across `CLOCK_50`, `wr_clk`, and `rd_clk`. While simple, `set_clock_groups -asynchronous` disables **all** cross-clock skew and delay analysis, leaving Gray-code pointer routing skew completely unbounded—if skew across Gray bits exceeds one fast clock period, multi-bit skew can corrupt pointers despite Gray encoding.

Instead, `fpga/topic7_fifo_de2_115.sdc` uses **targeted CDC constraints (`A-07`)**:
1. **Gray-Code Stage-0 Bounds:** `set_max_delay` (`10.000 ns` on `wr_gray -> u_sync_w2r` and `rd_gray -> u_sync_r2w`; `20.000 ns` on `rd_cnt_gray_q -> u_rd_cnt_sync`), paired with `set_false_path -hold` and `set_max_skew` (`4.000 ns`, `4.000 ns`, `6.000 ns`). In `.sta.rpt`, the 5-bit `wr_gray` arrival data delays spanned `1.129 ns` to `1.449 ns` (`0.320 ns` total bus spread—over `12x` tighter than the `4.000 ns` skew budget).
2. **Single-Bit & Hold-Stable Paths:** Bounded `set_max_delay` (`10/20 ns`) + `set_false_path -hold` on stage-0 of `u_wr_hb_sync`, `u_rd_hb_sync`, and `u_disp_*_req`/`ack`; `set_false_path` on dual-port M9K reads (`*u_af|*mem* -> *u_af|dout[*]`), hold-stable 4-phase display buses (`wr_snap_*/rd_snap_* -> disp_*`), async clear-only reset sources (`KEY[0]`, `pll_lock_sync`), and board I/O (`KEY[*]`, `SW[*]`, `LEDR[*]`, `LEDG[*]`, `HEX0..7[*]`). Crucially, intra-domain paths and `sync_pipe[0] -> sync_pipe[1]` remain **fully timed**, and both Fitter and STA accepted all constraints with **`0` ignored SDC filters**.

Executing `quartus_timing` (`status = "success"`, `return_code = 0`, `0` errors, `1` warning `18236`) closed timing with wide positive margins across all three Cyclone IV E PVT corners (`timing_met = true`, all `TNS = 0.000 ns`):

| Clock Domain | Target Period / Freq | Fmax (`Slow 85C`) | Fmax (`Slow 0C`) | Restricted Fmax (`Slow 85C / 0C`) |
|---|---|---|---|---|
| `CLOCK_50` | `20.000 ns` (`50.000 MHz`) | `311.14 MHz` | `342.11 MHz` | `250.0 MHz` (max I/O toggle limit) |
| `wr_clk` (`pll1\|clk[0]`) | `10.000 ns` (`100.000 MHz`) | `222.87 MHz` | `248.51 MHz` | `222.87 / 248.51 MHz` (`> 2.2x` target) |
| `rd_clk` (`pll1\|clk[1]`) | `27.000 ns` (`37.037 MHz`) | `206.78 MHz` | `228.26 MHz` | `206.78 / 228.26 MHz` (`> 5.5x` target) |

| PVT Corner Model | Setup (`clk[0]` / `clk[1]` / `CLOCK_50`) | Hold (`clk[0]` / `clk[1]` / `CLOCK_50`) | Recovery (`clk[0]` / `CLOCK_50` / `clk[1]`) | Removal (`CLOCK_50` / `clk[1]` / `clk[0]`) | Min Pulse Width (`clk[0]` / `CLOCK_50` / `clk[1]`) |
|---|---:|---:|---:|---:|---:|
| **`Slow 1200mV 85C`** | `5.202` / `8.342` / `11.301` | `0.360` / `0.387` / `0.415` | `7.103` / `17.193` / `23.445` | `1.018` / `1.194` / `1.205` | `4.699` / `9.678` / `13.193` |
| **`Slow 1200mV 0C`** | `5.754` / `8.471` / `11.063` | `0.315` / `0.340` / `0.384` | `7.317` / `17.446` / `23.733` | `0.919` / `1.100` / `1.111` | `4.690` / `9.688` / `13.186` |
| **`Fast 1200mV 0C`** | `7.377` / `9.138` / `10.752` | **`0.164`** / `0.175` / `0.183` | `8.526` / `18.500` / `25.106` | `0.470` / `0.558` / `0.564` | `4.752` / `9.242` / `13.256` |

- **Critical Paths:** Worst Setup (`5.202 ns` at `Slow 85C`) occurs on `wr_req_tgl_sys` (`CLOCK_50`) `-> u_disp_wr_req|sync_pipe[0][0]` (`clk[0]`, `Relationship = 10.000 ns`, `Skew = -3.300 ns`, `Data Delay = 1.446 ns`), while worst intra-domain `clk[0]` Setup is `5.513 ns` (`u_af|u_sync_r2w|sync_pipe[1][4] -> u_af|almost_full`). Worst Hold (`0.164 ns` at `Fast 0C`) is `u_sw_wr_sync|sync_pipe[1][2] -> u_af|wr_bin[0]` (`clk[0]`, `Skew = 0.244 ns`, `Data Delay = 0.492 ns`).
- **Unconstrained Paths & Observed TimeQuest Metastability Metrics:** `0` Setup and `0` Hold unconstrained paths across all `6` categories (`Illegal Clocks`, `Unconstrained Clocks`, `Unconstrained Input Ports`, `Unconstrained Input Port Paths`, `Unconstrained Output Ports`, `Unconstrained Output Port Paths`). TimeQuest natively reports `Number of Synchronizer Chains Found: 20`, `Shortest Synchronizer Chain: 2 Registers`, `Typical MTBF of Design is 1e+09 years or 3.15e+16 seconds` (`Fraction of Chains for which MTBFs Could Not be Calculated: 0.400`), and `Worst Case Available Settling Time: 9.116 ns` (`Slow 85C`), `9.204 ns` (`Slow 0C`), `9.569 ns` (`Fast 0C`).

### 6.4 Bitstream Assembly & Physical DE2-115 Hardware Verification

Following static timing closure, the complete Quartus Prime compilation flow (`map`, `merge`, `fit`, `asm`, `sta`, `eda`) executed cleanly in `00:00:27` (`flow.rpt`, `0` errors):
1. **`.sof` Bitstream Generated (`asm.rpt`):** `quartus_asm` assembled `fpga/output_files/topic7_fifo_de2_115.sof` (`3,541,772` bytes, JTAG usercode/checksum `0x005A11BF`, `0` errors, `1` warning `18236`).
2. **Physical DE2-115 Silicon Verification (`7 / 7` Hardware Demo Scenarios):** After programming `topic7_fifo_de2_115.sof` onto the Terasic DE2-115 (`EP4CE115F29C7`) via USB-Blaster JTAG, all `7` interactive board scenarios were verified and photographed (`c:\Users\ADMIN\Documents\DSD\demo\kịch bản 1..7`):
   - **Scenario 1 (Idle / Reset, `SW[3:0]=0000`):** `LEDG[0]=1` (`pll_locked`), `LEDG[3:4]=11` (clock heartbeats), `LEDR[1]=1` (`empty`), `LEDR[3]=1` (`almost_empty`), `HEX7:0 = 00_00_0000`.
   - **Scenario 2 (Counter Streaming, `SW[0]=1`):** Continuous `100 MHz -> 37.037 MHz` transfer passes `PASS_MIN_COUNT=256`: `LEDR[0,2,4,6]=1` (`full`, `af`, `running`, `test_pass`), `LEDG[1]=1` (`test_pass`), `HEX1:0 = 00` (0 errors).
   - **Scenario 3 (`KEY[3]` Display Freeze, `SW[0]=1`):** Holding `KEY[3]=0` freezes `HEX7:6` sharply at `55`, `04`, `E0` and `HEX3:2` at `10` / `0F` while `LEDR`/`LEDG` stay live and `HEX1:0 = 00`.
   - **Scenario 4 (`SW[1]=1` LFSR Streaming):** `8'hA5` Fibonacci LFSR achieves `LEDR[6]=1`, `LEDG[1]=1` (`test_pass`), `HEX1:0 = 00`.
   - **Scenario 5 (`SW[2]=1` Read-Stall Full & Release):** Stalling reads halts `HEX7:6 = A7`, fills `HEX5:4 = 10` (`16`) & `HEX3:2 = 10` (`16`), asserts `LEDR[0,2,12,17]=1`, with `HEX1:0 = 00`; releasing `SW[2]` resumes streaming error-free.
   - **Scenario 6 (`SW[3]=1` Write-Throttle Empty & Release):** Throttling writes drains FIFO empty: `LEDR[1,3]=1` (`empty`, `almost_empty`), `HEX5:4 = 00`, `HEX3:2 = 00`, `LEDR[17:8]=0`, `HEX1:0 = 00`; releasing `SW[3]` refills immediately.
   - **Scenario 7 (`SW[1]` Mid-Run Fault & `KEY[1]` Soft-Clear):** Mid-run mode toggle injects mismatches (`LEDR[5]=1` `err_det`, `LEDR[7]=1` `test_fail`, `LEDR[6]=0`, `LEDG[1]=0`, `HEX1:0 = 59` = `89` errors); pressing `KEY[1]=0` clears `HEX1:0 = 00` and restores clean empty state. *(Optional SignalTap II on-chip logic analyzer capture was not performed.)*

---

## 7. Engineering Challenges, Root-Cause Fixes & Lessons Learned

Across Phases 0–6, **16 engineering issues (`ISS-001`–`ISS-016`)** were discovered, diagnosed at root cause, and resolved or formally bounded. Table 7-1 summarizes the major technical challenges and lessons learned.

### 7.1 Subtle CDC & Protocol Case Studies

1. **Cycle-1 `0xA` Shadow Clobber Under Slow/Stopped Async Clocks (`ISS-008`):**
   - *Symptom & Root Cause:* In a naive 4-phase toggle-handshake reset (`req=0, ack=0`), `req == ack_sync` holds immediately on Cycle 1 after `PRESETn` release. If `rd_clk` is slower than `PCLK`, gated off, or still held in reset, `PCLK` samples an uninitialized or zeroed `rd_snap_hold` and overwrites `ASYNC_STATUS` from `0x0000_000A` (`empty=1, almost_empty=1`) to `0x0000_0000` (falsely reporting non-empty).
   - *Fix & Lesson:* Initialize `req_tgl_pclk <= 1'b1` vs. `ack_tgl_src <= 1'b0` / `ack_synced_pclk <= 1'b0`, initialize `rd_snap_hold` to the empty vector (`empty=1, almost_empty=1, 0...`), and enforce the **CDC Bridge Co-Reset Rule**. Verified across `APB-TC07`, `Probe 3`, and `T5_ADV_07`. Always design handshake resets with `req != ack` so the consumer waits for an active producer acknowledgment.

2. **`HEX6` `20 ns / 27 ns` LCM Harmonic Digit Skip (`ISS-013`):**
   - *Symptom & Root Cause:* In M5A `tb_top`, transferring `dc_rd_count[7:0]` into `CLOCK_50` (`20 ns`) via a 4-phase toggle-handshake caused `HEX6` to miss hex digit `0x8` (`seen_mask = 0xfeff`) while `dc_rd_count` incremented every `27 ns` (`rd_clk`). Because the toggle round-trip latency ($\approx 4$–$6$ cycles) aligned periodically with $\text{LCM}(20, 27) = 540\text{ ns}$, the snapshot engine sampled `dc_rd_count` at regular multi-word intervals that skipped specific low nibbles.
   - *Fix & Lesson:* Replaced the `HEX7:HEX6` toggle-handshake with an oversampled registered **Gray-code 2-FF CDC bridge** (`bin2gray8 -> u_rd_cnt_sync -> gray2bin8`). Because `dc_rd_count` increments by at most `+1` per `27 ns` cycle and `CLOCK_50` (`20 ns`) oversamples it at $1.35\times$, every single increment crosses tear-free (`12/12` `tb_top`, `T2_F16_01`, and `T5_ADV_13` `0x7F->0x80` / `0xFF->0x00` rollover). Toggle-handshakes are ideal for arbitrary-jump/bundled buses (`ERROR_COUNT` + flags), whereas unit-step monotonic counters benefit from oversampled Gray coding.

3. **Stall-Safe `data_checker` In-Flight Word Loss (`ISS-006` / `ISS-012`):**
   - *Symptom & Root Cause:* Because `async_fifo.dout` has 1-cycle registered latency, gating the comparison block with `if (enable && rd_valid_d1)` would drop the final popped word whenever `enable` (`SW[0]`) deasserts on the exact cycle `dout` arrives, causing sequence misalignment upon resume.
   - *Fix & Lesson:* Gated `rd_en = enable && !empty`, registered `rd_valid_d1 <= rd_en && !empty`, and evaluated `dout` unconditionally `if (rd_valid_d1)` regardless of `enable` (`T2_F15_04`, `T5_ADV_10`). Downstream FIFO consumers must decouple request acceptance (`enable`) from pipeline response retirement (`rd_valid_d1`).

### 7.2 Full Issue Resolution Summary (`ISS-001`–`ISS-016`)

| ID | Phase | Category | Resolution Summary | Final Status |
|---|---|---|---|---|
| **ISS-001** | P0 | Toolchain | Questa `vsim` license NIC mismatch; standardized on `iverilog 12.0` + procedural assertions + Questa `vlog -sv +define+SVA` / `-lint`. | **MITIGATED (Active)** |
| **ISS-002** | P0/M7 | Hardware | Initially `No JTAG hardware available`; full Quartus `.sof` (`0x005A11BF`) subsequently built and all 7 DE2-115 scenarios verified on silicon. | **RESOLVED / VERIFIED ON HARDWARE** |
| **ISS-003** | P0/M5B | Pins/Banks | `HEX3[1:0]` (`2.5 V`, Bank 5) vs. `HEX3[6:2]` (`3.3-V LVTTL`, Bank 4) resolved via per-pin `DE2_115.qsf_assignments.tcl` (`106/106` CSV match). | **RESOLVED / VERIFIED** |
| **ISS-004** | P0/M2 | Spec/TB | Extended Guide `TC01`–`TC10` with `TC11` (thresholds) & `TC12` (wrap + mid-op reset) to satisfy `R4`. | **RESOLVED / VERIFIED** |
| **ISS-005** | P1/M5A | Simulator/PLL | Avoided `$fatal` inside `always_ff`; realized `~37 MHz` via exact `ALTPLL` `50 * 20 / 27 = 37.037037 MHz`. | **RESOLVED / VERIFIED** |
| **ISS-006** | P1/M5A | Latency | Froze 1-cycle registered `dout` and `rd_valid_d1` pipeline across scoreboards and `data_checker`. | **RESOLVED / VERIFIED** |
| **ISS-007** | P1/M4 | Parameters | Added `FIFO_DATA_WIDTH`/`FIFO_DEPTH` (`<=255`) and dynamic `0x1C FIFO_INFO` (`0x0701_1008` / `0x0701_2020`). | **RESOLVED / VERIFIED** |
| **ISS-008** | P1/M4 | APB CDC | Fixed Cycle-1 `0xA` clobber (`req=1` vs. `ack=0` + empty `rd_snap_hold`) and froze CDC Co-Reset Rule. | **RESOLVED / VERIFIED** |
| **ISS-009** | P1/M2 | Wrap Logic | Added modulo-`FIFO_DEPTH` wrap (`>=2`) in `sync_fifo` (`8x6`, `8x10`, `5x3`, `24x255`) and pow2 `>=4` in `async_fifo`. | **RESOLVED / VERIFIED** |
| **ISS-010** | P1/M4 | `ctrl_reg` CDC | Mandated 2-FF synchronization for cross-domain consumers of `PCLK`-owned `ctrl_reg` (`T5_ADV_11`). | **RESOLVED / VERIFIED** |
| **ISS-011** | P1/M4 | Timing/Flags | Registered `_next` async occupancies for cycle-exact flags; froze `SETUP`-latched `PRDATA`/`PSLVERR` (`0` in `IDLE`/`SETUP`). | **RESOLVED / VERIFIED** |
| **ISS-012** | P1/M5A | LFSR/Stall | Froze `8'hA5` first-word LFSR taps (`x^8+x^6+x^5+x^4+1`), multi-width replication, and stall-safe `rd_valid_d1`. | **RESOLVED / VERIFIED** |
| **ISS-013** | M5A | Display CDC | Replaced `HEX6` toggle-handshake with registered Gray-code 2-FF bridge (`u_rd_cnt_sync`) eliminating `20/27 ns` skip. | **RESOLVED / VERIFIED** |
| **ISS-014** | M5A | `altera_mf` | Added `port_*="PORT_USED"` in `altpll_fifo.v` and `` `ifdef ALTERA_RESERVED_QIS `` guard in `synchronizer.sv`. | **RESOLVED / VERIFIED** |
| **ISS-015** | M5B | Quartus/MCP | Documented benign pre-fit `Warning (332182)` (`0` ignored filters in fit/STA) & disabled MCP `quartus_compile`/`program`. | **MITIGATED / DOCUMENTED** |
| **ISS-016** | M6 | E2E Gate | Hardened `T1_F15_03` (`pg_wr_en === 1'b0` on `full=1`), added 14 Tier 5 adversarial tests, enforced `$WarnCount -eq 0`. | **RESOLVED / VERIFIED** |

---

## 8. Conclusion, Compliance Matrix & References

### 8.1 Conclusion & Future Work

This project delivered a complete, original, parameterized **Synchronous and Asynchronous FIFO IP suite** with a zero-wait-state **AMBA APB4 status/control slave** and a **Terasic DE2-115 FPGA demonstration system**. Every design contract frozen in Phase 1 (`INTERFACE_SPEC.md`, `docs/REGISTER_MAP.md`) held intact through M6 without requiring RTL changes after M5A (`RTL_MODIFIED = false`). Across `4` multi-configuration unit/integration testbenches (`40,130` async writes across 4 clock profiles, `17,536` sync stress transactions, `17,352` FIFO / `4,250` APB4 transactions, `2,118` top-level pattern words) and `190` opaque-box E2E tests across 5 tiers, every simulation compiled with **`0` warnings**, passed with **`0` errors**, and passed an independent whole-project Forensic Integrity Audit (**`CLEAN`**). On Cyclone IV E (`EP4CE115F29C7`), Quartus Prime `24.1std.0` closed timing cleanly across all three PVT corners (`389` LEs, `1` M9K, `1` PLL, `106/106` CSV-verified pins, `WNS = 5.202 ns`, `WHS = 0.164 ns`, `0` unconstrained paths, `20` synchronizer chains).

**Optional Further Enhancement:**
If internal M9K signal waveforms are desired beyond visual `LED`/`HEX` verification and `tb_top` simulation, a SignalTap II Logic Analyzer instance can optionally be attached on `wr_clk` / `rd_clk` in a future instrumentation build.

### 8.2 Requirement & Deliverable Compliance Matrix

| Requirement / Deliverable | Scope & Verification Basis | Status |
|---|---|---|
| **R1** Governance & Provenance | `M-01..M-06`, `G-01..G-06`, `A-01..A-08` distinguished; governance & `docs/*` maintained. | **COMPLETE** |
| **R2** Sync & Async FIFO RTL (`D2`) | `sync_fifo.sv`, `synchronizer.sv`, `async_fifo.sv` original RTL, verified in unit + E2E + Quartus. | **COMPLETE** |
| **R3** APB4 Status Slave (`D2`) | `apb_fifo_slave.sv` APB4 protocol, `0x00`–`0x20`, dual 4-phase toggle CDC, `0` errors. | **COMPLETE** |
| **R4** Verification Package (`D3`) | `4/4` unit/integ TBs + `190/190` E2E Tiers 1–5, `9` logs + `9` VCDs, `0` warnings, Auditor `CLEAN`. | **COMPLETE** |
| **R5** DE2-115 Quartus Project (`D4`) | `fpga/*` (`106/106` CSV pins, `fit` & `sta` `timing_met=true`, `.sof` `0x005A11BF`, `7/7` DE2-115 silicon scenarios verified). | **COMPLETE (Silicon Verified)** |
| **R6** Deliverables `D1`, `D5`, `D6` | `D1` (`reports/D1_Design_Specification.md`), `D5` (`reports/D5_Technical_Report.md`, `Topic7_Synchronous_and_Asynchronous_FIFO_IP_Report.pdf`), `D6` (`presentation/Topic7_Synchronous_and_Asynchronous_FIFO_IP_Presentation.pptx`), stretch goals excluded. | **COMPLETE** |

### 8.3 References

1. `c:\Users\ADMIN\Documents\DSD\Topic7_Synchronous_and_Asynchronous_FIFO_IP_Guide.docx` — Primary Topic 7 Project Guide (Sections 1–18).
2. `c:\Users\ADMIN\Documents\DSD\DSD_LAB1\DE2_115_pin_assignments.csv` — Terasic DE2-115 Official Pin Assignment and I/O Standard Reference (`EP4CE115F29C7`).
3. ARM Limited, *AMBA APB Protocol Specification v2.0 (APB4)*, IHI 0024C, 2010.
4. C. E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design,"* SNUG San Jose, 2002.
5. Intel Corporation, *Cyclone IV Device Handbook, Volume 1* & *Quartus Prime Standard Edition User Guide: Timing Analyzer (24.1std.0)*.
6. Terasic Technologies, *DE2-115 User Manual* (`Cyclone IV EP4CE115F29C7`).
