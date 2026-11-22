# Automatic DOT8 compilation

This directory contains an opt-in LLVM pass for the repository's RV64 Rocket
core with the DOT8 coprocessor. An ordinary signed INT8 dot product compiles to
the scalar loop by default. Passing `--enable-dot8` to `dot8cc.py` lets the pass
replace an eligible reduction with a guarded DOT8 path.

```c
int32_t dot(const int8_t *a, const int8_t *b, int n)
{
    int32_t sum = 0;
    for (int i = 0; i < n; ++i)
        sum += a[i] * b[i];
    return sum;
}
```

The matcher works on LLVM IR, independent of the names of functions or local
variables. It recognizes pretested reductions with a signed 32-bit length, a
zero-based unit step, contiguous signed byte loads, and one 32-bit sum. This
includes row reductions in GEMV, transposed GEMM, and the channel reduction of
channels-last convolution. The pass also recognizes the shared dot function
called by the original repository kernels. The driver inlines small functions
before recognition so it can see these reductions in the enclosing loops.

For aligned operands and lengths divisible by eight, the compiler inlines
the packed loop. It processes four MACs per loop branch for longer dots and
issues independent loads in pairs. Short dots use a straight-line path. For
recognized 3×3 convolution, aligned input and weight bases and a positive
channel count divisible by eight allow one CLEAR/READ pair per output. The
pass verifies that the filter positions contribute to the same sum and that
no stores, calls, or other side effects intervene. Other layouts use the
individual dot paths.

Loops with volatile or atomic loads, stores, unsigned byte operands, or
nonunit strides stay scalar. Functions using inline assembly or the explicit
DOT8 entry points also keep their original scalar loops.

The runtime checks the pointer offsets and length before issuing custom
instructions. If the offsets match, it uses a scalar prefix to align both
pointers, processes complete groups of eight with DOT8, and handles the tail
with scalar operations. Mismatched offsets or a range too short for a group
use scalar code. Empty and negative lengths keep the original sum without
reading either input. Arithmetic preserves the 32-bit result for inputs with
defined source behavior and supports wrapping 32-bit sums.

Use `dot8_intrinsics.h` for explicit calls to `__dot8_clear()` (zero the
accumulator), `__dot8_mac(a8, b8)` (add eight signed byte products from two
packed RV64 registers), and `__dot8_read()` (return the accumulator as
`int32_t`). These named C entry points lower to instructions during the pass.
The hardware has one accumulator. Complete a CLEAR/MAC/READ sequence before
calling code that may start another DOT8 session. An interrupt handler that
uses DOT8 must also preserve exclusive access. Use the scalar build for a
core without the coprocessor.

## Build and run

Use LLVM with a shared library and matching `llvm-config`, `clang`, `opt`,
and `llvm-link`.
The checked measurements used LLVM 23.1.0. For linking and the simulator
memory image, use the repository's RISC-V GCC and binutils. The tests and
benchmarks use the repo's installed Spike extension and built Rocket
simulator. The host model test requires a C compiler with ASan and UBSan.
Set `LLVM_CONFIG`, `RISCV_PREFIX`, `SPIKE`, `ROCKET`, or `HOST_CC` on the
`make` command line to override tool discovery.

From the repository root, with the simulators built:

```sh
make -C compiler -j4 check
make -C compiler bench
```

`check` verifies LLVM IR and instruction lowering, exercises the runtime with
sanitizers on the host, and compares compiled outputs with an independent
reference on Spike and Rocket. `bench` builds one program with scalar,
automatic, and handwritten variants. It compares all outputs and verifies
that retirement counts match on Spike and Rocket at every delay before
writing the CSV and report. The default delays are 0, 20, 40, and 80 cycles per
external memory request. Pass `LATENCIES='0 40'` to run a subset. Outputs and
logs go under `compiler/build/benchmarks` by default. The optimized results
are in [the benchmark report](results/optimized/benchmark.md) and [raw CSV](results/optimized/benchmark.csv).
The [initial sweep](results/benchmark.md) used a helper call for every dot
product and a separate accumulation for each convolution filter position.

To inspect a standalone transformation, use the `patterns.c` fixture or your
own source. With your matching LLVM tools on `PATH`, run:

```sh
make -C compiler all
python3 compiler/dot8cc.py --enable-dot8 --emit ir compiler/patterns.c \
    -o compiler/build/example.ll
python3 compiler/dot8cc.py --enable-dot8 --emit assembly compiler/dot8_runtime.c \
    -o compiler/build/example-runtime.s
```

For your own program, compile to object code by omitting `--emit`, then link
with `compiler/build/dot8_runtime.o` (built by `make -C compiler runtime`).
Use `--help` for the driver options. The opt-in pass is built as a plugin
using LLVM's [new pass manager](https://llvm.org/docs/WritingAnLLVMNewPMPass.html).
