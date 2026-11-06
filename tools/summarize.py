#!/usr/bin/env python3
"""summarize.py - turn benchmark runs into the results tables for the report.

    python3 tools/summarize.py <results folder> <run> [<run> ...]

Each <run> is  name|label|log file . The names tools/run_all.sh uses:
    spike                       Spike, coprocessor build (instruction counts)
    rocket-baseline             "before": stock Rocket, plain versions only
    rocket                      "after": Rocket with dot8, both versions
    ...-latency<N>              the same with N extra cycles of memory delay

For every run this reads the CSV block that sw/bench.c prints at the end of
its output and writes <results folder>/<name>.csv. Then it writes
<results folder>/summary.md (the tables for the report) and prints the
before/after tables on the screen. summary.md also splits every speedup into
its two parts: how many times fewer instructions the coprocessor version
runs, and how many times fewer cycles each of those instructions takes.

tools/run_all.sh (what "make" runs) calls this; there is no need to run it
by hand.
"""

import csv
import datetime
import io
import os
import sys

FIELDS = ["kernel", "shape", "macs", "base_cycles", "dot8_cycles",
          "base_instret", "dot8_instret", "check"]


def read_csv_block(path):
    """Rows of the CSV block in a benchmark log, as dicts."""
    lines = open(path, errors="replace").read().splitlines()
    try:
        start = lines.index("CSV") + 1
    except ValueError:
        raise SystemExit("summarize.py: no CSV block in %s" % path)
    block = []
    for line in lines[start:]:
        if line.strip() in ("", "END CSV"):
            break
        block.append(line)
    rows = list(csv.DictReader(io.StringIO("\n".join(block))))
    if not rows or list(rows[0].keys()) != FIELDS:
        raise SystemExit("summarize.py: unexpected CSV format in %s" % path)
    return rows


def ratio(a, b):
    a, b = int(a), int(b)
    if b == 0:
        return "-"
    return "%.2fx" % (a / b)


def number(x):
    return "{:,}".format(int(x))


def md_table(header, rows):
    out = ["| " + " | ".join(header) + " |",
           "|" + "|".join("---" for _ in header) + "|"]
    for r in rows:
        out.append("| " + " | ".join(r) + " |")
    return "\n".join(out)


def text_table(header, rows):
    widths = [max(len(header[i]), *(len(r[i]) for r in rows)) for i in range(len(header))]

    def fmt(r):
        return "  ".join(c.ljust(widths[i]) if i < 2 else c.rjust(widths[i])
                         for i, c in enumerate(r))
    return "\n".join([fmt(header), fmt(["-" * w for w in widths])] + [fmt(r) for r in rows])


def latency_of(name):
    """Memory delay of a Rocket run, from its name (rocket-latency40 -> 40)."""
    if "-latency" in name:
        return int(name.split("-latency")[1])
    return 0


def latency_text(lat):
    if lat == 0:
        return "no extra memory delay"
    return "memory +%d cycles" % lat


def per(x, n, digits=2):
    """x / n with a fixed number of decimals, or "-"."""
    x, n = int(x), int(n)
    if n == 0:
        return "-"
    return "%.*f" % (digits, x / n)


def breakdown(keys, before, after, macs, lat):
    """Markdown lines: each speedup split into fewer instructions times fewer
    cycles per instruction."""
    header = ["Kernel", "Shape",
              "Instr. per MAC, before", "Instr. per MAC, after",
              "Cycles per instr., before", "Cycles per instr., after",
              "Fewer instructions", "Fewer cycles per instr.", "Speedup"]
    rows = []
    for k in keys:
        b, a = before.get(k), after.get(k)
        if not b or not a:
            continue
        bc, bi = int(b["base_cycles"]), int(b["base_instret"])
        ac, ai = int(a["dot8_cycles"]), int(a["dot8_instret"])
        if not (bc and bi and ac and ai):
            continue
        rows.append([k[0], k[1],
                     per(bi, macs[k]), per(ai, macs[k]),
                     per(bc, bi), per(ac, ai),
                     ratio(bi, ai),
                     "%.2fx" % ((bc / bi) / (ac / ai)),
                     ratio(bc, ac)])
    if not rows:
        return []
    return ["",
            "#### Where the speedup comes from, %s" % latency_text(lat),
            "",
            "Speedup = fewer instructions x fewer cycles per instruction. \"Before\" is the "
            "plain version on the stock core, \"after\" the coprocessor version on the core "
            "with dot8. README.md, \"Where the speedup comes from\", explains both factors.",
            "",
            md_table(header, rows)]


