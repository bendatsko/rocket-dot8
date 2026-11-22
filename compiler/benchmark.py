#!/usr/bin/env python3
"""Compare scalar, compiler-selected, and handwritten DOT8 on one binary."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
from pathlib import Path
import subprocess


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
INPUTS = {
    ("dot", "n=64"): 64,
    ("dot", "n=512"): 512,
    ("dot", "n=4096"): 4096,
    ("gemv", "64x64"): 64 * 64,
    ("gemv", "128x784"): 128 * 784,
    ("gemm", "16x16x16"): 16 * 16 * 16,
    ("gemm", "32x32x64"): 32 * 32 * 64,
    ("conv3x3", "10x10x8 f8"): 8 * 8 * 8 * 9 * 8,
    ("conv3x3", "10x10x16 f16"): 8 * 8 * 16 * 9 * 16,
    ("mlp", "784-128-10"): (784 + 10) * 128,
}
VARIANTS = ("scalar", "auto", "handwritten")
COUNTERS = tuple(f"{v}_{c}" for v in VARIANTS for c in ("cycles", "instret"))


def collect(command, log_path, timeout):
    with log_path.open("w") as log:
        result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT,
                                timeout=timeout, check=False)
    if result.returncode:
        raise ValueError(f"simulator exited with status {result.returncode}; see {log_path}")

    lines = log_path.read_text(errors="replace").splitlines()
    if lines.count("DOT8_BENCH_PASS") != 1 or "DOT8_BENCH_FAIL" in lines:
        raise ValueError(f"missing or contradictory completion marker in {log_path}")

    rows = {}
    for line in lines:
        if not line.startswith("DOT8_BENCH,"):
            continue
        fields = line.split(",")
        if len(fields) != 11 or fields[-1] != "PASS":
            raise ValueError(f"malformed or failing benchmark row in {log_path}: {line}")
        key = tuple(fields[1:3])
        if key in rows or key not in INPUTS or int(fields[3]) != INPUTS[key]:
            raise ValueError(f"unexpected, duplicate, or inconsistent row in {log_path}: {line}")
        values = [int(v) for v in fields[4:-1]]
        if min(values) <= 0:
            raise ValueError(f"nonpositive counter in {log_path}: {line}")
        rows[key] = dict(zip(COUNTERS, values))
    if rows.keys() != INPUTS.keys():
        raise ValueError(f"missing workloads in {log_path}: {sorted(INPUTS.keys() - rows.keys())}")
    return rows


def write_results(out, rock, spike, elf, hex_image):
    out.mkdir(parents=True, exist_ok=True)
    csv_path = out / "benchmark.csv"
    columns = ["delay", "kernel", "shape", "macs", *COUNTERS,
               *(f"spike_{v}_instret" for v in VARIANTS), "check"]
    with csv_path.open("w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=columns)
        writer.writeheader()
        for delay, rows in rock.items():
            for key, macs in INPUTS.items():
                writer.writerow(dict(delay=delay, kernel=key[0], shape=key[1], macs=macs,
                                     **rows[key], **{f"spike_{v}_instret": spike[key][f"{v}_instret"]
                                                     for v in VARIANTS}, check="PASS"))

    summary = [
        "# DOT8 compiler benchmarks",
        "",
        "All variants executed in one binary on the simulated Rocket with the DOT8 coprocessor.",
        "Each timed call follows one warm-up call to the same variant. Input generation, output",
        "comparison, and printing are outside the timed region. The timings include call overhead.",
        "The MNIST row measures classification of one exported sample using the trained weights.",
        "Every output matched the scalar version, and Rocket's retired-instruction counts matched Spike.",
        "Cycle counts are from cycle-accurate Rocket simulation. Spike is used for correctness and",
        "retired-instruction counts. The delay is the extra latency per external memory request.",
        "",
        "Automatic speedup is scalar cycles divided by automatic cycles.",
    ]
    for delay, rows in rock.items():
        summary += [
            "", f"## Extra memory delay {delay} cycles", "",
            "| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |",
            "| --- | --- | ---: | ---: | ---: | ---: |",
        ]
        for kernel, shape in INPUTS:
            row = rows[kernel, shape]
            summary.append(f"| {kernel} | {shape} | {row['scalar_cycles']:,} | "
                           f"{row['auto_cycles']:,} | {row['handwritten_cycles']:,} | "
                           f"{row['scalar_cycles'] / row['auto_cycles']:.2f}× |")
    summary += ["", "## Input hashes", "",
                f"- ELF SHA-256 `{hashlib.sha256(elf.read_bytes()).hexdigest()}`",
                f"- HEX SHA-256 `{hashlib.sha256(hex_image.read_bytes()).hexdigest()}`"]
    (out / "benchmark.md").write_text("\n".join(summary) + "\n")
    print(f"Validated {len(INPUTS)} workloads at {len(rock)} Rocket delays and on Spike.")
    print(f"Wrote {csv_path} and {out / 'benchmark.md'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--elf", type=Path, default=HERE / "build/bench.elf")
    parser.add_argument("--hex", type=Path, default=HERE / "build/bench.hex")
    parser.add_argument("--rocket", type=Path, default=ROOT / "rocket/build/dot8/rocket-sim")
    parser.add_argument("--spike", type=Path, default=Path.home() / "spike-dot8/bin/spike")
    parser.add_argument("--latencies", type=int, nargs="+", default=[0, 20, 40, 80])
    parser.add_argument("--out", type=Path, default=HERE / "build/benchmarks")
    parser.add_argument("--logs", type=Path, default=HERE / "build/benchmarks/logs")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--timeout", type=int, default=600, help="wall-clock seconds per simulator")
    parser.add_argument("--max-cycles", type=int, default=300_000_000)
    args = parser.parse_args()
    if min(args.latencies) < 0 or len(set(args.latencies)) != len(args.latencies):
        parser.error("latencies must be distinct nonnegative values")
    if min(args.jobs, args.timeout, args.max_cycles) < 1:
        parser.error("jobs, timeout, and max-cycles must be positive")
    for path in (args.elf, args.hex, args.rocket, args.spike):
        if not path.is_file():
            parser.error(f"file not found: {path}")
    args.logs.mkdir(parents=True, exist_ok=True)

    try:
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            spike_task = pool.submit(collect, [str(args.spike.resolve()),
                                     "-m0x60000000:0x1000,0x80000000:0x1000000",
                                     "--extension=dot8", str(args.elf.resolve())],
                                     args.logs / "spike.log", args.timeout)
            rocket_tasks = {
                n: pool.submit(collect, [str(args.rocket.resolve()), f"+program={args.hex.resolve()}",
                               f"+latency={n}", f"+max-cycles={args.max_cycles}"],
                               args.logs / f"rocket-{n}.log", args.timeout)
                for n in sorted(args.latencies)
            }
            spike = spike_task.result()
            rock = {n: task.result() for n, task in rocket_tasks.items()}
        for delay, rows in rock.items():
            for key in INPUTS:
                for v in VARIANTS:
                    metric = f"{v}_instret"
                    if rows[key][metric] != spike[key][metric]:
                        raise ValueError(f"{key} {v} instruction count mismatch at +{delay}: "
                                         f"Rocket {rows[key][metric]}, Spike {spike[key][metric]}")
        write_results(args.out, rock, spike, args.elf, args.hex)
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"Benchmark failed: {error}\n")


if __name__ == "__main__":
    main()
