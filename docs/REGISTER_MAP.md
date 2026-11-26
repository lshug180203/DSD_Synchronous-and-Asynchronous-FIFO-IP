# APB4 Register Map (`docs/REGISTER_MAP.md`)

**Module:** `rtl/apb_fifo_slave.sv`  
**Bus Standard:** AMBA APB4 (`PCLK`, `PRESETn`, `PSEL`, `PENABLE`, `PREADY`, `PADDR[7:0]`, `PWRITE`, `PWDATA[31:0]`, `PRDATA[31:0]`, `PSLVERR`)  
**Address Width:** 8-bit byte offset (`0x00`–`0xFF`, 32-bit word aligned `PADDR[1:0] == 2'b00`)

---

## 1. Requirement Provenance Classification

Per Requirement `R1`, this register map explicitly distinguishes:
- **Mandatory Requirement (`ORIGINAL_REQUEST.md` R3):** APB4 slave providing read access to Sync FIFO flags/occupancy and Async FIFO flags/`wr_occupancy`/`rd_occupancy` using safe CDC, plus defined `PCLK` ownership and invalid-address behavior.
- **Guide §7.3 Proposed Baseline (`0x00`–`0x18`):** Adopted offsets and `STATUS[3:0]` bit layout suggested in `Topic7_Synchronous_and_Asynchronous_FIFO_IP_Guide.docx` §7.3.
- **Agent-Proposed Enhancements (`0x1C`–`0x20` & strict RO-write `PSLVERR`):** Added for software discoverability of parameterized depth/width, clean checker pass/fail exposure, and strict bus error reporting.

---

## 2. Register Summary Table

| Offset | Register Name | Access | Origin | Reset Value | Description |
|---|---|---|---|---|---|
| `0x00` | `SYNC_STATUS` | `RO` | Guide §7.3 / R3 | `0x0000_000A` | Sync FIFO status flags (`empty=1, almost_empty=1`) |
| `0x04` | `SYNC_COUNT` | `RO` | Guide §7.3 / R3 | `0x0000_0000` | Sync FIFO occupancy (`0..FIFO_DEPTH`) |
| `0x08` | `ASYNC_STATUS` | `RO` | Guide §7.3 / R3 | `0x0000_000A` | Async FIFO status flags (CDC-synchronized into `PCLK`) |
| `0x0C` | `ASYNC_WR_COUNT` | `RO` | Guide §7.3 / R3 | `0x0000_0000` | Async write-domain occupancy (CDC snapshot from `wr_clk`) |
| `0x10` | `ASYNC_RD_COUNT` | `RO` | Guide §7.3 / R3 | `0x0000_0000` | Async read-domain occupancy (CDC snapshot from `rd_clk`) |
| `0x14` | `CONTROL` | `RW` | Guide §7.3 (Opt.) | `0x0000_0000` | Demo pattern generator / checker control |
| `0x18` | `ERROR_COUNT` | `RO` | Guide §7.3 (Opt.) | `0x0000_0000` | Data checker mismatch error count (CDC from `rd_clk`) |
| `0x1C` | `FIFO_INFO` | `RO` | Agent Improvement | `{IP_ID_VER, FIFO_DEPTH[7:0], FIFO_DATA_WIDTH[7:0]}` | IP ID (`0x0701`) and configured `FIFO_DEPTH`/`FIFO_DATA_WIDTH` (`0x0701_1008` default) |
| `0x20` | `DEMO_STATUS` | `RO` | Agent Improvement | `0x0000_0000` | Checker status flags (`test_running`, `test_pass`, `test_fail`, CDC) |

---

## 3. Detailed Bit-Field Definitions

### `0x00` — `SYNC_STATUS` (RO, `PCLK` Domain)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[0]` | `sync_full` | `0` | Sync FIFO full flag |
| `[1]` | `sync_empty` | `1` | Sync FIFO empty flag |
| `[2]` | `sync_almost_full` | `0` | Sync FIFO almost-full flag |
| `[3]` | `sync_almost_empty` | `1` | Sync FIFO almost-empty flag |
| `[31:4]` | `RESERVED` | `0` | Read as `0` |

### `0x04` — `SYNC_COUNT` (RO, `PCLK` Domain)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[FIFO_ADDR_WIDTH:0]` | `sync_occupancy` | `0` | Current Sync FIFO entry count (`[4:0]` for depth 16) |
| `[31:FIFO_ADDR_WIDTH+1]` | `RESERVED` | `0` | Read as `0` |

### `0x08` — `ASYNC_STATUS` (RO, CDC Shadow in `PCLK`)
| Bits | Field | Reset | CDC Source | Description |
|---|---|---|---|---|
| `[0]` | `async_full` | `0` | `wr_clk` snapshot | Async FIFO write-domain full flag |
| `[1]` | `async_empty` | `1` | `rd_clk` snapshot | Async FIFO read-domain empty flag |
| `[2]` | `async_almost_full` | `0` | `wr_clk` snapshot | Async FIFO write-domain almost-full flag |
| `[3]` | `async_almost_empty` | `1` | `rd_clk` snapshot | Async FIFO read-domain almost-empty flag |
| `[31:4]` | `RESERVED` | `0` | — | Read as `0` |

