#!/usr/bin/env python3
"""Records one dot product on both simulated Rocket cores and draws their
waveforms, before and after, for the slides.

    python3 tools/waves.py

The program is sw/wave.c: a dot product of 64 eight-bit numbers, the core
operation of the digit network. The stock core runs the plain version
(sw/build/wave-baseline.hex); the core with dot8 runs the dot8 version
(sw/build/wave.hex). Both cores are the same Verilator simulations as the
benchmark (rocket/), built with waveform recording (TRACE=1).

From each waveform it reads, cycle by cycle: the clock, every instruction the
core retires (its write-back stage), the multiplier's busy state, and on the
dot8 core every command dot8 takes. It writes:
  report/generated/slide_waves.png   the two timing diagrams, one above the
                                     other, on the same cycle axis
  report/generated/waves.json        the cycle counts the slide quotes: the
                                     plain loop's first 8 MACs, and all 64
                                     MACs with dot8 (both from the cycle the
                                     function starts)

Needs the generated Rocket Verilog (make), Verilator with waveform support
(./install.sh), a RISC-V GCC, and the Python packages pywellen and matplotlib
(pip3 install pywellen matplotlib).
"""
import json
import os
import struct
import subprocess
import sys

try:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import pywellen
    from matplotlib.patches import Polygon, Rectangle
except ImportError as e:
    sys.exit(f"waves.py: the Python package {e.name} is missing (pip3 install pywellen matplotlib)")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GEN = os.path.join(ROOT, "report", "generated")
TILE = "TOP.tb_rocket.dut.dut.tile_prci_domain.element_reset_domain_rockettile."
PERIOD = 10                                  # simulation time units per clock cycle (harness/sim_main.cpp)


def make(*args):
    r = subprocess.run(["make", *args], cwd=ROOT)
    if r.returncode:
        sys.exit(f"waves.py: make {' '.join(args)} failed")


