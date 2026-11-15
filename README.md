# rocket-dot8

EECS 573 (Fall 2026) group project: Benjamin Datsko, Angela Li, Jordan Jones, Tzu-Hsuan Lee, Wei-Tung Lai.

We add a small helper circuit, a **coprocessor**, to the RISC-V Rocket core. One new instruction multiplies eight pairs of 8-bit numbers at once and adds the results to a running total. We measure how much faster this makes common math kernels and a small neural network.

The tools are the standard ones: **Verilator** and **Icarus Verilog** for simulation, and **GCC** for RISC-V. They run on Linux, macOS, and Windows (through WSL).

## Status

| Piece | State |
|---|---|
| Coprocessor hardware (`hw/Dot8RoCC.v`) | Done. Passes its testbench (2,028 checks) in Icarus Verilog and in Verilator. |
| C functions for the new instructions (`sw/dot8.h`) | Done. Encodings checked by disassembling a RISC-V build. |
| Benchmark kernels (`sw/`) | Done. Every coprocessor version gives the same answers as the plain version: on a laptop (C model), in Spike, and on the simulated Rocket. |
| Digit network (`sw/mnist_net.h`, `tools/mnist/`) | Done. Trained weights; 95.0% of 2,000 held-out digits right in 8-bit integers. Timed per layer and per image. See [The digit network](#the-digit-network). |
| Spike model of the coprocessor (`tools/spike-dot8/`) | Done. |
| Rocket simulation in Verilator (`rocket/`), before and after | Done. Runs on macOS, Windows (WSL) and the University of Michigan servers. |
| Before/after cycle counts on Rocket | Done: 12.7x faster on a long dot product, 8.4x on the digit network per image (5.9x with slow memory). See [Results](#results). |
| Synthesis and layout (`make synth`, `make apr`) | Synthesis done (TSMC 16 nm): 951 µm², meets 1 GHz. Place and route: the first run had DRC errors and a damaged GDS; the flow is fixed and needs one more run on the server. See [Synthesis and layout](#synthesis-and-layout). |
| Final report (`report/report.pdf`, also `report/report.docx`) and slides (`slides/rocket-dot8.pptx`) | Done, from these results. `bash report/build.sh` remakes all three. |

## Setup (once per computer)

**macOS or Linux** (Ubuntu, Debian, Fedora, Arch, and the University of Michigan servers):

```sh
git clone https://github.com/bendatsko/rocket-dot8.git
cd rocket-dot8
./install.sh
make
```

**Windows:** get the repo (with Git for Windows, or GitHub's "Download ZIP"), then double-click `install.bat`. It installs WSL, a Linux system built into Windows, with Ubuntu, and runs `install.sh` inside it. The first time, it needs administrator permission and a restart. Run `install.bat` again after the restart. Then do all the work in the **Ubuntu** terminal (Start menu → Ubuntu). See [Windows notes](#windows-notes).

Three scripts, each doing one thing:

| Script | What it does | When |
|---|---|---|
| `./install.sh` | Installs the tools on this computer, with no options to pick: Verilator 5, Icarus Verilog, a RISC-V GCC, make, a C/C++ compiler, git, Python 3, Yosys, dtc and Java, from the system's package manager (apt, dnf, pacman, or Homebrew on macOS, which it installs if needed; asks for your password), and Spike with the coprocessor model, built into `~/spike-dot8`. It builds nothing inside the repo. 10 to 30 minutes the first time (Spike is the slow part); seconds when run again, since it skips what is already there. | Once per computer |
| `source setup.sh` | Puts the tools on the terminal's PATH (and, on the University of Michigan servers, loads the chip-layout tool modules), then prints every tool's version and says what is missing. Installs and builds nothing. `make` does not need it: `make` finds the tools by itself. | When you want to run `verilator`, `spike`, `innovus` etc. by hand, or to check the install |
| `./uninstall.sh` | Removes what `install.sh` installed: `~/.rocket-dot8-tools`, `~/spike-dot8`, the Verilator it built, the lines it added to your shell start-up file, and the packages only this project uses (Verilator, Icarus Verilog, Yosys, dtc, the RISC-V GCC). Keeps the compiler, make, git, Python, Java and Homebrew. | When you want the dependencies gone |

Everything inside the repo is built by `make`, and only when it is missing or older than its sources: the Rocket Verilog (about 15 minutes the first time, see [Rocket Verilog](#rocket-verilog)), the simulators, the benchmark. So after `git pull`, run `make`, not `install.sh`: if the pull changed the RTL, `make` remakes the Rocket Verilog; if not, it goes straight to the tests.

Two terminals can run `make` at the same time as long as they build different things, for example `make all` in one and `make layout` in the other: they write to different folders. Two `make all` at once do not work: they build the same files.

**On a shared server without sudo**, such as the University of Michigan EECS servers, the same `./install.sh` works without a password: it can't install packages there, so it puts the tools in your home folder instead (`~/.rocket-dot8-tools`, about 4.5 GB), from conda-forge's prebuilt packages: Verilator, Icarus Verilog, Java 17, dtc, Yosys, GCC and a RISC-V GCC (GCC 16.2). `make` finds them there by itself; nothing else on the server changes. If your home folder is short on space, put the tools elsewhere: `ROCKET_DOT8_TOOLS=/path/to/folder ./install.sh`, and run `make` with the same `ROCKET_DOT8_TOOLS`.

## Running everything: `make`

From the repo's top folder:

```sh
make
```

That runs every test, then every benchmark, and writes the results for the report. It does not do the chip layout; that is `make layout` (see [Synthesis and layout](#synthesis-and-layout)).

| File | What is in it |
|---|---|
| `results/summary.md` | The tables for the report: before/after cycles and speedups, where each speedup comes from, instruction counts, and the raw counts of every run |
| `results/rocket-baseline.csv` | Before: the stock Rocket core, plain code |
| `results/rocket.csv` | After: Rocket with dot8, plain and coprocessor code |
| `results/rocket-baseline-latency40.csv`, `results/rocket-latency40.csv` | The same with 40 extra cycles of delay on every memory access |
| `results/spike.csv` | Instruction counts from Spike |
| `results/logs/` | The full output of every step |

The screen shows one line per step (PASS, FAIL or SKIPPED), then the before/after tables, then at the end anything that was skipped and why. A failed step shows the end of its log.

If a file the Rocket Verilog is made from has changed (`hw/Dot8RoCC.v`, `rocket/Dot8Config.scala`), `make` makes the Verilog again first.

Settings go on the `make` line, for example `make LATENCIES="0 20 80"`: `LATENCIES` sets the extra memory delays for the Rocket runs (default `0 40`, see [What sets the timing](#what-sets-the-timing)), and `MAX_CYCLES` sets the cycle limit per run (default 300 million).

Other targets: `make check` runs only the tests (about a minute), `make results` only the benchmarks and tables, `make rocket-verilog` only remakes `rocket/generated/` if it is out of date, `make synth`, `make apr` and `make layout` do the chip layout (licensed tools only), and `make help` lists them all.

Cleaning up:

| Command | Deletes | Keeps |
|---|---|---|
| `make clean` | builds, benchmark results (`results/`) | the Rocket Verilog (minutes to remake), the chip layout output |
| `make layout-clean` | the chip layout output | everything else |
| `make nuke` | everything that is not source: all of the above, the Rocket Verilog and rocket-chip's downloads, LaTeX and Python leftovers | only the source. Then `make` remakes everything except the layout. |

What git keeps: the source, `results/summary.md` and the CSVs (so everyone sees the latest numbers), and the chip layout output (see [Synthesis and layout](#synthesis-and-layout)). It leaves out the builds, the logs, the Rocket Verilog (`rocket/generated/`, remade on each computer) and rocket-chip's downloads (see `.gitignore`).

## Before and after

The point of the project is to compare the processor before and after our changes, on the same programs:

- **Before**: the stock Rocket core, rocket-chip's standard `DefaultConfig` with nothing added, running the plain version of every kernel.
- **After**: Rocket with our changes (the dot8 coprocessor) running the coprocessor version.

Both are defined in `rocket/Dot8Config.scala` (`BaselineConfig` and `Dot8Config`), and both are built and run by the same `make`. Everything else is identical: the same simulation harness, the same memory, the same benchmark program and data. Any later change to the processor goes into `Dot8Config`, so "before" always stays the stock core.

`results/summary.md` has one before/after table per memory delay: before cycles, after cycles, and the speedup (before divided by after), followed by a table that splits each speedup into its two parts (see [Where the speedup comes from](#where-the-speedup-comes-from)).

Under each table is a check that the plain code takes exactly the same number of cycles on both cores, to the cycle. That shows adding the coprocessor slowed nothing else down, and that the comparison is fair. Three things make it exact:

1. **One program.** The baseline build and the coprocessor build are the same program. They differ in one number, which tells the program at run time whether to run the coprocessor versions. So every instruction and every piece of data sits at the same address on both cores.
2. **Plain versions first.** The benchmark times every plain version first (pass 1), and only then every coprocessor version (pass 2), checking its answers against pass 1. Up to the end of pass 1, both cores run exactly the same instructions on exactly the same data.
3. **Same starting state.** The simulators start every register and memory at zero. With random start values (Chipyard's default), the two designs would draw different random numbers, because one has more registers, and the branch predictor and caches would start differently.

Without these, an earlier run showed the plain code taking up to 20 cycles (2.4%) longer or shorter on one core than the other, and up to 60 cycles (7%) with the extra memory delay, only because of where things happened to sit in memory and what state the caches and branch predictor started in.

## Running one piece

Run these from the repo's top folder.

| Command | What it does |
|---|---|
| `make -C hw` | Coprocessor testbench in Icarus Verilog |
| `make -C hw verilator` | The same testbench in Verilator |
| `make -C hw gates` | Quick gate count of the coprocessor block (Yosys, generic gates). Real area and timing: [Synthesis and layout](#synthesis-and-layout). |
| `make -C sw host` | Benchmark on your own computer with a C model of the coprocessor. Checks answers, no timing. |
| `make -C sw spike` | Benchmark in Spike: instruction counts, a few seconds |
| `make -C sw rocket` | Benchmark on the simulated Rocket with dot8 ("after"): cycle counts. The first run builds the simulator, which takes several minutes. |
| `make -C sw rocket DESIGN=baseline` | The same on the stock core ("before"), plain code only |

Add `QUICK=1` to any `spike` or `rocket` line to run only the small sizes. Each benchmark prints two tables (pass 1: cycles and instructions of every plain version; pass 2: the same for every coprocessor version, its speedup, and PASS or FAIL), then all the numbers as CSV.

Options for single Rocket runs, added to the `make -C sw rocket` line:

- `ARGS=+latency=40` adds 40 cycles of delay to every memory access.
- `ARGS=+max-cycles=N` changes the cycle limit (default 300 million).
- `ARGS=+trace-mem` prints every memory request the core makes.
- To record waveforms, add `TRACE=1` (and `DESIGN=baseline` for the stock core) and `ARGS=+waves=out.fst`, then open `out.fst` in GTKWave. The recording simulator builds into `rocket/build/<design>-waves/`, so the normal one stays as it is.

## How it fits together

```
sw/bench.c, kernels.c   the benchmark: plain and coprocessor version of each kernel
sw/dot8.h               the three new instructions, each one asm line
sw/rt/                  start-up code, printf, memory layout. No C library, so any RISC-V GCC works
        │  make -C sw riscv  →  sw/build/bench.elf and bench.hex
        │  (DESIGN=baseline  →  bench-baseline.elf and .hex: the same program,
        │   set to run only the plain versions, for the stock core)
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

Why it helps: a stock RISC-V core does one multiply-accumulate at a time. In the compiled plain loop that is 7 instructions each (load, load, multiply, add, two address steps, and the loop branch), so 56 for eight. Rocket's registers are 64 bits wide, so each one already holds eight 8-bit numbers. With the coprocessor, eight multiply-accumulates take 6 instructions: load, load, `dot8_mac`, two address steps and the branch. The core itself is not changed.

## Rocket Verilog

Rocket is written in Chisel, a hardware language built on Scala, so its Verilog has to be produced by running Chisel. `rocket/generate.sh` does that with rocket-chip, the official Rocket repository (no Chipyard). It builds both designs from `rocket/Dot8Config.scala` (for "after", it adds our `hw/Dot8RoCC.v`) and writes them to `rocket/generated/baseline/` and `rocket/generated/dot8/`.

You don't run it by hand: `make` runs it when `rocket/generated/` is missing or older than one of its source files. The output stays on your computer and is not committed. The first run takes about 15 minutes and needs about 1 GB of disk and 6 GB of RAM.

What the script uses, all pinned to versions that are known to work together: rocket-chip commit `ece7b9ad` (Sept 2026), Chisel 6.7.0, mill 0.11.1 (rocket-chip's build tool), and firtool 1.75.0 (the Chisel-to-Verilog compiler). Both designs are rocket-chip's standard `DefaultConfig` (one Rocket core, 16 KB instruction and data caches, floating-point unit, 16 MB of memory in the simulation) with two changes the simulation needs and that do not affect speed: the core starts straight at the program, and there is no debug module. "After" adds the coprocessor.

It has run end to end on macOS, on Windows (WSL), and on the University of Michigan servers.

To run everything on GitHub's machines instead (no local install), use **Actions → Full run → Run workflow**. It runs `install.sh` and `make` on a fresh Ubuntu machine and shows `results/summary.md` on the run's summary page.

## Synthesis and layout

An extra for the end of the project: it turns the coprocessor into a real chip layout, with its area, power, timing, and a picture for the slides. Nothing else in the project needs it.

It needs three things that an ordinary computer does not have:

- **Synopsys Design Compiler** (synthesis) and **Cadence Innovus** (place and route), with licenses.
- **A process kit (PDK):** the standard-cell libraries and layer rules of a real process.
- **Ali's APR driver** from the Cerberus supervisor flow, in `hw/apr/generic_flow/`.

On a computer without the tools, `make synth`, `make apr` and `make layout` say that the tools or their licenses are missing and stop.

**On the University of Michigan servers** (what it is set up for: TSMC 16 nm, typical corner, 0.8 V, 1 GHz clock, the same kit and flow as Ben's Cerberus supervisor chip), from the repo's top folder:

```sh
make layout
```

It loads the tool modules itself (`hw/load_modules.bash`) when Design Compiler or Innovus is not on the PATH yet; on those servers the tools already find the university's license servers. If it still says the tools are missing, run `eecstokens` and `aklog`, then try again.

**Anywhere else with the tools.** The kit and the license servers are settings:

```sh
make layout PDK_ROOT=/path/to/CRN16FFCLL/2025.02          # the same TSMC kit, installed elsewhere
make layout PDK=mykit PDK_ROOT=/path/to/kit                # another kit: hw/pdk/mykit.tcl
make layout SNPSLMD_LICENSE_FILE=port@host CDS_LIC_FILE=port@host   # license servers, if the tools don't know them
```

Each kit is one settings file in `hw/pdk/`: library paths, cell names, routing layers and power layout. `hw/pdk/tsmc16.tcl` is the one in use; for an open-source kit or another foundry's, copy `hw/pdk/template.tcl` (it explains every setting) and fill it in. `hw/pdk/README.md` has the details.

What gets laid out is `dot8_block` (`hw/dot8_block.v`): `Dot8RoCC` exactly as it sits in Rocket, with only the 184 pins it uses. Rocket's coprocessor port has 1,278 wires, most of them for memory and floating-point features dot8 never touches; the wrapper ties those off. Rocket itself is not synthesized (the instructor's advice: only the functional unit).

| Step | Output |
|---|---|
| `make synth` | `hw/synth/results_<PDK>/dot8_block.syn.v` (netlist), `.sdc`, `.sdf`, and `.syn.rpt` (area, power, cells, timing). Area and the worst path also print on screen. |
| `make apr` | `hw/apr/results_<PDK>/dot8_block/`: the GDS, netlists, `reports/` (timing, gate count, DRC, connectivity) and `dot8_block.layout.gif`, a picture of the finished block. The picture needs a display, so run it from a VNC session. |

`hw/apr/render_gds.py` turns the finished GDS into pictures and numbers for the slides, with no license or display (it needs only `pip3 install klayout`): `report/generated/layout_die.png` (the whole block, every layer), `layout_cells.png` (one full adder: fins, gates, contacts and first metal), and `layout_stats.json` (size, transistors, cells, flip-flops, and the timing, DRC and area from the reports). `bash report/build.sh` runs it when klayout is installed.

`tools/waves.py` draws the waveform slide: one dot product of 64 numbers (`sw/wave.c`, built by `make -C sw wave`), recorded cycle by cycle on both simulated cores (`make -C rocket sim TRACE=1`, which builds into `rocket/build/<design>-waves/` and leaves the normal simulator alone). It reads the clock, each retired instruction, the multiplier's busy state and dot8's commands from the waveforms and writes `report/generated/slide_waves.png` and `waves.json`. It needs `pip3 install pywellen`; `bash report/build.sh` runs it when the Rocket Verilog is there.

`make apr` fails unless Innovus's routing (DRC), geometry and connectivity checks come out clean. Connectivity means every signal net connected, and VDD and VSS each one piece of rings, stripes and rails with no dangling wire (the check of Ben's supervisor flow). The die is exactly square; `make apr BLOCK_ASPECT=2` makes it twice as wide as tall.

This output is committed to git, so everyone can open the GDS in KLayout and read the reports: everything in `hw/synth/results_<PDK>/` and `hw/apr/results_<PDK>/`, except the logs and Innovus's saved databases (`dbsave/`, hundreds of MB). The GDS and the netlists hold TSMC 16 nm library data, so keep the repository private.

**Results of the first run** (November 6, 2026, University of Michigan server; TSMC 16 nm, typical corner, 0.8 V, 25 °C; 1 GHz clock with 0.25 ns of clock uncertainty). The place-and-route column is replaced after the next run:

| | After synthesis (Design Compiler) | After place and route (Innovus) |
|---|---|---|
| Logic cell area | 951 µm² | 1,379 µm² |
| Logic cells | 2,052, of which 70 flip-flops | 2,276 (4,827 with filler, tap and other physical cells) |
| Block | | 3,141 µm² (core 1,937 µm², 71% of it logic) |
| Worst setup slack at 1 GHz | 0.00 ns: met | −0.013 ns: missed by 13 ps |
| Worst hold slack | | +0.050 ns: met |
| Checks | | Antenna clean; every signal net connected; VDD and VSS each one piece, with one dangling VDD wire. 91 DRC errors: 90 in the via stacks Innovus built where the first VDD stripe sat on the edge of the core (VIA6 cut spacing, M6 minimum step), and one end-of-line spacing between the `clock` and `cmd_rs2[53]` pins at a corner of the block |

The worst path, after synthesis and after place and route, runs from the `rs1` operand pins through the multipliers and adder tree into the running total; it includes 0.40 ns of input delay that the constraints assume for the wires from Rocket. Clock tree synthesis inserted no clock buffers in this run, and the final timing still treated the clock as ideal.

Innovus's own connectivity count said 80 problems. 77 of them are not opens: each is the band of the cells' VPP or VBB (well) pins along a cell row, which reach VDD and VSS through the tap cells, not through metal Innovus checks. The other three are the dangling VDD wire and one line for each power net saying its mesh does not reach those bands.

The committed GDS does not open in KLayout, and 13 of the 96 gzipped reports are damaged. The damage is git's, not Innovus's: it happened when the files were committed on the server. The repo's old `.gitattributes` line `* text=auto eol=lf` makes git older than 2.10 (git 1.8 on the University of Michigan servers) treat every file as text, so it turned each CR LF byte pair in these binary files into a lone LF. `.gitattributes` now marks the layout files as binary, which git 1.8 respects, so the next commit stores them intact. The layout picture (`dot8_block.layout.gif`) was not made in this run, because Innovus ran without a display.

What the next run changes (`hw/apr/dot8.apr.tcl`): the power stripes are centred in the core, none on its edge; the pins stay off the corners, with the clock pin in the middle of the left edge; the die is exactly square, 59.04 × 59.04 µm (the core rounds up to whole placement sites and cell rows); timing after clock tree synthesis uses the real clock network; and the connectivity check is the supervisor flow's, described above.

On any computer, `make -C hw gates` gives a quick generic gate count of the same block with Yosys (about 4,900 gates and 70 flip-flops).

## Fast check in Spike

Spike is the standard RISC-V instruction simulator. It runs the full benchmark in seconds, but it counts one cycle per instruction, so it shows instruction counts, not real timing. `install.sh` builds it, and `make` runs it; on its own: `make -C sw spike`.

## Results

From the run on the University of Michigan server on November 6, 2026, with the benchmark compiled with GCC 16.2 (`results/summary.md` has every count). "Before" is the plain version on the stock core, "after" the coprocessor version on the core with dot8. The plain code took exactly the same number of cycles on both cores at both memory delays, and every coprocessor answer matched.

| Kernel | Shape | Before (cycles) | After (cycles) | Speedup | Speedup, memory +40 |
|---|---|---|---|---|---|
| dot | n=64 | 833 | 108 | 7.7x | 9.0x |
| dot | n=512 | 6,156 | 568 | 10.8x | 9.0x |
| dot | n=4096 | 49,537 | 3,911 | **12.7x** | 11.7x |
| gemv | 64x64 | 46,108 | 5,143 | 9.0x | 8.4x |
| gemv | 128x784 | 1,129,091 | 114,049 | 9.9x | 6.6x |
| gemm | 16x16x16 | 52,643 | 9,368 | 5.6x | 5.6x |
| gemm | 32x32x64 | 801,320 | 86,505 | 9.3x | 9.3x |
| conv3x3 | 10x10, 8 channels | 535,470 | 130,013 | 4.1x | 4.1x |
| conv3x3 | 10x10, 16 channels | 1,881,046 | 350,961 | 5.4x | 5.4x |
| fir | 256 outputs, 16 taps | 52,594 | 13,925 | 3.8x | 3.8x |
| fir | 256 outputs, 64 taps | 199,753 | 26,342 | 7.6x | 7.6x |
| mlp | layer 1 (784 to 128) | 1,101,741 | 130,749 | 8.4x | 5.9x |
| mlp | layer 2 (128 to 10) | 14,430 | 1,505 | 9.6x | 9.6x |
| mlp | 784-128-10, one image | 1,116,718 | 132,868 | **8.4x** | 5.9x |

## Where the speedup comes from

Every speedup is the product of two factors:

**Speedup = (how many times fewer instructions) x (how many times fewer cycles each instruction takes)**

| Kernel | Shape | Instructions per MAC, before → after | Fewer instructions | Cycles per instruction, before → after | Fewer cycles per instruction | Speedup |
|---|---|---|---|---|---|---|
| dot | n=4096 | 7.00 → 0.76 | 9.3x | 1.73 → 1.26 | 1.37x | 12.7x |
| mlp | 784-128-10, one image | 7.03 → 0.78 | 9.0x | 1.56 → 1.67 | 0.94x | 8.4x |
| mlp, memory +40 | 784-128-10, one image | 7.03 → 0.78 | 9.0x | 1.66 → 2.53 | 0.66x | 5.9x |
| gemm | 16x16x16 | 7.50 → 1.37 | 5.5x | 1.71 → 1.67 | 1.03x | 5.6x |
| conv3x3 | 10x10, 8 channels | 9.43 → 3.22 | 2.9x | 1.54 → 1.09 | 1.41x | 4.1x |
| fir | 256 outputs, 16 taps | 7.44 → 2.39 | 3.1x | 1.73 → 1.42 | 1.21x | 3.8x |

(`results/summary.md` has this table for every kernel and both memory delays.)

**Fewer instructions.** In a long loop, the plain version spends 7 instructions per multiply-accumulate (56 per eight) and the coprocessor version 6 per eight, so at best 9.3x fewer. Every dot product also has fixed costs that the coprocessor does not shrink: the function call, `dot8_clear`, `dot8_read`, storing the result, and setting up the loop. Long dot products (n=4096, the 784-wide network layer) hide those costs and reach about 9x fewer. Short ones do not: GEMM with K=16 is two `dot8_mac` per output, the 8-channel convolution one `dot8_mac` per filter position, and the 16-tap FIR filter pays an extra group of eight zeros for every output (see [Kernels](#kernels)).

**Fewer cycles per instruction.** The plain loop waits on Rocket's multiplier, which works through 8 bits per cycle, so a plain instruction averages about 1.6 to 1.7 cycles. `dot8_mac` finishes in one cycle; the coprocessor loop averages about 1.26 cycles per instruction, mostly because `dot8_mac` waits for the load just before it (issuing the loads earlier removes that wait; see [How far can this go](#how-far-can-this-go)). That is the extra 1.37x on the long dot product, and why 9.3x fewer instructions became 12.7x fewer cycles.

**Memory.** The data cache holds 16 KB. The network's first layer has 100 KB of weights, so every 64-byte line of weights misses, and the cache handles one miss at a time. A miss costs about 15 cycles with no extra delay and about 55 with 40 extra (worked out from the GEMV numbers). The plain version spends most of its time multiplying, so the misses hardly show; the coprocessor version is 9 times shorter, so the same misses are a big part of it. Even with no extra delay, the network's coprocessor version takes more cycles per instruction than the plain one (1.67 against 1.56). With the extra delay the network drops from 8.4x to 5.9x, while the dot product, whose 8 KB fits in the cache, keeps 11.7x.

## How far can this go

One dot product of 4096 numbers that sits in the cache. The first two rows are from the results above; the unrolled loops were measured separately on the simulated Rocket with dot8 (not part of `make`).

| Version | Cycles per 8 multiply-accumulates | Speedup over plain |
|---|---|---|
| Plain C | 97 | 1x |
| dot8, the loop as it is now | 7.6 | 12.7x |
| dot8, loop unrolled 4 times, loads first | 4.1 | about 23x |
| dot8, loop unrolled 8 times, loads first | 3.6 | about 27x |

The unrolled loops are a software change only. They help because the core issues the loads early, so `dot8_mac` never waits for one, and the loop's own instructions are shared by four or eight groups.

With the core doing the loads, the floor is about 3 cycles per eight: two loads and one `dot8_mac`, one instruction per cycle. That is about 32x. To go further, the core has to stop moving the data:

- **Keep one operand inside the coprocessor.** In a matrix-vector product (every network layer) the same input vector is used for every row. Load it into a small buffer in the coprocessor once (the network's 784 inputs take under 1 KB), and then both 64-bit operands of each instruction can be weights: 16 multiply-accumulates per instruction, still two loads. Estimated floor: about 1.5 cycles per eight, roughly 60x.
- **Let the coprocessor read memory itself.** Rocket's coprocessor port includes a connection to the data cache. With the input vector kept inside, the coprocessor needs 8 new bytes of weights per eight multiply-accumulates, which is exactly the width of the cache port: about 1 cycle per eight, roughly 95x. That is about as far as this cache goes.
- **Memory sets the limit for the network.** Its weights do not fit in the cache. With one miss at a time, its roughly 1,600 misses alone take about 1,600 x 55 = 88,000 cycles with the extra delay, so the network cannot go past about 13x there (1,185,603 plain cycles / 88,000) however fast the coprocessor is. Past that needs the weights on chip (a bigger cache or a buffer) or a cache that handles several misses at once.

The last three are estimates from the cache port width and the measured cost of one instruction, not measurements. None of them changes the core: they are changes to the coprocessor, which attaches through the standard port.

## What sets the timing

Nothing in the timing is tuned or guessed. It comes from the design and from one setting:

| What | Value | Where it is set |
|---|---|---|
| Core | Rocket: one instruction per cycle at best, in order, 5 stages | rocket-chip `DefaultConfig` (`WithNBigCores`) |
| Multiplier | Works through 8 bits per cycle, stops early for small numbers | `MulDivParams(mulUnroll = 8, mulEarlyOut = true)`, rocket-chip `rocket/Configs.scala` |
| Data cache | 16 KB, 4 ways, 64-byte lines, random replacement, one miss at a time | `DCacheParams` defaults with `nMSHRs = 0`, same file |
| Instruction cache | 16 KB, 4 ways, 64-byte lines | `ICacheParams` defaults |
| Coprocessor | Takes one instruction per cycle; `dot8_mac` done in that cycle | `hw/Dot8RoCC.v` |
| Coprocessor port | A 2-entry queue on instructions and one on replies | rocket-chip `tile/LazyRoCC.scala` |
| Memory | 16 MB; every request waits `LATENCIES` extra cycles: 0 (best case) and 40 | top-level `Makefile`, read by `rocket/harness/axi_mem.v` |

## Kernels

BLAS is the standard library of linear-algebra routines. We use the same operations on 8-bit integers with 32-bit running totals.

| Kernel | What it computes | Where it shows up | Sizes |
|---|---|---|---|
| DOT (BLAS level 1) | one dot product of two vectors | the building block of everything below | 64, 512, 4096 |
| GEMV (BLAS level 2) | matrix times vector | every fully connected neural-network layer | 64x64, 128x784 |
| GEMM (BLAS level 3) | matrix times matrix | batched inference, most ML workloads | 16x16x16, 32x32x64 |
| 3x3 convolution | sliding weighted sum over an image | image filters, convolutional network layers | 10x10, 8 and 16 channels |
| FIR filter | sliding weighted sum over a signal | audio and signal processing | 256 outputs, 16 and 64 taps |
| MLP | 784 inputs, 128 hidden neurons (ReLU), 10 outputs, trained weights | the network from the proposal | layer 1, layer 2, and one whole image |

For each kernel the benchmark reports cycles and instructions for both versions, the speedup, and PASS or FAIL. Each version runs once untimed first, so both start with warm caches.

Two places where the coprocessor's groups of eight cost something, which the analysis should point out:

- **FIR filter.** Each output's window of samples usually doesn't start on an 8-byte boundary, and Rocket can't load a misaligned 64-bit word. So the coprocessor version keeps 8 shifted copies of the filter taps, padded with zeros, and pays for one extra group of eight per output.
- **GEMM.** The second matrix is stored transposed so that each output is a dot product of two rows that sit next to each other in memory.

FFT doesn't fit this coprocessor: its basic step combines numbers two at a time, not as a long dot product. That makes it a useful example of a kernel the coprocessor can't speed up.

## The digit network

The network from the proposal, with real weights: 784 inputs (a 28x28 image), 128 hidden neurons (ReLU), 10 outputs, one per digit. The answer is the largest output.

- **Data:** 10,000 handwritten MNIST digits from the npm package [`mnist` 1.1.0](https://github.com/cazala/mnist) (MIT license). A fixed seed splits them into 8,000 for training and 2,000 held out for testing.
- **Training:** `tools/mnist/train.py` trains the network in floating point (Python with numpy only), then converts it to the integers the benchmark uses: pixels 0 to 127, 8-bit weights, 32-bit biases, and hidden values `(sum + bias) >> 11`, clamped to 0 to 127. It writes `sw/mnist_net.h`: the weights, and the first 10 held-out digits with their labels and the answer it expects for each.
- **Accuracy:** the integer network gets 1,899 of the 2,000 held-out digits right (95.0%); the floating-point network gets 1,901 (95.0%).
- **In the benchmark:** three rows time the network on the first held-out digit (a 2): layer 1 (784 to 128), layer 2 (128 to 10), and the whole image. The predicted digit must be the one `train.py` expects, and both versions must agree. `make -C sw host` also runs both versions on all 10 digits in `sw/mnist_net.h` and prints each answer.

`sw/mnist_net.h` is checked in, so nothing here needs Python or the internet. To train again: `python3 tools/mnist/train.py` (needs numpy; it downloads the package once into `tools/mnist/download/` and checks its SHA-1), then `make clean` and `make`.

## Repo layout

```
install.sh, install.bat  install the tools (Linux/macOS, Windows); uninstall.sh removes them
setup.sh                 source it: the tools on this terminal's PATH, and a check of every tool
Makefile                 make (everything), make check (tests only)
tools/run_all.sh         what make runs, step by step
tools/summarize.py       turns the benchmark runs into results/summary.md and the CSV files
hw/Dot8RoCC.v            the coprocessor: dot8_unit (the math) and Dot8RoCC (talks to Rocket)
hw/tb/tb_dot8.v          testbench for the coprocessor alone
hw/dot8_block.v          the coprocessor with only the pins it uses, for synthesis and layout
hw/synth/                Design Compiler scripts
hw/apr/                  Innovus scripts and the APR driver
hw/apr/render_gds.py     renders the finished GDS for the slides and counts its transistors
tools/waves.py           records one dot product on both simulated cores and draws the waveform slide
sw/wave.c                that dot product (make -C sw wave)
hw/pdk/                  one settings file per process kit (tsmc16.tcl, template.tcl)
hw/load_modules.bash     loads Design Compiler, Innovus and Calibre on the University of Michigan servers
                         (setup.sh and make layout source it there)
sw/                      benchmark, kernels, dot8.h, and rt/ (runtime for RISC-V)
sw/mnist_net.h           the digit network's trained weights and 10 test digits (made by tools/mnist/train.py)
tools/mnist/train.py     trains the digit network and writes sw/mnist_net.h
report/                  the final report in the IEEE journal format: report.tex, report.pdf,
                         report.docx (the same report in the JSSC paper's Word template,
                         JSSC-template.docx, made by to_docx.py), and build.sh, which remakes the report,
                         its table, figures and numbers from results/, then the .docx, the layout
                         pictures and the slides
slides/                  the presentation: build.py writes rocket-dot8.pptx (for PowerPoint or Google
                         Slides) on the ISSCC 2025 slide template, from results/ and the layout pictures
rocket/Dot8Config.scala  the two Rocket designs: stock (before) and with our coprocessor (after)
rocket/generate.sh       makes rocket/generated/ (the Rocket Verilog of both designs)
rocket/make_wrapper.py   gives each generated design simple port names (RocketTop.sv)
rocket/harness/          simulation memory, console, run loop, and a self-test
rocket/generated/        the Rocket Verilog, made on your computer (not in git)
tools/spike-dot8/        the coprocessor as a Spike model, and a script that builds Spike with it
.github/workflows/       GitHub Action "Full run": install.sh and make on GitHub's machines
results/                 what make writes: summary.md and the CSV files (in git), logs/ (not in git)
hw/synth/results_tsmc16/ synthesis output: netlist, SDC, SDF, report (in git)
hw/apr/results_tsmc16/   place-and-route output: GDS, netlists, SDF, LEF, .lib, reports (in git)
```

## Windows notes

- Everything runs inside Ubuntu (WSL). Open **Ubuntu** from the Start menu. `install.bat` prints the `cd` command for your repo folder; your C: drive is under `/mnt/c`.
- Building the Rocket simulation is several times faster when the repo lives in Ubuntu's own folders instead of on the C: drive. To set that up, in Ubuntu:

  ```sh
  sudo apt install -y gh && gh auth login
  gh repo clone bendatsko/rocket-dot8 ~/rocket-dot8 && cd ~/rocket-dot8 && ./install.sh && make
  ```

  Then use that copy, and not the one on C:, from now on.
- If a script fails with `$'\r': command not found`, Git converted its line endings to the Windows style. Run `git config --global core.autocrlf input`, then clone the repo again.

## Troubleshooting

- **A command is "not found" right after `install.sh`**: close the terminal and open a new one, or run `source setup.sh`.
- **`./install.sh: Permission denied`**: run `bash install.sh` instead (the same goes for the other `.sh` scripts).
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
| If you do synthesis, only do the functional unit. | `make synth` and `make apr` take only the coprocessor (`dot8_block`: the 8-wide multiply-add unit and its 70 flip-flops), not the Rocket core. |

## To-do

- [ ] Layout: run `make apr` again on the server with the fixed flow (from a VNC session, for the layout picture), commit its output, and put its numbers in the table above and in the report (see [Synthesis and layout](#synthesis-and-layout)).
- [ ] Presentation: decide who presents which part.
