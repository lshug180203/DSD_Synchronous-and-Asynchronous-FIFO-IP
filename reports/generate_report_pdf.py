#!/usr/bin/env python3
"""
Generate the Complete Engineering Technical Report PDF for:
DSD Midterm Project — Topic 7: Synchronous and Asynchronous FIFO IP (Terasic DE2-115)

Synthesizes D1 (Design Specification), D3 (Verification Package), D4 (DE2-115 Quartus
Implementation), and D5 (Technical Report) into a publication-grade A4 PDF document with:
  - Dedicated Cover Page & Executive KPI Dashboard
  - Table of Contents & List of Figures / Tables
  - Crisp Vector SVG Architecture, APB4 Timing, and 4-Phase Toggle-Handshake Diagrams
  - 4 High-Resolution Simulation Waveform Captures (tb_sync_fifo, tb_async_fifo,
    tb_apb_fifo_slave, tb_top)
  - 2 High-DPI Matplotlib Engineering Charts (5-Tier E2E Breakdown & Multi-Corner STA)
  - Full Coverage, Pinout, Resource Utilization, STA, and Issue Resolution Tables
"""

import base64
import io
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from PIL import Image, ImageOps


SCRIPT_DIR = Path(__file__).resolve().parent
ROOT_DIR = SCRIPT_DIR.parent
WAVE_DIR = ROOT_DIR / "testbench" / "waves"
DEMO_DIR = ROOT_DIR.parent / "demo"
OUT_PDF = SCRIPT_DIR / "Topic7_Synchronous_and_Asynchronous_FIFO_IP_Report.pdf"


def b64_png_file(path: Path) -> str:
    data = path.read_bytes()
    return "data:image/png;base64," + base64.b64encode(data).decode("ascii")


def b64_demo_photo(path: Path, max_w: int = 1100) -> str:
    with Image.open(path) as im:
        im = ImageOps.exif_transpose(im)
        # Rotate sideways capture (Scenario 7 photo 1: 1920x2560) upright landscape
        if im.height > im.width * 1.15:
            im = im.transpose(Image.Transpose.ROTATE_90)
        if im.mode != "RGB":
            im = im.convert("RGB")
        if im.width > max_w:
            new_h = int(im.height * (max_w / im.width))
            im = im.resize((max_w, new_h), Image.Resampling.LANCZOS)
        buf = io.BytesIO()
        im.save(buf, format="JPEG", quality=82, optimize=True)
        return "data:image/jpeg;base64," + base64.b64encode(buf.getvalue()).decode("ascii")


def load_demo_scenarios_b64() -> dict:
    photos = {}
    for idx in range(1, 8):
        folder = DEMO_DIR / f"kịch bản {idx}"
        files = sorted(folder.glob("*.jpg"))
        if not files:
            raise FileNotFoundError(f"Missing JPG photos in {folder}")
        photos[idx] = [b64_demo_photo(f) for f in files]
    return photos


def b64_bytes(buf: io.BytesIO) -> str:
    return "data:image/png;base64," + base64.b64encode(buf.getvalue()).decode("ascii")


def make_e2e_chart_b64() -> str:
    fig, ax = plt.subplots(figsize=(7.2, 3.1), dpi=240)
    tiers = ["Tier 1\nFeature", "Tier 2\nBoundary", "Tier 3\nPairwise", "Tier 4\nWorkload", "Tier 5\nAdversarial"]
    tests = [75, 75, 18, 8, 14]
    checks = [212, 167, 52, 58, 172]

    x = np.arange(len(tiers))
    w = 0.36
    b1 = ax.bar(x - w / 2, tests, w, label="Tests Passed (190 / 190)", color="#0284C7", edgecolor="#0F172A", linewidth=0.7)
    b2 = ax.bar(x + w / 2, checks, w, label="Explicit E2E_CHECK Assertions (661 total)", color="#059669", edgecolor="#0F172A", linewidth=0.7)

    for bar in b1:
        h = bar.get_height()
        ax.annotate(f"{h}", xy=(bar.get_x() + bar.get_width() / 2, h),
                    xytext=(0, 3), textcoords="offset points", ha="center", va="bottom",
                    fontsize=8.5, fontweight="bold", color="#0284C7")
    for bar in b2:
        h = bar.get_height()
        ax.annotate(f"{h}", xy=(bar.get_x() + bar.get_width() / 2, h),
                    xytext=(0, 3), textcoords="offset points", ha="center", va="bottom",
                    fontsize=8.5, fontweight="bold", color="#059669")

    ax.set_xticks(x)
    ax.set_xticklabels(tiers, fontsize=9, fontweight="bold", color="#0F172A")
    ax.set_ylabel("Count", fontsize=9.5, fontweight="bold", color="#0F172A")
    ax.set_title("5-Tier Opaque-Box E2E Suite Breakdown (190 / 190 PASS, 0 Warnings, 0 DUT Probes)", fontsize=10.5, fontweight="bold", color="#0F172A", pad=10)
    ax.set_ylim(0, 250)
    ax.grid(axis="y", linestyle="--", alpha=0.35)
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.legend(frameon=True, facecolor="#F8FAFC", fontsize=8.5, loc="upper right")
    fig.tight_layout()

    buf = io.BytesIO()
    fig.savefig(buf, format="png", transparent=False, facecolor="white")
    plt.close(fig)
    buf.seek(0)
    return b64_bytes(buf)


def make_sta_chart_b64() -> str:
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(7.6, 3.0), dpi=240)

    clocks = ["CLOCK_50\n(50.0 MHz)", "wr_clk\n(100.0 MHz)", "rd_clk\n(37.04 MHz)"]
    target = [50.0, 100.0, 37.037]
    fmax_85c = [311.14, 222.87, 206.78]
    fmax_0c = [342.11, 248.51, 228.26]

    x = np.arange(len(clocks))
    w = 0.25
    ax1.bar(x - w, target, w, label="Target (MHz)", color="#64748B")
    b85 = ax1.bar(x, fmax_85c, w, label="Slow 85C Fmax", color="#0284C7")
    ax1.bar(x + w, fmax_0c, w, label="Slow 0C Fmax", color="#059669")

    for bar in b85:
        h = bar.get_height()
        ax1.annotate(f"{h:.0f}", xy=(bar.get_x() + bar.get_width() / 2, h),
                     xytext=(0, 2), textcoords="offset points", ha="center", va="bottom",
                     fontsize=7.5, fontweight="bold", color="#0284C7")

    ax1.set_xticks(x)
    ax1.set_xticklabels(clocks, fontsize=8.5, fontweight="bold", color="#0F172A")
    ax1.set_ylabel("Frequency (MHz)", fontsize=9, fontweight="bold", color="#0F172A")
    ax1.set_title("Achieved Fmax vs. Target (>2x Margin)", fontsize=9.8, fontweight="bold", color="#0F172A")
    ax1.set_ylim(0, 395)
    ax1.grid(axis="y", linestyle="--", alpha=0.35)
    ax1.spines["top"].set_visible(False)
    ax1.spines["right"].set_visible(False)
    ax1.legend(fontsize=7.5, loc="upper right")

    setup_slack = [11.301, 5.202, 8.342]
    hold_actual = [0.183, 0.164, 0.175]
    hold_x10 = [v * 10 for v in hold_actual]

    w2 = 0.34
    bs = ax2.bar(x - w2 / 2, setup_slack, w2, label="Setup Slack (ns, Slow 85C)", color="#0D9488")
    bh = ax2.bar(x + w2 / 2, hold_x10, w2, label="Hold Slack x10 (ns, Fast 0C)", color="#7C3AED")

    for bar, val in zip(bs, setup_slack):
        ax2.annotate(f"+{val:.2f}ns", xy=(bar.get_x() + bar.get_width() / 2, bar.get_height()),
                     xytext=(0, 2), textcoords="offset points", ha="center", va="bottom",
                     fontsize=7.5, fontweight="bold", color="#0D9488")
    for bar, val in zip(bh, hold_actual):
        ax2.annotate(f"+{val:.3f}ns", xy=(bar.get_x() + bar.get_width() / 2, bar.get_height()),
                     xytext=(0, 2), textcoords="offset points", ha="center", va="bottom",
                     fontsize=7.5, fontweight="bold", color="#7C3AED")

    ax2.set_xticks(x)
    ax2.set_xticklabels(clocks, fontsize=8.5, fontweight="bold", color="#0F172A")
    ax2.set_ylabel("Slack (ns)", fontsize=9, fontweight="bold", color="#0F172A")
    ax2.set_title("Multi-Corner Positive Slacks (TNS = 0.000 ns)", fontsize=9.8, fontweight="bold", color="#0F172A")
    ax2.set_ylim(0, 13.8)
    ax2.grid(axis="y", linestyle="--", alpha=0.35)
    ax2.spines["top"].set_visible(False)
    ax2.spines["right"].set_visible(False)
    ax2.legend(fontsize=7.5, loc="upper right")

    fig.tight_layout()
    buf = io.BytesIO()
    fig.savefig(buf, format="png", transparent=False, facecolor="white")
    plt.close(fig)
    buf.seek(0)
    return b64_bytes(buf)


def svg_system_architecture() -> str:
    return """
<svg viewBox="0 0 880 430" xmlns="http://www.w3.org/2000/svg" style="width:100%;height:auto;font-family:'Segoe UI',sans-serif;">
  <defs>
    <marker id="arr-b" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
      <path d="M 0 1 L 10 5 L 0 9 z" fill="#0284C7"/>
    </marker>
    <marker id="arr-t" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
      <path d="M 0 1 L 10 5 L 0 9 z" fill="#0D9488"/>
    </marker>
    <marker id="arr-p" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
      <path d="M 0 1 L 10 5 L 0 9 z" fill="#7C3AED"/>
    </marker>
    <marker id="arr-r" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
      <path d="M 0 1 L 10 5 L 0 9 z" fill="#DC2626"/>
    </marker>
  </defs>

  <!-- Background Domain Zones -->
  <rect x="12" y="95" width="285" height="175" rx="8" fill="#F0FDFA" stroke="#0D9488" stroke-width="1.2" stroke-dasharray="5,3"/>
  <text x="22" y="113" font-size="10" font-weight="700" fill="#0F766E">wr_clk Domain (100.000 MHz, 10.0 ns)</text>

  <rect x="583" y="95" width="285" height="175" rx="8" fill="#EFF6FF" stroke="#0284C7" stroke-width="1.2" stroke-dasharray="5,3"/>
  <text x="593" y="113" font-size="10" font-weight="700" fill="#0369A1">rd_clk Domain (37.037 MHz, 27.0 ns)</text>

  <rect x="12" y="285" width="525" height="133" rx="8" fill="#F5F3FF" stroke="#7C3AED" stroke-width="1.2" stroke-dasharray="5,3"/>
  <text x="22" y="303" font-size="10" font-weight="700" fill="#6D28D9">PCLK Domain (AMBA APB4 SoC Interface)</text>

  <rect x="553" y="285" width="315" height="133" rx="8" fill="#FFFBEB" stroke="#D97706" stroke-width="1.2" stroke-dasharray="5,3"/>
  <text x="563" y="303" font-size="10" font-weight="700" fill="#B45309">CLOCK_50 Display Domain (50.000 MHz)</text>

  <!-- Top Clock Generation -->
  <rect x="295" y="8" width="290" height="36" rx="6" fill="#0F172A"/>
  <text x="440" y="24" text-anchor="middle" font-size="11" font-weight="700" fill="#FFFFFF">DE2-115 CLOCK_50 (PIN_Y2, 50.0 MHz) + KEY[0]</text>
  <text x="440" y="38" text-anchor="middle" font-size="9" fill="#94A3B8">Feeds 3x Independent 2-FF Domain Reset Synchronizers</text>

  <line x1="440" y1="44" x2="440" y2="60" stroke="#0284C7" stroke-width="1.8" marker-end="url(#arr-b)"/>

  <rect x="330" y="62" width="220" height="44" rx="6" fill="#E0F2FE" stroke="#0284C7" stroke-width="1.6"/>
  <text x="440" y="80" text-anchor="middle" font-size="11" font-weight="700" fill="#0F172A">altpll_fifo (PLL_1, qmegawiz)</text>
  <text x="440" y="96" text-anchor="middle" font-size="9.5" fill="#0369A1">c0=100 MHz (2/1) | c1=37.037 MHz (20/27) | locked</text>

  <!-- PLL Arrows -->
  <path d="M 330 84 L 155 84 L 155 126" fill="none" stroke="#0D9488" stroke-width="1.6" marker-end="url(#arr-t)"/>
  <text x="235" y="79" text-anchor="middle" font-size="9" font-weight="700" fill="#0F766E">wr_clk + wr_rst_n</text>

  <path d="M 550 84 L 725 84 L 725 126" fill="none" stroke="#0284C7" stroke-width="1.6" marker-end="url(#arr-b)"/>
  <text x="645" y="79" text-anchor="middle" font-size="9" font-weight="700" fill="#0369A1">rd_clk + rd_rst_n</text>

  <!-- pattern_generator -->
  <rect x="28" y="130" width="248" height="122" rx="6" fill="#FFFFFF" stroke="#0D9488" stroke-width="1.8"/>
  <text x="152" y="150" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0F172A">pattern_generator.sv</text>
  <text x="152" y="166" text-anchor="middle" font-size="9.2" fill="#475569">PG_IDLE / PG_RUN FSM (wr_clk)</text>
  <text x="40" y="185" font-size="9" fill="#0F172A">• Mode 0: Binary Counter (+1)</text>
  <text x="40" y="200" font-size="9" fill="#0F172A">• Mode 1: 8'hA5 Fibonacci LFSR-8</text>
  <text x="40" y="215" font-size="9" fill="#0F172A">• Backpressure: wr_en = enable &amp;&amp; !full</text>
  <text x="40" y="230" font-size="9" fill="#0F172A">• SW[3] ÷32 write-throttle support</text>

  <!-- async_fifo -->
  <rect x="318" y="122" width="244" height="140" rx="6" fill="#FFFFFF" stroke="#0F172A" stroke-width="2"/>
  <rect x="318" y="122" width="244" height="24" rx="4" fill="#0F172A"/>
  <text x="440" y="138" text-anchor="middle" font-size="11" font-weight="700" fill="#FFFFFF">async_fifo.sv (1x M9K Block)</text>
  <text x="440" y="162" text-anchor="middle" font-size="9.2" font-weight="700" fill="#0369A1">Cummings Style #1 (16 x 8-bit)</text>
  <rect x="330" y="172" width="220" height="22" rx="4" fill="#FEF3C7" stroke="#D97706" stroke-width="1"/>
  <text x="440" y="187" text-anchor="middle" font-size="8.8" font-weight="700" fill="#92400E">wr_gray → 2-FF sync → rd_clk</text>
  <rect x="330" y="199" width="220" height="22" rx="4" fill="#FEF3C7" stroke="#D97706" stroke-width="1"/>
  <text x="440" y="214" text-anchor="middle" font-size="8.8" font-weight="700" fill="#92400E">rd_gray → 2-FF sync → wr_clk</text>
  <text x="440" y="238" text-anchor="middle" font-size="8.6" fill="#0F172A">Isolated: wr_occupancy | rd_occupancy</text>
  <text x="440" y="252" text-anchor="middle" font-size="8.5" fill="#475569">Registered full, af, empty, ae flags</text>

  <!-- data_checker -->
  <rect x="604" y="130" width="248" height="122" rx="6" fill="#FFFFFF" stroke="#0284C7" stroke-width="1.8"/>
  <text x="728" y="150" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0F172A">data_checker.sv</text>
  <text x="728" y="166" text-anchor="middle" font-size="9.2" fill="#475569">Stall-Safe Verifier (rd_clk)</text>
  <text x="616" y="185" font-size="9" fill="#0F172A">• Auto-drain: rd_en = enable &amp;&amp; !empty</text>
  <text x="616" y="200" font-size="9" fill="#0F172A">• rd_valid_d1 retires 1-cyc dout</text>
  <text x="616" y="215" font-size="9" fill="#0F172A">• 32-bit error_count + sticky test_fail</text>
  <text x="616" y="230" font-size="9" fill="#0F172A">• test_pass (rd_count ≥ 256, 0 err)</text>

  <!-- Data Arrows -->
  <line x1="276" y1="168" x2="315" y2="168" stroke="#0D9488" stroke-width="1.8" marker-end="url(#arr-t)"/>
  <text x="296" y="162" text-anchor="middle" font-size="8" font-weight="700" fill="#0F766E">din</text>
  <line x1="315" y1="205" x2="278" y2="205" stroke="#DC2626" stroke-width="1.4" marker-end="url(#arr-r)"/>
  <text x="296" y="199" text-anchor="middle" font-size="8" font-weight="700" fill="#DC2626">full</text>

  <line x1="562" y1="168" x2="601" y2="168" stroke="#0284C7" stroke-width="1.8" marker-end="url(#arr-b)"/>
  <text x="582" y="162" text-anchor="middle" font-size="8" font-weight="700" fill="#0369A1">dout</text>
  <line x1="601" y1="205" x2="564" y2="205" stroke="#DC2626" stroke-width="1.4" marker-end="url(#arr-r)"/>
  <text x="582" y="199" text-anchor="middle" font-size="8" font-weight="700" fill="#DC2626">rd_en</text>

  <!-- sync_fifo -->
  <rect x="28" y="316" width="190" height="90" rx="6" fill="#FFFFFF" stroke="#7C3AED" stroke-width="1.6"/>
  <text x="123" y="336" text-anchor="middle" font-size="11" font-weight="700" fill="#0F172A">sync_fifo.sv</text>
  <text x="123" y="352" text-anchor="middle" font-size="8.8" fill="#6D28D9">Single-Clock (PCLK, rst_n)</text>
  <text x="38" y="370" font-size="8.6" fill="#0F172A">• Modulo-DEPTH wrap (≥2)</text>
  <text x="38" y="384" font-size="8.6" fill="#0F172A">• Sim R/W policy + 4 flags</text>
  <text x="38" y="398" font-size="8.6" fill="#0F172A">• 1-cyc dout + occupancy</text>

  <!-- apb_fifo_slave -->
  <rect x="260" y="314" width="262" height="94" rx="6" fill="#FFFFFF" stroke="#7C3AED" stroke-width="1.8"/>
  <text x="391" y="333" text-anchor="middle" font-size="11" font-weight="700" fill="#0F172A">apb_fifo_slave.sv</text>
  <text x="391" y="348" text-anchor="middle" font-size="8.8" fill="#6D28D9">Zero-Wait-State APB4 (0x00–0x20)</text>
  <text x="272" y="366" font-size="8.6" fill="#0F172A">• PREADY=1, ACCESS-only PSLVERR</text>
  <text x="272" y="380" font-size="8.6" fill="#0F172A">• Dual 4-Phase Toggle CDC Bridges</text>
  <text x="272" y="394" font-size="8.6" fill="#0F172A">• Cycle-1 0xA Guard (req=1 vs ack=0)</text>

  <line x1="218" y1="360" x2="257" y2="360" stroke="#7C3AED" stroke-width="1.6" marker-end="url(#arr-p)"/>
  <text x="238" y="353" text-anchor="middle" font-size="7.8" font-weight="700" fill="#6D28D9">flags</text>

  <!-- CDC lines from async/checker down to APB and Display -->
  <path d="M 390 262 L 390 311" fill="none" stroke="#DC2626" stroke-width="1.5" stroke-dasharray="4,2" marker-end="url(#arr-r)"/>
  <text x="330" y="281" font-size="8" font-weight="700" fill="#DC2626">Toggle-Handshake CDC</text>

  <!-- Display Module -->
  <rect x="570" y="314" width="282" height="94" rx="6" fill="#FFFFFF" stroke="#D97706" stroke-width="1.8"/>
  <text x="711" y="333" text-anchor="middle" font-size="11" font-weight="700" fill="#0F172A">top_module.sv Board I/O &amp; CDC</text>
  <text x="711" y="348" text-anchor="middle" font-size="8.8" fill="#B45309">106/106 CSV Pins (HEX3 Bank 4/5 Split)</text>
  <text x="582" y="366" font-size="8.6" fill="#0F172A">• Dual 4-Phase Toggle → LEDR[17:0], HEX0–5</text>
  <text x="582" y="380" font-size="8.6" fill="#0F172A">• Gray 2-FF u_rd_cnt_sync → HEX7:HEX6</text>
  <text x="582" y="394" font-size="8.6" fill="#0F172A">• LEDG[4:0] lock/pass/hb | KEY[3] freeze</text>

  <path d="M 728 252 L 728 311" fill="none" stroke="#0284C7" stroke-width="1.5" stroke-dasharray="4,2" marker-end="url(#arr-b)"/>
  <text x="795" y="281" text-anchor="middle" font-size="8" font-weight="700" fill="#0369A1">Gray + Toggle CDC</text>
</svg>
"""


