#!/usr/bin/env python3
"""figures.py - makes the report's table, figures and numbers from a results
folder, so every number in the report comes straight from a run of "make".

    python3 report/figures.py [results folder]     (default: results)

Reads   <results>/rocket-baseline.csv, rocket.csv           (no extra delay)
        <results>/rocket-baseline-latency40.csv, rocket-latency40.csv
        <results>/spike.csv, summary.md (for the compiler)
        sw/mnist_net.h (for the network's accuracy)
Writes  report/generated/numbers.tex       one LaTeX macro per number
        report/generated/table_results.tex the results table
        report/generated/fig_results.pdf   speedups, and where they come from
        report/generated/fig_*.png         the same plots, for the slides

Needs Python 3 with matplotlib. report/build.sh runs this, then LaTeX.
"""

import csv
import os
import re
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt                          # noqa: E402
import matplotlib.ticker                                 # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
OUT = os.path.join(HERE, "generated")

# Every row of the benchmark: (kernel, shape) -> short name for macros, and
# the label the table and plots use.
ROWS = [
    (("dot", "n=64"), "DotS", "dot", "n = 64"),
    (("dot", "n=512"), "DotM", "dot", "n = 512"),
    (("dot", "n=4096"), "DotL", "dot", "n = 4096"),
    (("gemv", "64x64"), "GemvS", "gemv", "64 x 64"),
    (("gemv", "128x784"), "GemvL", "gemv", "128 x 784"),
    (("gemm", "16x16x16"), "GemmS", "gemm", "16 x 16 x 16"),
    (("gemm", "32x32x64"), "GemmL", "gemm", "32 x 32 x 64"),
    (("conv3x3", "10x10x8 f8"), "ConvS", "conv 3x3", "8 channels"),
    (("conv3x3", "10x10x16 f16"), "ConvL", "conv 3x3", "16 channels"),
    (("fir", "256 out 16 taps"), "FirS", "fir", "16 taps"),
    (("fir", "256 out 64 taps"), "FirL", "fir", "64 taps"),
    (("mlp", "layer1 784->128"), "NetA", "network", "layer 1"),
    (("mlp", "layer2 128->10"), "NetB", "network", "layer 2"),
    (("mlp", "784-128-10"), "Net", "network", "one image"),
]
DELAY = 40      # the second memory delay "make" runs

# Colors: categorical slots 1 and 2 of the dataviz reference palette
# (validated together, light surface). Ink and grid from the same palette.
C_FAST = "#2a78d6"     # no extra memory delay
C_SLOW = "#eb6834"     # memory +40 cycles
INK = "#0b0b0b"
INK2 = "#52514e"
MUTED = "#898781"
GRID = "#e1e0d9"
AXIS = "#c3c2b7"


def read(path):
    with open(path) as f:
        return {(r["kernel"], r["shape"]): r for r in csv.DictReader(f)}


def fmt_int(x):
    return "{:,}".format(int(x)).replace(",", "{,}")


def fmt_x(x, digits=1):
    return "%.*f" % (digits, x)


def macro(name, value):
    return "\\newcommand{\\%s}{%s}" % (name, value)


