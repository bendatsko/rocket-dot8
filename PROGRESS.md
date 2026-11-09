# Verified project status and next steps

Date: November 9, 2026. Branch: `checkpoint/verified-status`, based on
`main` at `f2c0c47`.

The earlier evaluation implementation was explicitly reverted on its branch
with commit `ab4a75b`. This branch starts from unchanged main. The previous
`tools/evaluate.py`, its nine tests, `make evaluate`, `make plots`, and
four-delay GitHub Actions changes are absent. They must not be counted as
completed features. This update adds documentation and checkpoint evidence.

## Checkpoint acceptance

The requested checkpoint is: before/after numbers and a passing testbench.
For the expanded evaluation, also require a complete pair of Rocket runs at
each requested delay and a matching Spike instruction-count run.

Freshly verified on this Apple Silicon Mac:

- `make check` passes all five existing steps: Icarus testbench, Verilator
  testbench, native C-model benchmark, RISC-V builds of both designs, and
  the simulation-harness test at delays 0 and 7.
- Both RTL simulators report **2,028 checks passed**. The C model passes all
  14 benchmark cases and reproduces the exported Python predictions on the
  10 MNIST sample digits. One sample is misclassified by both versions;
  matching implementations does not imply 100% digit accuracy.
- Both complete Rocket designs generated successfully from pinned
  rocket-chip `ece7b9ad`, Chisel 6.7.0, and firtool 1.75.0. Both Verilator
  simulators compiled successfully.
- Spike with the dot8 extension built successfully in `~/spike-dot8`, and
  its full benchmark passes.
- The original saved data (November 6, GCC 16.2.0) has 14 workloads at delays
  0 and 40. All 28 comparisons have matching shapes and MAC counts, passing
  accelerated answers, identical plain cycles between the two cores, and
  Rocket retired-instruction counts equal to Spike's.

The expanded checkpoint is **complete**. All eight fresh full-size Rocket
runs (stock and dot8 at delays 0, 20, 40, and 80) exited successfully. All
**56 paired measurements** passed the workload-coverage, MAC-count, answer,
plain-cycle-equality, and Rocket/Spike instruction-count checks. The repeated
0/40 and Spike measurements exactly reproduce every previously committed
CSV value. The existing `tools/summarize.py` regenerated the agreed summary
and nine run CSVs; no new evaluation implementation was added.

Headline fresh results, stock plain cycles -> accelerated Rocket cycles:

- Memory +0: dot 4096, **49,537 -> 3,911 (12.67x)**; whole MLP,
  **1,116,718 -> 132,868 (8.40x)**.
- Memory +20: dot 4096, **49,785 -> 4,091 (12.17x)**; whole MLP,
  **1,151,163 -> 167,113 (6.89x)**.
- Memory +40: dot 4096, **50,045 -> 4,271 (11.72x)**; whole MLP,
  **1,185,603 -> 201,404 (5.89x)**.
- Memory +80: dot 4096, **50,565 -> 4,631 (10.92x)**; whole MLP,
  **1,254,477 -> 269,951 (4.65x)**.

The sweep ran the existing benchmark memory images in independent simulator
processes with `+latency=N +max-cycles=300000000`. The baseline +0 run used
`make -C sw rocket`; the other seven ran the same compiled simulators
concurrently with separate logs. Spike ran through `make -C sw spike`.
Concurrent host execution changes wall-clock run duration, not simulated
cycle counts. These are measurements of simulated Rocket, not fabricated
estimates or measurements of physical silicon.

Local tool versions: Icarus Verilog 13.0, Verilator 5.054, RISC-V GCC 16.2.0,
dtc 1.8.1, and Java 11.0.30. Homebrew installed the missing simulation tools,
cross-compiler/binutils, and dtc. Yosys is still absent and is optional for
the functional checks and benchmarks.

Evidence logs are in `results/logs/`: `hw-icarus.log`, `hw-verilator.log`,
`sw-host.log`, `sw-riscv.log`, `rocket-harness.log`, `spike.log`, and the
`rocket[-baseline][-latencyN].log` files. Generated RTL and build files stay
ignored by Git. No source changes were needed to pass the checks.

## What already exists

- Working eight-lane signed INT8 dot-product hardware and three custom
  instructions: clear, MAC, and read. The accumulator is 32 bits.
