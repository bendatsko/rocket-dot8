# Rocket dot8: project and Mac guide

## What we are trying to show

The project asks whether a small custom coprocessor can make an ordinary
RISC-V Rocket processor much faster at 8-bit dot products and neural-network
inference. The experiment compares the stock core running plain C against
Rocket with the coprocessor running accelerated C, with identical inputs
and matching integer answers.

Your Apple Silicon Mac is the development and simulation machine. Rocket is
the RISC-V processor being simulated. The custom instruction runs inside
that simulated processor; it is not an instruction your Mac's CPU executes.

## How the hardware and software fit together

1. A dot product computes `a[0]*b[0] + a[1]*b[1] + ...`. It is the main
   operation in all the benchmark kernels and fully connected network layers.
2. `hw/Dot8RoCC.v` implements eight signed 8-bit multipliers and an adder
   tree, plus a 32-bit running total and Rocket's coprocessor interface,
   called RoCC. Two 64-bit CPU registers each hold eight input bytes.
3. `sw/dot8.h` exposes three custom instructions: `dot8_clear()` resets the
   total, `dot8_mac(w, x)` adds eight products, and `dot8_read()` returns it.
   A 784-element dot product uses one clear, 98 MACs, and one read.
4. `sw/kernels.c` supplies plain and accelerated DOT, matrix-vector,
   matrix-matrix, convolution, FIR, and neural-network functions.
   The processor still loads both operands; the coprocessor currently makes
   no memory requests of its own.
5. `rocket/Dot8Config.scala` describes stock Rocket and Rocket with dot8.
   `rocket/generate.sh` uses Scala/Chisel and firtool to produce the two
   Verilog designs under `rocket/generated/`.
6. Verilator compiles each design and `rocket/harness/` into a native Mac
   simulator. RISC-V GCC compiles the C benchmark into a RISC-V ELF and a
   hexadecimal memory image. The simulator loads that image and runs it on
   the modeled Rocket core, with simulated memory and console output.
7. `sw/bench.c` checks results and reads cycle/instruction counters.
   `tools/run_all.sh` runs tests and benchmarks; `tools/summarize.py` writes
   `results/summary.md` and the CSVs.

Spike is a separate RISC-V instruction simulator with a C++ model of dot8
in `tools/spike-dot8/`. It supplies instruction counts, not Rocket timing.
The native Mac C model checks arithmetic correctness without simulating
Rocket or measuring its speed.

## What the experiments mean

The baseline is kept stock. Both designs use the same harness, data, and
program layout. Plain functions run first on both designs; their cycle
counts should match exactly. Accelerated outputs must match the plain ones.

Cycle speedup is stock plain cycles divided by accelerated Rocket cycles.
Instruction reduction is plain instructions divided by accelerated
instructions. They can differ because instructions take different numbers
of cycles and because memory misses stall execution. In symbols:

`speedup = instruction reduction * (plain CPI / accelerated CPI)`

Long dot products amortize the clear/read and loop costs. The network has
about 100 KB of first-layer weights, which do not fit in the 16 KB data
cache, so memory delay limits its speedup. FIR also has alignment/padding
overhead: it uses shifted coefficient arrays and one extra group of eight.
`LATENCIES=40` means 40 additional simulated cycles per memory request,
not a measured delay in the Mac's own RAM.

The network is an MLP: 784 image pixels, 128 hidden units with ReLU, and 10
digit outputs. `tools/mnist/train.py` trains and quantizes it and exports
`sw/mnist_net.h`. The checked-in header reports 1,899/2,000 held-out digits
correct (94.95%, rounded to 95.0%). Timing one image and evaluating accuracy
on 2,000 images are separate experiments.

## Run on this Mac

Start in the repository:

```sh
cd /Users/angelali/cse573/rocket-dot8
git branch --show-current
```

For a full installation on a new machine, use the project's installer:

```sh
./install.sh
bash setup.sh
```