def svg_apb_timing() -> str:
    return """
<svg viewBox="0 0 860 225" xmlns="http://www.w3.org/2000/svg" style="width:100%;height:auto;font-family:'Consolas',monospace;">
  <rect x="0" y="0" width="860" height="225" rx="6" fill="#0F172A"/>

  <!-- Gridlines -->
  <g stroke="#1E293B" stroke-width="1">
    <line x1="120" y1="18" x2="120" y2="205"/>
    <line x1="250" y1="18" x2="250" y2="205"/>
    <line x1="380" y1="18" x2="380" y2="205"/>
    <line x1="510" y1="18" x2="510" y2="205"/>
    <line x1="640" y1="18" x2="640" y2="205"/>
    <line x1="770" y1="18" x2="770" y2="205"/>
  </g>

  <!-- Phase Labels -->
  <text x="185" y="15" text-anchor="middle" font-size="10" font-weight="700" fill="#94A3B8">IDLE</text>
  <text x="315" y="15" text-anchor="middle" font-size="10" font-weight="700" fill="#38BDF8">SETUP</text>
  <text x="445" y="15" text-anchor="middle" font-size="10" font-weight="700" fill="#34D399">ACCESS (Read)</text>
  <text x="575" y="15" text-anchor="middle" font-size="10" font-weight="700" fill="#38BDF8">SETUP</text>
  <text x="705" y="15" text-anchor="middle" font-size="10" font-weight="700" fill="#F87171">ACCESS (Err)</text>
  <text x="815" y="15" text-anchor="middle" font-size="10" font-weight="700" fill="#94A3B8">IDLE</text>

  <!-- Labels -->
  <g font-size="11" font-weight="700" fill="#E2E8F0">
    <text x="14" y="42">PCLK</text>
    <text x="14" y="68">PSEL</text>
    <text x="14" y="94">PENABLE</text>
    <text x="14" y="120">PWRITE</text>
    <text x="14" y="146">PADDR</text>
    <text x="14" y="172">PRDATA</text>
    <text x="14" y="198">PSLVERR</text>
  </g>

  <!-- PCLK -->
  <polyline fill="none" stroke="#38BDF8" stroke-width="1.8"
    points="120,44 120,28 185,28 185,44 250,44 250,28 315,28 315,44 380,44 380,28 445,28 445,44 510,44 510,28 575,28 575,44 640,44 640,28 705,28 705,44 770,44 770,28 835,28 835,44"/>

  <!-- PSEL -->
  <polyline fill="none" stroke="#22D3EE" stroke-width="2"
    points="120,70 250,70 250,54 770,54 770,70 845,70"/>

  <!-- PENABLE -->
  <polyline fill="none" stroke="#A78BFA" stroke-width="2"
    points="120,96 380,96 380,80 510,80 510,96 640,96 640,80 770,80 770,96 845,96"/>

  <!-- PWRITE -->
  <polyline fill="none" stroke="#FBBF24" stroke-width="2"
    points="120,122 510,122 510,106 770,106 770,122 845,122"/>

  <!-- PADDR Bus -->
  <polygon points="120,141 128,133 242,133 250,141 242,149 128,149" fill="#1E293B" stroke="#64748B" stroke-width="1.2"/>
  <text x="185" y="145" text-anchor="middle" font-size="9.5" fill="#94A3B8">0x00</text>
  <polygon points="250,141 258,133 502,133 510,141 502,149 258,149" fill="#0C4A6E" stroke="#38BDF8" stroke-width="1.4"/>
  <text x="380" y="145" text-anchor="middle" font-size="10" font-weight="700" fill="#E0F2FE">0x1C (FIFO_INFO)</text>
  <polygon points="510,141 518,133 762,133 770,141 762,149 518,149" fill="#7F1D1D" stroke="#F87171" stroke-width="1.4"/>
  <text x="640" y="145" text-anchor="middle" font-size="10" font-weight="700" fill="#FEE2E2">0x24 (Unmapped Write)</text>
  <polygon points="770,141 778,133 840,133 845,141 840,149 778,149" fill="#1E293B" stroke="#64748B" stroke-width="1.2"/>

  <!-- PRDATA Bus -->
  <polygon points="120,167 128,159 372,159 380,167 372,175 128,175" fill="#1E293B" stroke="#64748B" stroke-width="1.2"/>
  <text x="250" y="171" text-anchor="middle" font-size="9.5" fill="#94A3B8">0x0000_0000</text>
  <polygon points="380,167 388,159 502,159 510,167 502,175 388,175" fill="#065F46" stroke="#34D399" stroke-width="1.5"/>
  <text x="445" y="171" text-anchor="middle" font-size="10" font-weight="700" fill="#D1FAE5">0x0701_1008</text>
  <polygon points="510,167 518,159 838,159 845,167 838,175 518,175" fill="#1E293B" stroke="#64748B" stroke-width="1.2"/>
  <text x="678" y="171" text-anchor="middle" font-size="9.5" fill="#94A3B8">0x0000_0000 (Error clears PRDATA)</text>

  <!-- PSLVERR -->
  <polyline fill="none" stroke="#F87171" stroke-width="2.2"
    points="120,200 640,200 640,184 770,184 770,200 845,200"/>
  <text x="705" y="214" text-anchor="middle" font-size="8.8" font-weight="700" fill="#FCA5A5">Asserts ONLY in ACCESS (0 in IDLE/SETUP)</text>
  <text x="445" y="214" text-anchor="middle" font-size="8.8" font-weight="700" fill="#6EE7B7">PREADY = 1'b1 (Zero Wait States)</text>
</svg>
"""


def svg_toggle_handshake() -> str:
    return """
<svg viewBox="0 0 860 190" xmlns="http://www.w3.org/2000/svg" style="width:100%;height:auto;font-family:'Segoe UI',sans-serif;">
  <defs>
    <marker id="h-arr-t" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto">
      <path d="M 0 1 L 10 5 L 0 9 z" fill="#0D9488"/>
    </marker>
    <marker id="h-arr-p" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto">
      <path d="M 0 1 L 10 5 L 0 9 z" fill="#7C3AED"/>
    </marker>
    <marker id="h-arr-g" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto">
      <path d="M 0 1 L 10 5 L 0 9 z" fill="#059669"/>
    </marker>
  </defs>

  <rect x="10" y="10" width="265" height="170" rx="8" fill="#F0FDFA" stroke="#0D9488" stroke-width="1.8"/>
  <text x="142" y="30" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0F766E">Source Domain (wr_clk / rd_clk)</text>
  <text x="22" y="52" font-size="9.5" font-weight="700" fill="#0F172A">Reset State (Co-Reset Rule):</text>
  <text x="22" y="68" font-size="9" font-family="Consolas,monospace" fill="#334155">ack_tgl_src  &lt;= 1'b0;</text>
  <text x="22" y="83" font-size="9" font-family="Consolas,monospace" fill="#334155">rd_snap_hold &lt;= {empty=1, ae=1, 0};</text>
  <line x1="22" y1="95" x2="262" y2="95" stroke="#99F6E4" stroke-width="1"/>
  <text x="22" y="112" font-size="9.5" font-weight="700" fill="#0F172A">When (req_synced_src != ack_tgl_src):</text>
  <text x="22" y="130" font-size="9" fill="#0F172A">1. Atomically register flags + count</text>
  <text x="22" y="145" font-size="9" fill="#0F172A">   + error_count into *_snap_hold</text>
  <text x="22" y="163" font-size="9" font-family="Consolas,monospace" fill="#0F766E">2. ack_tgl_src &lt;= req_synced_src;</text>

  <!-- Center Crossings -->
  <rect x="305" y="25" width="130" height="36" rx="5" fill="#EDE9FE" stroke="#7C3AED" stroke-width="1.4"/>
  <text x="370" y="40" text-anchor="middle" font-size="9.5" font-weight="700" fill="#5B21B6">2-FF ack_sync</text>
  <text x="370" y="54" text-anchor="middle" font-size="8.5" fill="#6D28D9">wr/rd_clk → PCLK</text>
  <line x1="275" y1="43" x2="302" y2="43" stroke="#0D9488" stroke-width="1.8" marker-end="url(#h-arr-t)"/>
  <line x1="435" y1="43" x2="462" y2="43" stroke="#7C3AED" stroke-width="1.8" marker-end="url(#h-arr-p)"/>

  <rect x="305" y="77" width="130" height="36" rx="5" fill="#FEF3C7" stroke="#D97706" stroke-width="1.4"/>
  <text x="370" y="92" text-anchor="middle" font-size="9.5" font-weight="700" fill="#92400E">Stable Hold Bus</text>
  <text x="370" y="106" text-anchor="middle" font-size="8.5" font-family="Consolas,monospace" fill="#B45309">*_snap_hold (Quiescent)</text>
  <line x1="275" y1="95" x2="302" y2="95" stroke="#0D9488" stroke-width="1.8" marker-end="url(#h-arr-t)"/>
  <line x1="435" y1="95" x2="462" y2="95" stroke="#7C3AED" stroke-width="1.8" marker-end="url(#h-arr-p)"/>

  <rect x="305" y="129" width="130" height="36" rx="5" fill="#E0F2FE" stroke="#0284C7" stroke-width="1.4"/>
  <text x="370" y="144" text-anchor="middle" font-size="9.5" font-weight="700" fill="#0369A1">2-FF req_sync</text>
  <text x="370" y="158" text-anchor="middle" font-size="8.5" fill="#0284C7">PCLK → wr/rd_clk</text>
  <line x1="465" y1="147" x2="438" y2="147" stroke="#7C3AED" stroke-width="1.8" marker-end="url(#h-arr-p)"/>
  <line x1="305" y1="147" x2="278" y2="147" stroke="#0D9488" stroke-width="1.8" marker-end="url(#h-arr-t)"/>

  <!-- PCLK Domain -->
  <rect x="465" y="10" width="260" height="170" rx="8" fill="#F5F3FF" stroke="#7C3AED" stroke-width="1.8"/>
  <text x="595" y="30" text-anchor="middle" font-size="11.5" font-weight="700" fill="#5B21B6">PCLK Domain (apb_fifo_slave)</text>
  <text x="477" y="52" font-size="9.5" font-weight="700" fill="#B91C1C">Reset: req_tgl_pclk &lt;= 1'b1 (Guard!)</text>
  <text x="477" y="68" font-size="9" font-family="Consolas,monospace" fill="#334155">rd_shadow &lt;= {empty=1, ae=1, 0};</text>
  <line x1="477" y1="80" x2="713" y2="80" stroke="#DDD6FE" stroke-width="1"/>
  <text x="477" y="98" font-size="9.5" font-weight="700" fill="#0F172A">Waits until (req_tgl_pclk == ack_synced):</text>
  <text x="477" y="116" font-size="9" fill="#0F172A">3. Safely latch quiescent *_snap_hold</text>
  <text x="477" y="131" font-size="9" fill="#0F172A">   into PCLK-local *_shadow registers</text>
  <text x="477" y="149" font-size="9" font-family="Consolas,monospace" fill="#5B21B6">4. req_tgl_pclk &lt;= ~req_tgl_pclk;</text>
  <text x="477" y="167" font-size="8.5" fill="#059669">Prevents Cycle-1 0xA clobber when rd_clk=0</text>

  <!-- APB Mux -->
  <line x1="725" y1="95" x2="752" y2="95" stroke="#059669" stroke-width="2" marker-end="url(#h-arr-g)"/>
  <rect x="755" y="32" width="95" height="126" rx="8" fill="#ECFDF5" stroke="#059669" stroke-width="1.8"/>
  <text x="802" y="58" text-anchor="middle" font-size="10.5" font-weight="700" fill="#065F46">APB4 Mux</text>
  <text x="802" y="80" text-anchor="middle" font-size="9" font-weight="700" fill="#059669">PREADY = 1</text>
  <text x="802" y="102" text-anchor="middle" font-size="8.5" fill="#0F172A">Zero Wait</text>
  <text x="802" y="116" text-anchor="middle" font-size="8.5" fill="#0F172A">Coherent</text>
  <text x="802" y="130" text-anchor="middle" font-size="8.5" fill="#0F172A">0x08..0x20</text>
</svg>
"""


def build_html() -> str:
    w_sync = b64_png_file(WAVE_DIR / "tb_sync_fifo_waveform.png")
    w_async = b64_png_file(WAVE_DIR / "tb_async_fifo_waveform.png")
    w_apb = b64_png_file(WAVE_DIR / "tb_apb_fifo_slave_waveform.png")
    w_top = b64_png_file(WAVE_DIR / "tb_top_waveform.png")
    c_e2e = make_e2e_chart_b64()
    c_sta = make_sta_chart_b64()
    demo_photos = load_demo_scenarios_b64()

    arch_svg = svg_system_architecture()
    apb_svg = svg_apb_timing()
    tgl_svg = svg_toggle_handshake()

    html = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<title>Topic 7: Synchronous and Asynchronous FIFO IP — Complete Technical Report</title>