- Plain and accelerated DOT, GEMV, GEMM, convolution, FIR, and MLP kernels.
- Stock Rocket and Rocket-plus-dot8 configurations, common simulation
  harness, benchmark orchestration, CSV extraction, and summary tables.
- Real trained/quantized MNIST weights in `sw/mnist_net.h`. The header
  records 1,899/2,000 held-out digits correct (94.95%, rounded to 95.0%).
  Training and the full accuracy evaluation have not been rerun in this
  verification; the 10 exported sample predictions were checked in C.
- `report/figures.py` and existing report/deck artifacts. The figure script
  uses delays 0 and 40 and plots per-workload speedups and instruction-ratio
  versus cycle-ratio. It does not yet plot arbitrary delays, speedup against
  work size, or absolute instructions saved against cycles saved.
- A real-cell-library synthesis flow and saved TSMC 16 nm reports for
  `dot8_block` (the coprocessor plus interface), not an isolated measurement
  of the combinational `dot8_unit` alone.
- Report and slides exist. The Group Dynamics section exists but only
  contains two sentences; the team should review it for sufficient detail
  and accurate contributions.

## Status discrepancies to resolve

- `hw/synth/results_tsmc16/dot8_block.syn.rpt` reports **940.273937 µm²** and
  **1,929 cells**, including 70 sequential cells. Its reported timing paths
  show MET at a 1 ns clock, with slack rounded to 0.00 ns. README/report
  prose instead says 951 µm² and 2,052 cells. Reconcile the source run and
  reporting scope before updating final deliverables.
- The current `dot8_block_drc.rpt` reports **41 DRC violations**, and there
  is no `APR_CHECKS_PASSED` marker. The report text instead refers to an older
  run with 91 violations. Layout signoff is not complete. The connectivity
  summary reports zero signal opens, which does not clear DRC or establish
  timing closure. The GDS was not independently validated in this work.
- README's unrolled-loop speedups are described as separate experiments.
  The checked-in `dot_dot8` loop is still rolled, and those optimization
  numbers are not part of the standard benchmark CSVs.
- `bash setup.sh` prints a missing-Yosys error but still exits successfully
  and says every tool works: its version-check pipeline observes `head`'s
  status instead of the missing executable's status. Yosys is not needed
  for this checkpoint, but the diagnostic should be corrected and tested.

## Next work, in order

1. **Automate the validity checks.** Add a small tested check to the
   existing results pipeline. Test missing/duplicate workloads, failed
   answers, instruction-count mismatches, baseline-cycle mismatches, and
   incomplete delay pairs. Do not mix stale CSVs from another run. Also fix
   and test the setup checker's handling of missing executables.
2. **Make the requested evaluation plots.** Generalize the plot inputs to
   all measured delays. Add speedup versus useful MAC count, and absolute
   Spike instructions saved versus Rocket cycles saved. Export PNG/PDF and
   record exactly which result files were used.
3. **Explain the performance gaps.** Use cycle and instruction counts to
   separate instruction reduction from CPI changes. Discuss memory
   sensitivity, clear/read and RoCC costs, loop overhead, and FIR's padded
   group. These totals alone cannot directly attribute exact stall cycles
   to each cause; use controlled experiments or counters for that claim.
4. **Try a controlled software optimization.** Four-way unrolling with
   loads issued ahead of MACs is the smallest next performance experiment.
   Preserve the rolled version for comparison, handle shorter/remainder
   groups, and test host/RTL/Spike/Rocket before collecting the same sweep.
   Keep the stock-core baseline unchanged. Do not claim the README's
   isolated optimization numbers as newly reproduced measurements.
5. **Finish physical-design reporting on the university server.** Reconcile
   synthesis numbers, distinguish `dot8_block` from `dot8_unit`, rerun APR,
   and require zero DRC errors plus the pass marker and valid timing/GDS
   checks. Real-library synthesis/APR need licensed tools and the PDK.
6. **Refresh final deliverables.** Regenerate figures/report/slides from the
   agreed results and correct the stale physical-design numbers. Expand
   Group Dynamics using the team's real contributions and collaboration
   details. Optional FFT is still a useful negative-control kernel.

After those steps, consider a fused final-MAC/read instruction (requires
changes to RTL, the C wrapper, the Spike model, and backpressure/response
tests). Coprocessor-initiated memory loads are a larger architecture change.
Only pipeline the multiply/add if measured timing justifies it.

See `MAC_GUIDE.md` for the project explanation and Mac run/test commands.