def symbols(elf):
    """name -> (address, size) of every function in an ELF64 file."""
    data = open(elf, "rb").read()
    shoff, = struct.unpack_from("<Q", data, 0x28)
    shentsize, shnum = struct.unpack_from("<HH", data, 0x3A)
    sections = [struct.unpack_from("<IIQQQQIIQQ", data, shoff + i * shentsize) for i in range(shnum)]
    out = {}
    for name, kind, _, _, off, size, link, _, _, entsize in sections:
        if kind != 2:                         # SHT_SYMTAB
            continue
        stroff = sections[link][4]
        for i in range(size // entsize):
            st_name, st_info, _, _, st_value, st_size = struct.unpack_from("<IBBHQQ", data, off + i * entsize)
            if st_info & 0xF == 2:            # STT_FUNC
                end = data.index(b"\0", stroff + st_name)
                out[data[stroff + st_name:end].decode()] = (st_value, st_size)
    return out


def kind(inst):
    """What a retired instruction does, from its (expanded) encoding."""
    op, f3, f7 = inst & 0x7F, (inst >> 12) & 7, inst >> 25
    if op == 0x0B:                            # custom-0: dot8
        return {0: "clear", 1: "mac", 2: "read"}.get(f7, "other")
    if op == 0x03:
        return "load"
    if op in (0x33, 0x3B) and f7 == 1:
        return "mul"
    if op == 0x3B and f3 == 0 and f7 == 0:    # addw: the running total
        return "add"
    if op in (0x13, 0x1B, 0x33):              # addi, add, shifts: addresses and loop counts
        return "addr"
    if op == 0x63:
        return "branch"
    return "other"


def record(design, program):
    sim = os.path.join(ROOT, "rocket", "build", design + "-waves", "rocket-sim")
    fst = os.path.join(ROOT, "rocket", "build", design + "-waves", "wave.fst")
    r = subprocess.run([sim, "+program=" + program, "+waves=" + fst], cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"waves.py: the {design} simulation failed:\n{r.stdout}{r.stderr}")
    w = pywellen.Waveform(fst)
    v = {x.full_name: x.signal for x in w.all_vars()}
    names = {"valid": "core.wb_valid", "pc": "core.wb_reg_pc", "inst": "core.wb_reg_inst", "div": "core.div.state"}
    if design == "dot8":
        names["cmd"] = "dot8_blackbox.cmd_fire"
    sig = {k: v[TILE + n] for k, n in names.items()}
    log = r.stdout + r.stderr
    end = int(log.split("after ")[1].split(" cycles")[0])
    cycles = []
    for c in range(end):
        t = c * PERIOD + PERIOD // 2 - 1       # just before the rising edge that ends cycle c
        row = {k: int(s.value_at(t)) for k, s in sig.items()}
        cycles.append(row)
    return cycles


def window(cycles, start_pc, run=2):
    """Cycle where the function at start_pc retires its first instruction, on
    its second run (code and data in the caches)."""
    seen = 0
    for i, c in enumerate(cycles):
        if c["valid"] and c["pc"] == start_pc:
            seen += 1
            if seen == run:
                return i
    sys.exit("waves.py: the function did not run twice")


# --- drawing ------------------------------------------------------------------
COL = {"load": "#404040", "mul": "#0000FF", "add": "#0000FF", "mac": "#0000FF", "addr": "#A6A6A6",
       "branch": "#D9D9D9", "clear": "#000080", "read": "#000080", "other": "#FFFFFF"}
ROWS = 4                                     # clock, instructions, unit busy, MACs done


def bus(ax, y, segs, h=0.32, fs=12):
    """A value row in timing-diagram style: hexagons with the value inside."""
    for x0, x1, val in segs:
        d = min(0.35, (x1 - x0) / 3)
        ax.add_patch(Polygon([(x0, y), (x0 + d, y + h), (x1 - d, y + h), (x1, y), (x1 - d, y - h), (x0 + d, y - h)],
                             closed=True, facecolor="white", edgecolor="black", linewidth=1.1))
        if x1 - x0 > 1.6:
            ax.text((x0 + x1) / 2, y, str(val), ha="center", va="center", fontsize=fs, fontweight="bold")


def panel(ax, cycles, t0, n, stop, title, busy_label, busy, macs_per, done, done_text):
    """One timing diagram of cycles t0 .. t0+n. Instructions are drawn up to
    `stop` (where the function returns); `done` marks the cycle the last MAC
    of the comparison retires."""
    ys = {"clk": 3.0, "inst": 2.0, "busy": 1.0, "macs": 0.0}
    for k in range(n):                        # clock
        ax.plot([k, k, k + 0.5, k + 0.5, k + 1], [ys["clk"] - 0.3, ys["clk"] + 0.3, ys["clk"] + 0.3,
                                                  ys["clk"] - 0.3, ys["clk"] - 0.3], color="black", lw=0.9)
    count, segs, start, hi = 0, [], 0, []
    for k in range(n):
        c = cycles[t0 + k]
        if c["valid"] and k < stop:
            what = kind(c["inst"])
            ax.add_patch(Rectangle((k + 0.06, ys["inst"] - 0.32), 0.88, 0.64, facecolor=COL[what],
                                   edgecolor="black", linewidth=0.6))
            if macs_per.get(what):
                segs.append((start, k + 1, count))
                count += macs_per[what]
                start = k + 1
        hi.append(busy(c) if k < stop else 0)
    segs.append((start, n, count))
    bus(ax, ys["macs"], segs)
    xs, yv = [0], [ys["busy"] - 0.3 + 0.6 * hi[0]]    # busy row: a digital signal
    for k in range(n):
        level = ys["busy"] - 0.3 + 0.6 * hi[k]
        xs += [k, k + 1]
        yv += [level, level]
    ax.plot(xs, yv, color="#0000FF", lw=1.8)
    ax.axvline(done, ymin=0.02, ymax=0.98, color="#0000FF", lw=1.6, ls=(0, (4, 3)))
    right = done > 0.7 * n                            # near the right edge: write it on the left of the line
    ax.text(done + (-0.6 if right else 0.6), 3.75, done_text, ha="right" if right else "left", va="center",
            fontsize=14, fontweight="bold", color="#0000FF")
    ax.set_xlim(-0.5, n + 0.5)
    ax.set_ylim(-0.6, 3.5)
    ax.set_yticks([ys["clk"], ys["inst"], ys["busy"], ys["macs"]])
    ax.set_yticklabels(["Clock", "Instruction\nretired", busy_label, "MACs done"], fontsize=13)
    ax.tick_params(axis="y", length=0)
    for sp in ("top", "right", "left"):
        ax.spines[sp].set_visible(False)
    ax.set_title(title, loc="left", fontsize=15, fontweight="bold", pad=4)


def nth(cycles, t0, what, count):
    """Cycles from t0 until the count-th retired instruction of this kind retires (inclusive)."""
    seen = 0
    for k, c in enumerate(cycles[t0:]):
        if c["valid"] and kind(c["inst"]) == what:
            seen += 1
            if seen == count:
                return k + 1
    sys.exit(f"waves.py: fewer than {count} {what} instructions")


def leaves(cycles, t0, lo, hi):
    """Cycles from t0 until the first retired instruction outside [lo, hi): the function has returned."""
    for k, c in enumerate(cycles[t0:]):
        if c["valid"] and not lo <= c["pc"] < hi:
            return k
    return len(cycles) - t0


def draw(before, b0, after, a0, a_end, n_mac, path):
    plt.rcParams.update({"font.family": "sans-serif",
                         "font.sans-serif": ["Arial", "Liberation Sans", "Helvetica", "DejaVu Sans"],
                         "font.weight": "bold", "axes.linewidth": 1.2})
    plain8 = nth(before, b0, "add", 8)                 # Rocket: its 8th multiply-accumulate
    dot_all = nth(after, a0, "mac", n_mac // 8)        # dot8: all of them
    n = max(plain8, a_end) + 4
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(11.9, 4.9), sharex=True)
    panel(ax1, before, b0, n, n, "Rocket: plain C", "Multiplier\nbusy", lambda c: c["div"] != 0, {"add": 1},
          plain8, f"8 MACs: {plain8} cycles")
    panel(ax2, after, a0, n, a_end, "Rocket + dot8", "dot8\ncommand", lambda c: c["cmd"], {"mac": 8},
          dot_all, f"all {n_mac} MACs: {dot_all} cycles")
    ax2.set_xlabel("Clock cycle", fontsize=13)
    ax2.tick_params(axis="x", labelsize=12)
    handles = [Rectangle((0, 0), 1, 1, facecolor=COL[k], edgecolor="black") for k in ("load", "mul", "addr", "branch", "clear")]
    fig.legend(handles, ["Load", "Multiply, add or dot8 MAC", "Address or loop count", "Branch", "dot8 CLEAR / READ"],
               loc="upper right", ncol=5, fontsize=11, frameon=False, bbox_to_anchor=(0.995, 1.0))
    fig.subplots_adjust(left=0.105, right=0.995, top=0.88, bottom=0.11, hspace=0.42)
    fig.savefig(path, dpi=220)
    plt.close(fig)
    return plain8, dot_all, n


def main():
    if not os.path.isfile(os.path.join(ROOT, "rocket", "generated", "dot8", "RocketTop.sv")):
        sys.exit("waves.py: rocket/generated is missing; run make first")
    make("-C", "sw", "wave")
    for design in ("baseline", "dot8"):
        make("-C", "rocket", "sim", "TRACE=1", "DESIGN=" + design)
    sym = symbols(os.path.join(ROOT, "sw", "build", "wave.elf"))
    sym_b = symbols(os.path.join(ROOT, "sw", "build", "wave-baseline.elf"))
    before = record("baseline", os.path.join("sw", "build", "wave-baseline.hex"))
    after = record("dot8", os.path.join("sw", "build", "wave.hex"))
    b0 = window(before, sym_b["dot_base"][0])
    a0 = window(after, sym["dot_dot8"][0])
    lo, size = sym["dot_dot8"]
    a_end = leaves(after, a0, lo, lo + size)
    os.makedirs(GEN, exist_ok=True)
    plain8, dot_all, n = draw(before, b0, after, a0, a_end, 64, os.path.join(GEN, "slide_waves.png"))
    out = dict(n=64, plain_8_macs_cycles=plain8, dot8_64_macs_cycles=dot_all, dot8_call_cycles=a_end,
               window_cycles=n)
    json.dump(out, open(os.path.join(GEN, "waves.json"), "w"), indent=1)
    print("Wrote report/generated/slide_waves.png and waves.json:", out)


if __name__ == "__main__":
    main()
