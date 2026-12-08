# rocket-dot8

A small coprocessor for the RISC-V Rocket core. One instruction multiplies eight pairs of signed 8-bit numbers and adds the products to a running total.

![The dot8 coprocessor and where it attaches](docs/dot8.png)

dot8 attaches through Rocket's standard coprocessor port (RoCC). The core is not modified, and neither are GCC, the assembler or the linker. On the simulated Rocket, a long dot product runs 12.7× faster and a handwritten-digit classifier runs 8.4× faster per image, with bit-identical answers.

The coprocessor is deliberately simple: eight multipliers, an adder tree and a 32-bit register, 70 flip-flops in all. Everything else here is the stock Rocket core from [rocket-chip](https://github.com/chipsalliance/rocket-chip), plus the measurement that shows what the addition is worth and where it stops helping.

The [final report](report/report.pdf) covers the coprocessor, LLVM pass, and benchmark results. To rebuild it, run `cd report && latexmk -pdf report.tex`.

## Results

Cycles on the simulated Rocket core (rocket-chip `DefaultConfig`, Verilator), benchmark compiled with GCC 16.2 at `-O2`. "Before" is plain C on the stock core; "after" is the dot8 version on the core with dot8. The last column repeats the run with 40 extra cycles on every memory request.

| Kernel | Shape | Before (cycles) | After (cycles) | Speedup | Speedup, memory +40 |
|---|---|---|---|---|---|
| dot | n=64 | 833 | 108 | 7.7× | 9.0× |
| dot | n=512 | 6,156 | 568 | 10.8× | 9.0× |
| dot | n=4096 | 49,537 | 3,911 | **12.7×** | 11.7× |
| gemv | 64×64 | 46,108 | 5,143 | 9.0× | 8.4× |
| gemv | 128×784 | 1,129,091 | 114,049 | 9.9× | 6.6× |
| gemm | 16×16×16 | 52,643 | 9,368 | 5.6× | 5.6× |
| gemm | 32×32×64 | 801,320 | 86,505 | 9.3× | 9.3× |
| conv3x3 | 10×10, 8 channels | 535,470 | 130,013 | 4.1× | 4.1× |
| conv3x3 | 10×10, 16 channels | 1,881,046 | 350,961 | 5.4× | 5.4× |
| fir | 256 outputs, 16 taps | 52,594 | 13,925 | 3.8× | 3.8× |
| fir | 256 outputs, 64 taps | 199,753 | 26,342 | 7.6× | 7.6× |
| mlp | layer 1 (784 to 128) | 1,101,741 | 130,749 | 8.4× | 5.9× |
| mlp | layer 2 (128 to 10) | 14,430 | 1,505 | 9.6× | 9.6× |
| mlp | 784-128-10, one image | 1,116,718 | 132,868 | **8.4×** | 5.9× |

Every dot8 answer matched the plain one, and the plain code took exactly the same number of cycles on both cores at both memory delays. `results/summary.md` has every count.

The same dot product of 64 numbers on both cores, cycle by cycle:

![Waveforms: Rocket takes 109 cycles for 8 multiply-accumulates; with dot8 it finishes all 64 in 60](docs/waves.png)

## Quick start

macOS or Linux (Ubuntu, Debian, Fedora, Arch):

```sh
git clone https://github.com/bendatsko/rocket-dot8.git
cd rocket-dot8
./install.sh
make
```

Windows: double-click `install.bat`. It sets up Ubuntu inside Windows (WSL) and runs `install.sh` there; see [Windows notes](#windows-notes).

`install.sh` installs the tools, once per computer: Verilator 5, Icarus Verilog, a RISC-V GCC, Yosys, Java, and Spike with a model of dot8. It takes 10 to 30 minutes the first time and builds nothing inside the repository. Without sudo it installs into your home folder instead (about 4.5 GB, from conda-forge). `./uninstall.sh` removes what it installed. `source setup.sh` puts the tools on a terminal's PATH and checks each one; `make` does not need it.

`make` runs every test, then every benchmark, and writes the results. The first run builds the Rocket Verilog (about 15 minutes, 1 GB of disk, 6 GB of RAM) and the simulators. Later runs rebuild only what changed.

| Command | What it does |
|---|---|
| `make` | Everything: tests, benchmarks, `results/summary.md` and one CSV per run |
| `make check` | Only the tests, about a minute |
| `make results` | Only the benchmarks and the tables |
| `make LATENCIES="0 20 80"` | Pick the extra memory delays (default `0 40`) |
| `make clean` | Delete builds and results; keep the Rocket Verilog |
| `make nuke` | Delete everything that is not source |
| `make help` | List every target and setting |

To run it without installing anything, use the GitHub Action: **Actions → Full run → Run workflow**.

## The instructions

All three use the RISC-V custom-0 opcode (0x0B). From C they are inline functions in `sw/dot8.h`, each one `.insn` line.

| C call | What it does |
|---|---|
| `dot8_clear()` | running total = 0 |
| `dot8_mac(w, x)` | running total += w0\*x0 + w1\*x1 + ... + w7\*x7 (eight signed 8-bit numbers in each 64-bit word) |
| `dot8_read()` | returns the running total (32 bits) |

A dot product of 784 numbers is one `dot8_clear()`, 98 `dot8_mac()` calls and one `dot8_read()`; see `dot_dot8()` in `sw/kernels.c`.

In compiled plain C, each multiply-accumulate (MAC) takes 7 instructions: two loads, a multiply, an add, two address steps and the loop branch. That is 56 for eight. Rocket's registers are 64 bits wide, so each already holds eight 8-bit numbers. With dot8, eight MACs take 6 instructions: two loads, `dot8_mac`, two address steps and the branch.

`compiler/` holds an optional LLVM pass that recognizes ordinary C dot-product loops and emits these instructions, so the source does not have to call them by hand. See `compiler/README.md`.

## A fair comparison

Both designs are in `rocket/Dot8Config.scala`: `BaselineConfig` is rocket-chip's `DefaultConfig`, and `Dot8Config` adds the coprocessor. The same `make` builds and runs both, on the same harness, memory, program and data. Three things make the comparison exact:

1. **One program.** Both cores run the same binary. One word in it says whether to run the dot8 versions, so every instruction and every byte of data sits at the same address on both.
2. **Plain versions first.** The benchmark times every plain version, then every dot8 version. Up to the end of the plain versions, both cores execute the same instructions on the same data.
3. **Same starting state.** Every register and memory starts at zero. With random start values the two designs would start their caches and branch predictor differently, because one has more registers.

Without these, plain code that never touches dot8 ran up to 2.4% apart on the two cores (7% with the memory delay). With them it matches to the cycle, which `results/summary.md` checks for every kernel.

## Where the speedup comes from

Every speedup is the product of two factors: how many times fewer instructions run, and how many times fewer cycles each instruction takes.

| Kernel | Shape | Instructions per MAC | Fewer instructions | Cycles per instruction | Fewer cycles per instruction | Speedup |
|---|---|---|---|---|---|---|
| dot | n=4096 | 7.00 → 0.76 | 9.3× | 1.73 → 1.26 | 1.37× | 12.7× |
| mlp | one image | 7.03 → 0.78 | 9.0× | 1.56 → 1.67 | 0.94× | 8.4× |
| mlp, memory +40 | one image | 7.03 → 0.78 | 9.0× | 1.66 → 2.53 | 0.66× | 5.9× |
| gemm | 16×16×16 | 7.50 → 1.37 | 5.5× | 1.71 → 1.67 | 1.03× | 5.6× |
| conv3x3 | 10×10, 8 channels | 9.43 → 3.22 | 2.9× | 1.54 → 1.09 | 1.41× | 4.1× |
| fir | 256 outputs, 16 taps | 7.44 → 2.39 | 3.1× | 1.73 → 1.42 | 1.21× | 3.8× |

**Fewer instructions.** A long loop goes from 56 instructions per eight MACs to 6, at best 9.3× fewer. Each dot product also has fixed costs dot8 does not shrink: the call, `dot8_clear`, `dot8_read`, storing the result, loop setup. Long dot products hide them. Short ones do not: GEMM with 16-long rows is two `dot8_mac` per output, and the 8-channel convolution is one per filter position.

**Fewer cycles per instruction.** The plain loop waits on Rocket's iterative multiplier, which handles 8 bits per cycle. `dot8_mac` finishes in one cycle. That is the extra 1.37× on the long dot product, and why eight MACs per instruction gives more than 8×.

**Memory.** The data cache holds 16 KB and serves one miss at a time. The network's first layer has 100 KB of weights, so every 64-byte line misses. The plain version spends most of its time multiplying and hardly notices. The dot8 version is nine times shorter, so the same misses are a large part of it: the network drops from 8.4× to 5.9× with slow memory, while the dot product, whose 8 KB fits in the cache, keeps 11.7×.

## Limits

- **Memory-bound workloads.** Once the arithmetic is fast, cache misses set the pace. With the 40-cycle delay, the network's roughly 1,600 weight misses alone cap it near 13× however fast the coprocessor is.
- **Groups of eight.** Operands must be 8-byte aligned, because Rocket traps on a misaligned 64-bit load. The FIR filter keeps eight shifted copies of its taps and pays one extra group per output.
- **Short dot products.** The fixed cost per dot product limits kernels with few MACs per output to 4× to 6×.
- **One running total.** The coprocessor has a single accumulator and no save or restore. Code that can be interrupted by other dot8 code has to finish its CLEAR, MAC, READ sequence first.
- **Not a fit for FFT.** Its basic step combines numbers two at a time, not as a long dot product.

There is headroom in software alone. On a 4,096-number dot product in the cache, unrolling the dot8 loop and issuing the loads first brings eight MACs from 7.6 cycles to 4.1 (unrolled 4 times) and 3.6 (unrolled 8 times), about 27× over plain C. These two were measured on the simulated Rocket separately and are not part of `make`.

## Synthesis

No cell library or process kit ships with this repository. `hw/pdk/README.md` has the details of each way to work:

| | Command | Gives |
|---|---|---|
| No library | `make -C hw gates` | Generic gate count (Yosys): about 4,900 gates, 70 flip-flops |
| Open cell library | `make synth LIB=/path/to/cells.lib` | Cells and area in that library (Yosys). SkyWater 130 nm `sky130_fd_sc_hd`: 3,263 cells, 26,728 µm². Nangate 45 nm: 4,188 cells, 5,106 µm². |
| Kit under NDA | `make synth-dc PDK=<name>` | Area, power and timing from Synopsys Design Compiler, for a kit you describe in `hw/pdk/<name>.tcl` |

Simulation alone gives cycle counts, which is what the speedups above are made of. It says nothing about clock period, area or power.

What is synthesized is `dot8_block` (`hw/dot8_block.v`): the coprocessor exactly as it sits in Rocket, with only the 184 pins it uses. Rocket's coprocessor port has 1,278 wires, most of them for memory and floating-point features dot8 never touches. Rocket itself is not synthesized.

For reference, the same block in a 16 nm FinFET process (typical corner, 0.8 V, 1 GHz target), from a commercial flow whose kit, netlists and layout cannot be published:

| | After synthesis | After place and route |
|---|---|---|
| Logic cells | 1,929, of which 70 flip-flops | 2,380 |
| Logic cell area | 940 µm² | 1,583 µm² |
| Block | | 59.04 × 59.04 µm, power rings included |
| Setup slack at 1 GHz | 0 ps: met | −14 ps: missed |
| Open issues | | 41 routing DRC violations |

The layout is a first pass, not a signoff: it misses timing by 14 ps and is not DRC clean.

## What sets the timing

Nothing in the timing is tuned. It comes from the design and one setting:

| What | Value | Where it is set |
|---|---|---|
| Core | Rocket: in order, 5 stages, one instruction per cycle at best | rocket-chip `DefaultConfig` |
| Multiplier | 8 bits per cycle, stops early on small operands | `MulDivParams(mulUnroll = 8, mulEarlyOut = true)` |
| Data cache | 16 KB, 4 ways, 64-byte lines, random replacement, one miss at a time | `DCacheParams` defaults, `nMSHRs = 0` |
| Instruction cache | 16 KB, 4 ways, 64-byte lines | `ICacheParams` defaults |
| Coprocessor | One instruction per cycle; `dot8_mac` done in that cycle | `hw/Dot8RoCC.v` |
| Coprocessor port | A 2-entry queue on instructions and one on replies | rocket-chip `tile/LazyRoCC.scala` |
| Memory | 16 MB; every request waits `LATENCIES` extra cycles | top-level `Makefile`, `rocket/harness/axi_mem.v` |

The Rocket Verilog is generated by `rocket/generate.sh` from pinned versions: rocket-chip commit `ece7b9ad`, Chisel 6.7.0, mill 0.11.1 and firtool 1.75.0. It uses rocket-chip directly, without Chipyard. Two changes to `DefaultConfig` let it run in simulation and do not affect speed: the core starts straight at the program, and there is no debug module.

## Kernels

The standard BLAS operations on 8-bit integers with 32-bit totals, plus two filters and a network. Each has a plain C version and a dot8 version in `sw/kernels.c`; each runs once untimed first, so caches start warm.

| Kernel | What it computes | Sizes |
|---|---|---|
| DOT | one dot product | 64, 512, 4096 |
| GEMV | matrix times vector: a fully connected layer | 64×64, 128×784 |
| GEMM | matrix times matrix | 16×16×16, 32×32×64 |
| 3×3 convolution | sliding weighted sum over an image | 10×10, 8 and 16 channels |
| FIR filter | sliding weighted sum over a signal | 256 outputs, 16 and 64 taps |
| MLP | 784 inputs, 128 hidden (ReLU), 10 outputs, trained weights | layer 1, layer 2, one image |

**The digit network.** `tools/mnist/train.py` trains the network in floating point on 8,000 MNIST digits and converts it to integers: pixels 0 to 127, 8-bit weights, 32-bit biases. On 2,000 held-out digits the integer network gets 1,899 right (95.0%); floating point gets 1,901. The weights and ten test digits are checked in as `sw/mnist_net.h`, so nothing here needs Python or the internet. The data is the npm package [`mnist` 1.1.0](https://github.com/cazala/mnist) (MIT license).

## Running one piece

From the top folder:

| Command | What it does |
|---|---|
| `make -C hw` | Coprocessor testbench in Icarus Verilog (2,028 checks) |
| `make -C hw verilator` | The same testbench in Verilator |
| `make -C sw host` | Benchmark on your own computer with a C model of dot8: answers, no timing |
| `make -C sw spike` | Benchmark in Spike: instruction counts, a few seconds |
| `make -C sw rocket` | Benchmark on the simulated Rocket with dot8: cycle counts |
| `make -C sw rocket DESIGN=baseline` | The same on the stock core, plain code only |

Add `QUICK=1` to a `spike` or `rocket` line to run only the small sizes. For a single Rocket run, `ARGS=+latency=40` adds memory delay, `ARGS=+max-cycles=N` changes the cycle limit, and `ARGS=+trace-mem` prints every memory request. To record waveforms, add `TRACE=1 ARGS=+waves=out.fst` and open `out.fst` in GTKWave. `python3 tools/waves.py` redraws the picture above (needs `pip3 install pywellen matplotlib`).

## Repository layout

```
hw/Dot8RoCC.v            the coprocessor: dot8_unit (the math) and Dot8RoCC (talks to Rocket)
hw/tb/tb_dot8.v          testbench for the coprocessor alone
hw/dot8_block.v          the coprocessor with only the pins it uses, for synthesis
hw/synth/, hw/pdk/       synthesis scripts, and how to bring a cell library or kit
sw/                      benchmark, kernels, dot8.h, and rt/ (a runtime with no C library)
sw/mnist_net.h           the digit network's trained weights and test digits
rocket/Dot8Config.scala  the two Rocket designs: stock (before) and with dot8 (after)
rocket/generate.sh       makes rocket/generated/, the Rocket Verilog of both designs
rocket/harness/          simulation memory, console, run loop, and a self-test
compiler/                optional LLVM pass that emits dot8 instructions from plain C loops
tools/run_all.sh         what make runs, step by step
tools/summarize.py       turns the benchmark runs into results/summary.md and the CSVs
tools/spike-dot8/        the coprocessor as a Spike model
tools/mnist/train.py     trains the digit network and writes sw/mnist_net.h
tools/waves.py           records the dot product on both cores and draws docs/waves.png
results/                 summary.md and the CSVs of the last full run
install.sh, setup.sh, uninstall.sh, install.bat
```

## Windows notes

- Everything runs inside Ubuntu (WSL). Open **Ubuntu** from the Start menu. `install.bat` prints the `cd` command for your folder; the C: drive is under `/mnt/c`. The first run needs administrator permission and a restart; run `install.bat` again afterwards.
- The Rocket simulation builds several times faster when the repository lives in Ubuntu's own folders instead of on C:. In Ubuntu: `git clone https://github.com/bendatsko/rocket-dot8.git ~/rocket-dot8 && cd ~/rocket-dot8 && ./install.sh && make`
- If a script fails with `$'\r': command not found`, Git converted its line endings. Run `git config --global core.autocrlf input` and clone again.

## Troubleshooting

- **A command is "not found" right after `install.sh`**: open a new terminal, or run `source setup.sh`.
- **`./install.sh: Permission denied`**: run `bash install.sh`.
- **`TRAP: mcause=...`**: the program crashed; the lines after it say why. `mcause=2` on a dot8 instruction means the coprocessor is not attached to the core. `mcause=4` or `6` is a misaligned load or store: `dot8_load()` needs an 8-byte-aligned address.
- **`TIMEOUT`**: the program did not finish within the cycle limit. Raise it with `ARGS=+max-cycles=N`.

## Credits

Built by Benjamin Datsko, Angela Li, Jordan Jones, Tzu-Hsuan Lee and Wei-Tung Lai for EECS 573 at the University of Michigan, Fall 2026.

The processor is the [Rocket core](https://github.com/chipsalliance/rocket-chip) (K. Asanović et al., "The Rocket Chip Generator," UC Berkeley, 2016), used unmodified. This repository does not include it; `rocket/generate.sh` downloads a pinned version. The port list of `Dot8RoCC` in `hw/Dot8RoCC.v` is copied from rocket-chip's `RoccBlackBox.v`. The instruction-level model runs in [Spike](https://github.com/riscv-software-src/riscv-isa-sim).

## License

Apache License 2.0. See `LICENSE` and `NOTICE`.
