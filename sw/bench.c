// bench.c - times the plain and the coprocessor version of every kernel,
// checks that their answers match, and prints cycle and instruction counts.
// It runs in two passes: every plain version first, then every coprocessor
// version (see "Two passes" below).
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
//
// The baseline and coprocessor builds are the same program. They differ in
// one number only, the word "design" below, which decides at run time
// whether the coprocessor versions run. Every instruction and every piece of
// data therefore sits at the same address in both builds, so "before" and
// "after" can be compared cycle for cycle.

#include <stdio.h>
#include <stdint.h>
#include "kernels.h"
#include "mnist_net.h"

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

// Which core this build is for: 1 the stock core (baseline build), 2 the
// core with the coprocessor. Both values are nonzero on purpose, so the word
// lands in the same data section, at the same address, in both builds.
// "volatile" makes the program read it at run time instead of the compiler
// leaving out the code it would skip.
#define DESIGN_BASELINE 1
#define DESIGN_DOT8     2
#ifdef BASELINE
static volatile int design = DESIGN_BASELINE;
#else
static volatile int design = DESIGN_DOT8;
#endif

static int run_dot8(void)
{
    return design == DESIGN_DOT8;
}

// ---------------------------------------------------------------------------
// Test data (all 8-byte aligned)
// ---------------------------------------------------------------------------

#define BIG (MLP_HIDDEN * MLP_IN)        // largest input any kernel needs
#define OUTS 2048                        // largest output any kernel needs

static int8_t  buf_a[BIG + 64] __attribute__((aligned(8)));
static int8_t  buf_b[BIG + 64] __attribute__((aligned(8)));
static int32_t out[OUTS] __attribute__((aligned(8)));  // where each kernel writes its answers

// The digit network, with the trained weights from mnist_net.h.
static const mlp_t mnist_net = { mnist_w1, mnist_b1, mnist_w2, mnist_b2, MNIST_SHIFT };
static int8_t mnist_hidden[MLP_HIDDEN] __attribute__((aligned(8)));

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
        out[i] = 0;
    }
}

// ---------------------------------------------------------------------------
// Two passes
//
// Pass 1 times the plain version of every test, one after the other. Pass 2
// (coprocessor build only) times the coprocessor version of every test and
// compares its answers with the ones pass 1 kept.
//
// Up to the end of pass 1 the stock core and the core with the coprocessor
// run exactly the same instructions on exactly the same data, starting from
// the same state. So the plain timings must come out identical on the two
// cores, cycle for cycle, and tools/summarize.py checks that they do. (If the
// two versions took turns instead, each core would reach the next plain run
// with different cache contents: Rocket's data cache picks which line to
// throw out at random, from a counter that moves on every miss.)
// ---------------------------------------------------------------------------

enum { PASS_PLAIN = 1, PASS_DOT8 = 2 };
static int pass;

// Every test is one row. Rows are kept and printed again as CSV at the end,
// so the numbers can go straight into a spreadsheet or a plotting script.
#define MAX_ROWS 32
#define KEPT_OUTS 4096                   // all plain answers of all tests

typedef struct {
    const char *kernel;
    char shape[32];
    long macs;
    cost_t base;                         // plain version (pass 1)
    cost_t fast;                         // coprocessor version (pass 2)
    int ok;                              // 1 match, 0 mismatch, -1 not checked
    uint32_t seed;                       // random-number state the test starts from
    int first_out;                       // where its plain answers are kept
    int n_out;                           // how many answers it has
    int digit;                           // network only: the plain version's digit
} row_t;

static row_t rows[MAX_ROWS];
static int n_rows = 0;
static int test_no = 0;                  // which test this pass is on
static int32_t kept[KEPT_OUTS];
static int n_kept = 0;
static int failures = 0;

