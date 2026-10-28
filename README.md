# rocket-dot8

EECS 573 (Fall 2026) group project: Angela Li, Benjamin Datsko, Jordan Jones, Tzu-Hsuan Lee, Wei-Tung Lai.

We add a small helper circuit, a **coprocessor**, to the RISC-V Rocket core. One new instruction multiplies eight pairs of 8-bit numbers at once and adds the results to a running total. We measure how much faster this makes common math kernels and a small neural network. The plan is in [docs/proposal.pdf](docs/proposal.pdf).

The tools are the standard ones: **Verilator** and **Icarus Verilog** for simulation, and **GCC** for RISC-V. They run on Linux, macOS, and Windows (through WSL).

## Status

| Piece | State |
|---|---|
| Coprocessor hardware (`hw/Dot8RoCC.v`) | Done. Passes its testbench (2,028 checks) in Icarus Verilog and in Verilator. The multiplier unit synthesizes in Yosys (about 4,300 generic gates). |
| C functions for the new instructions (`sw/dot8.h`) | Done. Encodings checked by disassembling a RISC-V build. |
| Benchmark kernels (`sw/`) | Done. Every coprocessor version matches the plain version, on a laptop (C model) and on RISC-V in Spike. |
| Spike model of the coprocessor (`tools/spike-dot8/`) | Done. Runs the full benchmark. |
| Rocket simulation in Verilator (`rocket/`), before and after | The memory, console and run loop are done and tested with a stand-in core. Making the Rocket Verilog (`rocket/generate.sh`) has not run end to end yet; see [Rocket Verilog](#rocket-verilog). |
| Before/after cycle counts on Rocket | Not yet: they need the Rocket Verilog. Instruction counts from Spike are in [First numbers](#first-numbers-instruction-counts-from-spike). |

## Setup (once per computer)

**macOS or Linux** (Ubuntu, Debian, Fedora, Arch):

```sh
git clone https://github.com/bendatsko/rocket-dot8.git
cd rocket-dot8
./setup.sh
```

**Windows:** get the repo (with Git for Windows, or GitHub's "Download ZIP"), then double-click `setup.bat`. It installs WSL, a Linux system built into Windows, with Ubuntu, and runs `setup.sh` inside it. The first time, it needs administrator permission and a restart. Run `setup.bat` again after the restart. Then do all the work in the **Ubuntu** terminal (Start menu → Ubuntu). See [Windows notes](#windows-notes).

`setup.sh` installs and builds everything, with no options to pick:

- Verilator 5, Icarus Verilog, a RISC-V GCC, make, a C/C++ compiler, git, Python 3, Yosys, dtc and Java, from the system's package manager (apt, dnf, pacman, or Homebrew on macOS, which it installs if needed). It asks for your password to install packages.
- Spike with the coprocessor model, into `~/spike-dot8`.
- The Rocket Verilog of both designs, into `rocket/generated/` (see [Rocket Verilog](#rocket-verilog)).
- Then it runs the quick tests (`make check`), which should end with **ALL TESTS PASSED**.

The first run takes roughly 30 to 60 minutes; building Spike and making the Rocket Verilog are the slow parts. Running it again is quick, because it skips anything already done.

## Running everything: `make`

From the repo's top folder:

```sh
make
```

That runs every test, then every benchmark, and writes the results for the report:

| File | What is in it |
|---|---|
| `results/summary.md` | The tables for the report: before/after cycles and speedups, instruction counts, and the raw counts of every run |
| `results/rocket-baseline.csv` | Before: the stock Rocket core, plain code |
| `results/rocket.csv` | After: Rocket with dot8, plain and coprocessor code |
| `results/rocket-baseline-latency40.csv`, `results/rocket-latency40.csv` | The same with 40 extra cycles of delay on every memory access |
| `results/spike.csv` | Instruction counts from Spike |
| `results/logs/` | The full output of every step |

The screen shows one line per step (PASS, FAIL or SKIPPED), then the before/after tables, then at the end anything that was skipped and why. A failed step shows the end of its log.

If a file the Rocket Verilog is made from has changed (`hw/Dot8RoCC.v`, `rocket/Dot8Config.scala`), `make` makes the Verilog again first.

Settings go on the `make` line, for example `make LATENCIES="0 20 80"`: `LATENCIES` sets the memory delays for the Rocket runs (default `0 40`), and `MAX_CYCLES` sets the cycle limit per run (default 300 million).

Other targets: `make check` runs only the tests (about a minute), `make results` only the benchmarks and tables, `make rocket-verilog` only remakes `rocket/generated/` if it is out of date, and `make help` lists them all.

Nothing `make` or `setup.sh` writes is committed to git (see `.gitignore`). To keep a set of results in the repo, add it on purpose: `git add -f results/summary.md results/*.csv`.

## Before and after

The point of the project is to compare the processor before and after our changes, on the same programs:

- **Before**: the stock Rocket core, rocket-chip's standard `DefaultConfig` with nothing added, running the plain version of every kernel.
- **After**: Rocket with our changes (so far, the dot8 coprocessor) running the coprocessor version.

Both are defined in `rocket/Dot8Config.scala` (`BaselineConfig` and `Dot8Config`), and both are built and run by the same `make`. Everything else is identical: the same simulation harness, the same memory, the same benchmark program and data. Any later change to the processor goes into `Dot8Config`, so "before" always stays the stock core.

`results/summary.md` has one before/after table per memory delay: before cycles, after cycles, and the speedup (before divided by after). Under each table is a check that the plain code takes the same number of cycles on both cores, which shows our changes did not slow anything else down. The program builds are laid out so that the plain code and all the data sit at the same addresses in both (see `sw/rt/link.ld`).

## Running one piece

Run these from the repo's top folder.

| Command | What it does |
|---|---|
| `make -C hw` | Coprocessor testbench in Icarus Verilog |
| `make -C hw verilator` | The same testbench in Verilator |
| `make -C hw synth` | Gate count of the multiplier unit (Yosys) |
| `make -C sw host` | Benchmark on your own computer with a C model of the coprocessor. Checks answers, no timing. |
| `make -C sw spike` | Benchmark in Spike: instruction counts, a few seconds |
| `make -C sw rocket` | Benchmark on the simulated Rocket with dot8 ("after"): cycle counts. The first run builds the simulator, which takes several minutes. |
| `make -C sw rocket DESIGN=baseline` | The same on the stock core ("before"), plain code only |

Add `QUICK=1` to any `spike` or `rocket` line to run only the small sizes. Each benchmark prints a table (cycles, instructions and speedup for every kernel, and PASS or FAIL), then the same numbers as CSV.

Options for single Rocket runs, added to the `make -C sw rocket` line:

- `ARGS=+latency=40` adds 40 cycles of delay to every memory access.
- `ARGS=+max-cycles=N` changes the cycle limit (default 300 million).
- `ARGS=+trace-mem` prints every memory request the core makes.
- To record waveforms, build with `make -C rocket clean sim TRACE=1` (add `DESIGN=baseline` for the stock core), then add `ARGS=+waves=out.fst` and open `out.fst` in GTKWave.

## How it fits together

```
sw/bench.c, kernels.c   the benchmark: plain and coprocessor version of each kernel
sw/dot8.h               the three new instructions, each one asm line
sw/rt/                  start-up code, printf, memory layout. No C library, so any RISC-V GCC works
        │  make -C sw riscv  →  sw/build/bench.elf and bench.hex
        │  (DESIGN=baseline  →  bench-baseline.elf and .hex: plain code only)
        ▼
rocket/generated/       both Rocket designs as Verilog (made by rocket/generate.sh)
rocket/harness/         memory that loads the .hex file, a console for printing, the run loop
        │  Verilator compiles them into one program per design:
        │  rocket/build/baseline/rocket-sim and rocket/build/dot8/rocket-sim
        ▼
    the program runs on the simulated Rocket, prints its table, and exits
```

The program prints and exits through `tohost`, an address in Rocket's uncached I/O region (0x6000_0000). This is the standard RISC-V simulator mechanism (HTIF), so the same program file also runs in Spike.

## The new instructions

All three use the RISC-V custom-0 opcode (0x0B). From C they are ordinary function calls in `sw/dot8.h`, each one raw instruction in an `asm` line. GCC, the assembler, and the linker are not changed.

| C call | What it does |
|---|---|
| `dot8_clear()` | running total = 0 |
| `dot8_mac(w, x)` | running total += w0\*x0 + w1\*x1 + ... + w7\*x7 (eight signed 8-bit numbers in each 64-bit word) |
| `dot8_read()` | returns the running total (32 bits) |

A dot product of 784 numbers is one `dot8_clear()`, 98 `dot8_mac()` calls, and one `dot8_read()`. See `dot_dot8()` in `sw/kernels.c`.

Why it should help: a stock RISC-V core does one multiply-accumulate at a time (load, load, multiply, add), so 32 instructions for eight. Rocket's registers are 64 bits wide, so each one already holds eight 8-bit numbers. With the coprocessor, eight multiply-accumulates take 2 loads and 1 instruction. The core itself is not changed.

## Rocket Verilog

Rocket is written in Chisel, a hardware language built on Scala, so its Verilog has to be produced by running Chisel. `rocket/generate.sh` does that with rocket-chip, the official Rocket repository (no Chipyard). It builds both designs from `rocket/Dot8Config.scala` (for "after", it adds our `hw/Dot8RoCC.v`) and writes them to `rocket/generated/baseline/` and `rocket/generated/dot8/`.

You don't run it by hand: `setup.sh` runs it the first time, and `make` runs it again whenever one of its source files changes. The output stays on your computer and is not committed. The first run takes about 15 minutes and needs about 1 GB of disk and 6 GB of RAM.

What the script uses, all pinned to versions that are known to work together: rocket-chip commit `ece7b9ad` (Sept 2026), Chisel 6.7.0, mill 0.11.1 (rocket-chip's build tool), and firtool 1.75.0 (the Chisel-to-Verilog compiler). Both designs are rocket-chip's standard `DefaultConfig` (one Rocket core, 16 KB instruction and data caches, floating-point unit, 16 MB of memory in the simulation) with two changes the simulation needs and that do not affect speed: the core starts straight at the program, and there is no debug module. "After" adds the coprocessor.

**Not yet tested end to end.** Every step that could run where this was written was tested: the downloads, the folder setup, firtool, the wrapper script, and the whole simulation harness with stand-in designs. The Chisel compile step could not run there, because it downloads Scala and Chisel from Maven Central, which was blocked. So the first run may stop with an error. If it does, the output is in `results/logs/rocket-verilog.log` (or on screen during `setup.sh`).

To run everything on GitHub's machines instead (no local install), use **Actions → Full run → Run workflow**. It runs `setup.sh` and `make` on a fresh Ubuntu machine and shows `results/summary.md` on the run's summary page.

## Fast check in Spike

Spike is the standard RISC-V instruction simulator. It runs the full benchmark in seconds, but it counts one cycle per instruction, so it shows instruction counts, not real timing. `setup.sh` builds it, and `make` runs it; on its own: `make -C sw spike`.

## First numbers: instruction counts from Spike

From [results/spike_instruction_counts.txt](results/spike_instruction_counts.txt). These are **instructions, not cycles**. Real cycles on Rocket can come out higher or lower: Rocket's multiplier takes several cycles per multiply, which should help the coprocessor, and waiting on memory and handing instructions to the coprocessor will hurt it.

| Kernel | Shape | Instructions, plain | Instructions, dot8 | Ratio |
|---|---|---|---|---|
| dot | n=4096 | 28,688 | 3,093 | 9.3x |
| gemv | 128x784 | 703,507 | 76,439 | 9.2x |
| mlp | 784-128-10 | 714,721 | 79,658 | 9.0x |
| gemm | 32x32x64 | 467,404 | 58,830 | 7.9x |
| gemm | 16x16x16 | 30,972 | 5,630 | 5.5x |
| fir | 64 taps | 116,753 | 22,070 | 5.3x |
| conv3x3 | 16 channels | 1,197,778 | 284,458 | 4.2x |
| fir | 16 taps | 30,737 | 9,782 | 3.1x |
| conv3x3 | 8 channels | 341,714 | 115,498 | 3.0x |

The pattern already shows: long dot products get close to the ideal 32-to-3 ratio (10.7x). Short ones (8 channels, 16 taps, K=16) lose much of the gain to loop overhead, setup, and the FIR padding. That is the story for the evaluation section.

## Kernels

BLAS is the standard library of linear-algebra routines. We use the same operations on 8-bit integers with 32-bit running totals.

| Kernel | What it computes | Where it shows up | Sizes |
|---|---|---|---|
| DOT (BLAS level 1) | one dot product of two vectors | the building block of everything below | 64, 512, 4096 |
| GEMV (BLAS level 2) | matrix times vector | every fully connected neural-network layer | 64x64, 128x784 |
| GEMM (BLAS level 3) | matrix times matrix | batched inference, most ML workloads | 16x16x16, 32x32x64 |
| 3x3 convolution | sliding weighted sum over an image | image filters, convolutional network layers | 10x10, 8 and 16 channels |
| FIR filter | sliding weighted sum over a signal | audio and signal processing | 256 outputs, 16 and 64 taps |
| MLP | 784 inputs, 128 hidden neurons (ReLU), 10 outputs | the network from the proposal | one image |

For each kernel the benchmark reports cycles and instructions for both versions, the speedup, and PASS or FAIL. Each version runs once untimed first, so both start with warm caches.

Two places where the coprocessor's groups of eight cost something, which the analysis should point out:

- **FIR filter.** Each output's window of samples usually doesn't start on an 8-byte boundary, and Rocket can't load a misaligned 64-bit word. So the coprocessor version keeps 8 shifted copies of the filter taps, padded with zeros, and pays for one extra group of eight per output.
- **GEMM.** The second matrix is stored transposed so that each output is a dot product of two rows that sit next to each other in memory.

FFT doesn't fit this coprocessor: its basic step combines numbers two at a time, not as a long dot product. That makes it a useful example of a kernel the coprocessor can't speed up.

## Repo layout

```
setup.sh, setup.bat      install everything (Linux/macOS, Windows)
Makefile                 make (everything), make check (tests only)
tools/run_all.sh         what make runs, step by step
tools/summarize.py       turns the benchmark runs into results/summary.md and the CSV files
hw/Dot8RoCC.v            the coprocessor: dot8_unit (the math) and Dot8RoCC (talks to Rocket)
hw/tb/tb_dot8.v          testbench for the coprocessor alone
sw/                      benchmark, kernels, dot8.h, and rt/ (runtime for RISC-V)
rocket/Dot8Config.scala  the two Rocket designs: stock (before) and with our coprocessor (after)
rocket/generate.sh       makes rocket/generated/ (the Rocket Verilog of both designs)
rocket/make_wrapper.py   gives each generated design simple port names (RocketTop.sv)
rocket/harness/          simulation memory, console, run loop, and a self-test
rocket/generated/        the Rocket Verilog, made on your computer (not in git)
tools/spike-dot8/        the coprocessor as a Spike model, and a script that builds Spike with it
.github/workflows/       GitHub Action "Full run": setup.sh and make on GitHub's machines
results/                 what make writes (summary.md, CSV files, logs/; not in git)
docs/proposal.pdf        the submitted proposal
```

## Windows notes

- Everything runs inside Ubuntu (WSL). Open **Ubuntu** from the Start menu. `setup.bat` prints the `cd` command for your repo folder; your C: drive is under `/mnt/c`.
- Building the Rocket simulation is several times faster when the repo lives in Ubuntu's own folders instead of on the C: drive. To set that up, in Ubuntu:

  ```sh
  sudo apt install -y gh && gh auth login
  gh repo clone bendatsko/rocket-dot8 ~/rocket-dot8 && cd ~/rocket-dot8 && ./setup.sh
  ```

  Then use that copy, and not the one on C:, from now on.
- If a script fails with `$'\r': command not found`, Git converted its line endings to the Windows style. Run `git config --global core.autocrlf input`, then clone the repo again.

## Troubleshooting

- **A command is "not found" right after setup**: close the terminal and open a new one.
- **`./setup.sh: Permission denied`**: run `bash setup.sh` instead (the same goes for the other `.sh` scripts).
- **`TRAP: mcause=...`** in the program's output: the program crashed. The lines after it say why. `mcause=2` (illegal instruction) on a dot8 instruction means the coprocessor is not attached to the core. `mcause=4` or `6` means a misaligned load or store: `dot8_load()` needs an 8-byte-aligned address.
- **`TIMEOUT`**: the program did not finish within the cycle limit. Raise it with `ARGS=+max-cycles=N`. If the program printed nothing at all, run it with `ARGS=+trace-mem`: the first requests should be reads from 0x80000000, where the program starts. If there are none, the core did not start.
- **A failed assertion** inside the Rocket design stops the simulation with a message naming the Verilog file and line.

## Instructor feedback from the proposal meeting

| Feedback | What we did |
|---|---|
| Access the coprocessor with a raw `asm` line. Don't extend GCC, the assembler, or the linker. | `sw/dot8.h`. Each instruction is one `.insn` line. No toolchain changes. |
| Make sure you have performance analysis. | `sw/bench.c` measures cycles and instructions for both versions of every kernel. |
| What kernels benefit? Look at BLAS and other multiply-accumulate kernels. | DOT, GEMV, GEMM, convolution, FIR, and the MLP. See [Kernels](#kernels). |
| Consider CVA6 instead of Rocket. | We stayed with Rocket. It is what the project prompt and our proposal name, and there is more room to improve on it. |
| If you do synthesis, only do the functional unit. | `dot8_unit` in `hw/Dot8RoCC.v` is the only module to synthesize. |

## To-do

Put your name next to anything you take. The final report needs a "Group Dynamics" section saying who did what, so keep this list current.

**Get the real numbers**
- [ ] First run of the Rocket Verilog (`./setup.sh`, or Actions → Full run), and fix anything that breaks
- [ ] Everyone: `git pull`, `./setup.sh`, then `make`
- [ ] Keep one agreed set of results: `git add -f results/summary.md results/*.csv`
- [ ] Compare the Rocket cycle counts with the Spike instruction counts
- [ ] Repeat with a few more memory delays (`make results LATENCIES="0 20 40 80"`)

**Checkpoint**
- [ ] Status report: before/after numbers, testbench passing

**Finish the evaluation**
- [ ] Plots from the before/after tables: speedup against size, and instructions saved against cycles saved
- [ ] Explain the gaps: waiting on memory, the cost of talking to the coprocessor, loop overhead, the FIR padding
- [ ] Real MNIST weights: train and quantize the network in Python, export it to C, report accuracy (the timing will not change)
- [ ] Synthesize `dot8_unit` alone for area and timing with a real cell library (`make -C hw synth` only gives a generic gate count)
- [ ] Optional: FFT, as a kernel the coprocessor can't help

**Ideas to try once the numbers are in** (each goes into `Dot8Config` or the coprocessor; "before" stays the stock core)
- [ ] Unroll the inner `dot8_mac` loops
- [ ] Combine the last multiply-accumulate and the read into one instruction
- [ ] Let the coprocessor load its own data through Rocket's memory port, so the core stops spending two loads per group of eight
- [ ] Split the multiply and the add into two clock cycles if synthesis shows the unit is too slow

**Final**
- [ ] Presentation
- [ ] Final report, including the Group Dynamics section
