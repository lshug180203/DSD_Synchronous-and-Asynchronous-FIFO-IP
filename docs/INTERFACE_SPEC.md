# Module Interface Specification (`docs/INTERFACE_SPEC.md`)

> **Authority Notice:** This file mirrors and summarizes the frozen interface contract in root `INTERFACE_SPEC.md`. In the event of any editorial discrepancy, root `INTERFACE_SPEC.md` is authoritative.
>
> **RTL Parameter/Localparam Placement & Pin Note (M5–M7 Alignment):** In `rtl/sync_fifo.sv` (line 32) and `rtl/apb_fifo_slave.sv` (lines 65–68), derived `localparam`s (`ADDR_WIDTH`, `FIFO_ADDR_WIDTH`, `IP_VERSION`) are placed inside the module body rather than inside `#(...)` for Intel Quartus Prime compatibility (`rtl/async_fifo.sv` retains `parameter int ADDR_WIDTH = $clog2(FIFO_DEPTH)`). Instantiator parameter overrides `#(...)` are unaffected. In `rtl/top_module.sv`, `KEY[2]` (`PIN_N21`) is pinned in `.qsf` and intentionally left reserved/unused (verified invariant in `T5_ADV_13`).

---

## 1. Frozen Parameter Defaults

- `DATA_WIDTH = 8` (integer `>= 1`)
- `FIFO_DEPTH = 16` (**power of 2 `>= 4`** for `async_fifo`; integer `>= 2` with modulo-`FIFO_DEPTH` pointer wrap for `sync_fifo`, power of 2 `>= 4` recommended; `<= 255` when paired with `apb_fifo_slave` `0x1C`)
- `ALMOST_FULL_THRESHOLD = 14` (`almost_full = (occ >= ALMOST_FULL_THRESHOLD)`)
- `ALMOST_EMPTY_THRESHOLD = 2` (`almost_empty = (occ <= ALMOST_EMPTY_THRESHOLD)`)
- `ADDR_WIDTH = $clog2(FIFO_DEPTH)` (`4` for `FIFO_DEPTH = 16`); pointer and occupancy widths are `ADDR_WIDTH + 1` (`5` bits, `[4:0]`).

---

## 2. Module Signatures (SystemVerilog)

### 2.1 `sync_fifo`
```systemverilog
module sync_fifo #(
    parameter int DATA_WIDTH            = 8,
    parameter int FIFO_DEPTH            = 16,
    parameter int ALMOST_FULL_THRESHOLD = 14,
    parameter int ALMOST_EMPTY_THRESHOLD= 2,
    localparam int ADDR_WIDTH           = $clog2(FIFO_DEPTH)
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    wr_en,
    input  logic                    rd_en,
    input  logic [DATA_WIDTH-1:0]   din,
    output logic [DATA_WIDTH-1:0]   dout,
    output logic                    full,
    output logic                    empty,
    output logic                    almost_full,
    output logic                    almost_empty,
    output logic [ADDR_WIDTH:0]     occupancy
);
```

### 2.2 `synchronizer`
```systemverilog
module synchronizer #(
    parameter int WIDTH  = 5,
    parameter int STAGES = 2
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic [WIDTH-1:0] din,
    output logic [WIDTH-1:0] dout
);
```

### 2.3 `async_fifo`
```systemverilog
module async_fifo #(
    parameter int DATA_WIDTH            = 8,
    parameter int FIFO_DEPTH            = 16,
    parameter int ALMOST_FULL_THRESHOLD = 14,
    parameter int ALMOST_EMPTY_THRESHOLD= 2,
    localparam int ADDR_WIDTH           = $clog2(FIFO_DEPTH)
) (
    // Write Clock Domain
    input  logic                    wr_clk,
    input  logic                    wr_rst_n,
    input  logic                    wr_en,
    input  logic [DATA_WIDTH-1:0]   din,
    output logic                    full,
    output logic                    almost_full,
    output logic [ADDR_WIDTH:0]     wr_occupancy,
    // Read Clock Domain
    input  logic                    rd_clk,
    input  logic                    rd_rst_n,
    input  logic                    rd_en,
    output logic [DATA_WIDTH-1:0]   dout,
    output logic                    empty,
    output logic                    almost_empty,
    output logic [ADDR_WIDTH:0]     rd_occupancy
);
```