// Start the next test. In pass 1 this makes its row and remembers the
// random-number state; in pass 2 it restores that state, so the test gets
// exactly the same input data as in pass 1.
static row_t *begin_test(const char *kernel, long macs)
{
    row_t *r = &rows[test_no++];
    if (pass == PASS_PLAIN) {
        n_rows = test_no;
        r->kernel = kernel;
        r->macs = macs;
        r->seed = rng_state;
        r->ok = -1;
    }
    else {
        rng_state = r->seed;
    }
    return r;
}

// Pass 1: keep the plain version's answers for pass 2.
static void keep_answers(row_t *r, int n)
{
    r->first_out = n_kept;
    r->n_out = n;
    for (int i = 0; i < n && n_kept < KEPT_OUTS; i++) {
        kept[n_kept++] = out[i];
    }
}

// Pass 2: do the coprocessor version's answers match the kept ones?
static int same_answers(const row_t *r)
{
    if (r->first_out + r->n_out > KEPT_OUTS) {
        return 0;
    }
    for (int i = 0; i < r->n_out; i++) {
        if (out[i] != kept[r->first_out + i]) {
            return 0;
        }
    }
    return 1;
}

// ---------------------------------------------------------------------------
// Printing
// ---------------------------------------------------------------------------

// ok: 1 the answers match, 0 they do not, -1 not checked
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

static void print_pass_header(void)
{
    if (pass == PASS_PLAIN && HAVE_COUNTERS) {
        printf("Pass 1: plain versions\n");
        printf("%-8s %-16s %8s %11s %11s\n", "kernel", "shape", "MACs", "base cyc", "base inst");
    }
    if (pass == PASS_DOT8) {
        if (HAVE_COUNTERS) {
            printf("\nPass 2: coprocessor versions, checked against pass 1\n");
            printf("%-8s %-16s %8s %11s %11s %9s  %s\n",
                   "kernel", "shape", "MACs", "dot8 cyc", "dot8 inst", "speedup", "check");
        }
        else {
            printf("%-8s %-16s %8s  %s\n", "kernel", "shape", "MACs", "check");
        }
    }
}

static void print_row(const row_t *r)
{
    if (pass == PASS_PLAIN) {
        if (HAVE_COUNTERS) {
            printf("%-8s %-16s %8ld %11lu %11lu\n",
                   r->kernel, r->shape, r->macs, r->base.cycles, r->base.instret);
        }
        return;
    }
    if (HAVE_COUNTERS) {
        unsigned long x100 = 0;
        if (r->fast.cycles > 0) {
            x100 = (r->base.cycles * 100) / r->fast.cycles;
        }
        printf("%-8s %-16s %8ld %11lu %11lu %5lu.%02lux  %s\n",
               r->kernel, r->shape, r->macs, r->fast.cycles, r->fast.instret,
               x100 / 100, x100 % 100, check_text(r->ok));
    }
    else {
        printf("%-8s %-16s %8ld  %s\n", r->kernel, r->shape, r->macs, check_text(r->ok));
    }
}

// The end of each test: time the version this pass runs, keep or check the
// answers, print the row. PLAIN and FAST are the two versions' code.
#define RUN_TEST(r, n_answers, PLAIN, FAST)                  \
    do {                                                     \
        clear_outputs();                                     \
        if (pass == PASS_PLAIN) {                            \
            MEASURE((r)->base, PLAIN);                       \
            keep_answers((r), (n_answers));                  \
        }                                                    \
        else {                                               \
            MEASURE((r)->fast, FAST);                        \
            (r)->ok = same_answers(r);                       \
            if ((r)->ok == 0) {                              \
                failures++;                                  \
            }                                                \
        }                                                    \
        print_row(r);                                        \
    } while (0)

// ---------------------------------------------------------------------------
// One test per kernel and size
// ---------------------------------------------------------------------------