`install.sh` installs dependencies and builds Spike; it may update your shell
startup file. `setup.sh` only checks tools and configures PATH when sourced;
it no longer generates Rocket Verilog. `make` finds the installed tools itself.
Using `bash setup.sh` also works from the Mac's default zsh terminal.

This Mac now passes `make check` and has completed the full Rocket sweep
at delays 0, 20, 40, and 80 plus the Spike benchmark. The fresh checks
installed Homebrew's Icarus Verilog, Verilator, RISC-V GCC/binutils, and dtc,
and built Spike into `~/spike-dot8`. Rocket's generated designs and both
simulators are built and reusable. See `PROGRESS.md` for measured results.
Yosys is only needed for generic gate
counting (`make -C hw gates`); it is not required for `make check`.
The current setup checker can still print "Every tool works" after a
missing-Yosys error, so inspect its individual lines and use the actual
test results rather than that final message as evidence.

Run the quick checks first:

```sh
make -C sw host       # native C-model correctness, no Rocket timing
make check           # RTL tests, host checks, RISC-V builds, harness test
```

Successful output ends in `ALL KERNELS MATCH` and `ALL TESTS PASSED`.
The coprocessor testbench should report `ALL 2028 CHECKS PASSED` in each
simulator. Full logs are under `results/logs/`.

Run the complete benchmark experiment:

```sh
make LATENCIES="0 20 40 80"
```

The first run downloads/builds Rocket dependencies and generates Verilog,
then builds the two simulators. Later runs reuse these files. On Apple
Silicon, the pinned firtool executable uses Rosetta; if the generator says
it cannot run, follow its Rosetta installation message.

To run only the measurements after checks have passed:

```sh
make results LATENCIES="0 20 40 80"
```

Read `results/summary.md`. For each delay there is a stock-core CSV
(`rocket-baseline[-latencyN].csv`) and an accelerated-core CSV
(`rocket[-latencyN].csv`), plus `spike.csv` for instruction counts. Delay zero
has no suffix. Check for skipped steps as well as failures: a successful
partial run is not evidence that every simulator ran.

For smaller individual runs:

```sh
make rocket-verilog
make -C sw spike QUICK=1
make -C sw rocket QUICK=1 DESIGN=baseline ARGS="+latency=20"
make -C sw rocket QUICK=1 DESIGN=dot8 ARGS="+latency=20"
```

`QUICK=1` omits the larger cases, so it is a smoke test rather than the final
evaluation. `make -C sw rocket` expects the generated Verilog to exist.

## Use or extend it

Add or modify accelerated kernels in `sw/kernels.c` and register their test
cases in `sw/bench.c`. Keep an independent plain implementation for checking.
The current packed-load interface requires 8-byte-aligned arrays and dot
lengths divisible by eight. FIR has extra readable-padding requirements
documented in `sw/kernels.h`. Accumulation uses a 32-bit total.

Run host checks first, then the hardware tests, Spike, and Rocket. Mac host
timings do not establish a Rocket speedup. Add processor/coprocessor changes
only to the accelerated design and keep `BaselineConfig` stock.

The existing report figures can be regenerated with:

```sh
python3 -m venv /private/tmp/rocket-dot8-report-env
/private/tmp/rocket-dot8-report-env/bin/python -m pip install matplotlib
/private/tmp/rocket-dot8-report-env/bin/python report/figures.py results
```

This existing plot script uses delays 0 and 40. It does not yet provide the
full arbitrary-delay size/savings plots listed as future work in
`PROGRESS.md`. The earlier `make evaluate` and `make plots` additions were
reverted and are not commands on this branch.

`bash report/build.sh` rebuilds the report PDF, Word document, and slides,
but also needs LaTeX, pandoc, poppler, and the Python document/presentation
packages listed in that script. Those tools are separate from benchmarking.

Real-library synthesis and place-and-route need licensed university tools
and the PDK. Run `make synth`/`make layout` on the configured university
server. Yosys's generic gate count on your Mac is not a substitute for
standard-cell area and timing.

`make clean` deletes benchmark results as well as builds. Copy any results
you want to keep before using it.