### 2.4 `apb_fifo_slave`
```systemverilog
module apb_fifo_slave #(
    parameter int ADDR_WIDTH       = 8,
    parameter int DATA_WIDTH       = 32,
    parameter int FIFO_DATA_WIDTH  = 8,
    parameter int FIFO_DEPTH       = 16,
    parameter bit [15:0] IP_ID_VER = 16'h0701,
    localparam int FIFO_ADDR_WIDTH = $clog2(FIFO_DEPTH),
    localparam bit [31:0] IP_VERSION = {IP_ID_VER, FIFO_DEPTH[7:0], FIFO_DATA_WIDTH[7:0]}
) (
    input  logic                        PCLK,
    input  logic                        PRESETn,
    input  logic                        PSEL,
    input  logic                        PENABLE,
    output logic                        PREADY,
    input  logic [ADDR_WIDTH-1:0]       PADDR,
    input  logic                        PWRITE,
    input  logic [DATA_WIDTH-1:0]       PWDATA,
    output logic [DATA_WIDTH-1:0]       PRDATA,
    output logic                        PSLVERR,
    // Sync FIFO Status (PCLK domain)
    input  logic                        sync_full,
    input  logic                        sync_empty,
    input  logic                        sync_almost_full,
    input  logic                        sync_almost_empty,
    input  logic [FIFO_ADDR_WIDTH:0]    sync_occupancy,
    // Async FIFO Write Domain Status (wr_clk domain)
    input  logic                        wr_clk,
    input  logic                        wr_rst_n,
    input  logic                        async_full,
    input  logic                        async_almost_full,
    input  logic [FIFO_ADDR_WIDTH:0]    async_wr_occupancy,
    // Async FIFO Read Domain Status (rd_clk domain)
    input  logic                        rd_clk,
    input  logic                        rd_rst_n,
    input  logic                        async_empty,
    input  logic                        async_almost_empty,
    input  logic [FIFO_ADDR_WIDTH:0]    async_rd_occupancy,
    // Demo Control & Checker Status
    output logic [31:0]                 ctrl_reg,
    input  logic [31:0]                 error_count,
    input  logic                        test_running,
    input  logic                        test_pass,
    input  logic                        test_fail
);
```

### 2.5 `pattern_generator`, `data_checker`, `top_module`
```systemverilog
module pattern_generator #(
    parameter int DATA_WIDTH = 8
) (
    input  logic                  wr_clk,
    input  logic                  wr_rst_n,
    input  logic                  enable,
    input  logic                  mode,
    input  logic                  full,
    output logic                  wr_en,
    output logic [DATA_WIDTH-1:0] din,
    output logic [31:0]           wr_count,
    output logic                  active
);

module data_checker #(
    parameter int DATA_WIDTH     = 8,
    parameter int PASS_MIN_COUNT = 256
) (
    input  logic                  rd_clk,
    input  logic                  rd_rst_n,
    input  logic                  enable,
    input  logic                  mode,
    input  logic                  empty,
    input  logic [DATA_WIDTH-1:0] dout,
    output logic                  rd_en,
    output logic [31:0]           rd_count,
    output logic [31:0]           error_count,
    output logic                  test_running,
    output logic                  test_pass,
    output logic                  test_fail
);

module top_module (
    input  logic        CLOCK_50,
    input  logic [3:0]  KEY,
    input  logic [17:0] SW,
    output logic [17:0] LEDR,
    output logic [8:0]  LEDG,
    output logic [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7
);
```

---

## 3. Protocol & Behavioral Guarantees

1. **Read Latency:** 1 clock cycle registered `dout` on `rd_en && !empty`; holds previous value when idle/empty; `0` on reset.
2. **Simultaneous R/W (`sync_fifo`):** Both accepted iff `!full && !empty` (occupancy unchanged); if `full`, write is blocked and read proceeds (`occ = DEPTH - 1`); if `empty`, write proceeds and read is blocked (`occ = 1`).
3. **Overflow/Underflow:** Ignored without corrupting memory or pointers.
4. **APB4 CDC:** `PCLK` reads coherent `wr_clk` and `rd_clk` shadow registers updated continuously by 4-phase toggle-handshakes (`PREADY = 1'b1`; `req_tgl_pclk` resets to `1'b1` vs. `ack_tgl_src = 0` with empty-initialized `rd_snap_hold` and co-reset of `PRESETn`, `wr_rst_n`, `rd_rst_n`). `ctrl_reg` is `PCLK`-synchronous and MUST be 2-FF synchronized by cross-domain consumers.
5. **Invalid APB Access & Output Timing:** `PSLVERR = 1'b0` in `IDLE` and `SETUP`; `PRDATA`/`PSLVERR` are registered in `SETUP` (`PSEL && !PENABLE`) or driven combinationally in `ACCESS` (`PSEL && PENABLE`), never registered on `PSEL && PENABLE`. Unmapped/unaligned `PADDR` or `PWRITE=1` on RO registers asserts `PSLVERR = 1'b1` during `ACCESS` with `PRDATA = 32'h0`.