static void test_dot(int n)
{
    row_t *r = begin_test("dot", n);
    snprintf(r->shape, sizeof r->shape, "n=%d", n);
    fill(buf_a, n, -128, 127);
    fill(buf_b, n, -128, 127);
    RUN_TEST(r, 1,
             out[0] = dot_base(buf_a, buf_b, n),
             out[0] = dot_dot8(buf_a, buf_b, n));
}

static void test_gemv(int rows_, int cols)
{
    row_t *r = begin_test("gemv", (long)rows_ * cols);
    snprintf(r->shape, sizeof r->shape, "%dx%d", rows_, cols);
    fill(buf_a, rows_ * cols, -128, 127);
    fill(buf_b, cols, -128, 127);
    RUN_TEST(r, rows_,
             gemv_base(buf_a, buf_b, out, rows_, cols),
             gemv_dot8(buf_a, buf_b, out, rows_, cols));
}

static void test_gemm(int M, int N, int K)
{
    row_t *r = begin_test("gemm", (long)M * N * K);
    snprintf(r->shape, sizeof r->shape, "%dx%dx%d", M, N, K);
    fill(buf_a, M * K, -128, 127);
    fill(buf_b, N * K, -128, 127);
    RUN_TEST(r, M * N,
             gemm_base(buf_a, buf_b, out, M, N, K),
             gemm_dot8(buf_a, buf_b, out, M, N, K));
}

static void test_conv(int H, int W, int C, int F)
{
    int outs = (H - 2) * (W - 2) * F;
    row_t *r = begin_test("conv3x3", (long)outs * 9 * C);
    snprintf(r->shape, sizeof r->shape, "%dx%dx%d f%d", H, W, C, F);
    fill(buf_a, H * W * C, -128, 127);
    fill(buf_b, F * 9 * C, -128, 127);
    RUN_TEST(r, outs,
             conv3x3_base(buf_a, buf_b, out, H, W, C, F),
             conv3x3_dot8(buf_a, buf_b, out, H, W, C, F));
}

static void test_fir(int n_out, int taps)
{
    row_t *r = begin_test("fir", (long)n_out * taps);
    snprintf(r->shape, sizeof r->shape, "%d out %d taps", n_out, taps);
    fill(buf_a, n_out + taps + 8, -128, 127);
    fill(buf_b, taps, -128, 127);
    RUN_TEST(r, n_out,
             fir_base(buf_a, buf_b, out, n_out, taps),
             fir_dot8(buf_a, buf_b, out, n_out, taps));
}

// The digit network from the proposal, with the trained weights from
// mnist_net.h, on the first held-out test digit there. Three tests: layer 1
// alone, layer 2 alone, and the whole network on one image.
//
// Unlike the other tests, these run on real weights and a real image rather
// than random numbers. Most pixels of a handwritten digit are 0, for example.

// The predicted digit must be the one tools/mnist/train.py expects (the C
// integer math is the same as train.py's), and both versions must agree.
static void check_digit(row_t *r, int digit)
{
    if (pass == PASS_PLAIN) {
        r->digit = digit;
        if (digit != mnist_expected[0]) {
            printf("  ^ plain version answered %d, tools/mnist/train.py expects %d\n",
                   digit, mnist_expected[0]);
            failures++;
        }
    }
    else if (r->ok == 1 && digit != r->digit) {
        r->ok = 0;
        failures++;
    }
}

static void test_mlp_layer1(void)
{
    row_t *r = begin_test("mlp", (long)MLP_HIDDEN * MLP_IN);
    snprintf(r->shape, sizeof r->shape, "layer1 784->128");
    // The 128 one-byte hidden values go into out[], four to a word, so the
    // usual check compares all of them (32 words).
    RUN_TEST(r, MLP_HIDDEN / 4,
             mlp_layer1_base(&mnist_net, mnist_images, (int8_t *)out),
             mlp_layer1_dot8(&mnist_net, mnist_images, (int8_t *)out));
}

