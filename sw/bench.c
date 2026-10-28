// bench.c - runs every kernel twice (plain and coprocessor), checks that the
// answers match, and prints cycle and instruction counts.
//
// On RISC-V the counts come from the standard cycle and instret counters.
// On a laptop (the C model of the coprocessor) only the answers are checked,
// so only the check column is printed.
//
// Build options:
//   -DQUICK     only the small sizes, for a fast first run in simulation
//   -DWARMUP=0  skip the untimed warm-up run before each timed run
//   -DBASELINE  for the stock Rocket core ("before"): run only the plain
//               version of each kernel, because that core has no coprocessor.
//               The coprocessor columns print as "-".

#include <stdio.h>
#include <stdint.h>
#include "kernels.h"

#ifndef WARMUP
#define WARMUP 1
#endif

// ---------------------------------------------------------------------------
// Counters
// ---------------------------------------------------------------------------

#if defined(__riscv)
// These are "rdcycle" and "rdinstret" (read CSR 0xC00 and 0xC02), written as
// raw .insn lines so that older assemblers accept them too. The CSR number
// goes in a signed 12-bit field: 0xC00 is -1024 and 0xC02 is -1022.
static inline unsigned long read_cycles(void)
{
    unsigned long v;
    __asm__ volatile (".insn i 0x73, 2, %0, x0, -1024" : "=r"(v));
    return v;
}
static inline unsigned long read_instret(void)
{
    unsigned long v;
    __asm__ volatile (".insn i 0x73, 2, %0, x0, -1022" : "=r"(v));
    return v;
}
#define HAVE_COUNTERS 1
#else
static inline unsigned long read_cycles(void)  { return 0; }
static inline unsigned long read_instret(void) { return 0; }
#define HAVE_COUNTERS 0
#endif

typedef struct {
    unsigned long cycles;
    unsigned long instret;
} cost_t;

#define MEASURE(result, code)                         \
    do {                                              \
        if (WARMUP) { code; }                         \
        unsigned long c0_ = read_cycles();            \
        unsigned long i0_ = read_instret();           \
        code;                                         \
        (result).cycles  = read_cycles()  - c0_;      \
        (result).instret = read_instret() - i0_;      \
    } while (0)

// The coprocessor version is measured with MEASURE_DOT8 and its answers are
// compared with CHECK. In the baseline build the coprocessor version does not
// run: its counts stay 0 and the check is -1 ("not checked"). The comparison
// still gets compiled, so both builds keep the same variables at the same
// addresses (see rt/link.ld).
#ifdef BASELINE
#define MEASURE_DOT8(result, code) do { (result).cycles = 0; (result).instret = 0; } while (0)
#define CHECK(match) ((void)(match), -1)
#else
#define MEASURE_DOT8(result, code) MEASURE(result, code)
#define CHECK(match) (match)
#endif

// ---------------------------------------------------------------------------
// Test data (all 8-byte aligned)
// ---------------------------------------------------------------------------

#define BIG (MLP_HIDDEN * MLP_IN)        // largest input any kernel needs
#define OUTS 2048                        // largest output any kernel needs

static int8_t  buf_a[BIG + 64] __attribute__((aligned(8)));
static int8_t  buf_b[BIG + 64] __attribute__((aligned(8)));
// "used" keeps out_dot8 in the baseline build too (where nothing reads it),
// so the data sits at the same addresses in both builds.
static int32_t out_base[OUTS] __attribute__((used));
static int32_t out_dot8[OUTS] __attribute__((used));

static int8_t  mlp_w1[MLP_HIDDEN * MLP_IN] __attribute__((aligned(8)));
static int32_t mlp_b1[MLP_HIDDEN];
static int8_t  mlp_w2[MLP_OUT * MLP_HIDDEN] __attribute__((aligned(8)));
static int32_t mlp_b2[MLP_OUT];
static int8_t  mlp_image[MLP_IN] __attribute__((aligned(8)));

// Small fixed-seed random number generator, so every run sees the same data.
static uint32_t rng_state = 12345u;

static uint32_t rng_next(void)
{
    rng_state ^= rng_state << 13;
    rng_state ^= rng_state >> 17;
    rng_state ^= rng_state << 5;
    return rng_state;
}

// Fill with random values in [lo, hi].
static void fill(int8_t *p, int n, int lo, int hi)
{
    for (int i = 0; i < n; i++) {
        p[i] = (int8_t)(lo + (int)(rng_next() % (uint32_t)(hi - lo + 1)));
    }
}

static void clear_outputs(void)
{
    for (int i = 0; i < OUTS; i++) {
        out_base[i] = 0;
        out_dot8[i] = 0;
    }
}