*Coherence Guarantee:* `ASYNC_STATUS[0],[2]` and `ASYNC_WR_COUNT` come from the **same** `wr_clk` toggle-handshake snapshot; `ASYNC_STATUS[1],[3]` and `ASYNC_RD_COUNT` come from the **same** `rd_clk` toggle-handshake snapshot.

### `0x0C` — `ASYNC_WR_COUNT` (RO, CDC Shadow from `wr_clk`)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[FIFO_ADDR_WIDTH:0]` | `async_wr_occupancy` | `0` | Write-domain occupancy snapshot |
| `[31:FIFO_ADDR_WIDTH+1]` | `RESERVED` | `0` | Read as `0` |

### `0x10` — `ASYNC_RD_COUNT` (RO, CDC Shadow from `rd_clk`)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[FIFO_ADDR_WIDTH:0]` | `async_rd_occupancy` | `0` | Read-domain occupancy snapshot |
| `[31:FIFO_ADDR_WIDTH+1]` | `RESERVED` | `0` | Read as `0` |

### `0x14` — `CONTROL` (RW, `PCLK` Domain)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[0]` | `demo_enable` | `0` | `1` enables demo pattern generator & checker |
| `[1]` | `soft_reset` | `0` | `1` asserts demo soft clear/reset |
| `[2]` | `pattern_mode` | `0` | `0` = incrementing counter, `1` = LFSR sequence |
| `[31:3]` | `RESERVED` | `0` | Ignored on write, read as `0` |

*`ctrl_reg` CDC Rule:* `ctrl_reg` is strictly `PCLK`-synchronous. Any cross-domain consumer (`pattern_generator` in `wr_clk`, `data_checker` in `rd_clk`) MUST pass each used control bit through a 2-FF `synchronizer` (or co-clock with `PCLK`).

### `0x18` — `ERROR_COUNT` (RO, CDC Shadow from `rd_clk`)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[31:0]` | `error_count` | `0` | Mismatch count from `data_checker` (tie to `0` if standalone) |

### `0x1C` — `FIFO_INFO` (RO, Static Parameter Readback)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[7:0]` | `FIFO_DATA_WIDTH` | `8` (default) | Configured FIFO data width (`FIFO_DATA_WIDTH <= 255`) |
| `[15:8]` | `FIFO_DEPTH` | `16` (default) | Configured FIFO depth (`FIFO_DEPTH <= 255`) |
| `[31:16]` | `IP_ID_VER` | `16'h0701` | Topic 7 v1.0 identifier (`IP_VERSION = {IP_ID_VER, FIFO_DEPTH[7:0], FIFO_DATA_WIDTH[7:0]}`) |

### `0x20` — `DEMO_STATUS` (RO, CDC Shadow from `rd_clk`)
| Bits | Field | Reset | Description |
|---|---|---|---|
| `[0]` | `test_running` | `0` | Checker running indicator |
| `[1]` | `test_pass` | `0` | Checker PASS indicator |
| `[2]` | `test_fail` | `0` | Checker FAIL indicator |
| `[31:3]` | `RESERVED` | `0` | Read as `0` |

---

## 4. APB4 Bus Timing & Error Response Policy

- **Phases:** `IDLE` (`PSEL=0, PENABLE=0`) -> `SETUP` (`PSEL=1, PENABLE=0`, 1 cycle) -> `ACCESS` (`PSEL=1, PENABLE=1`, completes in 1 cycle with `PREADY=1`).
- **Output Timing & Idle Default:** `PSLVERR = 1'b0` during `IDLE` and `SETUP`. `PRDATA` and `PSLVERR` MUST be registered during `SETUP` (`PSEL && !PENABLE`) or driven combinationally during `ACCESS` (`PSEL && PENABLE`), never registered on `PSEL && PENABLE`.
- **Invalid Address:** Any `PADDR` not matching `{0x00, 0x04, 0x08, 0x0C, 0x10, 0x14, 0x18, 0x1C, 0x20}` returns `PRDATA = 32'h0000_0000`, `PREADY = 1'b1`, and asserts `PSLVERR = 1'b1` during `ACCESS`.
- **Illegal Write to RO Register:** Any `PWRITE == 1` to any RO register (`!= 0x14`) does not modify state, returns `PRDATA = 32'h0000_0000`, `PREADY = 1'b1`, and asserts `PSLVERR = 1'b1` during `ACCESS`.

---

## 5. Verification Sign-Off (M4 & M6)

- **Status:** Verified (`0` errors, `0` contract deviations) against `rtl/apb_fifo_slave.sv`.
- **Unit & Adversarial Coverage:** `testbench/tb_apb_fifo_slave.sv` hit `20/20 (100.0%)` coverage bins across `CFG0_DEFAULT_8x16` (`FIFO_INFO = 0x0701_1008`, `12,808` FIFO / `3,067` APB4 txns) and `CFG1_PARAM_32x32` (`FIFO_INFO = 0x0701_2020`, `4,544` FIFO / `1,183` APB4 txns), supplemented by 6/6 M4 Challenger probes (exhaustive `0x00`–`0xFF` R/W sweep, Cycle-1 `0xA` reset-skew checks, extreme clock-ratio CDC coherence) and E2E `T5_ADV_05..08, 11` (`testbench/e2e/tier5_adversarial_e2e.sv`).
