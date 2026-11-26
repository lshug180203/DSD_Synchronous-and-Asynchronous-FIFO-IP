#!/usr/bin/env python3
"""
Parse the project's VCD waveform files in testbench/waves/ and render high-DPI
logic-analyzer style PNG waveform diagrams so they can be viewed immediately in
Antigravity IDE or inserted into reports/slides without external VCD software.
"""

from pathlib import Path
import re
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


WAVES_DIR = Path(r"c:\Users\ADMIN\Documents\DSD\Topic7_FIFO_IP\testbench\waves")


def parse_vcd_window(vcd_path: Path, wanted_names, max_timestamps: int = 180):
    """
    Parse VCD header and first active window of value changes for wanted signal names.
    Returns (times_ns, signals_dict) where signals_dict[label] = (width, [(t, val_str), ...])
    """
    scope_stack = []
    id_to_meta = {}  # id_code -> (full_path, short_name, width)
    timescale_ns = 1e-3  # default 1ps = 0.001 ns

    with open(vcd_path, "r", encoding="utf-8", errors="replace") as f:
        in_header = True
        cur_t = 0
        raw_events = {}  # id_code -> [(t, val_str)]
        seen_active_steps = 0
        last_active_t = None

        for line in f:
            s = line.strip()
            if not s:
                continue
            if in_header:
                if s.startswith("$timescale"):
                    ts_text = s
                    while "$end" not in ts_text:
                        ts_text += " " + next(f, "").strip()
                    if "1ps" in ts_text or "1 ps" in ts_text:
                        timescale_ns = 1e-3
                    elif "10ps" in ts_text or "10 ps" in ts_text:
                        timescale_ns = 1e-2
                    elif "100ps" in ts_text or "100 ps" in ts_text:
                        timescale_ns = 1e-1
                    elif "1ns" in ts_text or "1 ns" in ts_text:
                        timescale_ns = 1.0
                elif s.startswith("$scope"):
                    parts = s.split()
                    if len(parts) >= 3:
                        scope_stack.append(parts[2])
                elif s.startswith("$upscope"):
                    if scope_stack:
                        scope_stack.pop()
                elif s.startswith("$var"):
                    # $var wire 8 ! din [7:0] $end
                    parts = s.split()
                    if len(parts) >= 5:
                        width = int(parts[2])
                        id_code = parts[3]
                        short_name = parts[4]
                        full_path = ".".join(scope_stack + [short_name])
                        if id_code not in id_to_meta:
                            id_to_meta[id_code] = (full_path, short_name, width)
                elif s.startswith("$enddefinitions"):
                    in_header = False
                    # Select best matching IDs for wanted_names
                    selected_ids = {}
                    for w_label, w_patterns in wanted_names:
                        for id_code, (fpath, sname, width) in id_to_meta.items():
                            if any(
                                fpath.endswith(pat) or sname == pat
                                for pat in w_patterns
                            ):
                                selected_ids[w_label] = (id_code, fpath, width)
                                raw_events.setdefault(id_code, [])
                                break
                    wanted_id_set = {v[0] for v in selected_ids.values()}
                continue

            # Body parsing
            if s.startswith("#"):
                try:
                    cur_t = int(s[1:])
                except ValueError:
                    continue
                if seen_active_steps >= max_timestamps:
                    break
            elif s[0] in "01xXzZ":
                val = s[0]
                id_code = s[1:].strip()
                if id_code in wanted_id_set:
                    raw_events[id_code].append((cur_t * timescale_ns, val))
                    if cur_t != last_active_t and cur_t > 0:
                        seen_active_steps += 1
                        last_active_t = cur_t
            elif s[0] in "bB":
                parts = s.split()
                if len(parts) >= 2:
                    val = parts[0][1:]
                    id_code = parts[1]
                    if id_code in wanted_id_set:
                        raw_events[id_code].append((cur_t * timescale_ns, val))
                        if cur_t != last_active_t and cur_t > 0:
                            seen_active_steps += 1
                            last_active_t = cur_t

    result = {}
    max_t = 1.0
    for w_label, _ in wanted_names:
        if w_label in selected_ids:
            id_code, fpath, width = selected_ids[w_label]
            ev = raw_events.get(id_code, [])
            if ev:
                max_t = max(max_t, ev[-1][0])
            result[w_label] = (width, ev)
    return max_t, result


