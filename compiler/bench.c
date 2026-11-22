// Run the same kernels, inputs, and warm-up on all three compilation paths.
#include <stdint.h>
#include <stdio.h>

#include "kernels.h"
#include "mnist_net.h"

int32_t dot_auto(const int8_t *, const int8_t *, int);
void gemv_auto(const int8_t *, const int8_t *, int32_t *, int, int);
void gemm_auto(const int8_t *, const int8_t *, int32_t *, int, int, int);
void conv3x3_auto(const int8_t *, const int8_t *, int32_t *, int, int, int, int);
int mlp_auto(const mlp_t *, const int8_t *, int32_t *);

enum { MAX_OUTPUTS = 1024 };
static int8_t a[MLP_HIDDEN * MLP_IN] __attribute__((aligned(8)));
static int8_t b[4096] __attribute__((aligned(8)));
static int32_t output[MAX_OUTPUTS];
static int32_t expected[MAX_OUTPUTS];
static uint32_t seed = 12345;
static int failures;

typedef struct {
    unsigned long cycles;
    unsigned long instructions;
} measurement_t;

static inline unsigned long cycles(void)
{
    unsigned long value;
    __asm__ volatile (".insn i 0x73, 2, %0, x0, -1024" : "=r"(value) : : "memory");
    return value;
}

static inline unsigned long instructions(void)
{
    unsigned long value;
    __asm__ volatile (".insn i 0x73, 2, %0, x0, -1022" : "=r"(value) : : "memory");
    return value;
}

// Use the same output buffer for each variant. Poison it before the warm-up
// and restore a distinct pattern before measurement so a missed write cannot
// accidentally compare equal to the preceding run.
static void poison(int n, int32_t value)
{
    for (int i = 0; i < n; ++i)
        output[i] = value;
}

#define MEASURE(cost, count, operation) do {                           \
    poison(count, INT32_MAX);                                          \
    operation;                                                        \
    poison(count, INT32_MIN);                                          \
    unsigned long start_cycles = cycles();                             \
    unsigned long start_instructions = instructions();                 \
    operation;                                                        \
    (cost).cycles = cycles() - start_cycles;                            \
    (cost).instructions = instructions() - start_instructions;          \
} while (0)

static void fill(int8_t *buffer, int n)
{
    for (int i = 0; i < n; ++i) {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        buffer[i] = (int8_t)((int)(seed & 255u) - 128);
    }
}

static void save_outputs(int count)
{
    for (int i = 0; i < count; ++i)
        expected[i] = output[i];
}

static int good_scalar(int count)
{
    for (int i = 0; i < count; ++i) {
        if (output[i] == INT32_MIN)
            return 0;
    }
    return 1;
}

static int same_outputs(int count)
{
    for (int i = 0; i < count; ++i) {
        if (output[i] != expected[i])
            return 0;
    }
    return 1;
}

static void emit_row(const char *kernel, const char *shape, unsigned long macs,
                     measurement_t scalar, measurement_t automatic,
                     measurement_t handwritten, int ok)
{
    printf("DOT8_BENCH,%s,%s,%lu,%lu,%lu,%lu,%lu,%lu,%lu,%s\n",
           kernel, shape, macs, scalar.cycles, scalar.instructions,
           automatic.cycles, automatic.instructions, handwritten.cycles,
           handwritten.instructions, ok ? "PASS" : "FAIL");
    if (!ok)
        ++failures;
}

#define BENCH(kernel, shape, macs, count, scalar, automatic, handwritten) do { \
    measurement_t scalar_measurement, auto_measurement, hand_measurement;     \
    MEASURE(scalar_measurement, count, scalar);                               \
    int scalar_ok = good_scalar(count);                                     \
    save_outputs(count);                                                    \
    MEASURE(auto_measurement, count, automatic);                              \
    int automatic_ok = same_outputs(count);                                  \
    MEASURE(hand_measurement, count, handwritten);                            \
    emit_row(kernel, shape, macs,                                            \
             scalar_measurement, auto_measurement, hand_measurement,         \
             scalar_ok && automatic_ok && same_outputs(count));              \
} while (0)

static void benchmark_dot(int n)
{
    char shape[24];
    snprintf(shape, sizeof(shape), "n=%d", n);
    fill(a, n);
    fill(b, n);
    BENCH("dot", shape, (unsigned long)n, 1,
          output[0] = dot_base(a, b, n), output[0] = dot_auto(a, b, n),
          output[0] = dot_dot8(a, b, n));
}

static void benchmark_gemv(int rows, int cols)
{
    char shape[24];
    snprintf(shape, sizeof(shape), "%dx%d", rows, cols);
    fill(a, rows * cols);
    fill(b, cols);
    BENCH("gemv", shape, (unsigned long)rows * cols, rows,
          gemv_base(a, b, output, rows, cols), gemv_auto(a, b, output, rows, cols),
          gemv_dot8(a, b, output, rows, cols));
}

static void benchmark_gemm(int m, int n, int k)
{
    char shape[24];
    snprintf(shape, sizeof(shape), "%dx%dx%d", m, n, k);
    fill(a, m * k);
    fill(b, n * k);
    BENCH("gemm", shape, (unsigned long)m * n * k, m * n,
          gemm_base(a, b, output, m, n, k), gemm_auto(a, b, output, m, n, k),
          gemm_dot8(a, b, output, m, n, k));
}

static void benchmark_conv(int h, int w, int channels, int filters)
{
    char shape[24];
    int count = (h - 2) * (w - 2) * filters;
    snprintf(shape, sizeof(shape), "%dx%dx%d f%d", h, w, channels, filters);
    fill(a, h * w * channels);
    fill(b, filters * 9 * channels);
    BENCH("conv3x3", shape, (unsigned long)count * 9 * channels, count,
          conv3x3_base(a, b, output, h, w, channels, filters),
          conv3x3_auto(a, b, output, h, w, channels, filters),
          conv3x3_dot8(a, b, output, h, w, channels, filters));
}

static void benchmark_mlp(void)
{
    static const mlp_t net = {mnist_w1, mnist_b1, mnist_w2, mnist_b2, MNIST_SHIFT};
    // Include the predicted class as well as every output logit in the
    // comparison. The array includes one extra element for the prediction.
    BENCH("mlp", "784-128-10", (MLP_IN + MLP_OUT) * MLP_HIDDEN, MLP_OUT + 1,
          output[MLP_OUT] = mlp_base(&net, mnist_images, output),
          output[MLP_OUT] = mlp_auto(&net, mnist_images, output),
          output[MLP_OUT] = mlp_dot8(&net, mnist_images, output));
    if (expected[MLP_OUT] != mnist_expected[0]) {
        printf("Unexpected MNIST digit: got %d, expected %d\n",
               expected[MLP_OUT], mnist_expected[0]);
        ++failures;
    }
}

int main(void)
{
    benchmark_dot(64);
    benchmark_dot(512);
    benchmark_dot(4096);
    benchmark_gemv(64, 64);
    benchmark_gemv(128, 784);
    benchmark_gemm(16, 16, 16);
    benchmark_gemm(32, 32, 64);
    benchmark_conv(10, 10, 8, 8);
    benchmark_conv(10, 10, 16, 16);
    benchmark_mlp();
    puts(failures ? "DOT8_BENCH_FAIL" : "DOT8_BENCH_PASS");
    return failures != 0;
}