def main():
    res = sys.argv[1] if len(sys.argv) > 1 else os.path.join(TOP, "results")
    before = read(os.path.join(res, "rocket-baseline.csv"))
    after = read(os.path.join(res, "rocket.csv"))
    before_d = read(os.path.join(res, "rocket-baseline-latency%d.csv" % DELAY))
    after_d = read(os.path.join(res, "rocket-latency%d.csv" % DELAY))
    spike = read(os.path.join(res, "spike.csv"))
    os.makedirs(OUT, exist_ok=True)

    m = []          # macros
    data = []       # per row, for the plots
    for key, short, kname, shape in ROWS:
        b, a, bd, ad = before[key], after[key], before_d[key], after_d[key]
        macs = int(b["macs"])
        bc, bi = int(b["base_cycles"]), int(b["base_instret"])
        ac, ai = int(a["dot8_cycles"]), int(a["dot8_instret"])
        bcd, bid = int(bd["base_cycles"]), int(bd["base_instret"])
        acd, aid = int(ad["dot8_cycles"]), int(ad["dot8_instret"])
        sp, spd = bc / ac, bcd / acd
        ir, ird = bi / ai, bid / aid
        row = dict(key=key, short=short, kname=kname, shape=shape, macs=macs,
                   bc=bc, ac=ac, bcd=bcd, acd=acd, sp=sp, spd=spd, ir=ir, ird=ird,
                   cr=sp / ir, crd=spd / ird,
                   ipmb=bi / macs, ipma=ai / macs, cpib=bc / bi, cpia=ac / ai,
                   cpibd=bcd / bid, cpiad=acd / aid,
                   spike_ir=int(spike[key]["base_instret"]) / int(spike[key]["dot8_instret"]))
        data.append(row)
        m += [macro("Macs" + short, fmt_int(macs)),
              macro("Bc" + short, fmt_int(bc)), macro("Ac" + short, fmt_int(ac)),
              macro("Bcd" + short, fmt_int(bcd)), macro("Acd" + short, fmt_int(acd)),
              macro("Sp" + short, fmt_x(sp)), macro("Spd" + short, fmt_x(spd)),
              macro("Ir" + short, fmt_x(ir)), macro("Ird" + short, fmt_x(ird)),
              macro("Cr" + short, fmt_x(sp / ir, 2)), macro("Crd" + short, fmt_x(spd / ird, 2)),
              macro("Ipmb" + short, fmt_x(bi / macs, 2)), macro("Ipma" + short, fmt_x(ai / macs, 2)),
              macro("Cpib" + short, fmt_x(bc / bi, 2)), macro("Cpia" + short, fmt_x(ac / ai, 2)),
              macro("Cpibd" + short, fmt_x(bcd / bid, 2)), macro("Cpiad" + short, fmt_x(acd / aid, 2))]

    # The short kernels the text names together: their range of speedups.
    short = [r["sp"] for r in data if r["short"] in ("GemmS", "ConvS", "FirS")]
    m += [macro("ShortLo", fmt_x(min(short))), macro("ShortHi", fmt_x(max(short)))]
    # How many kernels run fewer cycles per instruction with dot8 (no extra delay).
    above = sum(1 for r in data if r["cr"] > 1)
    m.append(macro("CrAbove", "every kernel" if above == len(data)
                   else "%d of the %d kernels" % (above, len(data))))
    # Every kernel's range.
    m += [macro("AllLo", fmt_x(min(r["sp"] for r in data))),
          macro("AllHi", fmt_x(max(r["sp"] for r in data)))]

    # Real data against random numbers, same shape: layer 1 against GEMV 128x784.
    g = next(r for r in data if r["short"] == "GemvL")
    l1 = next(r for r in data if r["short"] == "NetA")
    m.append(macro("DataPct", fmt_x((g["bc"] - l1["bc"]) / g["bc"] * 100)))

    # The fairness check: plain code, same cycles on both cores?
    same = all(int(before[k]["base_cycles"]) == int(after[k]["base_cycles"]) and
               int(before_d[k]["base_cycles"]) == int(after_d[k]["base_cycles"])
               for k, _, _, _ in ROWS)
    checks = all(after[k]["check"] == "PASS" and after_d[k]["check"] == "PASS"
                 for k, _, _, _ in ROWS)
    m.append(macro("PlainSame", "yes" if same else "NO"))
    m.append(macro("AllMatch", "yes" if checks else "NO"))
    if not same or not checks:
        print("WARNING: the plain-code check or an answer check failed in these results")

    compiler = "an unknown compiler"
    summary = os.path.join(res, "summary.md")
    if os.path.exists(summary):
        found = re.search(r"Benchmark program compiled with (.+?)\.\s*$",
                          open(summary).read(), re.M)
        if found:
            compiler = found.group(1)
    m.append(macro("Compiler", compiler.replace("_", "\\_")))

    header = open(os.path.join(TOP, "sw", "mnist_net.h")).read()
    acc = re.search(r"integer network (\d+) of (\d+) \(([\d.]+)%\), floating point "
                    r"(\d+) of \d+ \(([\d.]+)%\)", header)
    m += [macro("AccRight", fmt_int(acc.group(1))), macro("AccTotal", fmt_int(acc.group(2))),
          macro("AccInt", acc.group(3)), macro("AccFloat", acc.group(5))]
    agree = re.search(r"same answer on (\d+) of (\d+) test digits", header)
    m.append(macro("AccAgree", fmt_int(agree.group(1))))

    with open(os.path.join(OUT, "numbers.tex"), "w") as f:
        f.write("%% Made by report/figures.py from %s; do not edit.\n" % os.path.relpath(res, TOP))
        f.write("\n".join(m) + "\n")

    write_table(data)
    plot(data)
    print("Wrote report/generated/ from %s (compiled with %s)" % (res, compiler))