static void test_mlp_layer2(void)
{
    int digit = 0;
    row_t *r = begin_test("mlp", (long)MLP_OUT * MLP_HIDDEN);
    snprintf(r->shape, sizeof r->shape, "layer2 128->10");
    // Layer 2's input is layer 1's output for the same image (not timed).
    mlp_layer1_base(&mnist_net, mnist_images, mnist_hidden);
    RUN_TEST(r, MLP_OUT,
             digit = mlp_layer2_base(&mnist_net, mnist_hidden, out),
             digit = mlp_layer2_dot8(&mnist_net, mnist_hidden, out));
    check_digit(r, digit);
}

static void test_mlp(void)
{
    int digit = 0;
    row_t *r = begin_test("mlp", (long)MLP_HIDDEN * MLP_IN + MLP_OUT * MLP_HIDDEN);
    snprintf(r->shape, sizeof r->shape, "784-128-10");
    RUN_TEST(r, MLP_OUT,
             digit = mlp_base(&mnist_net, mnist_images, out),
             digit = mlp_dot8(&mnist_net, mnist_images, out));
    check_digit(r, digit);
}

// On this computer only (no timing, so it is fast): run both versions on
// every test digit in mnist_net.h and print what the network answers.
static void classify_all_test_digits(void)
{
    printf("\nDigit network on the %d test digits in mnist_net.h:\n", MNIST_N_IMAGES);
    printf("%-6s %-6s %-6s %-12s %s\n", "image", "label", "plain", "coprocessor", "train.py");
    for (int i = 0; i < MNIST_N_IMAGES; i++) {
        const int8_t *image = mnist_images + i * MLP_IN;
        int plain = mlp_base(&mnist_net, image, out);
        int fast = mlp_dot8(&mnist_net, image, out);
        printf("%-6d %-6d %-6d %-12d %d%s\n", i, mnist_labels[i], plain, fast,
               mnist_expected[i],
               (plain == fast && plain == mnist_expected[i]) ? "" : "   MISMATCH");
        if (plain != fast || plain != mnist_expected[i]) {
            failures++;
        }
    }
}

static void run_all_tests(void)
{
    test_no = 0;
    print_pass_header();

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

    test_mlp_layer1();
    test_mlp_layer2();
    test_mlp();
}

// ---------------------------------------------------------------------------

int main(void)
{
    // Everything up to the end of pass 1 must be the same on both builds,
    // printing included, so the plain timings match cycle for cycle.
    if (HAVE_COUNTERS) {
        // The compiler matters: a different GCC version can make the plain
        // loops faster or slower. Both builds use the same one.
        printf("rocket-dot8 benchmark, compiled with GCC %s\n\n", __VERSION__);
    }
    else {
        printf("rocket-dot8 benchmark, C model of the coprocessor on this computer.\n"
               "This only checks that every coprocessor version gives the same answers\n"
               "as the plain version. Timing needs Spike or the Rocket simulation.\n\n");
    }

    pass = PASS_PLAIN;
    run_all_tests();
    if (run_dot8()) {
        pass = PASS_DOT8;
        run_all_tests();
    }
    else {
        printf("\nNo pass 2: this is the baseline build, for the stock Rocket core,\n"
               "which has no coprocessor.\n");
    }

    if (HAVE_COUNTERS) {
        printf("\nDigit network: test digit 0 in mnist_net.h is a %d. Plain version: %d.",
               mnist_labels[0], rows[n_rows - 1].digit);
        if (run_dot8()) {
            printf(" Coprocessor version: %s.", rows[n_rows - 1].ok == 1 ? "the same" : "DIFFERENT");
        }
        printf("\n");
    }
    else {
        classify_all_test_digits();
    }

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

    if (!run_dot8()) {
        printf("\nALL KERNELS RAN (plain versions only)\n");
    }
    else if (failures == 0) {
        printf("\nALL KERNELS MATCH\n");
    }
    else {
        printf("\n%d KERNEL(S) DID NOT MATCH\n", failures);
    }
    return failures;
}