def fmt_hex(bin_str: str, width: int) -> str:
    if not bin_str:
        return "0"
    b = bin_str.lower()
    if "x" in b:
        return "X"
    if "z" in b:
        return "Z"
    try:
        v = int(b, 2)
        hex_digits = max(1, (width + 3) // 4)
        return f"0x{v:0{hex_digits}X}"
    except ValueError:
        return bin_str


def render_vcd_png(title: str, max_t: float, signals: dict, out_png: Path):
    n_sig = len(signals)
    if n_sig == 0:
        return

    fig, ax = plt.subplots(figsize=(14.5, max(4.8, 0.58 * n_sig + 1.2)), dpi=200)
    fig.patch.set_facecolor("#0F172A")
    ax.set_facecolor("#0F172A")

    t_start = 0.0
    t_end = max(max_t, 10.0)

    labels = list(signals.keys())
    for idx, label in enumerate(reversed(labels)):
        y_base = idx * 1.35
        width, events = signals[label]
        if not events:
            events = [(0.0, "0")]

        # Ensure initial point at t=0 and final point at t_end
        pts = list(events)
        if pts[0][0] > 0:
            pts.insert(0, (0.0, pts[0][1]))

        # Vertical guide grid line
        ax.axhline(y_base - 0.15, color="#1E293B", linewidth=0.8)

        if width == 1:
            # 1-bit digital step waveform
            xs = []
            ys = []
            color = "#38BDF8" if "clk" in label.lower() else (
                "#F59E0B" if "rst" in label.lower() else (
                    "#34D399" if any(k in label.lower() for k in ("pass", "en", "ready", "lock", "sel")) else "#A78BFA"
                )
            )
            for i, (t, val) in enumerate(pts):
                next_t = pts[i + 1][0] if i + 1 < len(pts) else t_end
                v_num = 0.82 if val == "1" else (0.0 if val == "0" else 0.41)
                xs.extend([t, next_t])
                ys.extend([y_base + v_num, y_base + v_num])
            ax.plot(xs, ys, color=color, linewidth=1.7)
            ax.fill_between(xs, y_base, ys, color=color, alpha=0.14)
        else:
            # Multi-bit bus envelope with hex value annotations
            # Merge consecutive identical values
            merged = [pts[0]]
            for t, val in pts[1:]:
                if val != merged[-1][1]:
                    merged.append((t, val))

            for i, (t, val) in enumerate(merged):
                next_t = merged[i + 1][0] if i + 1 < len(merged) else t_end
                seg_w = next_t - t
                if seg_w <= 0:
                    continue
                slope = min(seg_w * 0.12, (t_end - t_start) * 0.004)
                hx = [t, t + slope, next_t - slope, next_t, next_t - slope, t + slope, t]
                hy = [
                    y_base + 0.41,
                    y_base + 0.80,
                    y_base + 0.80,
                    y_base + 0.41,
                    y_base + 0.02,
                    y_base + 0.02,
                    y_base + 0.41,
                ]
                is_x = "x" in val.lower()
                ec = "#F87171" if is_x else "#22D3EE"
                fc = "#451A1A" if is_x else "#164E63"
                ax.fill(hx, hy, facecolor=fc, edgecolor=ec, linewidth=1.3, alpha=0.85)
                if seg_w > (t_end - t_start) * 0.028:
                    ax.text(
                        t + seg_w / 2.0,
                        y_base + 0.41,
                        fmt_hex(val, width),
                        color="#F8FAFC",
                        fontsize=7.8,
                        fontfamily="Consolas",
                        fontweight="bold",
                        ha="center",
                        va="center",
                        clip_on=True,
                    )

    yticks = [i * 1.35 + 0.41 for i in range(n_sig)]
    ax.set_yticks(yticks)
    ax.set_yticklabels(
        list(reversed(labels)),
        color="#E2E8F0",
        fontsize=9.5,
        fontfamily="Consolas",
        fontweight="bold",
    )
    ax.set_xlim(t_start, t_end)
    ax.set_ylim(-0.3, n_sig * 1.35 + 0.2)
    ax.set_xlabel("Simulation Time (ns)", color="#94A3B8", fontsize=10, fontweight="bold")
    ax.set_title(title, color="#F8FAFC", fontsize=12.5, fontweight="bold", pad=12)
    ax.tick_params(axis="x", colors="#94A3B8", labelsize=9)
    ax.tick_params(axis="y", length=0)
    ax.grid(axis="x", linestyle="--", color="#334155", alpha=0.55)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    for sp in ("bottom", "left"):
        ax.spines[sp].set_color("#475569")

    fig.tight_layout()
    fig.savefig(str(out_png), dpi=200, facecolor=fig.get_facecolor())
    plt.close(fig)
    print(f"Rendered {out_png.name} ({out_png.stat().st_size:,} bytes)")


def main():
    specs = [
        (
            "tb_sync_fifo.vcd",
            "tb_sync_fifo_waveform.png",
            "Synchronous FIFO (tb_sync_fifo.vcd) — Reset, Directed Writes/Reads, Flags & Occupancy",
            [
                ("clk", ["u_dut8x16.clk", "clk"]),
                ("rst_n", ["u_dut8x16.rst_n", "rst_n"]),
                ("wr_en", ["u_dut8x16.wr_en", "wr_en"]),
                ("din[7:0]", ["u_dut8x16.din", "din"]),
                ("rd_en", ["u_dut8x16.rd_en", "rd_en"]),
                ("dout[7:0]", ["u_dut8x16.dout", "dout"]),
                ("occupancy[4:0]", ["u_dut8x16.occupancy", "occupancy"]),
                ("full", ["u_dut8x16.full", "full"]),
                ("almost_full", ["u_dut8x16.almost_full", "almost_full"]),
                ("empty", ["u_dut8x16.empty", "empty"]),
                ("almost_empty", ["u_dut8x16.almost_empty", "almost_empty"]),
            ],
            160,
        ),
        (
            "tb_async_fifo.vcd",
            "tb_async_fifo_waveform.png",
            "Asynchronous FIFO & Gray-Code 2-FF CDC (tb_async_fifo.vcd) — Dual Clocks (wr_clk / rd_clk), Gray Pointers & Occupancies",
            [
                ("wr_clk (100MHz)", ["u_dut.wr_clk", "wr_clk"]),
                ("wr_rst_n", ["u_dut.wr_rst_n", "wr_rst_n"]),
                ("wr_en", ["u_dut.wr_en", "wr_en"]),
                ("din[7:0]", ["u_dut.din", "din"]),
                ("wr_gray[4:0]", ["wr_gray"]),
                ("wr_occupancy[4:0]", ["u_dut.wr_occupancy", "wr_occupancy"]),
                ("full", ["u_dut.full", "full"]),
                ("rd_clk (37.04MHz)", ["u_dut.rd_clk", "rd_clk"]),
                ("rd_en", ["u_dut.rd_en", "rd_en"]),
                ("dout[7:0]", ["u_dut.dout", "dout"]),
                ("rd_gray[4:0]", ["rd_gray"]),
                ("rd_occupancy[4:0]", ["u_dut.rd_occupancy", "rd_occupancy"]),
                ("empty", ["u_dut.empty", "empty"]),
            ],
            190,
        ),
        (
            "tb_apb_fifo_slave.vcd",
            "tb_apb_fifo_slave_waveform.png",
            "APB4 Status Slave & 4-Phase Toggle-Handshake CDC (tb_apb_fifo_slave.vcd) — SETUP/ACCESS, PRDATA & PSLVERR",
            [
                ("PCLK", ["u_apb0.PCLK", "PCLK"]),
                ("PRESETn", ["u_apb0.PRESETn", "PRESETn"]),
                ("PSEL", ["u_apb0.PSEL", "PSEL"]),
                ("PENABLE", ["u_apb0.PENABLE", "PENABLE"]),
                ("PWRITE", ["u_apb0.PWRITE", "PWRITE"]),
                ("PADDR[7:0]", ["u_apb0.PADDR", "PADDR"]),
                ("PRDATA[31:0]", ["u_apb0.PRDATA", "PRDATA"]),
                ("PREADY", ["u_apb0.PREADY", "PREADY"]),
                ("PSLVERR", ["u_apb0.PSLVERR", "PSLVERR"]),
                ("wr_req_tgl", ["u_apb0.wr_req_tgl_pclk"]),
                ("rd_req_tgl", ["u_apb0.rd_req_tgl_pclk"]),
            ],
            180,
        ),
        (
            "tb_top.vcd",
            "tb_top_waveform.png",
            "DE2-115 Top-Level Integration (tb_top.vcd) — ALTPLL Lock, Pattern Gen -> Async FIFO -> Data Checker & LEDs/HEX",
            [
                ("CLOCK_50", ["CLOCK_50"]),
                ("pll_locked", ["pll_locked"]),
                ("wr_clk (100MHz)", ["wr_clk"]),
                ("pg_wr_en", ["pg_wr_en"]),
                ("pg_din[7:0]", ["pg_din"]),
                ("af_full", ["af_full"]),
                ("rd_clk (37.04MHz)", ["rd_clk"]),
                ("dc_rd_en", ["dc_rd_en"]),
                ("af_dout[7:0]", ["af_dout"]),
                ("af_empty", ["af_empty"]),
                ("LEDR[17:0]", ["LEDR"]),
                ("LEDG[8:0]", ["LEDG"]),
                ("HEX6[6:0]", ["HEX6"]),
                ("HEX0[6:0]", ["HEX0"]),
            ],
            220,
        ),
    ]

    for vcd_name, png_name, title, wanted, max_ts in specs:
        vcd_path = WAVES_DIR / vcd_name
        if vcd_path.is_file():
            max_t, sigs = parse_vcd_window(vcd_path, wanted, max_timestamps=max_ts)
            render_vcd_png(title, max_t, sigs, WAVES_DIR / png_name)


if __name__ == "__main__":
    main()
