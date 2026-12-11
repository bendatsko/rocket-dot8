#!/usr/bin/env python3
"""Regenerate the result tables and vector plot from the included rerun CSVs."""

import csv
from pathlib import Path

HERE = Path(__file__).resolve().parent
DELAYS = (0, 20, 40, 80)
LABELS = {
    "dot": "Dot",
    "gemv": "GEMV",
    "gemm": "GEMM",
    "conv3x3": "Conv.",
    "fir": "FIR",
    "mlp": "MLP",
}
DIGIT = ("mlp", "784-128-10")


def read_results(filename, delay_column):
    with (HERE / "data" / filename).open(newline="") as file:
        rows = {}
        for row in csv.DictReader(file):
            key = (row["kernel"], row["shape"], int(row[delay_column]))
            if key in rows:
                raise ValueError(f"{filename} has duplicate measurement {key}")
            rows[key] = row
    return rows


def speedup(row, baseline, variant):
    return int(row[baseline]) / int(row[variant])


def require_sweep(rows, n_workloads):
    workloads = {(kernel, shape) for kernel, shape, _ in rows}
    if len(workloads) != n_workloads or set(rows) != {
        (kernel, shape, delay) for kernel, shape in workloads for delay in DELAYS
    }:
        raise ValueError("Missing, extra, or inconsistent benchmark rows")


def shape_label(shape):
    dimensions, _, filters = shape.partition(" f")
    label = dimensions.replace("->", r"$\to$").replace("x", r"$\times$")
    return f"{label}, {filters} filters" if filters else label


def write_table(hardware):
    out = HERE / "figures" / "hardware-table.tex"
    with out.open("w") as file:
        file.write("\\newcommand{\\HardwareTableRows}{%\n")
        for kernel, shape, delay in hardware:
            if delay != 0:
                continue
            zero = hardware[kernel, shape, 0]
            ratios = [
                speedup(hardware[kernel, shape, d], "before_cycles", "after_cycles")
                for d in DELAYS
            ]
            fields = [
                LABELS[kernel],
                shape_label(shape),
                f'{int(zero["before_cycles"]):,}',
                f'{int(zero["after_cycles"]):,}',
                *(f"{value:.2f}" for value in ratios),
            ]
            file.write(" & ".join(fields) + r" \\%" + "\n")
        file.write("}\n")


def write_compiler_table(compiler):
    out = HERE / "figures" / "compiler-table.tex"
    with out.open("w") as file:
        file.write("\\newcommand{\\CompilerTableRows}{%\n")
        for (kernel, shape, delay), row in compiler.items():
            if delay != 0:
                continue
            label, size = ("MNIST", "One image") if (kernel, shape) == DIGIT else (
                LABELS[kernel], shape_label(shape)
            )
            generated = speedup(row, "scalar_cycles", "auto_cycles")
            handwritten = speedup(row, "scalar_cycles", "handwritten_cycles")
            file.write(f"{label} & {size} & {generated:.2f} & {handwritten:.2f}" + r" \\%" + "\n")
        file.write("}\n")


def plot_memory(hardware, compiler):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.ticker import FuncFormatter

    plt.rcParams["font.family"] = "serif"
    plt.rcParams["font.serif"] = ["Times New Roman", "Liberation Serif", "DejaVu Serif"]
    fig, (left, right) = plt.subplots(1, 2, figsize=(7.1, 2.42), sharey=True, layout="constrained")
    navy, teal, gray = "#00274C", "#007C78", "#506573"
    left.plot(DELAYS, [
        speedup(hardware["dot", "n=4096", d], "before_cycles", "after_cycles")
        for d in DELAYS
    ], "s--", color=navy, linewidth=1.65, markersize=4.2, label="4,096-element dot")
    left.plot(DELAYS, [
        speedup(hardware[*DIGIT, d], "before_cycles", "after_cycles")
        for d in DELAYS
    ], "o-", color=teal, linewidth=1.65, markersize=4.2, label="MNIST, handwritten")
    for column, label, style, color in (
        ("auto_cycles", "MNIST, automatic", "o-", teal),
        ("handwritten_cycles", "MNIST, handwritten", "s--", navy),
    ):
        right.plot(DELAYS, [
            speedup(compiler[*DIGIT, d], "scalar_cycles", column) for d in DELAYS
        ], style, color=color, linewidth=1.65, markersize=4.2, label=label)
    left.set_title("(a) Hardware comparison", fontsize=10, loc="left")
    right.set_title("(b) Compiler comparison", fontsize=10, loc="left")
    left.set_ylabel("Cycle speedup", fontsize=9)
    for axis in (left, right):
        axis.set(xlim=(-4, 84), ylim=(0, 15), xticks=DELAYS, yticks=(0, 3, 6, 9, 12, 15))
        axis.set_xlabel("Added memory delay (cycles)", fontsize=9)
        axis.yaxis.set_major_formatter(FuncFormatter(lambda value, _: f"{value:.0f}×"))
        axis.tick_params(labelsize=9, length=3, color=gray)
        axis.grid(axis="y", color="#dce4e9", linewidth=0.8)
        axis.spines[["top", "right"]].set_visible(False)
        axis.legend(
            loc="lower left", fontsize=9, handlelength=2,
            facecolor="white", edgecolor="none", framealpha=1,
        )
    with matplotlib.rc_context({"pdf.fonttype": 42}):
        fig.savefig(HERE / "figures" / "memory-sweep.pdf", metadata={"CreationDate": None})
    plt.close(fig)


def main():
    hardware = read_results("hardware.csv", "latency")
    compiler = read_results("compiler.csv", "delay")
    require_sweep(hardware, 14)
    require_sweep(compiler, 10)
    write_table(hardware)
    write_compiler_table(compiler)
    plot_memory(hardware, compiler)


if __name__ == "__main__":
    main()