static int outputs_match(int n)
{
    for (int i = 0; i < n; i++) {
        if (out_base[i] != out_dot8[i]) {
            return 0;
        }
    }
    return 1;
}

// ---------------------------------------------------------------------------
// Results table
// ---------------------------------------------------------------------------

static int failures = 0;

// Every row is also kept here and printed again as CSV at the end, so the
// numbers can go straight into a spreadsheet or a plotting script.
#define MAX_ROWS 32

typedef struct {
    const char *kernel;
    char shape[32];
    long macs;
    cost_t base;
    cost_t fast;
    int ok;
} row_t;

static row_t rows[MAX_ROWS];
static int n_rows = 0;

static void print_header(void)
{
    if (HAVE_COUNTERS) {
        printf("%-8s %-16s %8s %11s %11s %9s %11s %11s  %s\n",
               "kernel", "shape", "MACs", "base cyc", "dot8 cyc", "speedup",
               "base inst", "dot8 inst", "check");
    }
    else {
        printf("%-8s %-16s %8s  %s\n", "kernel", "shape", "MACs", "check");
    }
}

// ok: 1 the answers match, 0 they do not, -1 not checked (baseline build)
static const char *check_text(int ok)
{
    if (ok > 0) {
        return "PASS";
    }
    if (ok == 0) {
        return "FAIL";
    }
    return "-";
}

static void print_row(const char *kernel, const char *shape, long macs,
                      cost_t base, cost_t fast, int ok)
{
    if (ok == 0) {
        failures++;
    }
    if (n_rows < MAX_ROWS) {
        row_t *r = &rows[n_rows++];
        r->kernel = kernel;
        snprintf(r->shape, sizeof r->shape, "%s", shape);
        r->macs = macs;
        r->base = base;
        r->fast = fast;
        r->ok = ok;
    }
    if (HAVE_COUNTERS && ok < 0) {
        printf("%-8s %-16s %8ld %11lu %11s %9s %11lu %11s  %s\n",
               kernel, shape, macs, base.cycles, "-", "-", base.instret, "-",
               check_text(ok));
    }
    else if (HAVE_COUNTERS) {
        unsigned long x100 = 0;
        if (fast.cycles > 0) {
            x100 = (base.cycles * 100) / fast.cycles;
        }
        printf("%-8s %-16s %8ld %11lu %11lu %5lu.%02lux %11lu %11lu  %s\n",
               kernel, shape, macs, base.cycles, fast.cycles,
               x100 / 100, x100 % 100, base.instret, fast.instret,
               check_text(ok));
    }
    else {
        printf("%-8s %-16s %8ld  %s\n", kernel, shape, macs, check_text(ok));
    }
}

// ---------------------------------------------------------------------------
// One test per kernel and size
// ---------------------------------------------------------------------------

static void test_dot(int n)
{
    char shape[32];
    cost_t base, fast;
    fill(buf_a, n, -128, 127);
    fill(buf_b, n, -128, 127);
    clear_outputs();
    MEASURE(base, out_base[0] = dot_base(buf_a, buf_b, n));
    MEASURE_DOT8(fast, out_dot8[0] = dot_dot8(buf_a, buf_b, n));
    snprintf(shape, sizeof shape, "n=%d", n);
    print_row("dot", shape, n, base, fast, CHECK(outputs_match(1)));
}

static void test_gemv(int rows, int cols)
{
    char shape[32];
    cost_t base, fast;
    fill(buf_a, rows * cols, -128, 127);
    fill(buf_b, cols, -128, 127);
    clear_outputs();
    MEASURE(base, gemv_base(buf_a, buf_b, out_base, rows, cols));
    MEASURE_DOT8(fast, gemv_dot8(buf_a, buf_b, out_dot8, rows, cols));
    snprintf(shape, sizeof shape, "%dx%d", rows, cols);
    print_row("gemv", shape, (long)rows * cols, base, fast, CHECK(outputs_match(rows)));
}

static void test_gemm(int M, int N, int K)
{
    char shape[32];
    cost_t base, fast;
    fill(buf_a, M * K, -128, 127);
    fill(buf_b, N * K, -128, 127);
    clear_outputs();
    MEASURE(base, gemm_base(buf_a, buf_b, out_base, M, N, K));
    MEASURE_DOT8(fast, gemm_dot8(buf_a, buf_b, out_dot8, M, N, K));
    snprintf(shape, sizeof shape, "%dx%dx%d", M, N, K);
    print_row("gemm", shape, (long)M * N * K, base, fast, CHECK(outputs_match(M * N)));
}