def write_table(data):
    lines = []
    last = None
    for r in data:
        if last is not None and r["kname"] != last:
            lines.append("\\addlinespace[2pt]")
        name = r["kname"] if r["kname"] != last else ""
        last = r["kname"]
        bold = r["short"] in ("DotL", "Net")
        sp = ("\\textbf{%s}" if bold else "%s") % fmt_x(r["sp"])
        lines.append(" & ".join([
            name, r["shape"], fmt_int(r["macs"]), fmt_int(r["bc"]), fmt_int(r["ac"]),
            sp, fmt_x(r["ir"]), fmt_x(r["cr"], 2), fmt_x(r["spd"])]) + " \\\\")
    head = r"""\begin{tabular}{@{}ll r r r r r r r@{}}
\toprule
 & & & \multicolumn{3}{c}{Cycles, no extra memory delay} & \multicolumn{2}{c}{Times fewer} & Memory +%d \\
\cmidrule(lr){4-6}\cmidrule(lr){7-8}\cmidrule(l){9-9}
Kernel & Shape & MACs & Before & After & Speedup & Instr. & Cyc./instr. & Speedup \\
\midrule
""" % DELAY
    with open(os.path.join(OUT, "table_results.tex"), "w") as f:
        f.write("% Made by report/figures.py; do not edit.\n")
        f.write(head + "\n".join(lines) + "\n\\bottomrule\n\\end{tabular}\n")


def style(ax, k):
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    for s in ("left", "bottom"):
        ax.spines[s].set_color(AXIS)
        ax.spines[s].set_linewidth(0.8 * k)
    ax.tick_params(colors=INK2, labelsize=7.5 * k, length=0)
    ax.grid(color=GRID, linewidth=0.6 * k)
    ax.set_axisbelow(True)


# k scales every font and line: 1 for the report, larger for the slides.
def speedup_panel(ax, data, k=1.0):
    labels = ["%s, %s" % (r["kname"], r["shape"]) for r in data]
    n = len(data)
    h = 0.32
    ys = list(range(n))[::-1]
    ax.barh([y + h / 2 + 0.02 for y in ys], [r["sp"] for r in data], height=h,
            color=C_FAST, label="no extra memory delay")
    ax.barh([y - h / 2 - 0.02 for y in ys], [r["spd"] for r in data], height=h,
            color=C_SLOW, label="memory +%d cycles" % DELAY)
    ax.set_ylim(-0.6, n - 0.4)
    ax.set_yticks(ys)
    ax.set_yticklabels(labels)
    ax.set_xlabel("speedup (cycles before / cycles after)", color=INK2, fontsize=7.5 * k)
    ax.grid(axis="y", visible=False)
    ax.xaxis.set_major_locator(matplotlib.ticker.MultipleLocator(2))
    # Direct labels on the headline rows only (the slides show them beside the chart).
    for r, y in zip(data, ys):
        if r["short"] in ("DotL", "Net") and k < 2:
            ax.text(max(r["sp"], r["spd"]) + 0.25, y, "%.1fx / %.1fx" % (r["sp"], r["spd"]),
                    va="center", fontsize=6.5 * k, color=INK)
    ax.set_xlim(0, max(max(r["sp"], r["spd"]) for r in data) * (1.3 if k < 2 else 1.08))