<style>
  @page {
    size: A4 portrait;
    margin: 19mm 14mm 18mm 14mm;
    @top-left {
      content: "DSD Midterm Project — Topic 7: Synchronous & Asynchronous FIFO IP";
      font-family: "Segoe UI", sans-serif;
      font-size: 7.8pt;
      color: #64748B;
      border-bottom: 0.5pt solid #CBD5E1;
      padding-bottom: 3pt;
      white-space: nowrap;
    }
    @top-right {
      content: "Terasic DE2-115 (EP4CE115F29C7)";
      font-family: "Segoe UI", sans-serif;
      font-size: 7.8pt;
      color: #0284C7;
      font-weight: 600;
      border-bottom: 0.5pt solid #CBD5E1;
      padding-bottom: 3pt;
      white-space: nowrap;
    }
    @bottom-left {
      content: "Deliverable D5: Complete Engineering Report (Simulation, Fit & STA Verified)";
      font-family: "Segoe UI", sans-serif;
      font-size: 7.8pt;
      color: #64748B;
      border-top: 0.5pt solid #CBD5E1;
      padding-top: 3pt;
      white-space: nowrap;
    }
    @bottom-right {
      content: "Page " counter(page) " of " counter(pages);
      font-family: "Segoe UI", sans-serif;
      font-size: 7.8pt;
      font-weight: 700;
      color: #0F172A;
      border-top: 0.5pt solid #CBD5E1;
      padding-top: 3pt;
      white-space: nowrap;
    }
  }
  @page :first {
    margin: 0mm;
    @top-left { content: none; }
    @top-right { content: none; }
    @bottom-left { content: none; }
    @bottom-right { content: none; }
  }

  * {
    box-sizing: border-box;
  }
  body {
    font-family: "Segoe UI", -apple-system, BlinkMacSystemFont, Arial, sans-serif;
    font-size: 9.4pt;
    line-height: 1.44;
    color: #0F172A;
    margin: 0;
    padding: 0;
    background: #FFFFFF;
  }

  /* Cover Page */
  .cover-page {
    width: 100%;
    min-height: 296mm;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    page-break-after: always;
    background: #FFFFFF;
  }
  .cover-hero {
    background: #0F172A;
    color: #FFFFFF;
    padding: 26mm 18mm 20mm 18mm;
    border-bottom: 5px solid #0284C7;
  }
  .cover-badge {
    display: inline-block;
    background: #1E293B;
    border: 1px solid #38BDF8;
    color: #38BDF8;
    font-size: 8.5pt;
    font-weight: 700;
    letter-spacing: 0.9px;
    padding: 4pt 10pt;
    border-radius: 4pt;
    margin-bottom: 12pt;
    text-transform: uppercase;
  }
  .cover-title {
    font-size: 25pt;
    font-weight: 800;
    line-height: 1.18;
    margin: 0 0 10pt 0;
    color: #FFFFFF;
  }
  .cover-subtitle {
    font-size: 12pt;
    line-height: 1.45;
    color: #CBD5E1;
    margin: 0;
    max-width: 170mm;
  }
  .cover-body {
    padding: 14mm 18mm 10mm 18mm;
    flex: 1;
  }
  .cover-kpi-grid {
    display: grid;
    grid-template-columns: repeat(4, 1fr);
    gap: 10pt;
    margin-bottom: 16pt;
  }
  .kpi-card {
    border: 1px solid #CBD5E1;
    border-top: 3.5px solid #0284C7;
    border-radius: 5pt;
    padding: 8pt 9pt;
    background: #F8FAFC;
    text-align: center;
  }
  .kpi-card.green { border-top-color: #059669; background: #ECFDF5; }
  .kpi-card.teal { border-top-color: #0D9488; background: #F0FDFA; }
  .kpi-card.purple { border-top-color: #7C3AED; background: #F5F3FF; }
  .kpi-val {
    font-size: 14pt;
    font-weight: 800;
    color: #0F172A;
    margin-bottom: 2pt;
  }
  .kpi-card.green .kpi-val { color: #059669; }
  .kpi-card.teal .kpi-val { color: #0D9488; }
  .kpi-card.purple .kpi-val { color: #7C3AED; }
  .kpi-lbl {
    font-size: 8.2pt;
    font-weight: 700;
    color: #1E293B;
  }
  .kpi-sub {
    font-size: 7.4pt;
    color: #475569;
    margin-top: 2pt;
  }
  .meta-box {
    border: 1px solid #CBD5E1;
    border-radius: 6pt;
    overflow: hidden;
    margin-bottom: 14pt;
  }
  .meta-box table {
    margin: 0;
    box-shadow: none;
  }
  .cover-footer {
    background: #F1F5F9;
    border-top: 1px solid #CBD5E1;
    padding: 10mm 18mm;
    font-size: 8.5pt;
    color: #475569;
  }

  /* Typography & Sections */
  h1.chapter {
    font-size: 15.5pt;
    font-weight: 800;
    color: #0F172A;
    border-bottom: 2.2px solid #0284C7;
    padding-bottom: 4pt;
    margin: 16pt 0 9pt 0;
    break-after: avoid;
    page-break-after: avoid;
  }
  .chapter-num {
    color: #0284C7;
    margin-right: 4pt;
  }
  h2 {
    font-size: 11.8pt;
    font-weight: 700;
    color: #1E293B;
    margin: 13pt 0 5pt 0;
    border-left: 3.5px solid #0D9488;
    padding-left: 7pt;
    break-after: avoid;
    page-break-after: avoid;
  }
  h3 {
    font-size: 10.2pt;
    font-weight: 700;
    color: #0F172A;
    margin: 9pt 0 4pt 0;
    break-after: avoid;
    page-break-after: avoid;
  }
  p {
    margin: 0 0 6pt 0;
    text-align: justify;
  }
  ul, ol {
    margin: 3pt 0 7pt 0;
    padding-left: 16pt;
  }
  li {
    margin-bottom: 2.5pt;
  }
  code {
    font-family: "Consolas", monospace;
    font-size: 8.4pt;
    background: #F1F5F9;
    color: #0F172A;
    padding: 0.5pt 3pt;
    border-radius: 2.5pt;
    border: 0.5px solid #E2E8F0;
  }

  /* Tables */
  table {
    width: 100%;
    border-collapse: collapse;
    margin: 6pt 0 10pt 0;
    font-size: 8.2pt;
    line-height: 1.32;
  }
  thead {
    display: table-header-group;
  }
  tr {
    break-inside: avoid;
    page-break-inside: avoid;
  }
  th {
    background: #0F172A;
    color: #FFFFFF;
    font-weight: 700;
    text-align: left;
    padding: 5pt 6pt;
    border: 0.6pt solid #334155;
  }
  td {
    padding: 4.2pt 6pt;
    border: 0.6pt solid #CBD5E1;
    vertical-align: top;
  }
  tbody tr:nth-child(even) {
    background: #F8FAFC;
  }
  .num { text-align: right; font-variant-numeric: tabular-nums; }
  .ctr { text-align: center; }

  /* Badges */
  .badge {
    display: inline-block;
    font-size: 7.4pt;
    font-weight: 700;
    padding: 1pt 5pt;
    border-radius: 3pt;
  }
  .b-pass { background: #D1FAE5; color: #065F46; border: 0.5pt solid #10B981; }
  .b-mand { background: #E0F2FE; color: #075985; border: 0.5pt solid #0284C7; }
  .b-guide { background: #F1F5F9; color: #334155; border: 0.5pt solid #94A3B8; }
  .b-agent { background: #EDE9FE; color: #5B21B6; border: 0.5pt solid #7C3AED; }
  .b-warn { background: #FEF3C7; color: #92400E; border: 0.5pt solid #F59E0B; }

  /* Callouts & Math */
  .callout {
    border: 1px solid #CBD5E1;
    border-left: 4px solid #0284C7;
    background: #F8FAFC;
    border-radius: 4pt;
    padding: 7pt 10pt;
    margin: 7pt 0 9pt 0;
    break-inside: avoid;
    page-break-inside: avoid;
  }
  .callout.amber {
    border-left-color: #D97706;
    background: #FFFBEB;
  }
  .callout.green {
    border-left-color: #059669;
    background: #ECFDF5;
  }
  .callout.purple {
    border-left-color: #7C3AED;
    background: #F5F3FF;
  }
  .callout-title {
    font-weight: 700;
    font-size: 9.2pt;
    color: #0F172A;
    margin-bottom: 3pt;
  }
  .eq-box {
    background: #F8FAFC;
    border: 1px solid #E2E8F0;
    border-radius: 4pt;
    padding: 6pt 10pt;
    margin: 6pt 0 8pt 0;
    text-align: center;
    font-family: "Cambria Math", "Segoe UI", serif;
    font-size: 10.2pt;
    color: #0F172A;
    break-inside: avoid;
  }

  /* Figures & Waveforms */
  .figure-box {
    border: 1px solid #CBD5E1;
    border-radius: 5pt;
    background: #FFFFFF;
    padding: 7pt;
    margin: 8pt 0 10pt 0;
    break-inside: avoid;
    page-break-inside: avoid;
  }
  .figure-box img {
    width: 100%;
    height: auto;
    display: block;
    border-radius: 3pt;
  }
  .figure-box.wave img {
    border: 1px solid #334155;
  }
  .figure-cap {
    font-size: 8.2pt;
    color: #334155;
    margin-top: 5pt;
    text-align: center;
  }
  .figure-cap strong {
    color: #0F172A;
  }

  /* TOC */
  .toc-box {
    border: 1px solid #CBD5E1;
    border-radius: 6pt;
    padding: 10pt 14pt;
    background: #F8FAFC;
    margin-bottom: 12pt;
  }
  .toc-grid {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 10pt 18pt;
    font-size: 8.8pt;
  }
  .toc-sec {
    font-weight: 700;
    color: #0F172A;
    margin-top: 4pt;
  }
  .toc-sub {
    color: #475569;
    padding-left: 10pt;
    font-size: 8.2pt;
  }
  .page-break {
    page-break-before: always;
    break-before: page;
  }
  .two-col {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 10pt;
  }

  /* Hardware Demo Scenario Cards */
  .scenario-card {
    border: 1px solid #CBD5E1;
    border-top: 3px solid #0284C7;
    border-radius: 5pt;
    background: #FFFFFF;
    padding: 8pt 10pt;
    margin: 7pt 0 9pt 0;
    break-inside: avoid;
    page-break-inside: avoid;
  }
  .scenario-card.pass { border-top-color: #059669; }
  .scenario-card.warn { border-top-color: #D97706; }
  .scenario-card.fault { border-top-color: #DC2626; }
  .scenario-hdr {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 5pt;
    border-bottom: 0.6pt solid #E2E8F0;
    padding-bottom: 3pt;
  }
  .scenario-title {
    font-size: 9.8pt;
    font-weight: 700;
    color: #0F172A;
  }
  .scenario-split {
    display: grid;
    grid-template-columns: 1.05fr 1.15fr;
    gap: 10pt;
    align-items: center;
  }
  .photo-grid-2 {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 8pt;
    margin-top: 5pt;
  }
  .photo-grid-3 {
    display: grid;
    grid-template-columns: 1fr 1fr 1fr;
    gap: 6pt;
    margin-top: 5pt;
  }
  .photo-frame {
    border: 1px solid #CBD5E1;
    border-radius: 4pt;
    background: #F8FAFC;
    padding: 4pt;
    text-align: center;
  }
  .photo-frame img {
    width: 100%;
    height: auto;
    display: block;
    border-radius: 2.5pt;
    border: 0.5pt solid #475569;
  }
  .photo-cap {
    font-size: 7.5pt;
    color: #334155;
    margin-top: 3pt;
    line-height: 1.25;
  }
</style>
</head>
<body>

<!-- ======================================================================= -->
<!-- COVER PAGE                                                              -->
<!-- ======================================================================= -->
<div class="cover-page">
  <div>
    <div class="cover-hero">
      <div class="cover-badge">Digital System Design (DSD) • Midterm Project • Deliverable D5</div>
      <h1 class="cover-title">Topic 7: Synchronous &amp; Asynchronous FIFO IP with AMBA APB4 Interface</h1>
      <p class="cover-subtitle">
        Complete Architecture, RTL Microarchitecture, Multi-Tier Self-Checking Verification,
        and Intel Quartus Prime 24.1std.0 Terasic DE2-115 FPGA Implementation Report
      </p>
    </div>

    <div class="cover-body">
      <div class="cover-kpi-grid">
        <div class="kpi-card">
          <div class="kpi-val">7 Modules</div>
          <div class="kpi-lbl">Original SystemVerilog</div>
          <div class="kpi-sub">1,365 RTL lines • 0 vendor FIFO IP</div>
        </div>
        <div class="kpi-card green">
          <div class="kpi-val">4/4 + 190/190</div>
          <div class="kpi-lbl">Unit &amp; Opaque E2E PASS</div>
          <div class="kpi-sub">0 warnings • 0 errors • CLEAN audit</div>
        </div>
        <div class="kpi-card teal">
          <div class="kpi-val">389 LEs (&lt;1%)</div>
          <div class="kpi-lbl">Cyclone IV E Fit</div>
          <div class="kpi-sub">1 M9K • 1 PLL • 106/106 CSV pins</div>
        </div>
        <div class="kpi-card purple">
          <div class="kpi-val">222.87 MHz</div>
          <div class="kpi-lbl">STA Timing Closed</div>
          <div class="kpi-sub">WNS +5.202 ns • WHS +0.164 ns</div>
        </div>
      </div>

      <div class="meta-box">
        <table>
          <thead>
            <tr><th style="width:28%;">Document Property</th><th>Verified Specification &amp; Environment</th></tr>
          </thead>
          <tbody>
            <tr><td><strong>Project &amp; Deliverable</strong></td><td>DSD Midterm Project — Topic 7 (Complete Unified Technical Report: D1 + D3 + D4 + D5)</td></tr>
            <tr><td><strong>Target Hardware Platform</strong></td><td>Terasic DE2-115 Development Board (Intel/Altera Cyclone IV E <code>EP4CE115F29C7</code>)</td></tr>
            <tr><td><strong>Simulation &amp; Lint Tools</strong></td><td>Icarus Verilog <code>12.0</code> (<code>iverilog -g2012 -Wall</code> + <code>vvp</code>) + Questa <code>vlog 2024.3</code> (lint &amp; <code>+define+SVA</code>)</td></tr>
            <tr><td><strong>FPGA Synthesis &amp; STA</strong></td><td>Intel Quartus Prime <code>24.1std.0 Build 1077 03/04/2025 SC Lite Edition</code> (via <code>quartus-fpga-assistant</code> MCP)</td></tr>
            <tr><td><strong>Verification Artifacts</strong></td><td>4 Unit/Integ TBs (<code>77k+</code> FIFO ops, <code>4,250</code> APB4 txns) + 5-Tier E2E (<code>190</code> tests, <code>9</code> logs, <code>9</code> VCDs, <code>4</code> waveforms)</td></tr>
            <tr><td><strong>FPGA Bitstream &amp; Board Test</strong></td><td><code>topic7_fifo_de2_115.sof</code> (<code>3,541,772 B</code>, checksum <code>0x005A11BF</code>) + <strong>7/7 DE2-115 board scenarios verified</strong> (12 photos)</td></tr>
            <tr><td><strong>Report Date &amp; Revision</strong></td><td>2026-12-17 (Final Hardware-Verified Baseline; <code>RTL_MODIFIED = false</code> after M5A closure)</td></tr>
          </tbody>
        </table>
      </div>

      <div class="callout green">
        <div class="callout-title">Engineering Integrity &amp; Provenance Statement</div>
        All FIFO and AMBA APB4 RTL (<code>rtl/*.sv</code>) was engineered from scratch with zero open-source core copies and zero vendor FIFO megafunctions (<code>scfifo</code>, <code>dcfifo</code>, <code>fifo_generator</code>, <code>xpm_fifo</code>). Every metric, resource figure, timing slack, and simulation pass count in this document cites actual tool outputs observed in workspace logs, Quartus reports (<code>.map.rpt</code>, <code>.fit.rpt</code>, <code>.sta.rpt</code>, <code>.pin</code>), and multi-seed E2E runs.
      </div>
    </div>
  </div>

  <div class="cover-footer">
    <strong>Repository:</strong> <code>Topic7_FIFO_IP/</code> &nbsp;|&nbsp;
    <strong>Reports:</strong> <code>D1_Design_Specification.md</code>, <code>D3_Verification_Report.md</code>, <code>FPGA_IMPLEMENTATION_REPORT.md</code>, <code>D5_Technical_Report.md</code> &nbsp;|&nbsp;
    <strong>Presentation:</strong> <code>Topic7_Synchronous_and_Asynchronous_FIFO_IP_Presentation.pptx</code>
  </div>
</div>

<!-- ======================================================================= -->
<!-- TABLE OF CONTENTS                                                       -->
<!-- ======================================================================= -->
<div class="toc-box">
  <h2 style="margin-top:0;border-left:none;padding-left:0;color:#0F172A;">Table of Contents &amp; Visual Index</h2>
  <div class="toc-grid">
    <div>
      <div class="toc-sec">1. Executive Summary &amp; Requirement Provenance</div>
      <div class="toc-sub">1.1 Requirement Classification (M-01..06, G-01..06, A-01..08)</div>
      <div class="toc-sub">1.2 Verified Key Performance Indicators (KPIs)</div>

      <div class="toc-sec">2. FIFO Fundamentals &amp; CDC Theory</div>
      <div class="toc-sub">2.1 Synchronous vs. Asynchronous Elastic Buffering</div>
      <div class="toc-sub">2.2 Metastability Physics &amp; 2-FF Synchronization</div>
      <div class="toc-sub">2.3 Binary Pointer Tearing vs. Gray Coding</div>
      <div class="toc-sub">2.4 Conservative Occupancy Invariant Across Clocks</div>

      <div class="toc-sec">3. System Architecture &amp; AMBA APB4 Protocol</div>
      <div class="toc-sub">3.1 Four-Clock Architecture &amp; Integration Boundary</div>
      <div class="toc-sub">3.2 AMBA APB4 Protocol Timing &amp; Error Semantics</div>
      <div class="toc-sub">3.3 Frozen Parameters &amp; Reset / Co-Reset Strategy</div>

      <div class="toc-sec">4. RTL Microarchitecture &amp; Waveforms</div>
      <div class="toc-sub">4.1 rtl/sync_fifo.sv &amp; Modulo Wrap + Waveform</div>
      <div class="toc-sub">4.2 rtl/synchronizer.sv Dual-Tool Synthesis Guard</div>
      <div class="toc-sub">4.3 rtl/async_fifo.sv Cummings Style #1 + Waveform</div>
      <div class="toc-sub">4.4 rtl/apb_fifo_slave.sv + Toggle CDC + Waveform</div>
      <div class="toc-sub">4.5 pattern_generator.sv &amp; data_checker.sv</div>
      <div class="toc-sub">4.6 top_module.sv, ALTPLL &amp; Board I/O + Waveform</div>
    </div>
    <div>
      <div class="toc-sec">5. Verification Strategy &amp; Simulation Results</div>
      <div class="toc-sub">5.1 Dual-Tool Flow, Scoreboards &amp; Assertions</div>
      <div class="toc-sub">5.2 Unit &amp; Integration Testbenches (4/4 TEST PASSED)</div>
      <div class="toc-sub">5.3 5-Tier Opaque-Box E2E Suite (190/190 PASS)</div>
      <div class="toc-sub">5.4 Tier 5 Adversarial Stress &amp; Log/VCD Inventory</div>

      <div class="toc-sec">6. DE2-115 FPGA Implementation &amp; Timing Closure</div>
      <div class="toc-sub">6.1 Quartus Project, ALTPLL &amp; HEX3 Bank Split (106/106)</div>
      <div class="toc-sub">6.2 Synthesis &amp; Per-Entity Fitter Utilization</div>
      <div class="toc-sub">6.3 Targeted SDC Policy &amp; Multi-Corner STA</div>
      <div class="toc-sub">6.4 Bitstream Assembly (.sof) &amp; Full Flow Summary</div>
      <div class="toc-sub">6.5 Physical DE2-115 Verification (Scenarios 1–7 Photos)</div>

      <div class="toc-sec">7. Engineering Challenges &amp; Issue Resolution</div>
      <div class="toc-sub">7.1 CDC &amp; Protocol Deep-Dive Case Studies</div>
      <div class="toc-sub">7.2 Full Issue Resolution Matrix (ISS-001..ISS-016)</div>

      <div class="toc-sec">8. Conclusion, Compliance Matrix &amp; References</div>
      <div class="toc-sub">8.1 Summary &amp; Next Hardware Steps</div>
      <div class="toc-sub">8.2 Requirement Compliance Matrix (R1–R6)</div>
      <div class="toc-sub">8.3 Technical References</div>
    </div>
  </div>
</div>

<!-- ======================================================================= -->
<!-- CHAPTER 1                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">1.</span> Executive Summary &amp; Requirement Provenance</h1>

<p>
Modern Digital Systems-on-Chip (SoCs) rely on deterministic elastic First-In, First-Out (FIFO) buffering both within single synchronous clock islands and across unrelated, plesiochronous clock domains, coupled with a standardized AMBA APB4 software register interface for observability and control. This report presents the end-to-end engineering design, RTL microarchitecture, multi-tier verification, and Intel Quartus Prime <code>24.1std.0</code> Terasic DE2-115 (<code>EP4CE115F29C7</code>) implementation of <strong>Topic 7: Synchronous and Asynchronous FIFO IP</strong>.
</p>

<h2>1.1 Requirement Provenance Classification</h2>
<p>
In accordance with governance requirement <code>R1</code> and <em>Topic7_Synchronous_and_Asynchronous_FIFO_IP_Guide.docx</em>, Table 1-1 separates <strong>Mandatory Requirements</strong> (<code>M-01</code>–<code>M-06</code>), <strong>Guide Suggestions</strong> (<code>G-01</code>–<code>G-06</code>), and <strong>Agent-Proposed Improvements</strong> (<code>A-01</code>–<code>A-08</code>). Optional stretch goals (FWFT mode and standalone MTBF report, Guide §11 &amp; §15 #20–#21) are excluded per <code>R6</code>; TimeQuest's observed native MTBF metric is cited solely as tool telemetry.
</p>

<table>
  <thead>
    <tr><th style="width:9%;">Class</th><th style="width:7%;">ID</th><th style="width:16%;">Source</th><th>Requirement / Decision Summary</th><th style="width:20%;">Primary Artifact(s)</th></tr>
  </thead>
  <tbody>
    <tr><td><span class="badge b-mand">Mandatory</span></td><td><strong>M-01</strong></td><td>Guide §1.1, §3.1; R2</td><td>Parameterized <code>sync_fifo</code>: single clock, active-low reset, accepted R/W gating, sim R/W hold, overflow/underflow blocking, 4 flags, <code>occupancy</code>.</td><td><code>rtl/sync_fifo.sv</code></td></tr>
    <tr><td><span class="badge b-mand">Mandatory</span></td><td><strong>M-02</strong></td><td>Guide §1.1, §3.2, §4; R2</td><td>Parameterized <code>async_fifo</code> (<code>wr_clk</code>/<code>rd_clk</code>), Gray pointers (<code>b^(b&gt;&gt;1)</code>), two 2-FF syncs, domain-local flags, isolated <code>wr_occ</code>/<code>rd_occ</code>.</td><td><code>rtl/synchronizer.sv</code>, <code>rtl/async_fifo.sv</code></td></tr>
    <tr><td><span class="badge b-mand">Mandatory</span></td><td><strong>M-03</strong></td><td>Guide §1.1, §7; R3</td><td>APB4 slave (<code>PCLK</code>/<code>PRESETn</code>, <code>PSEL</code>, <code>PENABLE</code>, <code>PREADY</code>, <code>PADDR</code>, <code>PWRITE</code>, <code>PWDATA</code>, <code>PRDATA</code>, <code>PSLVERR</code>), safe CDC, invalid-addr error.</td><td><code>rtl/apb_fifo_slave.sv</code></td></tr>
    <tr><td><span class="badge b-mand">Mandatory</span></td><td><strong>M-04</strong></td><td>Guide §1.1, §9; R4</td><td>Self-checking unit/system TBs, <code>TC01</code>–<code>TC12</code>, unrelated-clock stress, queue scoreboards (0 loss/dup/reorder), assertions, coverage, logs, VCDs.</td><td><code>testbench/tb_*.sv</code>, <code>testbench/e2e/*</code></td></tr>
    <tr><td><span class="badge b-mand">Mandatory</span></td><td><strong>M-05</strong></td><td>Guide §1.1, §10; R5</td><td>DE2-115 Quartus project (<code>EP4CE115F29C7</code>, 0 Xilinx files, CSV pins): <code>ALTPLL</code> (100/37.037 MHz), <code>pattern_generator</code>, <code>data_checker</code>, LEDs/HEX, STA.</td><td><code>pattern_generator.sv</code>, <code>data_checker.sv</code>, <code>top_module.sv</code>, <code>fpga/*</code></td></tr>
    <tr><td><span class="badge b-mand">Mandatory</span></td><td><strong>M-06</strong></td><td>Guide §12; R1, R6</td><td>Original RTL (no vendor FIFO IP) and English deliverables <code>D1</code>–<code>D6</code> citing verified results only.</td><td><code>docs/*</code>, <code>reports/*</code>, <code>presentation/*</code></td></tr>
    <tr><td><span class="badge b-guide">Guide</span></td><td><strong>G-01</strong></td><td>Guide §5.3</td><td>Default thresholds <code>14</code> (<code>almost_full</code>) and <code>2</code> (<code>almost_empty</code>) for <code>FIFO_DEPTH=16</code>, <code>DATA_WIDTH=8</code>.</td><td><code>INTERFACE_SPEC.md</code>, <code>rtl/*.sv</code></td></tr>
    <tr><td><span class="badge b-guide">Guide</span></td><td><strong>G-02</strong></td><td>Guide §7.3</td><td>Proposed APB offsets <code>0x00</code>–<code>0x18</code> and <code>STATUS[3:0]</code> layout (<code>{ae, af, empty, full}</code>).</td><td><code>rtl/apb_fifo_slave.sv</code></td></tr>
    <tr><td><span class="badge b-guide">Guide</span></td><td><strong>G-03</strong></td><td>Guide §10.3</td><td>Suggested <code>LED0</code>–<code>LED7</code> mapping adopted verbatim on <code>LEDR[7:0]</code>, extended to <code>LEDR[17:8]</code>, <code>LEDG</code>, <code>HEX0</code>–<code>HEX7</code>.</td><td><code>rtl/top_module.sv</code></td></tr>
    <tr><td><span class="badge b-guide">Guide</span></td><td><strong>G-04</strong></td><td>Guide §8.1</td><td>Example layout adapted to SystemVerilog (<code>rtl/*.sv</code>), Quartus (<code>.tcl</code>, no <code>.xdc</code>), <code>docs/</code>, <code>presentation/</code>, <code>testbench/e2e/</code>.</td><td>Repository layout</td></tr>
    <tr><td><span class="badge b-guide">Guide</span></td><td><strong>G-05</strong></td><td>Guide §9.2–9.3</td><td><code>TC01</code>–<code>TC10</code> extended with <code>TC11</code>–<code>TC12</code> (<code>ISS-004</code>); <code>~37 MHz</code> realized as exact <code>50×20/27 = 37.037 MHz</code>.</td><td><code>tb_sync_fifo.sv</code>, <code>altpll_fifo.v</code></td></tr>
    <tr><td><span class="badge b-guide">Guide</span></td><td><strong>G-06</strong></td><td>Guide §§13–14</td><td>3-week/2-person schedule mapped to 10-phase Multi-Agent workflow (<code>M1</code>–<code>M7</code> + <code>E2E</code>).</td><td>Governance docs</td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-01</strong></td><td>M1/M4 (<code>ISS-008</code>)</td><td>Dual 4-phase toggle-handshake CDC bridges with Cycle-1 <code>0xA</code> guard (<code>req=1</code> vs. <code>ack=0</code> + empty <code>rd_snap_hold</code>) &amp; Co-Reset Rule.</td><td><code>apb_fifo_slave.sv</code>, <code>top_module.sv</code></td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-02</strong></td><td>M5A (<code>ISS-013</code>)</td><td><code>HEX7:HEX6</code> Gray-code <code>dc_rd_count[7:0]</code> 2-FF bridge (<code>u_rd_cnt_sync</code>), eliminating <code>20/27 ns</code> LCM harmonic skip.</td><td><code>rtl/top_module.sv</code></td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-03</strong></td><td>M1/M4 (<code>ISS-007</code>, <code>011</code>)</td><td>Auxiliary <code>0x1C FIFO_INFO</code> (<code>0x0701_1008</code>) &amp; <code>0x20 DEMO_STATUS</code>, strict <code>PSLVERR</code>, <code>SETUP</code>-registered timing.</td><td><code>rtl/apb_fifo_slave.sv</code></td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-04</strong></td><td>M1/M5A</td><td>Interactive <code>KEY[1]</code> soft-clear, <code>KEY[3]</code> HEX freeze, <code>SW[2]</code> read-stall, <code>SW[3]</code> write-throttle, <code>LEDG[3:4]</code> heartbeats.</td><td><code>rtl/top_module.sv</code></td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-05</strong></td><td>M1 (<code>ISS-009</code>, <code>011</code>)</td><td>Modulo-<code>FIFO_DEPTH</code> wrap (<code>≥2</code>) in <code>sync_fifo</code>, pow2 <code>≥4</code> in <code>async_fifo</code>, registered <code>_next</code> async occupancies.</td><td><code>sync_fifo.sv</code>, <code>async_fifo.sv</code></td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-06</strong></td><td>M1/M5A (<code>ISS-006</code>, <code>012</code>)</td><td>Stall-safe <code>rd_valid_d1</code> pipeline in <code>data_checker</code> and multi-width <code>8'hA5</code> LFSR replication in <code>pattern_generator</code>.</td><td><code>pattern_generator.sv</code>, <code>data_checker.sv</code></td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-07</strong></td><td>M5B (<code>ISS-003</code>)</td><td>Per-pin <code>DE2_115.qsf_assignments.tcl</code> resolving <code>HEX3</code> Bank 5 (<code>2.5 V</code>) / Bank 4 (<code>3.3-V LVTTL</code>) split &amp; targeted <code>set_max_skew</code> SDC.</td><td><code>fpga/constraints/</code>, <code>fpga/*.sdc</code></td></tr>
    <tr><td><span class="badge b-agent">Agent</span></td><td><strong>A-08</strong></td><td>E2E/M6 (<code>ISS-016</code>)</td><td>5-tier opaque-box E2E suite (<code>190/190 PASS</code>, <code>0</code> DUT probes, <code>$WarnCount -eq 0</code>) + multi-config unit TBs.</td><td><code>testbench/</code></td></tr>
  </tbody>
</table>

<h2>1.2 Verified Key Performance Indicators (KPIs)</h2>
<ul>
  <li><strong>RTL Codebase:</strong> <code>7</code> original synthesizable SystemVerilog modules (<code>1,365</code> lines total) + Quartus <code>qmegawiz</code> <code>altpll_fifo.v</code> (<code>348</code> lines). Zero RTL edits after M5A (<code>RTL_MODIFIED = false</code>).</li>
  <li><strong>Unit &amp; Integration Simulation (<code>iverilog 12.0 -g2012 -Wall</code> + <code>vvp</code>):</strong> <code>4/4 TEST PASSED</code> with <code>0</code> warnings and <code>0</code> errors: <code>tb_sync_fifo</code> (<code>16/16</code> cov, <code>4</code> configs, <code>17,536</code> random txns), <code>tb_async_fifo</code> (<code>40,130</code> wr / <code>40,126</code> rd across <code>4</code> clock profiles), <code>tb_apb_fifo_slave</code> (<code>20/20</code> cov, <code>17,352</code> FIFO / <code>4,250</code> APB4 txns + Questa <code>vlog</code> clean), and <code>tb_top</code> (<code>12/12</code> cov, <code>6</code>-cycle PLL lock, <code>2,118</code> checked words).</li>
  <li><strong>Opaque-Box E2E (<code>run_e2e.ps1 -Wave</code>, <code>Seed=20261125</code>):</strong> <code>190/190 PASS</code> (<code>75+75+18+8+14</code>), <code>661</code> <code>E2E_CHECK</code> + <code>66</code> <code>assert</code> checks, <code>0</code> warnings, <code>0</code> DUT probes, <code>9</code> <code>.log</code> + <code>9</code> <code>.vcd</code> files, Forensic Auditor verdict <strong><code>CLEAN</code></strong>.</li>
  <li><strong>Quartus Prime <code>24.1std.0</code> (<code>EP4CE115F29C7</code>):</strong> Full compilation flow (<code>map</code>, <code>fit</code>, <code>asm</code>, <code>sta</code>, <code>eda</code>) succeeded with <code>0</code> errors (<code>27 s</code> elapsed): <code>389</code> LEs (<code>&lt;1%</code>), <code>279</code> comb, <code>318</code> regs, <code>1</code> M9K (<code>128</code> bits), <code>1</code> PLL, <code>106/106</code> CSV pins; <code>topic7_fifo_de2_115.sof</code> (<code>3,541,772 B</code>, checksum <code>0x005A11BF</code>); <code>timing_met=true</code>, <code>WNS = 5.202 ns</code>, <code>WHS = 0.164 ns</code>, <code>TNS = 0.000 ns</code>, <code>Fmax = 222.87 / 206.78 MHz</code>, <code>0</code> unconstrained paths, <code>20</code> synchronizer chains.</li>
  <li><strong>Physical DE2-115 Hardware Verification (<code>7 / 7</code> Scenarios Verified):</strong> Programmed via USB-Blaster JTAG and photo-verified across <code>demo/kịch bản 1..7</code> (12 hardware captures): idle empty, Counter PASS, <code>KEY[3]</code> freeze (<code>55/04/E0</code>), LFSR PASS, <code>SW[2]</code> read-stall full (<code>A7</code>, <code>10/10</code>), <code>SW[3]</code> write-throttle empty, and <code>SW[1]</code> fault (<code>HEX1:0=59</code>) + <code>KEY[1]</code> soft-clear recovery. <em>(Optional SignalTap II .stp capture not performed.)</em></li>
</ul>

<!-- ======================================================================= -->
<!-- CHAPTER 2                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">2.</span> FIFO Fundamentals &amp; Clock-Domain Crossing Theory</h1>

<h2>2.1 Synchronous vs. Asynchronous Elastic Buffering</h2>
<p>
A FIFO buffer stores <i>D</i> words of width <i>W</i> in memory array <code>mem[0:D-1]</code> and enforces strict first-in, first-out ordering without loss, duplication, or reordering. To disambiguate <strong>empty</strong> (occupancy = 0) from <strong>full</strong> (occupancy = <i>D</i>) when write and read array indices <code>ptr[ADDR_WIDTH-1:0]</code> coincide, every pointer carries an additional MSB wrap-around phase bit at index <code>ADDR_WIDTH = ceil(log2(D))</code>, yielding an <code>(ADDR_WIDTH+1)</code>-bit pointer. Wrapping the address from <code>D - 1 &rarr; 0</code> toggles the phase bit: pointers indicate <strong>empty</strong> when <code>wr_ptr == rd_ptr</code> (identical address and phase) and <strong>full</strong> when <code>wr_ptr[ADDR_WIDTH] != rd_ptr[ADDR_WIDTH]</code> with equal lower address indices. In a synchronous FIFO, a shared clock edge governs both write and read updates, making <code>occupancy</code> cycle-exact. In an asynchronous FIFO, <code>wr_clk</code> and <code>rd_clk</code> are phase- and frequency-unrelated, so direct comparison of multi-bit pointers violates setup/hold timing windows.
</p>

<h2>2.2 Metastability Physics &amp; 2-FF Synchronization</h2>
<p>
When a flip-flop samples an asynchronous input inside its aperture window <i>T</i><sub>w</sub> around the clock edge, internal regenerative feedback enters an unstable metastable equilibrium whose output takes exponentially long to resolve with silicon time constant <i>&tau;</i>. For a single synchronizer flip-flop clocked at frequency <i>f</i><sub>clk</sub> with incoming asynchronous edge rate <i>f</i><sub>data</sub> and available resolution slack <i>t</i><sub>res</sub>, the Mean Time Between Failures is:
</p>
<div class="eq-box">
  MTBF<sub>1</sub> = exp( <i>t</i><sub>res</sub> / <i>&tau;</i> ) / ( <i>T</i><sub>0</sub> &middot; <i>f</i><sub>clk</sub> &middot; <i>f</i><sub>data</sub> )
</div>
<p>
Cascading two flip-flops in series (<code>sync_pipe[0] &rarr; sync_pipe[1]</code>, <code>STAGES = 2</code>) isolates downstream combinational logic from the potentially metastable first stage and dedicates nearly a full destination clock period to resolution, multiplying MTBF exponentially—provided synthesis preserves both registers with zero combinational logic before or between stages (<code>rtl/synchronizer.sv</code>).
</p>

<h2>2.3 Binary Pointer Tearing vs. Gray Coding</h2>
<p>
Crossing multi-bit binary pointers across unrelated clocks fails due to <strong>pointer tearing</strong>. At a binary rollover such as <code>5'b01111 &rarr; 5'b10000</code>, all five bits switch simultaneously; minor routing or clock skew lets a destination clock edge sample a hybrid vector (e.g., <code>5'b11111</code> or <code>5'b00000</code>), inducing catastrophic phantom full/empty assertions or address corruption. Reflected binary <strong>Gray coding</strong> eliminates multi-bit transition tearing:
</p>
<div class="eq-box">
  <i>G</i>(<i>b</i>) = <i>b</i> &oplus; (<i>b</i> &gt;&gt; 1), &nbsp;&nbsp;&nbsp; <i>b</i><sub>MSB</sub> = <i>g</i><sub>MSB</sub>, &nbsp;&nbsp; <i>b</i><sub><i>i</i></sub> = <i>b</i><sub><i>i</i>+1</sub> &oplus; <i>g</i><sub><i>i</i></sub>
</div>
<p>
Because consecutive Gray values differ in at most a single bit, a destination clock edge sampling near a source transition resolves cleanly to either <i>G</i>(<i>b</i>) or <i>G</i>(<i>b</i>+1)—never an unrelated pointer value. Source Gray pointers (<code>wr_gray</code>, <code>rd_gray</code>) are registered in source flip-flops to eliminate combinational glitches, and <code>async_fifo</code> mandates power-of-2 <code>FIFO_DEPTH &ge; 4</code> so wrap-around (<code>2D-1 &rarr; 0</code>) flips only the MSB and slice <code>[ADDR_WIDTH-2:0]</code> remains non-empty.
</p>

<h2>2.4 Conservative Occupancy Invariant Across Unrelated Clocks</h2>
<p>
Because no counter can be safely clocked by both <code>wr_clk</code> and <code>rd_clk</code>, <code>async_fifo</code> computes <code>wr_occupancy = wr_bin - gray2bin(rd_gray_sync)</code> inside <code>wr_clk</code> and <code>rd_occupancy = gray2bin(wr_gray_sync) - rd_bin</code> inside <code>rd_clk</code>. Since 2-FF synchronization delays remote pointer visibility by 2–3 destination cycles (<code>rd_ptr_sync &le; rd_bin</code> and <code>wr_ptr_sync &le; wr_bin</code>), <code>wr_occupancy</code> always acts as a conservative <strong>upper bound</strong> (preventing overflow) while <code>rd_occupancy</code> acts as a conservative <strong>lower bound</strong> (preventing underflow):
</p>
<div class="eq-box">
  <code>rd_occupancy(t) &le; true_occupancy(t) &le; wr_occupancy(t)</code>
</div>
<p>
Once both domains sit idle for &ge; 3 clock cycles, the synchronizer pipelines drain and both local occupancy counters converge exactly to <code>true_occupancy(t)</code>.
</p>

<!-- ======================================================================= -->
<!-- CHAPTER 3                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">3.</span> System Architecture &amp; AMBA APB4 Protocol</h1>

<h2>3.1 Four-Clock Architecture &amp; Integration Boundary</h2>
<p>
The Topic 7 design comprises three core reusable IP blocks (<code>sync_fifo</code>, <code>async_fifo</code> with <code>synchronizer</code>, and <code>apb_fifo_slave</code>) alongside a Terasic DE2-115 board demonstration chain (<code>altpll_fifo</code>, <code>pattern_generator</code>, <code>data_checker</code>, and <code>top_module</code>). Figure 3-1 details the four clock domains and synchronization boundaries.
</p>

<div class="figure-box">
  __ARCH_SVG__
  <div class="figure-cap"><strong>Figure 3-1:</strong> Topic 7 System Architecture, Four-Clock Partitioning (<code>CLOCK_50</code>, <code>wr_clk</code>, <code>rd_clk</code>, <code>PCLK</code>), and CDC Bridges.</div>
</div>

<div class="callout">
  <div class="callout-title">Architectural Integration Boundary Clarification</div>
  On the Terasic DE2-115 demonstration board (<code>rtl/top_module.sv</code>), no external microprocessor or HPS master exists to drive AMBA APB4 bus pins; accordingly, <code>top_module.sv</code> instantiates the live hardware demo chain (<code>altpll_fifo &rarr; pattern_generator &rarr; async_fifo &rarr; data_checker</code>) and board-level <code>CLOCK_50</code> display bridges. Simultaneously, <code>rtl/sync_fifo.sv</code> and <code>rtl/apb_fifo_slave.sv</code> are registered in <code>fpga/topic7_fifo_de2_115.qsf</code> (compiling cleanly in Quartus) and are exhaustively verified standalone and system-integrated in <code>tb_sync_fifo.sv</code>, <code>tb_apb_fifo_slave.sv</code>, and E2E Tiers 1–5.
</div>

<h2>3.2 AMBA APB4 Protocol Timing &amp; Error Semantics</h2>
<p>
<code>apb_fifo_slave</code> implements a strict zero-wait-state AMBA APB4 slave clocked by <code>PCLK</code> with active-low <code>PRESETn</code>. All asynchronous counters and checker telemetry reside in <code>PCLK</code>-local shadow registers updated autonomously by background toggle-handshake bridges, enabling <code>PREADY = 1'b1</code> with zero risk of bus stall even when <code>wr_clk</code> or <code>rd_clk</code> stops.
</p>
<ul>
  <li><strong><code>IDLE</code> (<code>PSEL=0, PENABLE=0</code>):</strong> Bus quiescent; <code>PRDATA = 32'h0</code> and <code>PSLVERR = 1'b0</code>.</li>
  <li><strong><code>SETUP</code> (<code>PSEL=1, PENABLE=0</code>, 1 cycle):</strong> Master drives <code>PADDR</code>, <code>PWRITE</code>, and <code>PWDATA</code>. On the rising <code>PCLK</code> edge ending <code>SETUP</code>, the slave decodes <code>PADDR</code>, checks alignment and RO protection, and <strong>registers <code>PRDATA</code> and <code>PSLVERR</code></strong> so outputs remain glitch-free across <code>ACCESS</code>. <code>PSLVERR</code> stays <code>0</code> during <code>SETUP</code>.</li>
  <li><strong><code>ACCESS</code> (<code>PSEL=1, PENABLE=1</code>, 1 cycle):</strong> Because <code>PREADY = 1'b1</code>, transfers finish in one cycle. Valid writes to <code>0x14 CONTROL</code> commit <code>PWDATA[2:0]</code>; zero-gap back-to-back transfers transition directly to the next <code>SETUP</code>, while aborted <code>SETUP</code> phases cleanly suppress writes and clear outputs.</li>
</ul>

<div class="figure-box">
  __APB_SVG__
  <div class="figure-cap"><strong>Figure 3-2:</strong> Zero-Wait-State AMBA APB4 Protocol Timing Showing <code>SETUP</code>-Registered <code>PRDATA</code> and <code>ACCESS</code>-Only <code>PSLVERR</code>.</div>
</div>

<p>
<code>PSLVERR</code> asserts strictly during <code>ACCESS</code> (while forcing <code>PRDATA = 32'h0000_0000</code> and leaving all registers unchanged) on any of three illegal accesses: (1) unaligned byte offset <code>PADDR[1:0] != 2'b00</code>, (2) unmapped address outside <code>0x00..0x20</code>, or (3) illegal write (<code>PWRITE == 1</code>) targeting any of the 8 Read-Only registers (<code>PADDR != 0x14</code>).
</p>

<h2>3.3 Frozen Parameters &amp; Reset / Co-Reset Strategy</h2>
<table>
  <thead>
    <tr><th style="width:24%;">Global Parameter</th><th style="width:12%;">Default</th><th style="width:28%;">Allowed Range / Constraint</th><th>Architectural Scope &amp; Rationale</th></tr>
  </thead>
  <tbody>
    <tr><td><code>DATA_WIDTH</code></td><td><code>8</code></td><td>Integer <code>&ge; 1</code> (<code>&le; 255</code> via <code>0x1C</code>)</td><td>FIFO word width (<code>din</code> / <code>dout</code>).</td></tr>
    <tr><td><code>FIFO_DEPTH</code></td><td><code>16</code></td><td>Pow2 <code>&ge; 4</code> (<code>async</code>); int <code>&ge; 2</code> (<code>sync</code>); <code>&le; 255</code></td><td>Storage slots. Pow2 <code>&ge; 4</code> ensures 1-bit Gray wrap and non-empty <code>[ADDR_WIDTH-2:0]</code> slice.</td></tr>
    <tr><td><code>ALMOST_FULL_THRESHOLD</code></td><td><code>14</code></td><td><code>1 &le; AF &le; FIFO_DEPTH</code></td><td>Combinational/registered flag threshold: <code>occ &ge; AF</code> (Guide G-01).</td></tr>
    <tr><td><code>ALMOST_EMPTY_THRESHOLD</code></td><td><code>2</code></td><td><code>0 &le; AE &lt; FIFO_DEPTH</code>, <code>AE &le; AF</code></td><td>Threshold flag: <code>occ &le; AE</code> (Guide G-01).</td></tr>
    <tr><td><code>ADDR_WIDTH</code></td><td><code>4</code></td><td><code>$clog2(FIFO_DEPTH)</code></td><td>Array address width; pointer/occupancy width is <code>ADDR_WIDTH + 1</code> (<code>5</code> bits).</td></tr>
    <tr><td><code>PASS_MIN_COUNT</code></td><td><code>256</code></td><td>Integer <code>&ge; 1</code></td><td>Error-free verified words required for <code>data_checker</code> <code>test_pass</code>.</td></tr>
    <tr><td><code>IP_ID_VER</code></td><td><code>16'h0701</code></td><td>16-bit constant</td><td>Topic 7 IP v1.0 runtime discovery identifier in register <code>0x1C</code>.</td></tr>
  </tbody>
</table>
<p>
<strong>Reset &amp; CDC Co-Reset Rule:</strong> Every leaf RTL module uses active-low asynchronous reset assertion with synchronous deassertion. Storage arrays <code>mem</code> remain unreset so Quartus maps <code>async_fifo</code> to M9K block RAM, while pointers, flags, occupancies, and <code>dout</code> initialize deterministically (<code>empty=1, almost_empty=1, full=0, almost_full=0, occ=0, dout=0</code>). Inside <code>top_module</code>, <code>raw_rst_n = KEY[0] &amp; pll_locked</code> passes through three 2-FF synchronizers (<code>u_rst_sys</code>, <code>u_rst_wr</code>, <code>u_rst_rd</code>). Across <code>apb_fifo_slave</code>, <code>PRESETn</code>, <code>wr_rst_n</code>, and <code>rd_rst_n</code> must co-assert when resetting the CDC snapshot bridge.
</p>

<!-- ======================================================================= -->
<!-- CHAPTER 4                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">4.</span> RTL Microarchitecture &amp; Simulation Waveforms</h1>

<h2>4.1 Synchronous FIFO (<code>rtl/sync_fifo.sv</code>, 115 lines)</h2>
<p>
<code>sync_fifo</code> implements a single-clock FIFO with modulo-<code>FIFO_DEPTH</code> pointer wrap (<code>A-05 / ISS-009</code>), accepted-operation gating (<code>write_accepted = wr_en &amp;&amp; !full</code>, <code>read_accepted = rd_en &amp;&amp; !empty</code>), explicit occupancy tracking, and 1-cycle registered read latency. Rather than relying on binary rollover—which fails when <code>FIFO_DEPTH</code> is non-power-of-2—helper function <code>next_ptr(ptr)</code> wraps <code>ptr[ADDR_WIDTH-1:0] == FIFO_DEPTH - 1</code> cleanly to <code>'0</code> while toggling phase bit <code>ptr[ADDR_WIDTH]</code>.
</p>
<table>
  <thead>
    <tr><th style="width:26%;">Simultaneous Condition (<code>wr_en=1, rd_en=1</code>)</th><th style="width:14%;"><code>write_accepted</code></th><th style="width:14%;"><code>read_accepted</code></th><th style="width:16%;">Next Occupancy</th><th>Architectural Behavior</th></tr>
  </thead>
  <tbody>
    <tr><td>Mid-Fill (<code>!full &amp;&amp; !empty</code>)</td><td><code>1</code> (Accepted)</td><td><code>1</code> (Accepted)</td><td>Unchanged</td><td>Writes incoming word to <code>wr_addr</code>, registers oldest word from <code>rd_addr</code> into <code>dout</code> simultaneously.</td></tr>
    <tr><td>At Empty Boundary (<code>empty == 1</code>)</td><td><code>1</code> (Accepted)</td><td><code>0</code> (Blocked)</td><td><code>occ + 1 (&rarr; 1)</code></td><td>Underflow read suppressed (no FWFT bypass); incoming word stored at <code>wr_addr</code>.</td></tr>
    <tr><td>At Full Boundary (<code>full == 1</code>)</td><td><code>0</code> (Blocked)</td><td><code>1</code> (Accepted)</td><td><code>occ - 1 (&rarr; D-1)</code></td><td>Conservative overflow protection blocks incoming write while draining one stored word.</td></tr>
  </tbody>
</table>

<div class="figure-box wave">
  <img src="__W_SYNC__" alt="tb_sync_fifo waveform"/>
  <div class="figure-cap"><strong>Figure 4-1:</strong> Simulation Waveform Capture (<code>tb_sync_fifo.vcd</code>) — Verifies burst fills to <code>occupancy = 16</code>, glitch-free assertion of <code>almost_full</code> (at 14) and <code>full</code>, 1-cycle registered <code>dout</code> latency during burst reads, <code>almost_empty</code> (at 2), and <code>empty</code> boundary enforcement.</div>
</div>

<h2>4.2 Dual-Tool CDC Synchronizer (<code>rtl/synchronizer.sv</code>, 48 lines)</h2>
<p>
<code>synchronizer</code> (<code>WIDTH=5, STAGES=2</code>) implements a clean multi-stage register chain in the destination clock domain with zero combinational logic before or between stages. To preserve compatibility across both Intel Quartus Prime and simulation/lint tools (<code>ISS-014</code>), synthesis attributes are conditionally guarded with <code>`ifdef ALTERA_RESERVED_QIS</code> (<code>SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS</code>, <code>DONT_MERGE_REGISTER ON</code>, <code>PRESERVE_REGISTER ON</code>, plus <code>ASYNC_REG = "TRUE"</code> outside Quartus).
</p>

<h2>4.3 Asynchronous FIFO &amp; Gray CDC (<code>rtl/async_fifo.sv</code>, 189 lines)</h2>
<p>
<code>async_fifo</code> follows Cummings Style #1 partitioning across <code>wr_clk</code> and <code>rd_clk</code>. Binary pointers increment via <code>wr_bin_next</code> / <code>rd_bin_next</code>, convert via <code>bin2gray(b) = b ^ (b &gt;&gt; 1)</code>, and register into <code>wr_gray</code> / <code>rd_gray</code> before crossing through <code>u_sync_w2r</code> and <code>u_sync_r2w</code>. Omitting reset on <code>mem[0:FIFO_DEPTH-1]</code> allows Quartus synthesis to infer a native simple dual-port <code>altsyncram</code> M9K block.
</p>
<ul>
  <li><strong>Cummings Full &amp; Empty Equations:</strong> <code>full_next</code> compares inverted top-2 Gray bits and identical lower bits (<code>wr_gray_next == {~rd_gray_sync[A:A-1], rd_gray_sync[A-2:0]}</code>) in <code>wr_clk</code>; <code>empty_next = (rd_gray_next == wr_gray_sync)</code> evaluates in <code>rd_clk</code>.</li>
  <li><strong>Cycle-Aligned Registered Occupancies (<code>A-05 / ISS-011</code>):</strong> Registering <code>wr_occ_next = wr_bin_next - gray2bin(rd_gray_sync)</code> alongside <code>full_next</code> and <code>almost_full_next</code> (and identically on the read side) ensures <code>full == (wr_occupancy == FIFO_DEPTH)</code> and <code>empty == (rd_occupancy == 0)</code> on every cycle with zero glitches.</li>
</ul>

<div class="figure-box wave">
  <img src="__W_ASYNC__" alt="tb_async_fifo waveform"/>
  <div class="figure-cap"><strong>Figure 4-2:</strong> Dual-Clock Simulation Waveform Capture (<code>tb_async_fifo.vcd</code>) — Demonstrates <code>100.0 MHz wr_clk</code> vs. <code>37.037 MHz rd_clk</code> operation, single-bit Gray pointer progression (<code>wr_gray</code>, <code>rd_gray</code>), registered 1-cycle <code>dout</code> transfers, and independent pessimistic <code>wr_occupancy</code> / <code>rd_occupancy</code> counters.</div>
</div>

<h2>4.4 AMBA APB4 Status Slave &amp; Toggle CDC (<code>rtl/apb_fifo_slave.sv</code>, 332 lines)</h2>
<p>
<code>apb_fifo_slave</code> exposes nine 32-bit word-aligned registers spanning <code>0x00</code>–<code>0x20</code> across <code>PCLK</code>, <code>wr_clk</code>, and <code>rd_clk</code>:
</p>
<table>
  <thead>
    <tr><th style="width:8%;">Offset</th><th style="width:17%;">Register</th><th style="width:7%;">Access</th><th style="width:10%;">Origin</th><th style="width:13%;">Reset Value</th><th>Bit Fields &amp; Clock Source</th></tr>
  </thead>
  <tbody>
    <tr><td><code>0x00</code></td><td><code>SYNC_STATUS</code></td><td>RO</td><td>G-02 / M-03</td><td><code>0x0000_000A</code></td><td><code>[3:0] = {sync_ae, sync_af, sync_empty, sync_full}</code> (direct <code>PCLK</code>)</td></tr>
    <tr><td><code>0x04</code></td><td><code>SYNC_COUNT</code></td><td>RO</td><td>G-02 / M-03</td><td><code>0x0000_0000</code></td><td><code>[FIFO_ADDR_WIDTH:0] = sync_occupancy</code> (direct <code>PCLK</code>)</td></tr>
    <tr><td><code>0x08</code></td><td><code>ASYNC_STATUS</code></td><td>RO</td><td>G-02 / M-03</td><td><code>0x0000_000A</code></td><td><code>[3:0] = {rd_sh_ae, wr_sh_af, rd_sh_empty, wr_sh_full}</code> (CDC shadows)</td></tr>
    <tr><td><code>0x0C</code></td><td><code>ASYNC_WR_COUNT</code></td><td>RO</td><td>G-02 / M-03</td><td><code>0x0000_0000</code></td><td><code>[FIFO_ADDR_WIDTH:0] = wr_sh_occ</code> (<code>wr_clk &rarr; PCLK</code> toggle CDC)</td></tr>
    <tr><td><code>0x10</code></td><td><code>ASYNC_RD_COUNT</code></td><td>RO</td><td>G-02 / M-03</td><td><code>0x0000_0000</code></td><td><code>[FIFO_ADDR_WIDTH:0] = rd_sh_occ</code> (<code>rd_clk &rarr; PCLK</code> toggle CDC)</td></tr>
    <tr><td><code>0x14</code></td><td><code>CONTROL</code></td><td>RW</td><td>G-02</td><td><code>0x0000_0000</code></td><td><code>[2:0] = {pattern_mode, soft_reset, demo_enable}</code> (<code>PCLK</code>; <code>[31:3]</code> masked to 0)</td></tr>
    <tr><td><code>0x18</code></td><td><code>ERROR_COUNT</code></td><td>RO</td><td>G-02</td><td><code>0x0000_0000</code></td><td><code>[31:0] = rd_sh_err_cnt</code> (32-bit <code>data_checker</code> error count via <code>rd_clk</code> CDC)</td></tr>
    <tr><td><code>0x1C</code></td><td><code>FIFO_INFO</code></td><td>RO</td><td>A-03</td><td><code>0x0701_1008</code></td><td><code>{IP_ID_VER[15:0], FIFO_DEPTH[7:0], FIFO_DATA_WIDTH[7:0]}</code> discovery</td></tr>
    <tr><td><code>0x20</code></td><td><code>DEMO_STATUS</code></td><td>RO</td><td>A-03</td><td><code>0x0000_0000</code></td><td><code>[2:0] = {rd_sh_fail, rd_sh_pass, rd_sh_run}</code> (<code>rd_clk</code> CDC shadow)</td></tr>
  </tbody>
</table>

<p>
Because multi-bit counters and 32-bit error counts cannot be Gray-coded when combined into atomic status bundles, <code>apb_fifo_slave</code> uses two autonomous 4-phase toggle-handshake snapshot bridges (Figure 4-3) with four 1-bit synchronizers. Asymmetric reset initialization (<code>req_tgl_pclk &lt;= 1'b1</code> vs. <code>ack_tgl_src &lt;= 1'b0</code>) forces <code>PCLK</code> to await a real source handshake before updating <code>*_shadow</code>, eliminating the Cycle-1 <code>0xA</code> clobber bug (<code>ISS-008</code>) when <code>rd_clk</code> is slow or held in reset.
</p>

<div class="figure-box">
  __TGL_SVG__
  <div class="figure-cap"><strong>Figure 4-3:</strong> Autonomous 4-Phase Toggle-Handshake Snapshot Bridge with Asymmetric <code>req=1 / ack=0</code> Cycle-1 Reset Guard.</div>
</div>

<div class="figure-box wave">
  <img src="__W_APB__" alt="tb_apb_fifo_slave waveform"/>
  <div class="figure-cap"><strong>Figure 4-4:</strong> AMBA APB4 Slave Simulation Waveform (<code>tb_apb_fifo_slave.vcd</code>) — Verifies 2-cycle <code>SETUP &rarr; ACCESS</code> reads (<code>0x0701_1008</code>, <code>0x0000_000A</code>), zero-wait-state <code>PREADY = 1</code>, <code>CONTROL</code> writes, and strict <code>ACCESS</code>-phase <code>PSLVERR</code> assertion on unaligned/unmapped/RO accesses.</div>
</div>

<h2>4.5 Pattern Generator (<code>pattern_generator.sv</code>) &amp; Data Checker (<code>data_checker.sv</code>)</h2>
<p>
<code>pattern_generator.sv</code> (67 lines, <code>wr_clk</code>) employs a 2-state FSM (<code>PG_IDLE</code> / <code>PG_RUN</code>) enforcing <code>wr_en = active &amp;&amp; enable &amp;&amp; !full</code>. Mode <code>0</code> outputs an incrementing binary counter; Mode <code>1</code> emits seed <code>8'hA5</code> first and advances on each accepted write via primitive Fibonacci LFSR polynomial <i>x</i><sup>8</sup> + <i>x</i><sup>6</sup> + <i>x</i><sup>5</sup> + <i>x</i><sup>4</sup> + 1 (<code>fb = lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]</code>, replicated for arbitrary <code>DATA_WIDTH</code>). Both data generation and <code>wr_count</code> freeze cleanly whenever <code>full == 1</code>.
</p>
<p>
<code>data_checker.sv</code> (77 lines, <code>rd_clk</code>, <code>PASS_MIN_COUNT = 256</code>) drives <code>rd_en = enable &amp;&amp; !empty</code> and pipelines <code>rd_valid_d1 &lt;= rd_en &amp;&amp; !empty</code> to match 1-cycle registered FIFO <code>dout</code>. Crucially (<code>A-06 / ISS-012</code>), comparison runs unconditionally whenever <code>rd_valid_d1 == 1</code>—even if <code>enable</code> drops mid-flight—so popped words are never lost. Mismatches increment 32-bit <code>error_count</code> and set sticky <code>test_fail</code>; <code>test_pass</code> asserts once <code>rd_count &ge; 256 &amp;&amp; error_count == 0 &amp;&amp; !test_fail</code>.
</p>

<h2>4.6 Top Integration (<code>top_module.sv</code>, 537 lines) &amp; <code>altpll_fifo.v</code></h2>
<p>
<code>top_module</code> integrates <code>altpll_fifo</code> (<code>CLOCK_50 50.000 MHz &rarr; wr_clk 100.000 MHz</code> via <code>2/1</code> and <code>rd_clk 37.037 MHz</code> via <code>20/27</code>), three PLL-lock-gated domain reset synchronizers, switch/key input synchronizers, and dual display CDC mechanisms into <code>CLOCK_50</code>: (1) two 4-phase toggle-handshake bridges for flags, occupancies, and <code>error_count</code>; and (2) an oversampled 8-bit registered Gray-code 2-FF bridge (<code>u_rd_cnt_sync</code>) for <code>HEX7:HEX6</code> (<code>dc_rd_count[7:0]</code>) eliminating the <code>20/27 ns</code> LCM harmonic skip (<code>ISS-013</code>).
</p>
<table>
  <thead>
    <tr><th style="width:22%;">DE2-115 I/O Group</th><th style="width:12%;">Width</th><th>Assigned Signals &amp; Hardware Behavior</th></tr>
  </thead>
  <tbody>
    <tr><td><code>CLOCK_50</code></td><td class="ctr">1</td><td><code>50.000 MHz</code> oscillator (<code>PIN_Y2</code>) driving <code>ALTPLL</code> and display domain (<code>CLKCTRL_G1</code>).</td></tr>
    <tr><td><code>KEY[3:0]</code></td><td class="ctr">4</td><td>Active-low keys: <code>KEY[0]</code> global reset; <code>KEY[1]</code> soft-clear; <code>KEY[3]</code> HEX freeze (<code>LEDR</code>/<code>LEDG</code> live); <code>KEY[2]</code> reserved.</td></tr>
    <tr><td><code>SW[17:0]</code></td><td class="ctr">18</td><td><code>SW[0]</code> enable; <code>SW[1]</code> mode (0=Counter, 1=LFSR); <code>SW[2]</code> read-stall (shows <code>full</code>); <code>SW[3]</code> ÷32 write-throttle (shows <code>empty</code>); <code>[17:4]</code> reserved.</td></tr>
    <tr><td><code>LEDR[17:0]</code></td><td class="ctr">18</td><td><code>[7:0] = {fail, pass, err_det, run, ae, af, empty, full}</code>; <code>LEDR[12:8] = wr_occupancy</code>; <code>LEDR[17:13] = rd_occupancy</code>.</td></tr>
    <tr><td><code>LEDG[8:0]</code></td><td class="ctr">9</td><td><code>[0]=pll_locked</code>, <code>[1]=test_pass</code>, <code>[2]=test_running</code>, <code>[3]=wr_hb</code>, <code>[4]=rd_hb</code> (÷32 toggle every 16 cyc), <code>[8:5]=4'b0000</code>.</td></tr>
    <tr><td><code>HEX7 .. HEX0</code></td><td class="ctr">56</td><td>Active-low 7-seg byte pairs: <code>HEX7:6 = rd_count[7:0]</code>, <code>HEX5:4 = rd_occupancy</code>, <code>HEX3:2 = wr_occupancy</code>, <code>HEX1:0 = error_count[7:0]</code>.</td></tr>
  </tbody>
</table>

<div class="figure-box wave">
  <img src="__W_TOP__" alt="tb_top waveform"/>
  <div class="figure-cap"><strong>Figure 4-5:</strong> DE2-115 Top-Level Integration Waveform (<code>tb_top.vcd</code>) — Verifies <code>pll_locked</code> assertion in <code>6 CLOCK_50</code> cycles, synchronized <code>wr_clk</code>/<code>rd_clk</code> streaming, and real-time updates across <code>LEDR</code> flags, <code>LEDG</code> heartbeats, and 7-segment buses (<code>HEX6</code>, <code>HEX0</code>) with 0 errors.</div>
</div>

<!-- ======================================================================= -->
<!-- CHAPTER 5                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">5.</span> Verification Strategy &amp; Simulation Results</h1>

<h2>5.1 Dual-Tool Flow, Scoreboards &amp; Assertions (<code>ISS-001</code>)</h2>
<p>
Dynamic simulations executed in <strong>Icarus Verilog 12.0</strong> (<code>iverilog -g2012 -Wall</code> + <code>vvp</code>) linked with Quartus's official <code>altera_mf.v</code> library for <code>altpll</code> behavioral modeling. Because Questa <code>vsim.exe</code> encountered a local host NIC license mismatch (<code>ISS-001</code>), Questa <code>vlog.exe -sv +define+SVA</code> and <code>vlog.exe -sv -lint</code> verified SystemVerilog compliance and concurrent SVA blocks (<code>0</code> errors, <code>0</code> warnings), while Icarus Verilog executed full procedural clocked equivalents inside <code>always @(posedge clk)</code> blocks across every testbench.
</p>
<p>
All testbenches enforce: (1) independent reference queue scoreboards (<code>expected_q[$]</code>) pushing on <code>wr_en &amp;&amp; !full</code> and comparing on 1-cycle delayed <code>rd_valid_d1</code> with clean drain checks (<code>q_rem == 0</code>), (2) realistic clocked assertions checking accepted gating without artificially banning <code>wr_en</code> on <code>full</code> or <code>rd_en</code> on <code>empty</code>, and (3) a strict zero-warning compilation gate (<code>$WarnCount -eq 0</code>) with zero leftover <code>.vvp</code> binaries.
</p>

<h2>5.2 Unit &amp; Integration Testbench Results (<code>4 / 4 TEST PASSED</code>)</h2>

<h3>5.2.1 Synchronous FIFO Unit Verification (<code>tb_sync_fifo.sv</code>, 1,304 lines, 42 Checks)</h3>
<table>
  <thead>
    <tr><th>Config ID</th><th>Parameters (<code>DW&times;DEPTH, AF/AE</code>)</th><th>Seed</th><th>Directed (<code>TC01–12</code>)</th><th class="num">Random <code>wr/rd</code></th><th class="num">Total Random</th><th class="num">Sim Cycles</th><th class="num">Errors</th></tr>
  </thead>
  <tbody>
    <tr><td><code>CFG0_DEFAULT_8x16</code></td><td><code>8 &times; 16</code>, <code>AF=14, AE=2</code></td><td><code>0x20260701</code></td><td><code>12 / 12 PASS</code></td><td class="num"><code>5,008 / 5,008</code></td><td class="num"><code>10,016</code></td><td class="num"><code>15,590</code></td><td class="num"><code>0</code></td></tr>
    <tr><td><code>CFG1_NPOT_8x6</code></td><td><code>8 &times; 6</code>, <code>AF=5, AE=1</code></td><td><code>0x20271610</code></td><td><code>12 / 12 PASS</code></td><td class="num"><code>1,251 / 1,251</code></td><td class="num"><code>2,502</code></td><td class="num"><code>4,201</code></td><td class="num"><code>0</code></td></tr>
    <tr><td><code>CFG2_NPOT_8x10</code></td><td><code>8 &times; 10</code>, <code>AF=8, AE=2</code></td><td><code>0x20242523</code></td><td><code>12 / 12 PASS</code></td><td class="num"><code>1,255 / 1,255</code></td><td class="num"><code>2,510</code></td><td class="num"><code>3,971</code></td><td class="num"><code>0</code></td></tr>
    <tr><td><code>CFG3_WIDE_32x8</code></td><td><code>32 &times; 8</code>, <code>AF=6, AE=2</code></td><td><code>0x20253432</code></td><td><code>12 / 12 PASS</code></td><td class="num"><code>1,254 / 1,254</code></td><td class="num"><code>2,508</code></td><td class="num"><code>3,792</code></td><td class="num"><code>0</code></td></tr>
    <tr><td><strong>Total</strong></td><td><strong>4 Parameterizations</strong></td><td>—</td><td><strong><code>48 / 48 PASS</code></strong></td><td class="num"><strong><code>8,768 / 8,768</code></strong></td><td class="num"><strong><code>17,536</code></strong></td><td class="num"><strong><code>27,554</code></strong></td><td class="num"><strong><code>0</code></strong></td></tr>
  </tbody>
</table>
<p>
Across all four configurations, <strong><code>16 / 16 (100.0%)</code></strong> functional coverage bins were hit: <code>wr_accepted=9,493</code>, <code>rd_accepted=9,477</code>, <code>sim_rw_mid=4,822</code>, <code>sim_rw_empty=810</code>, <code>sim_rw_full=711</code>, <code>overflow_blocked=4,455</code>, <code>underflow_blocked=4,123</code>, <code>full_hit=7,377</code>, <code>empty_hit=6,777</code>, <code>almost_full_rise/fall=325/325</code>, <code>almost_empty_rise/fall=262/266</code>, <code>wr_ptr_wrap/rd_ptr_wrap=865/865</code>, and <code>mid_op_reset_recovery=4</code>.
</p>

<h3>5.2.2 Asynchronous FIFO Unit Verification (<code>tb_async_fifo.sv</code>, 973 lines, 41 Checks)</h3>
<table>
  <thead>
    <tr><th>Test / Profile</th><th>Clock Ratio (<code>wr_clk</code> vs. <code>rd_clk</code>)</th><th class="num">Accepted Writes</th><th class="num">Accepted Reads</th><th>Status</th></tr>
  </thead>
  <tbody>
    <tr><td><code>ATC01</code>–<code>ATC04</code></td><td>Directed reset, staggered releases, mid-op reset, thresholds, 80-txn wrap</td><td class="num"><code>130</code></td><td class="num"><code>126</code> (<code>4</code> rst-flushed)</td><td><span class="badge b-pass">PASS (0 err)</span></td></tr>
    <tr><td><code>ATC05-P0</code></td><td><code>100.0 MHz</code> wr vs. <code>37.037 MHz</code> rd (fast wr / slow rd)</td><td class="num"><code>10,000</code></td><td class="num"><code>10,000</code></td><td><span class="badge b-pass">PASS (0 err)</span></td></tr>
    <tr><td><code>ATC05-P1</code></td><td><code>37.037 MHz</code> wr vs. <code>100.0 MHz</code> rd (slow wr / fast rd)</td><td class="num"><code>10,000</code></td><td class="num"><code>10,000</code></td><td><span class="badge b-pass">PASS (0 err)</span></td></tr>
    <tr><td><code>ATC05-P2</code></td><td><code>100.0 MHz</code> wr vs. <code>97.0 MHz</code> rd (plesiochronous drift)</td><td class="num"><code>10,000</code></td><td class="num"><code>10,000</code></td><td><span class="badge b-pass">PASS (0 err)</span></td></tr>
    <tr><td><code>ATC05-P3</code></td><td><code>100.0 MHz</code> wr vs. <code>100.0 MHz</code> rd (<code>+3.3 ns</code> phase shift)</td><td class="num"><code>10,000</code></td><td class="num"><code>10,000</code></td><td><span class="badge b-pass">PASS (0 err)</span></td></tr>
    <tr><td><strong>Total / Coverage</strong></td><td><code>full=62,495</code>, <code>empty=60,861</code>, <code>af=84,545</code>, <code>ae=82,371</code>, <code>ovf=50,618</code>, <code>udf=49,275</code>, <code>wraps=2,507</code></td><td class="num"><strong><code>40,130</code></strong></td><td class="num"><strong><code>40,126</code></strong></td><td><span class="badge b-pass">TEST PASSED</span></td></tr>
  </tbody>
</table>

<h3>5.2.3 APB4 Slave Verification (<code>tb_apb_fifo_slave.sv</code>, 1,728 lines) &amp; Top Integration (<code>tb_top.sv</code>, 604 lines)</h3>
<ul>
  <li><strong><code>tb_apb_fifo_slave</code> (<code>SEED=0x20261125</code>):</strong> Verified across <code>CFG0_DEFAULT_8x16</code> (<code>FIFO_INFO=0x07011008</code>, <code>12,808</code> FIFO / <code>3,067</code> APB txns) and <code>CFG1_PARAM_32x32</code> (<code>FIFO_INFO=0x07012020</code>, <code>4,544</code> FIFO / <code>1,183</code> APB txns), totaling <strong><code>17,352</code> FIFO operations</strong> and <strong><code>4,250</code> APB4 transactions</strong> (<code>3,305</code> IDLE-gap, <code>943</code> back-to-back, <code>2</code> aborted SETUP, unaligned/unmapped/RO <code>PSLVERR</code>, Cycle-1 <code>0xA</code> with stopped/reset async clocks, and <code>0x18</code>/<code>0x20</code> CDC checks), hitting <strong><code>20 / 20 (100.0%)</code></strong> coverage bins with <code>0</code> errors.</li>
  <li><strong>M4 Challenger Isolated Probes (<code>6 / 6</code> PASS, <code>0</code> RTL Defects):</strong> Validated 256-address exhaustive R/W sweep, Cycle-1 <code>ASYNC_STATUS=0xA</code> under <code>1/2/5/20</code>-cycle reset skew, extreme <code>200/11 MHz</code> &amp; <code>11/133 MHz</code> toggle-handshake snapshots (<code>1,031</code> wr / <code>747</code> rd snapshots), and Questa <code>vlog -sv -lint</code> clean.</li>
  <li><strong><code>tb_top.sv</code> (<code>TOP01</code>–<code>TOP04</code>):</strong> Locked <code>altpll_fifo</code> in <strong><code>6 CLOCK_50 cycles</code></strong>, verified <code>1,059</code> Counter words + <code>1,059</code> LFSR words (<code>2,118</code> checked words, <code>wr=2,180</code> / <code>rd=2,165</code> / <code>15</code> reset-flushed / <code>q_rem=0</code>), exercised <code>SW[2]</code> stall, <code>SW[3]</code> throttle, <code>KEY[3]</code> freeze, <code>KEY[1]</code> soft-clear, <code>KEY[0]</code> override, and observed all <code>16</code> hex digits (<code>0..F</code>) on <code>HEX6</code> (<strong><code>12 / 12 = 100.0%</code></strong> bins, <code>0</code> errors).</li>
</ul>

<h2>5.3 Opaque-Box 5-Tier E2E Suite (<code>190 / 190 PASS</code>, <code>0</code> Warnings)</h2>
<p>
Complementing white-box unit tests, <code>testbench/e2e/</code> implements a strictly <strong>opaque-box, port-only</strong> verification suite (<code>0</code> internal DUT hierarchical probes across <code>tier1</code>–<code>tier5</code>), driven by <code>run_e2e.ps1 -Wave</code> at default <code>Seed=20261125</code>. Multi-seed robustness was independently confirmed across <code>Seed = 1, 42, 999999</code> for Tiers 1–4 (<code>528 / 528 PASS</code>) and <code>Seed = 1, 42, 999999, 20261125</code> for Tier 5 (<code>14 / 14 PASS</code> on every seed), alongside a <strong><code>CLEAN</code></strong> Whole-Project Forensic Auditor verdict.
</p>

<table>
  <thead>
    <tr><th style="width:6%;">Tier</th><th style="width:20%;">Suite File</th><th class="num" style="width:8%;">Lines</th><th style="width:10%;">Passed</th><th class="num" style="width:12%;">Checks / <code>assert</code></th><th>Scope &amp; Key Verification Coverage</th></tr>
  </thead>
  <tbody>
    <tr><td class="ctr"><strong>T1</strong></td><td><code>tier1_feature_e2e.sv</code></td><td class="num">1,937</td><td><code>75 / 75</code></td><td class="num"><code>212 / 18</code></td><td>Happy-path equivalence across <code>F02</code>–<code>F16</code> (5 tests/group); hardened <code>T1_F15_03</code> (<code>pg_wr_en === 1'b0</code> on <code>full=1</code>).</td></tr>
    <tr><td class="ctr"><strong>T2</strong></td><td><code>tier2_boundary_e2e.sv</code></td><td class="num">1,697</td><td><code>75 / 75</code></td><td class="num"><code>167 / 20</code></td><td>Boundary, negative APB rejection, <code>HEX6</code> 1,500-cyc sweep, mid-flight <code>data_checker</code> disable (<code>rd_valid_d1</code>), asymmetric resets.</td></tr>
    <tr><td class="ctr"><strong>T3</strong></td><td><code>tier3_pairwise_e2e.sv</code></td><td class="num">595</td><td><code>18 / 18</code></td><td class="num"><code>52 / 0</code></td><td>Pairwise combinatorial interactions (<code>T3_PW_01</code>–<code>18</code>) across widths, depths, thresholds, clock ratios, APB polling.</td></tr>
    <tr><td class="ctr"><strong>T4</strong></td><td><code>tier4_workload_e2e.sv</code></td><td class="num">620</td><td><code>8 / 8</code></td><td class="num"><code>58 / 3</code></td><td>50-packet bursts, 16b sensor+APB, 3-fault recovery, DE2-115 demos, 5k-cyc SoC run (<code>wr_hb=50, rd_hb=19, hex=297</code>).</td></tr>
    <tr><td class="ctr"><strong>T5</strong></td><td><code>tier5_adversarial_e2e.sv</code></td><td class="num">1,613</td><td><code>14 / 14</code></td><td class="num"><code>172 / 25</code></td><td>White-box-informed adversarial stress (<code>T5_ADV_01</code>–<code>14</code>): odd NPOT, 20:1/1:20 ratios, beat drift, 0-ps edges, rollover.</td></tr>
    <tr><td class="ctr"><strong>ALL</strong></td><td><strong>5 Tiers + <code>e2e_common</code> + <code>run_e2e</code></strong></td><td class="num"><strong>6,926</strong></td><td><strong><code>190 / 190</code></strong></td><td class="num"><strong><code>661 / 66</code></strong></td><td><strong>0 compile warnings, 0 errors, 0 internal probes, 9 logs + 9 VCDs regenerated 2026-11-26.</strong></td></tr>
  </tbody>
</table>

<div class="figure-box">
  <img src="__C_E2E__" alt="E2E Suite Breakdown Chart"/>
  <div class="figure-cap"><strong>Figure 5-1:</strong> 5-Tier Opaque-Box E2E Suite Distribution — <code>190 / 190</code> Tests Passed and <code>661</code> Explicit Assertions Executed with Zero Compiler Warnings.</div>
</div>

<h2>5.4 Tier 5 Adversarial Stress &amp; Fresh Log / VCD Inventory</h2>
<table>
  <thead>
    <tr><th style="width:12%;">ID</th><th style="width:16%;">Target Module</th><th>Adversarial Scenario Summary (Opaque-Box Port Stimulus Only)</th></tr>
  </thead>
  <tbody>
    <tr><td><code>T5_ADV_01</code></td><td><code>sync_fifo</code></td><td>Odd non-pow2 <code>(5,3,3,0)</code> &amp; <code>(24,255,250,5)</code>: full, overflow, sim R/W, drain, underflow, <code>650+700</code>-cyc random stress.</td></tr>
    <tr><td><code>T5_ADV_02</code></td><td><code>async_fifo</code></td><td>Minimum pow2 <code>(8,4,4,0)</code> under <code>20:1</code>, <code>1:20</code>, <code>5.0 vs 5.03 ns</code> beat drift, and <code>0 ps</code> coincident clock edges (<code>&ge;1,000</code> txns).</td></tr>
    <tr><td><code>T5_ADV_03–04</code></td><td><code>async_fifo</code> / <code>sync</code></td><td>Mid-op dual reset + 15-cyc staggered releases; <code>(64,5)</code> walking-1/checkerboard 5-cyc latency &amp; zero async reset leak.</td></tr>
    <tr><td><code>T5_ADV_05–08</code></td><td><code>apb_fifo_slave</code></td><td><code>(12,2)</code> 256B sweep; continuous <code>PSEL=1</code>, aborted SETUP, mid-ACCESS <code>PRESETn=0</code>; staggered resets; slow-PCLK <code>error_count 1..300</code>.</td></tr>
    <tr><td><code>T5_ADV_09–11</code></td><td><code>PG &rarr; AF &rarr; DC</code></td><td><code>1b</code> &amp; <code>32b</code> chains with MSB/LSB faults; 1-cyc enable, alternating full, <code>PASS_MIN_COUNT=16</code> boundary; APB <code>soft_reset</code> recovery.</td></tr>
    <tr><td><code>T5_ADV_12–14</code></td><td><code>top_module</code></td><td><code>SW[1]</code> mid-run fault + <code>KEY[1]</code> recovery; 750-cyc <code>SW[17:4]/KEY[2]</code> invariance + <code>0x7F&rarr;0x80</code>/<code>0xFF&rarr;0x00</code>; <code>KEY[3]+KEY[1]</code> freeze/clear.</td></tr>
  </tbody>
</table>

<table>
  <thead>
    <tr><th>Suite / Tier</th><th>Log Artifact</th><th class="num">Log (B)</th><th>Waveform Artifact</th><th class="num">VCD (B)</th><th>Timestamp (Local)</th></tr>
  </thead>
  <tbody>
    <tr><td>Unit: <code>tb_sync_fifo</code></td><td><code>testbench/logs/tb_sync_fifo.log</code></td><td class="num">5,071</td><td><code>testbench/waves/tb_sync_fifo.vcd</code></td><td class="num">31,016,797</td><td>2026-11-26 10:12:52</td></tr>
    <tr><td>Unit: <code>tb_async_fifo</code></td><td><code>testbench/logs/tb_async_fifo.log</code></td><td class="num">2,408</td><td><code>testbench/waves/tb_async_fifo.vcd</code></td><td class="num">42,741,403</td><td>2026-11-26 10:13:00</td></tr>
    <tr><td>Unit: <code>tb_apb_fifo_slave</code></td><td><code>testbench/logs/tb_apb_fifo_slave.log</code></td><td class="num">4,209</td><td><code>testbench/waves/tb_apb_fifo_slave.vcd</code></td><td class="num">28,247,364</td><td>2026-11-26 10:13:02</td></tr>
    <tr><td>Integ: <code>tb_top</code></td><td><code>testbench/logs/tb_top.log</code></td><td class="num">1,610</td><td><code>testbench/waves/tb_top.vcd</code></td><td class="num">62,248,883</td><td>2026-11-26 10:13:13</td></tr>
    <tr><td>E2E Tiers 1–5</td><td><code>testbench/logs/tier[1..5]_*.log</code></td><td class="num">16,140</td><td><code>testbench/waves/tier[1..5]_*.vcd</code></td><td class="num">414,910,635</td><td>2026-11-26 10:13:29–14:39</td></tr>
  </tbody>
</table>

<!-- ======================================================================= -->
<!-- CHAPTER 6                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">6.</span> Terasic DE2-115 FPGA Implementation &amp; Timing Closure</h1>

<h2>6.1 Quartus Project, ALTPLL &amp; <code>HEX3</code> Mixed-Bank Solution (<code>106 / 106</code> Pins)</h2>
<p>
The Quartus project under <code>fpga/</code> (<code>topic7_fifo_de2_115.qpf</code>, <code>.qsf</code>, <code>.sdc</code>, <code>constraints/DE2_115.qsf_assignments.tcl</code>, <code>ip/altpll_fifo.v</code>) targets Cyclone IV E <code>EP4CE115F29C7</code> (resolved from lead-free ordering suffix <code>EP4CE115F29C7N</code> per <code>AGENTS.md</code> Rule 8) using <strong>Quartus Prime <code>24.1std.0 Build 1077 03/04/2025 SC Lite Edition</code></strong> with zero Xilinx/Vivado files. Cross-checking <code>fpga/output_files/topic7_fifo_de2_115.pin</code> against <code>DE2_115_pin_assignments.csv</code> confirmed <strong><code>106 / 106</code></strong> exact pin and I/O standard matches (<code>34</code> pins at <code>3.3-V LVTTL</code>, <code>72</code> pins at <code>2.5 V</code>).
</p>
<p>
Crucially, Phase 0 inspection (<code>ISS-003</code>) discovered a board-level voltage split across <code>HEX3</code>: <code>HEX3[1:0]</code> connect to FPGA Bank 5 (<code>2.5 V</code>), whereas <code>HEX3[6:2]</code> connect to Bank 4 (<code>3.3-V LVTTL</code>). Assigning a bus-wide wildcard fails Fitter bank checks; per-pin assignments in <code>DE2_115.qsf_assignments.tcl</code> resolve this cleanly:
</p>
<table>
  <thead>
    <tr><th>Signal Group / Segment</th><th>FPGA Pin(s) / Width</th><th>Direction</th><th>I/O Bank(s)</th><th>Verified <code>IO_STANDARD</code></th><th>Audit vs. CSV</th></tr>
  </thead>
  <tbody>
    <tr><td><code>CLOCK_50</code></td><td><code>PIN_Y2</code> (1)</td><td>Input</td><td>Bank 2</td><td><code>3.3-V LVTTL</code></td><td>1 / 1 Exact Match</td></tr>
    <tr><td><code>KEY[3:0]</code> &amp; <code>SW[17:0]</code></td><td>22 user pins</td><td>Input</td><td>Banks 4, 5, 6</td><td><code>2.5 V</code></td><td>22 / 22 Exact Match</td></tr>
    <tr><td><code>LEDR[17:0]</code> &amp; <code>LEDG[8:0]</code></td><td>27 user pins</td><td>Output</td><td>Banks 4, 5, 6, 7, 8</td><td><code>2.5 V</code></td><td>27 / 27 Exact Match</td></tr>
    <tr><td><code>HEX0[6:0] .. HEX2[6:0]</code></td><td>21 user pins</td><td>Output</td><td>Banks 6, 7</td><td><code>2.5 V</code></td><td>21 / 21 Exact Match</td></tr>
    <tr><td><strong><code>HEX3[1:0]</code></strong> (Bank 5 Split)</td><td><code>PIN_V21</code>, <code>PIN_U21</code> (2)</td><td>Output</td><td>Bank 5</td><td><strong><code>2.5 V</code></strong></td><td>2 / 2 Exact Match</td></tr>
    <tr><td><strong><code>HEX3[6:2]</code></strong> (Bank 4 Split)</td><td><code>AB20, AA21, AD24, AF23, Y19</code> (5)</td><td>Output</td><td>Bank 4</td><td><strong><code>3.3-V LVTTL</code></strong></td><td>5 / 5 Exact Match</td></tr>
    <tr><td><code>HEX4[6:0] .. HEX7[6:0]</code></td><td>28 user pins</td><td>Output</td><td>Bank 8</td><td><code>3.3-V LVTTL</code></td><td>28 / 28 Exact Match</td></tr>
  </tbody>
</table>

<h2>6.2 Synthesis &amp; Per-Entity Fitter Utilization</h2>
<p>
Running <code>quartus_fit</code> (<code>run_prerequisites: true</code>, <code>duration_s = 47.89</code>) exited with <strong><code>return_code = 0</code></strong>, <code>0</code> errors, <code>0</code> critical warnings, and <code>4</code> benign informational warnings (<code>18236</code>, <code>292013</code>, <code>15714</code>, <code>169177</code>).
</p>
<table>
  <thead>
    <tr><th>Hierarchy Node / Resource</th><th class="num">Map (Pre-Fit)</th><th class="num">Fit Logic Cells (Self)</th><th class="num">Dedicated Regs (Self)</th><th class="num">Memory / M9K</th><th>Physical Mapping &amp; Role</th></tr>
  </thead>
  <tbody>
    <tr><td><strong><code>|top_module</code> (Total Device)</strong></td><td class="num">420 LEs</td><td class="num"><strong>389 / 114,480 (&lt;1%)</strong> (134)</td><td class="num"><strong>318 / 114,480 (&lt;1%)</strong> (102)</td><td class="num"><strong>128 bits / 1 M9K</strong></td><td>279 comb funcs, 106/529 pins (20%), 4 GCLKs</td></tr>
    <tr><td><code>|top_module|async_fifo:u_af</code></td><td class="num">—</td><td class="num">83 (63)</td><td class="num">71 (51)</td><td class="num">128 bits / 1 M9K</td><td><code>altsyncram</code> at <code>M9K_X78_Y23_N0</code> + 20 sync FFs</td></tr>
    <tr><td><code>|top_module|data_checker:u_dc</code></td><td class="num">—</td><td class="num">111 (111)</td><td class="num">75 (75)</td><td class="num">0 / 0</td><td><code>rd_valid_d1</code>, LFSR/counter check, 32b error cnt</td></tr>
    <tr><td><code>|top_module|pattern_generator:u_pg</code></td><td class="num">—</td><td class="num">26 (26)</td><td class="num">17 (17)</td><td class="num">0 / 0</td><td><code>PG_IDLE/RUN</code>, counter + <code>8'hA5</code> LFSR</td></tr>
    <tr><td><code>|top_module|altpll_fifo:u_pll</code></td><td class="num">1 PLL</td><td class="num">2 (0)</td><td class="num">1 (0)</td><td class="num">0 / 0</td><td><code>PLL_1</code> (<code>100.0 MHz</code> + <code>37.037 MHz</code>, 1/4 PLL)</td></tr>
    <tr><td>Synchronizer Instances (<code>20</code> chains)</td><td class="num">—</td><td class="num">52 (52)</td><td class="num">52 (52)</td><td class="num">0 / 0</td><td><code>u_rd_cnt_sync</code> (16), switches (12), 12x 1b syncs (24)</td></tr>
  </tbody>
</table>

<h2>6.3 Targeted SDC Policy &amp; Multi-Corner STA Results</h2>
<p>
Rather than disabling all cross-domain checks with a blanket <code>set_clock_groups -asynchronous</code>—which leaves Gray pointer skew unchecked—<code>fpga/topic7_fifo_de2_115.sdc</code> constrains stage-0 Gray inputs with <code>set_max_delay</code> (<code>10.0/20.0 ns</code>), <code>set_false_path -hold</code>, and <code>set_max_skew</code> (<code>4.000 ns</code> on FIFO pointers, <code>6.000 ns</code> on <code>HEX7:HEX6</code>), keeping all intra-domain and <code>sync_pipe[0] &rarr; sync_pipe[1]</code> paths strictly timed (<code>0</code> ignored SDC filters). In <code>.sta.rpt</code>, the 5-bit <code>wr_gray</code> arrival delays span <code>1.129 ns</code> to <code>1.449 ns</code> (<strong><code>0.320 ns</code></strong> skew vs. <code>4.000 ns</code> budget).
</p>
<table>
  <thead>
    <tr><th>Clock Domain / PVT Corner</th><th>Target Freq</th><th>Slow 85C Fmax (Restr.)</th><th>Slow 0C Fmax</th><th>Worst Setup (Slow 85C)</th><th>Worst Hold (Fast 0C)</th><th>Recovery / Removal / MPW</th></tr>
  </thead>
  <tbody>
    <tr><td><code>CLOCK_50</code></td><td><code>50.000 MHz</code></td><td><code>311.14 MHz</code> (<code>250</code> I/O)</td><td><code>342.11 MHz</code></td><td class="num"><code>+11.301 ns</code></td><td class="num"><code>+0.183 ns</code></td><td class="num"><code>+17.193 / +0.558 / +9.242</code></td></tr>
    <tr><td><code>wr_clk</code> (<code>pll1|clk[0]</code>)</td><td><code>100.000 MHz</code></td><td><strong><code>222.87 MHz</code></strong> (&gt;2.2&times;)</td><td><code>248.51 MHz</code></td><td class="num"><strong><code>+5.202 ns</code></strong></td><td class="num"><strong><code>+0.164 ns</code></strong></td><td class="num"><code>+7.103 / +0.564 / +4.690</code></td></tr>
    <tr><td><code>rd_clk</code> (<code>pll1|clk[1]</code>)</td><td><code>37.037 MHz</code></td><td><strong><code>206.78 MHz</code></strong> (&gt;5.5&times;)</td><td><code>228.26 MHz</code></td><td class="num"><code>+8.342 ns</code></td><td class="num"><code>+0.175 ns</code></td><td class="num"><code>+23.445 / +0.470 / +13.186</code></td></tr>
  </tbody>
</table>

<div class="figure-box">
  <img src="__C_STA__" alt="Multi-Corner STA Chart"/>
  <div class="figure-cap"><strong>Figure 6-1:</strong> Multi-Corner TimeQuest Static Timing Closure — Over 2&times; Frequency Headroom, <code>TNS = 0.000 ns</code>, Zero Unconstrained Paths (6/6 Categories), 20 Recognized Synchronizer Chains, and Observed Typical Design MTBF = <code>1e+09 years</code> (<code>Worst Settling Time = 9.116 ns</code>).</div>
</div>

<h2>6.4 Bitstream Assembly (<code>.sof</code>) &amp; Full Flow Summary</h2>
<p>
Following MCP timing closure, the full Quartus Prime compilation flow (<code>Analysis &amp; Synthesis</code>, <code>Partition Merge</code>, <code>Fitter</code>, <code>Assembler</code>, <code>Timing Analyzer</code>, and <code>EDA Netlist Writer</code>) executed cleanly in <strong><code>00:00:27</code></strong> with <strong><code>0</code> errors</strong> (<code>topic7_fifo_de2_115.flow.rpt</code>):
</p>
<ul>
  <li><strong>Assembler Output (<code>topic7_fifo_de2_115.asm.rpt</code>):</strong> <code>quartus_asm</code> completed in <code>2 s</code> (<code>0</code> errors, <code>1</code> warning <code>18236</code>), generating <code>fpga/output_files/topic7_fifo_de2_115.sof</code> (<strong><code>3,541,772</code> bytes</strong>, JTAG usercode / checksum <strong><code>0x005A11BF</code></strong>).</li>
  <li><strong>USB-Blaster Programming:</strong> The <code>.sof</code> image was downloaded to the physical Terasic DE2-115 (<code>Cyclone IV E EP4CE115F29C7</code>) via USB-Blaster JTAG for complete on-board functional verification. <em>(Optional SignalTap II <code>.stp</code> capture was not performed; observability is provided by <code>18</code> LEDRs, <code>9</code> LEDGs, <code>8</code> 7-segment HEX displays, and cycle-accurate <code>tb_top.vcd</code>.)</em></li>
</ul>

<h2>6.5 Physical Terasic DE2-115 Hardware Verification (Scenarios 1–7)</h2>
<p>
All seven hardware test scenarios defined for the DE2-115 demonstration suite (<code>c:/Users/ADMIN/Documents/DSD/demo/kịch bản 1..7</code>) were executed sequentially on physical silicon and photo-documented. Table 6-1 summarizes the stimulus and verified board response across all 7 scenarios, followed by the chronological hardware photographs (Figures 6-2 through 6-8).
</p>

<table>
  <thead>
    <tr><th style="width:11%;">Scenario</th><th style="width:20%;">Board Controls (<code>SW</code>/<code>KEY</code>)</th><th style="width:36%;">Observed LEDs (<code>LEDR</code> / <code>LEDG</code>)</th><th>Observed <code>HEX7:0</code> &amp; Verdict</th></tr>
  </thead>
  <tbody>
    <tr><td><strong>Scenario 1</strong></td><td><code>SW[3:0]=0000</code> (Idle)</td><td><code>LEDG[0,3,4]=1</code> (lock+HBs); <code>LEDR[1,3]=1</code> (<code>empty</code>, <code>ae</code>)</td><td><code>HEX7:0 = 00_00_0000</code> <span class="badge b-pass">PASS</span></td></tr>
    <tr><td><strong>Scenario 2</strong></td><td><code>SW[0]=1</code> (Counter Run)</td><td><code>LEDR[0,2,4,6]=1</code> (<code>full,af,run,PASS</code>); <code>LEDG[1]=1</code></td><td><code>HEX7:6</code> counting; <code>HEX1:0 = 00</code> <span class="badge b-pass">PASS</span></td></tr>
    <tr><td><strong>Scenario 3</strong></td><td><code>SW[0]=1</code>, Hold <code>KEY[3]=0</code></td><td><code>LEDR[6]=1</code>, <code>LEDR[4]=1</code>, <code>LEDG[0..4]</code> live</td><td><code>HEX7:6 = 55 / 04 / E0</code>; <code>HEX3:2 = 10 / 0F</code> <span class="badge b-pass">PASS</span></td></tr>
    <tr><td><strong>Scenario 4</strong></td><td><code>SW[1:0]=2'b11</code> (LFSR)</td><td><code>LEDR[4,6]=1</code>, <code>LEDG[1]=1</code> (<code>PASS</code>); <code>LEDR[5,7]=0</code></td><td><code>HEX7:6</code> streaming; <code>HEX1:0 = 00</code> <span class="badge b-pass">PASS</span></td></tr>
    <tr><td><strong>Scenario 5</strong></td><td><code>SW[2]=1</code> (Read-Stall) &amp; Rel</td><td><code>LEDR[0,2,6,12,17]=1</code> (<code>full,af,PASS</code>, <code>occ=16</code>)</td><td><code>HEX7:6=A7</code>; <code>HEX5:4=10</code>; <code>HEX3:2=10</code> <span class="badge b-pass">PASS</span></td></tr>
    <tr><td><strong>Scenario 6</strong></td><td><code>SW[3]=1</code> (Wr-Throttle) &amp; Rel</td><td><code>LEDR[1,3,4,6]=1</code> (<code>empty,ae,run,PASS</code>); bars=0</td><td><code>HEX5:4=00</code>; <code>HEX3:2=00</code>; <code>HEX1:0=00</code> <span class="badge b-pass">PASS</span></td></tr>
    <tr><td><strong>Scenario 7</strong></td><td><code>SW[1]</code> Fault &rarr; <code>KEY[1]=0</code></td><td>Fault: <code>LEDR[5,7]=1</code>, <code>LEDR[6]/LEDG[1]=0</code> &rarr; Cleared</td><td>Fault: <code>HEX1:0=59</code> (89) &rarr; Reset <code>00</code> <span class="badge b-pass">PASS</span></td></tr>
  </tbody>
</table>

<!-- Scenario 1 -->
<div class="scenario-card pass">
  <div class="scenario-hdr">
    <div class="scenario-title">Scenario 1 (<code>kịch bản 1</code>): Power-On / Idle Empty Baseline (<code>SW[3:0] = 0000</code>)</div>
    <span class="badge b-pass">SILICON VERIFIED</span>
  </div>
  <div class="scenario-split">
    <div>
      <ul>
        <li><strong>Control Setup:</strong> All slide switches <code>SW[3:0]</code> set DOWN (<code>0</code>); <code>KEY[0]</code> released so <code>altpll_fifo</code> locks cleanly.</li>
        <li><strong>Observed LEDs:</strong> <code>LEDG[0]=1</code> (<code>pll_locked</code>) and <code>LEDG[3:4]=11</code> (100 MHz <code>wr_clk</code> &amp; 37.037 MHz <code>rd_clk</code> heartbeats active). <code>LEDR[1]=1</code> (<code>empty</code>) and <code>LEDR[3]=1</code> (<code>almost_empty</code>).</li>
        <li><strong>Observed 7-Segment:</strong> All four byte pairs rest at <code>HEX7:6 = 00</code>, <code>HEX5:4 = 00</code>, <code>HEX3:2 = 00</code>, <code>HEX1:0 = 00</code>.</li>
      </ul>
    </div>
    <div class="photo-frame">
      <img src="__KB1_0__" alt="Scenario 1 DE2-115 Idle Empty"/>
      <div class="photo-cap"><strong>Figure 6-2:</strong> Scenario 1 — Idle empty baseline with PLL locked (<code>LEDG[0]</code>) and <code>empty/almost_empty</code> (<code>LEDR[1,3]</code>).</div>
    </div>
  </div>
</div>

<!-- Scenario 2 -->
<div class="scenario-card pass">
  <div class="scenario-hdr">
    <div class="scenario-title">Scenario 2 (<code>kịch bản 2</code>): Continuous Counter Mode Streaming &amp; Self-Test PASS (<code>SW[0] = 1</code>)</div>
    <span class="badge b-pass">SILICON VERIFIED</span>
  </div>
  <div class="scenario-split">
    <div>
      <ul>
        <li><strong>Control Setup:</strong> <code>SW[0] = 1</code> (enable UP), <code>SW[1] = 0</code> (incrementing binary counter mode).</li>
        <li><strong>Dual-Clock Flow:</strong> Because <code>wr_clk</code> (<code>100 MHz</code>) outpaces <code>rd_clk</code> (<code>37.037 MHz</code>), the async FIFO operates full-speed under continuous backpressure.</li>
        <li><strong>Observed Indicators:</strong> <code>LEDR[0]=1</code> (<code>full</code>), <code>LEDR[2]=1</code> (<code>almost_full</code>), <code>LEDR[4]=1</code> (<code>running</code>), <strong><code>LEDR[6]=1</code></strong> &amp; <strong><code>LEDG[1]=1</code> (<code>test_pass</code>)</strong>, occupancy bars active on <code>LEDR[17:8]</code>, <code>HEX7:6</code> counting rapidly, and <strong><code>HEX1:0 = 00</code> (0 errors)</strong>.</li>
      </ul>
    </div>
    <div class="photo-frame">
      <img src="__KB2_0__" alt="Scenario 2 DE2-115 Counter Mode PASS"/>
      <div class="photo-cap"><strong>Figure 6-3:</strong> Scenario 2 — Continuous Counter streaming passing <code>&ge;256</code> words with <code>LEDR[6]/LEDG[1] = 1</code> and <code>HEX1:0 = 00</code>.</div>
    </div>
  </div>
</div>

<!-- Scenario 3 -->
<div class="scenario-card pass">
  <div class="scenario-hdr">
    <div class="scenario-title">Scenario 3 (<code>kịch bản 3</code>): Live 7-Segment Display Freeze (<code>SW[0] = 1</code>, Holding <code>KEY[3] = 0</code>)</div>
    <span class="badge b-pass">SILICON VERIFIED</span>
  </div>
  <p style="margin-bottom:4pt;">
    Holding push-button <code>KEY[3]</code> freezes the <code>HEX7..HEX0</code> shadow registers cleanly while <code>LEDR</code> and <code>LEDG</code> remain live. Three sequential captures freeze distinct snapshots: <code>HEX7:6 = 55 / 04 / E0</code> (<code>rd_count[7:0]</code>) and <code>HEX3:2 = 10 / 0F / 0F</code> (<code>wr_occupancy = 16, 15</code>), confirming tear-free Gray-code <code>HEX7:6</code> CDC and Bank 4/5 <code>HEX3</code> operation with <code>HEX1:0 = 00</code> and <code>LEDR[6]=1</code>.
  </p>
  <div class="photo-grid-3">
    <div class="photo-frame">
      <img src="__KB3_0__" alt="Scenario 3 Freeze Snapshot 55"/>
      <div class="photo-cap"><strong>Figure 6-4a:</strong> Freeze #1 — <code>HEX7:6 = 55</code>, <code>HEX3:2 = 10</code>, <code>HEX1:0 = 00</code>.</div>
    </div>
    <div class="photo-frame">
      <img src="__KB3_1__" alt="Scenario 3 Freeze Snapshot 04"/>
      <div class="photo-cap"><strong>Figure 6-4b:</strong> Freeze #2 — <code>HEX7:6 = 04</code>, <code>HEX3:2 = 0F</code>, <code>HEX1:0 = 00</code>.</div>
    </div>
    <div class="photo-frame">
      <img src="__KB3_2__" alt="Scenario 3 Freeze Snapshot E0"/>
      <div class="photo-cap"><strong>Figure 6-4c:</strong> Freeze #3 — <code>HEX7:6 = E0</code>, <code>HEX3:2 = 0F</code>, <code>HEX1:0 = 00</code>.</div>
    </div>
  </div>
</div>

<!-- Scenario 4 -->
<div class="scenario-card pass">
  <div class="scenario-hdr">
    <div class="scenario-title">Scenario 4 (<code>kịch bản 4</code>): LFSR Pseudo-Random Streaming &amp; PASS (<code>SW[1] = 1, SW[0] = 1</code>)</div>
    <span class="badge b-pass">SILICON VERIFIED</span>
  </div>
  <div class="scenario-split">
    <div>
      <ul>
        <li><strong>Control Setup:</strong> Both <code>SW[1]=1</code> and <code>SW[0]=1</code> enabled to run the <code>8'hA5</code>-seeded Fibonacci LFSR-8 sequence (<i>x</i><sup>8</sup>+<i>x</i><sup>6</sup>+<i>x</i><sup>5</sup>+<i>x</i><sup>4</sup>+1).</li>
        <li><strong>Observed Indicators:</strong> <code>LEDR[4]=1</code> (<code>running</code>), <strong><code>LEDR[6]=1</code></strong> &amp; <strong><code>LEDG[1]=1</code> (<code>test_pass</code>)</strong>, while error flags <code>LEDR[5]</code> &amp; <code>LEDR[7]</code> stay OFF.</li>
        <li><strong>Observed 7-Segment:</strong> <code>HEX1:0 = 00</code> confirms zero mismatches across continuous LFSR wrap-arounds; <code>HEX7:6</code> increments continuously.</li>
      </ul>
    </div>
    <div class="photo-frame">
      <img src="__KB4_0__" alt="Scenario 4 DE2-115 LFSR Mode"/>
      <div class="photo-cap"><strong>Figure 6-5:</strong> Scenario 4 — LFSR mode (<code>SW[1:0]=11</code>) achieving <code>test_pass</code> with <code>HEX1:0 = 00</code>.</div>
    </div>
  </div>
</div>

<!-- Scenario 5 -->
<div class="scenario-card warn">
  <div class="scenario-hdr">
    <div class="scenario-title">Scenario 5 (<code>kịch bản 5</code>): Read-Stall Backpressure Forcing FIFO Full (<code>SW[2] = 1</code>) &amp; Release</div>
    <span class="badge b-pass">SILICON VERIFIED</span>
  </div>
  <p style="margin-bottom:4pt;">
    Setting <code>SW[2]=1</code> stalls <code>data_checker</code> reads (<code>rd_en=0</code>), forcing <code>async_fifo</code> to fill to capacity and exercising producer backpressure. Releasing <code>SW[2]=0</code> resumes draining with zero data loss or sequence errors.
  </p>
  <div class="photo-grid-2">
    <div class="photo-frame">
      <img src="__KB5_0__" alt="Scenario 5 Read Stall Full"/>
      <div class="photo-cap"><strong>Figure 6-6a:</strong> <code>SW[2]=1</code> Stalled — <code>HEX7:6</code> halts cleanly at <code>A7</code>; <code>HEX5:4 = 10</code> (16) &amp; <code>HEX3:2 = 10</code> (16); <code>LEDR[0]=1</code> (<code>full</code>), <code>LEDR[2]=1</code> (<code>af</code>), <code>LEDR[12,17]=1</code>, <code>HEX1:0 = 00</code>.</div>
    </div>
    <div class="photo-frame">
      <img src="__KB5_1__" alt="Scenario 5 Released Resumed"/>
      <div class="photo-cap"><strong>Figure 6-6b:</strong> <code>SW[2]=0</code> Released — Streaming resumes immediately without errors (<code>LEDR[6]=1 PASS</code>, <code>LEDG[1]=1</code>, <code>HEX1:0 = 00</code>).</div>
    </div>
  </div>
</div>

<!-- Scenario 6 -->
<div class="scenario-card warn">
  <div class="scenario-hdr">
    <div class="scenario-title">Scenario 6 (<code>kịch bản 6</code>): Write-Throttle &divide;32 Forcing FIFO Empty (<code>SW[3] = 1</code>) &amp; Release</div>
    <span class="badge b-pass">SILICON VERIFIED</span>
  </div>
  <p style="margin-bottom:4pt;">
    Setting <code>SW[3]=1</code> throttles producer writes by &divide;32 (~3.125 MHz) while <code>rd_clk</code> (37.037 MHz) drains the FIFO completely empty. Returning <code>SW[3]=0</code> restores full-rate streaming.
  </p>
  <div class="photo-grid-2">
    <div class="photo-frame">
      <img src="__KB6_0__" alt="Scenario 6 Write Throttle Empty"/>
      <div class="photo-cap"><strong>Figure 6-7a:</strong> <code>SW[3]=1</code> Throttled — <code>LEDR[1]=1</code> (<code>empty</code>), <code>LEDR[3]=1</code> (<code>ae</code>), <code>HEX5:4 = 00</code> &amp; <code>HEX3:2 = 00</code>, <code>LEDR[17:8]=0</code>, while <code>LEDR[6]=1 PASS</code> and <code>HEX1:0 = 00</code> hold clean.</div>
    </div>
    <div class="photo-frame">
      <img src="__KB6_1__" alt="Scenario 6 Throttle Released"/>
      <div class="photo-cap"><strong>Figure 6-7b:</strong> <code>SW[3]=0</code> Released — Producer refills FIFO cleanly (<code>LEDR[0,2,6]=1</code>, <code>LEDG[0..4]=1</code>, <code>HEX1:0 = 00</code>).</div>
    </div>
  </div>
</div>

<!-- Scenario 7 -->
<div class="scenario-card fault">
  <div class="scenario-hdr">
    <div class="scenario-title">Scenario 7 (<code>kịch bản 7</code>): Mid-Run Fault Injection (<code>SW[1]</code> Toggle) &amp; Soft-Clear Recovery (<code>KEY[1]</code>)</div>
    <span class="badge b-pass">SILICON VERIFIED</span>
  </div>
  <p style="margin-bottom:4pt;">
    Toggling <code>SW[1]</code> mid-run switches <code>pattern_generator</code> from Counter to LFSR without resetting <code>data_checker</code>, proving live mismatch detection and sticky failure latching. Pressing <code>KEY[1]</code> then validates synchronous soft-clear recovery.
  </p>
  <div class="photo-grid-2">
    <div class="photo-frame">
      <img src="__KB7_0__" alt="Scenario 7 Fault Injection 0x59 Errors"/>
      <div class="photo-cap"><strong>Figure 6-8a:</strong> Fault Detected (<code>SW[1]</code> toggled) — <strong><code>LEDR[5]=1</code></strong> (<code>error_det</code>), <strong><code>LEDR[7]=1</code></strong> (<code>test_fail</code>), <code>LEDR[6]/LEDG[1]=0</code> (<code>PASS</code> cleared), <strong><code>HEX1:0 = 59</code></strong> (<code>89</code> errors latched).</div>
    </div>
    <div class="photo-frame">
      <img src="__KB7_1__" alt="Scenario 7 KEY1 Soft-Clear Recovery"/>
      <div class="photo-cap"><strong>Figure 6-8b:</strong> Recovery (Pressing <code>KEY[1]=0</code>) — Clears <code>HEX1:0 = 00</code>, clears <code>LEDR[5,7]</code>, resets displays to <code>00</code>, and restores clean empty state (<code>LEDR[1,3]=1</code>, <code>LEDG[0,3,4]=1</code>).</div>
    </div>
  </div>
</div>

<!-- ======================================================================= -->
<!-- CHAPTER 7                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">7.</span> Engineering Challenges, Root-Cause Fixes &amp; Lessons Learned</h1>

<h2>7.1 CDC &amp; Protocol Deep-Dive Case Studies</h2>
<ul>
  <li><strong>Case Study 1 — Cycle-1 <code>0xA</code> Shadow Clobber (<code>ISS-008</code>):</strong> Resetting both toggle-handshake sides to <code>0</code> makes <code>req == ack_sync</code> true immediately after reset release, causing <code>PCLK</code> to sample stale/zeroed <code>rd_snap_hold</code> and overwrite <code>ASYNC_STATUS</code> from <code>0xA</code> to <code>0x0</code> if <code>rd_clk</code> is slow or stopped. Setting <code>req_tgl_pclk &lt;= 1'b1</code> against <code>ack_tgl_src &lt;= 1'b0</code> with empty-initialized <code>rd_snap_hold</code> eliminated the hazard across <code>APB-TC07</code>, <code>Probe 3</code>, and <code>T5_ADV_07</code>.</li>
  <li><strong>Case Study 2 — <code>HEX6</code> <code>20 ns / 27 ns</code> LCM Harmonic Skip (<code>ISS-013</code>):</strong> Transferring <code>dc_rd_count[7:0]</code> via a 4–6 cycle toggle-handshake beat harmonically with <code>LCM(20, 27) = 540 ns</code>, causing periodic sampling strides that skipped digit <code>0x8</code> on <code>HEX6</code> (<code>11/12</code> bins). Switching that channel to an oversampled Gray-code 2-FF bridge (<code>bin2gray8 &rarr; u_rd_cnt_sync &rarr; gray2bin8</code>) achieved tear-free <code>12/12</code> coverage.</li>
  <li><strong>Case Study 3 — Stall-Safe <code>data_checker</code> Pipeline (<code>ISS-006 / ISS-012</code>):</strong> Because FIFO <code>dout</code> lags <code>rd_en</code> by 1 cycle, gating verification on <code>enable &amp;&amp; rd_valid_d1</code> drops in-flight words when <code>SW[0]</code> turns off. Evaluating <code>dout</code> unconditionally on <code>rd_valid_d1</code> guarantees zero lost words across arbitrary stalls.</li>
</ul>

<h2>7.2 Complete Issue Resolution Matrix (<code>ISS-001</code>–<code>ISS-016</code>)</h2>
<table>
  <thead>
    <tr><th style="width:9%;">ID</th><th style="width:8%;">Phase</th><th style="width:14%;">Category</th><th>Root Cause &amp; Verified Resolution</th><th style="width:18%;">Status</th></tr>
  </thead>
  <tbody>
    <tr><td><strong>ISS-001</strong></td><td>P0</td><td>Toolchain</td><td>Questa <code>vsim</code> NIC license mismatch; verified with <code>iverilog 12.0</code> + Questa <code>vlog +define+SVA</code> / <code>-lint</code>.</td><td><span class="badge b-warn">MITIGATED</span></td></tr>
    <tr><td><strong>ISS-002</strong></td><td>P0/M7</td><td>Hardware</td><td>Initially <code>No JTAG hardware available</code>; full Quartus <code>.sof</code> (<code>0x005A11BF</code>) subsequently assembled and 7/7 DE2-115 scenarios verified on silicon.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-003</strong></td><td>P0/M5B</td><td>Pins / Banks</td><td><code>HEX3[1:0]</code> (2.5 V, Bank 5) vs. <code>HEX3[6:2]</code> (3.3-V LVTTL, Bank 4) fixed via per-pin Tcl (<code>106/106</code> CSV match).</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-004</strong></td><td>P0/M2</td><td>Spec / TB</td><td>Extended Guide <code>TC01–10</code> with <code>TC11</code> (thresholds) &amp; <code>TC12</code> (wrap + mid-op reset) for <code>R4</code>.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-005</strong></td><td>P1/M5A</td><td>Sim / PLL</td><td>Replaced <code>always_ff</code> <code>$fatal</code>; realized <code>~37 MHz</code> as exact <code>ALTPLL 50&times;20/27 = 37.037 MHz</code>.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-006</strong></td><td>P1/M5A</td><td>Latency</td><td>Aligned 1-cycle registered <code>dout</code> and <code>rd_valid_d1</code> across all scoreboards and <code>data_checker</code>.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-007</strong></td><td>P1/M4</td><td>Params</td><td>Added <code>FIFO_DATA_WIDTH</code>/<code>FIFO_DEPTH</code> (<code>&le;255</code>) &amp; <code>0x1C FIFO_INFO</code> discovery (<code>0x0701_1008</code>).</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-008</strong></td><td>P1/M4</td><td>APB CDC</td><td>Fixed Cycle-1 <code>0xA</code> clobber (<code>req=1</code> vs. <code>ack=0</code> + empty <code>rd_snap_hold</code>) &amp; Co-Reset Rule.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-009</strong></td><td>P1/M2</td><td>Wrap Logic</td><td>Modulo-<code>FIFO_DEPTH</code> wrap (<code>&ge;2</code>) in <code>sync_fifo</code> (NPOT tested) &amp; pow2 <code>&ge;4</code> in <code>async_fifo</code>.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-010</strong></td><td>P1/M4</td><td><code>ctrl_reg</code> CDC</td><td>Mandated 2-FF sync for cross-domain consumers of <code>PCLK</code>-owned <code>ctrl_reg</code> (<code>T5_ADV_11</code>).</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-011</strong></td><td>P1/M4</td><td>Timing/Flags</td><td>Registered <code>_next</code> async occupancies; <code>SETUP</code>-latched <code>PRDATA</code>/<code>PSLVERR</code> (<code>0</code> in <code>IDLE/SETUP</code>).</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-012</strong></td><td>P1/M5A</td><td>LFSR / Stall</td><td><code>8'hA5</code> first-word LFSR taps, multi-width replication, and stall-safe <code>rd_valid_d1</code>.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-013</strong></td><td>M5A</td><td>Display CDC</td><td>Replaced <code>HEX7:6</code> toggle-handshake with oversampled Gray 2-FF bridge (<code>u_rd_cnt_sync</code>).</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-014</strong></td><td>M5A</td><td><code>altera_mf</code></td><td>Added <code>port_*="PORT_USED"</code> in <code>altpll_fifo.v</code> &amp; <code>ALTERA_RESERVED_QIS</code> guard in <code>synchronizer.sv</code>.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
    <tr><td><strong>ISS-015</strong></td><td>M5B</td><td>Quartus/MCP</td><td>Documented benign pre-fit <code>Warning (332182)</code> (<code>0</code> ignored filters) &amp; disabled MCP compile/program.</td><td><span class="badge b-warn">MITIGATED</span></td></tr>
    <tr><td><strong>ISS-016</strong></td><td>M6</td><td>E2E Gate</td><td>Hardened <code>T1_F15_03</code>, added 14 Tier 5 adversarial tests, enforced <code>$WarnCount -eq 0</code>.</td><td><span class="badge b-pass">RESOLVED</span></td></tr>
  </tbody>
</table>

<!-- ======================================================================= -->
<!-- CHAPTER 8                                                               -->
<!-- ======================================================================= -->
<h1 class="chapter"><span class="chapter-num">8.</span> Conclusion, Compliance Matrix &amp; References</h1>

<h2>8.1 Engineering Conclusion</h2>
<p>
This project successfully delivered an original, parameterized <strong>Synchronous and Asynchronous FIFO IP suite</strong> with a zero-wait-state <strong>AMBA APB4 slave</strong> and a complete <strong>Terasic DE2-115 FPGA demonstration system</strong>. All architectural contracts frozen in Phase 1 held through M7 with zero post-M5A RTL edits. Across <code>4</code> multi-configuration unit/integration testbenches and <code>190</code> opaque-box E2E tests, every run compiled with <strong><code>0</code> warnings</strong>, passed with <strong><code>0</code> errors</strong>, and received a <strong><code>CLEAN</code></strong> Forensic Audit verdict. In Quartus Prime <code>24.1std.0</code>, <code>top_module</code> closed timing across all three Cyclone IV E PVT corners using <code>389</code> LEs (<code>&lt;1%</code>), <code>1</code> M9K, <code>1</code> PLL, <code>106/106</code> CSV-verified pins, <code>WNS = +5.202 ns</code>, <code>WHS = +0.164 ns</code>, and <code>0</code> unconstrained paths, and assembled cleanly into <code>topic7_fifo_de2_115.sof</code> (<code>0x005A11BF</code>). Finally, physical USB-Blaster programming and on-board testing across all <strong>7 demonstration scenarios</strong> (<code>demo/kịch bản 1..7</code>) verified every control, display bridge, FIFO boundary, fault detector, and soft-clear path directly on silicon.
</p>

<h2>8.2 Requirement &amp; Deliverable Compliance Matrix (<code>R1</code>–<code>R6</code>)</h2>
<table>
  <thead>
    <tr><th style="width:18%;">Requirement</th><th>Scope &amp; Verification Evidence</th><th style="width:22%;">Compliance Status</th></tr>
  </thead>
  <tbody>
    <tr><td><strong>R1</strong> Governance</td><td><code>M-01..06</code>, <code>G-01..06</code>, <code>A-01..08</code> classified; interface &amp; planning docs frozen and audited.</td><td><span class="badge b-pass">COMPLETE</span></td></tr>
    <tr><td><strong>R2</strong> FIFO Core RTL</td><td><code>sync_fifo.sv</code>, <code>synchronizer.sv</code>, <code>async_fifo.sv</code> original RTL; verified unit + E2E + Quartus.</td><td><span class="badge b-pass">COMPLETE</span></td></tr>
    <tr><td><strong>R3</strong> APB4 Slave</td><td><code>apb_fifo_slave.sv</code> (<code>0x00–0x20</code>), dual 4-phase toggle CDC, Cycle-1 <code>0xA</code> fix, 0 errors.</td><td><span class="badge b-pass">COMPLETE</span></td></tr>
    <tr><td><strong>R4</strong> Verification (D3)</td><td><code>4/4</code> Unit/Integ TBs + <code>190/190</code> E2E Tiers 1–5, <code>9</code> logs + <code>9</code> VCDs + <code>4</code> waveforms, Auditor <code>CLEAN</code>.</td><td><span class="badge b-pass">COMPLETE</span></td></tr>
    <tr><td><strong>R5</strong> DE2-115 FPGA (D4)</td><td><code>fpga/*</code> (<code>106/106</code> CSV pins, Fit &amp; STA <code>timing_met=true</code>, <code>.sof</code> <code>0x005A11BF</code>, <strong>7/7 board scenarios verified</strong>).</td><td><span class="badge b-pass">COMPLETE (Silicon Verified)</span></td></tr>
    <tr><td><strong>R6</strong> Reports &amp; Slides</td><td><code>D1</code>, <code>D3</code>, <code>D4</code>, <code>D5</code> (Markdown + Complete Illustrated PDF Report) &amp; <code>D6</code> (18-slide Widescreen PPTX).</td><td><span class="badge b-pass">COMPLETE</span></td></tr>
  </tbody>
</table>

<h2>8.3 Technical References</h2>
<ol>
  <li><code>Topic7_Synchronous_and_Asynchronous_FIFO_IP_Guide.docx</code> — Primary DSD Midterm Project Topic 7 Guide (§§1–18).</li>
  <li><code>DE2_115_pin_assignments.csv</code> — Terasic DE2-115 Official Pin Assignment &amp; I/O Standard Reference (<code>EP4CE115F29C7</code>).</li>
  <li>ARM Limited, <em>AMBA APB Protocol Specification v2.0 (APB4)</em>, IHI 0024C, 2010.</li>
  <li>C. E. Cummings, <em>"Simulation and Synthesis Techniques for Asynchronous FIFO Design,"</em> SNUG San Jose, 2002.</li>
  <li>Intel Corporation, <em>Cyclone IV Device Handbook, Vol. 1</em> &amp; <em>Quartus Prime User Guide: Timing Analyzer (24.1std.0)</em>.</li>
  <li>Terasic Technologies, <em>DE2-115 User Manual</em> (<code>Cyclone IV EP4CE115F29C7</code>).</li>
</ol>

</body>
</html>
"""
    replacements = {
        "__ARCH_SVG__": arch_svg,
        "__APB_SVG__": apb_svg,
        "__TGL_SVG__": tgl_svg,
        "__W_SYNC__": w_sync,
        "__W_ASYNC__": w_async,
        "__W_APB__": w_apb,
        "__W_TOP__": w_top,
        "__C_E2E__": c_e2e,
        "__C_STA__": c_sta,
        "__KB1_0__": demo_photos[1][0],
        "__KB2_0__": demo_photos[2][0],
        "__KB3_0__": demo_photos[3][0],
        "__KB3_1__": demo_photos[3][1],
        "__KB3_2__": demo_photos[3][2],
        "__KB4_0__": demo_photos[4][0],
        "__KB5_0__": demo_photos[5][0],
        "__KB5_1__": demo_photos[5][1],
        "__KB6_0__": demo_photos[6][0],
        "__KB6_1__": demo_photos[6][1],
        "__KB7_0__": demo_photos[7][0],
        "__KB7_1__": demo_photos[7][1],
    }
    for k, v in replacements.items():
        html = html.replace(k, v)
    return html


def find_browser() -> str:
    candidates = [
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    ]
    for c in candidates:
        if os.path.exists(c):
            return c
    raise FileNotFoundError("Neither Google Chrome nor Microsoft Edge was found for headless PDF export.")


def main():
    html_content = build_html()
    browser = find_browser()

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp_html = Path(tmpdir) / "report_build.html"
        tmp_pdf = Path(tmpdir) / "report_build.pdf"
        tmp_html.write_text(html_content, encoding="utf-8")

        cmd = [
            browser,
            "--headless=new",
            "--disable-gpu",
            "--no-sandbox",
            "--allow-file-access-from-files",
            "--disable-pdf-tagging",
            "--no-pdf-header-footer",
            f"--print-to-pdf={tmp_pdf}",
            tmp_html.as_uri(),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if not tmp_pdf.exists() or tmp_pdf.stat().st_size == 0:
            raise RuntimeError(f"PDF generation failed (rc={res.returncode}):\n{res.stderr}")
        shutil.copy2(tmp_pdf, OUT_PDF)

    size = OUT_PDF.stat().st_size
    print(f"Generated complete PDF report: {OUT_PDF} ({size:,} bytes)")


if __name__ == "__main__":
    main()