static void test_conv(int H, int W, int C, int F)
{
    char shape[32];
    cost_t base, fast;
    int outs = (H - 2) * (W - 2) * F;
    fill(buf_a, H * W * C, -128, 127);
    fill(buf_b, F * 9 * C, -128, 127);
    clear_outputs();
    MEASURE(base, conv3x3_base(buf_a, buf_b, out_base, H, W, C, F));
    MEASURE_DOT8(fast, conv3x3_dot8(buf_a, buf_b, out_dot8, H, W, C, F));
    snprintf(shape, sizeof shape, "%dx%dx%d f%d", H, W, C, F);
    print_row("conv3x3", shape, (long)outs * 9 * C, base, fast, CHECK(outputs_match(outs)));
}

static void test_fir(int n_out, int taps)
{
    char shape[32];
    cost_t base, fast;
    fill(buf_a, n_out + taps + 8, -128, 127);
    fill(buf_b, taps, -128, 127);
    clear_outputs();
    MEASURE(base, fir_base(buf_a, buf_b, out_base, n_out, taps));
    MEASURE_DOT8(fast, fir_dot8(buf_a, buf_b, out_dot8, n_out, taps));
    snprintf(shape, sizeof shape, "%d out %d taps", n_out, taps);
    print_row("fir", shape, (long)n_out * taps, base, fast, CHECK(outputs_match(n_out)));
}

static void test_mlp(void)
{
    cost_t base, fast;
    int digit_base = 0;
    int digit_dot8 = 0;
    mlp_t net = { mlp_w1, mlp_b1, mlp_w2, mlp_b2, 7 };

    // Random weights stand in for trained ones. The timing depends only on
    // the layer sizes, not on the weight values.
    fill(mlp_w1, MLP_HIDDEN * MLP_IN, -16, 15);
    fill(mlp_w2, MLP_OUT * MLP_HIDDEN, -16, 15);
    fill(mlp_image, MLP_IN, 0, 127);
    for (int i = 0; i < MLP_HIDDEN; i++) {
        mlp_b1[i] = (int32_t)(rng_next() % 2048) - 1024;
    }
    for (int i = 0; i < MLP_OUT; i++) {
        mlp_b2[i] = (int32_t)(rng_next() % 2048) - 1024;
    }
    clear_outputs();
    MEASURE(base, digit_base = mlp_base(&net, mlp_image, out_base));
    MEASURE_DOT8(fast, digit_dot8 = mlp_dot8(&net, mlp_image, out_dot8));
    print_row("mlp", "784-128-10", (long)MLP_IN * MLP_HIDDEN + MLP_HIDDEN * MLP_OUT,
              base, fast, CHECK(outputs_match(MLP_OUT) && digit_base == digit_dot8));
}

// ---------------------------------------------------------------------------

int main(void)
{
#ifdef BASELINE
    printf("rocket-dot8 benchmark, baseline build: plain versions only\n"
           "(for the stock Rocket core, which has no coprocessor)\n\n");
#else
    if (HAVE_COUNTERS) {
        printf("rocket-dot8 benchmark\n\n");
    }
    else {
        printf("rocket-dot8 benchmark, C model of the coprocessor on this computer.\n"
               "This only checks that every coprocessor version gives the same answers\n"
               "as the plain version. Timing needs Spike or the Rocket simulation.\n\n");
    }
#endif
    print_header();

    test_dot(64);
    test_dot(512);
#ifndef QUICK
    test_dot(4096);
#endif

    test_gemv(64, 64);
#ifndef QUICK
    test_gemv(MLP_HIDDEN, MLP_IN);
#endif

    test_gemm(16, 16, 16);
#ifndef QUICK
    test_gemm(32, 32, 64);
#endif

    test_conv(10, 10, 8, 8);
#ifndef QUICK
    test_conv(10, 10, 16, 16);
#endif

    test_fir(256, 16);
#ifndef QUICK
    test_fir(256, 64);
#endif

    test_mlp();

    // The same numbers as CSV, for tools/summarize.py and spreadsheets.
    if (HAVE_COUNTERS) {
        printf("\nCSV\n");
        printf("kernel,shape,macs,base_cycles,dot8_cycles,base_instret,dot8_instret,check\n");
        for (int i = 0; i < n_rows; i++) {
            printf("%s,%s,%ld,%lu,%lu,%lu,%lu,%s\n",
                   rows[i].kernel, rows[i].shape, rows[i].macs,
                   rows[i].base.cycles, rows[i].fast.cycles,
                   rows[i].base.instret, rows[i].fast.instret,
                   check_text(rows[i].ok));
        }
        printf("END CSV\n");
    }

#ifdef BASELINE
    printf("\nALL KERNELS RAN (plain versions only)\n");
#else
    if (failures == 0) {
        printf("\nALL KERNELS MATCH\n");
    }
    else {
        printf("\n%d KERNEL(S) DID NOT MATCH\n", failures);
    }
#endif
    return failures;
}