def breakdown_panel(ax, data, k=1.0):
    top = max(max(r["ir"], r["sp"], r["spd"]) for r in data) * 1.1
    ax.set_aspect("equal")
    ax.plot([0, top], [0, top], color=MUTED, linewidth=0.8 * k, zorder=1)
    ax.text(top * 0.04, top * 0.96, "above the line: each instruction\nalso takes fewer cycles",
            ha="left", va="top", fontsize=6.5 * k, color=MUTED)
    ax.text(top * 0.96, top * 0.04, "below the line: each instruction\ntakes more cycles",
            ha="right", va="bottom", fontsize=6.5 * k, color=MUTED)
    size = 22 * k * k
    ax.scatter([r["ir"] for r in data], [r["sp"] for r in data], s=size, color=C_FAST,
               edgecolor="white", linewidth=0.8 * k, zorder=3, label="no extra memory delay")
    # Rings, so a +40 point on top of a no-delay point shows both.
    ax.scatter([r["ird"] for r in data], [r["spd"] for r in data], s=size * 2.2,
               facecolor="none", edgecolor=C_SLOW, linewidth=1.4 * k, zorder=4,
               label="memory +%d cycles" % DELAY)
    ax.set_xlim(0, top)
    ax.set_ylim(0, top)
    ax.set_xlabel("fewer instructions (instructions before / after)", color=INK2, fontsize=7.5 * k)
    ax.set_ylabel("speedup (cycles before / after)", color=INK2, fontsize=7.5 * k)
    # Label a few points that the text talks about.
    notes = {"DotL": ("dot 4096", (4, -9)), "Net": ("network", (6, -4)),
             "ConvS": ("conv, 8 ch.", (6, -9)), "FirS": ("fir, 16 taps", (-8, 6))}
    for r in data:
        if r["short"] in notes:
            text, off = notes[r["short"]]
            ax.annotate(text, (r["ir"], r["sp"]), xytext=(off[0] * k, off[1] * k),
                        textcoords="offset points", fontsize=6.5 * k, color=INK)
    net = next(r for r in data if r["short"] == "Net")
    ax.annotate("network,\nmemory +%d" % DELAY, (net["ird"], net["spd"]), xytext=(6 * k, -14 * k),
                textcoords="offset points", fontsize=6.5 * k, color=INK)


def legend(fig, ax, k):
    handles, labels = ax.get_legend_handles_labels()
    fig.legend(handles, labels, loc="upper center", ncol=2, fontsize=7.5 * k, frameon=False,
               bbox_to_anchor=(0.5, 1.0))


def plot(data):
    plt.rcParams["font.family"] = "DejaVu Sans"
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(7.0, 3.1),
                                 gridspec_kw={"width_ratios": [1.25, 1]})
    for ax in (a1, a2):
        style(ax, 1.0)
    speedup_panel(a1, data)
    breakdown_panel(a2, data)
    a1.set_title("(a) Speedup of every kernel", fontsize=8.5, color=INK, loc="left")
    a2.set_title("(b) Where the speedup comes from", fontsize=8.5, color=INK, loc="left")
    legend(fig, a1, 1.0)
    fig.tight_layout(w_pad=2.0, rect=(0, 0, 1, 0.94))
    fig.savefig(os.path.join(OUT, "fig_results.pdf"))
    plt.close(fig)

    # The same two plots, one per image, with larger type, for the slides.
    k = 2.5
    for name, fn, size in [("fig_speedup.png", speedup_panel, (8.0, 6.24)),
                           ("fig_breakdown.png", breakdown_panel, (6.4, 6.24))]:
        fig, ax = plt.subplots(figsize=size)
        style(ax, k)
        fn(ax, data, k)
        legend(fig, ax, k)
        fig.tight_layout(rect=(0, 0, 1, 0.93))
        fig.savefig(os.path.join(OUT, name), dpi=200)
        plt.close(fig)


if __name__ == "__main__":
    main()