def compiler_of(path):
    """The compiler line the benchmark prints first, or None."""
    for line in open(path, errors="replace"):
        if line.startswith("rocket-dot8 benchmark, compiled with "):
            return line.strip()[len("rocket-dot8 benchmark, compiled with "):]
    return None


def main():
    if len(sys.argv) < 3:
        sys.stderr.write(__doc__)
        sys.exit(2)
    outdir = sys.argv[1]
    runs = []
    compilers = set()
    for arg in sys.argv[2:]:
        name, label, log = arg.split("|", 2)
        rows = read_csv_block(log)
        with open(os.path.join(outdir, name + ".csv"), "w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=FIELDS)
            w.writeheader()
            w.writerows(rows)
        runs.append((name, label, rows))
        compilers.add(compiler_of(log))

    # Kernels in the order the benchmark ran them (the first run decides).
    keys = [(r["kernel"], r["shape"]) for r in runs[0][2]]
    macs = {(r["kernel"], r["shape"]): r["macs"] for _, _, rows in runs for r in rows}
    by_run = {name: {(r["kernel"], r["shape"]): r for r in rows} for name, _, rows in runs}
    failures = [(label, r["kernel"], r["shape"]) for _, label, rows in runs
                for r in rows if r["check"] == "FAIL"]

    spike = by_run.get("spike")
    baselines = {latency_of(n): n for n, _, _ in runs if n.startswith("rocket-baseline")}
    afters = {latency_of(n): n for n, _, _ in runs
              if n.startswith("rocket") and not n.startswith("rocket-baseline")}
    latencies = sorted(set(baselines) | set(afters))

    md = []
    screen = []
    md.append("# rocket-dot8 results")
    md.append("")
    md.append("Written by `make` on %s from these runs: %s."
              % (datetime.datetime.now().strftime("%Y-%m-%d %H:%M"),
                 ", ".join(label for _, label, _ in runs)))
    compilers.discard(None)
    if compilers:
        md.append("")
        md.append("Benchmark program compiled with %s." % ", ".join(sorted(compilers)))
    md.append("")
    if failures:
        md.append("**Some coprocessor results did not match the plain version:** "
                  + "; ".join("%s %s (%s)" % (k, s, l) for l, k, s in failures) + ".")
    else:
        md.append("Every coprocessor version gave the same answers as the plain version.")

    # --- Before and after, in cycles ------------------------------------------
    pairs = [lat for lat in latencies if lat in baselines and lat in afters]
    if pairs:
        md.append("")
        md.append("## Before and after: cycles on the simulated Rocket core")
        md.append("")
        md.append("- **Before**: the stock Rocket core (rocket-chip's DefaultConfig, unchanged) "
                  "running the plain version of each kernel.")
        md.append("- **After**: Rocket with our changes (the dot8 coprocessor) running the "
                  "coprocessor version.")
        md.append("- **Speedup**: before divided by after.")
    for lat in pairs:
        before, after = by_run[baselines[lat]], by_run[afters[lat]]
        header = ["Kernel", "Shape", "MACs", "Before (cycles)", "After (cycles)", "Speedup"]
        table = []
        worst = None
        for k in keys:
            b, a = before.get(k), after.get(k)
            if not b or not a:
                continue
            table.append([k[0], k[1], number(macs[k]), number(b["base_cycles"]),
                          number(a["dot8_cycles"]), ratio(b["base_cycles"], a["dot8_cycles"])])
            # The plain code must take exactly as many cycles on the changed
            # core as on the stock core: sw/bench.c times every plain version
            # first, with the same program and data on both cores.
            stock, new = int(b["base_cycles"]), int(a["base_cycles"])
            if new != stock and (worst is None or abs(new - stock) > abs(worst[2])):
                worst = ((new - stock) / stock * 100 if stock else 0.0, k, new - stock)
        if worst is None:
            same = ("Check: the plain code takes exactly the same number of cycles on both "
                    "cores, so our changes did not slow down anything else.")
        else:
            same = ("Check FAILED: the plain code takes a different number of cycles on the "
                    "changed core than on the stock core (largest difference %+d cycles, "
                    "%+.2f%%, %s %s). Both cores run the same program, and the plain "
                    "versions all run before any coprocessor instruction, so they should "
                    "match exactly. Find out why before using these numbers."
                    % (worst[2], worst[0], worst[1][0], worst[1][1]))
        title = "Before and after, %s" % latency_text(lat)
        md.append("")
        md.append("### " + title.capitalize())
        md.append("")
        md.append(md_table(header, table))
        md.append("")
        md.append(same)
        screen += [title + ":", "", text_table(header, table), "", same, ""]
        md += breakdown(keys, before, after, macs, lat)

    # --- Coprocessor version against plain version on the same core ----------
    # Shown when there is no baseline run to compare with.
    for lat in latencies:
        if lat in pairs or lat not in afters:
            continue
        after = by_run[afters[lat]]
        header = ["Kernel", "Shape", "MACs", "Plain (cycles)", "dot8 (cycles)", "Speedup"]
        table = [[k[0], k[1], number(macs[k]), number(after[k]["base_cycles"]),
                  number(after[k]["dot8_cycles"]), ratio(after[k]["base_cycles"], after[k]["dot8_cycles"])]
                 for k in keys if k in after]
        title = "Rocket with dot8, plain version against coprocessor version, %s" % latency_text(lat)
        md.append("")
        md.append("## " + title)
        md.append("")
        md.append("There is no run of the stock core at this memory delay, so this compares the two "
                  "versions on the changed core.")
        md.append("")
        md.append(md_table(header, table))
        screen += [title + ":", "", text_table(header, table), ""]

    # --- Instructions (Spike) ---------------------------------------------------
    if spike:
        header = ["Kernel", "Shape", "MACs", "Plain (instructions)", "dot8 (instructions)", "Ratio"]
        table = [[k[0], k[1], number(macs[k]), number(spike[k]["base_instret"]),
                  number(spike[k]["dot8_instret"]), ratio(spike[k]["base_instret"], spike[k]["dot8_instret"])]
                 for k in keys if k in spike]
        md.append("")
        md.append("## Instructions (Spike)")
        md.append("")
        md.append("Spike counts instructions, not time. The ratio shows how many fewer instructions "
                  "the coprocessor version needs; the cycle tables above show what that buys on real hardware.")
        md.append("")
        md.append(md_table(header, table))
        if not afters and not baselines:
            screen += ["Instructions (Spike), plain against coprocessor version:", "",
                       text_table(header, table), ""]

    # --- Raw counts ---------------------------------------------------------------
    md.append("")
    md.append("## Raw counts of every run")
    for name, label, rows in runs:
        md.append("")
        md.append("### %s" % label)
        md.append("")
        if name.startswith("rocket-baseline"):
            h = ["Kernel", "Shape", "MACs", "Cycles", "Instructions"]
            body = [[r["kernel"], r["shape"], number(r["macs"]), number(r["base_cycles"]),
                     number(r["base_instret"])] for r in rows]
        elif name == "spike":
            h = ["Kernel", "Shape", "MACs", "Instructions plain", "Instructions dot8", "Ratio", "Check"]
            body = [[r["kernel"], r["shape"], number(r["macs"]), number(r["base_instret"]),
                     number(r["dot8_instret"]), ratio(r["base_instret"], r["dot8_instret"]), r["check"]]
                    for r in rows]
        else:
            h = ["Kernel", "Shape", "MACs", "Cycles plain", "Cycles dot8", "Speedup",
                 "Instructions plain", "Instructions dot8", "Check"]
            body = [[r["kernel"], r["shape"], number(r["macs"]), number(r["base_cycles"]),
                     number(r["dot8_cycles"]), ratio(r["base_cycles"], r["dot8_cycles"]),
                     number(r["base_instret"]), number(r["dot8_instret"]), r["check"]]
                    for r in rows]
        md.append(md_table(h, body))
        md.append("")
        md.append("CSV: `%s.csv`" % name)
    open(os.path.join(outdir, "summary.md"), "w").write("\n".join(md) + "\n")

    print("\n".join(screen).rstrip())
    if failures:
        print()
        print("MISMATCH: " + "; ".join("%s %s (%s)" % (k, s, l) for l, k, s in failures))


if __name__ == "__main__":
    main()
