#include <limits.h>
#include <stdint.h>
#include <stdio.h>

int32_t product_sum(const int8_t *, const int8_t *, int);
uint32_t wrapping_sum(const int8_t *, const int8_t *, int, uint32_t);
void matrix_vector(const int8_t *, const int8_t *, int32_t *, int, int);
void matrix_matrix(const int8_t *, const int8_t *, int32_t *, int, int, int);
void convolution(const int8_t *, const int8_t *, int32_t *, int, int, int, int);
int32_t explicit_session(uint64_t, uint64_t);
int32_t explicit_and_scalar(uint64_t, uint64_t, const int8_t *, int);
int32_t volatile_input(const volatile int8_t *, const int8_t *, int);
int32_t strided_input(const int8_t *, const int8_t *, int);
int32_t unsigned_input(const uint8_t *, const uint8_t *, int);
int32_t writes_output(int8_t *, const int8_t *, int);
int32_t inclusive_bound(const int8_t *, const int8_t *, int);

static _Alignas(8) int8_t a[4096], b[4096];
static unsigned checks, failures;
static uint32_t rng = 0xa3d15b79;

static int8_t sample(void)
{
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return (int8_t)((int)(rng & 255) - 128);
}

static uint32_t reference(const int8_t *x, const int8_t *y, int n, uint32_t initial)
{
    int64_t sum = initial;
    for (int i = 0; i < n; ++i)
        sum += (int64_t)x[i] * y[i];
    return (uint32_t)sum;
}

static void expect(const char *name, uint32_t actual, uint32_t wanted)
{
    ++checks;
    if (actual != wanted) {
        if (++failures <= 8)
            printf("FAIL %s check %u: got %u expected %u\n", name, checks, actual, wanted);
    }
}

static void dot_tests(void)
{
    expect("zero length", product_sum(0, 0, 0), 0);
    expect("negative length", product_sum(0, 0, INT_MIN), 0);
    expect("preserve initial", wrapping_sum(0, 0, 0, 0x80000000u), 0x80000000u);
    for (int off_a = 0; off_a < 8; ++off_a) {
        for (int off_b = 0; off_b < 8; ++off_b) {
            for (int n = 0; n <= 65; ++n) {
                // Exercise every pair of byte offsets near the array ends.
                const int8_t *x = a + 4096 - ((n + 7) & ~7) - 8 + off_a;
                const int8_t *y = b + 4096 - ((n + 7) & ~7) - 8 + off_b;
                uint32_t initial = 0xfffffff0u ^ (uint32_t)(n & 1 ? 0x80000000u : 0);
                expect("dot alignment/length", product_sum(x, y, n), reference(x, y, n, 0));
                expect("initial/alignment/length", wrapping_sum(x, y, n, initial),
                       reference(x, y, n, initial));
            }
        }
    }
    expect("full arrays", product_sum(a, b, 4096), reference(a, b, 4096, 0));
    expect("same input", product_sum(a, a, 4096), reference(a, a, 4096, 0));
    expect("shifted alias", product_sum(a, a + 1, 4095), reference(a, a + 1, 4095, 0));
    expect("exact end with peel", product_sum(a + 1, b + 1, 4095),
           reference(a + 1, b + 1, 4095, 0));
    expect("peel and tail", product_sum(a + 1, b + 1, 4094),
           reference(a + 1, b + 1, 4094, 0));
    expect("explicit signed lanes", explicit_session(0x8080808080808080ULL, 0x7f7f7f7f7f7f7f7fULL),
           (uint32_t)(16 * -128 * 127));
    expect("explicit sequence with scalar loop",
           explicit_and_scalar(0x0101010101010101ULL, 0x0202020202020202ULL, a, 16),
           reference(a, a, 16, 16));
    expect("volatile", volatile_input(a, b, 37), reference(a, b, 37, 0));
    expect("inclusive bound", inclusive_bound(a, b, 37), reference(a, b, 38, 0));
    uint32_t strided = 0, unsigned_sum = 0;
    for (int i = 0; i < 37; ++i) {
        strided += (uint32_t)(a[2*i] * b[i]);
        unsigned_sum += (uint8_t)a[i] * (uint8_t)b[i];
    }
    expect("strided", strided_input(a, b, 37), strided);
    expect("unsigned operands", unsigned_input((uint8_t *)a, (uint8_t *)b, 37), unsigned_sum);
    _Alignas(8) int8_t writable[32];
    for (int i = 0; i < 32; ++i)
        writable[i] = a[i];
    expect("side-effecting loop sum", writes_output(writable, b, 32), reference(a, b, 32, 0));
    for (int i = 0; i < 32; ++i)
        expect("side-effecting loop store", writable[i], 0);
}

static void nested_tests(void)
{
    enum { ROWS = 5, COLS = 7, H = 5, W = 6, FILTERS = 3 };
    int32_t out[(H - 2) * (W - 2) * FILTERS];
    const int depths[] = {0, 1, 7, 8, 9, 15, 16, 17, 23, 24, 33};
    for (unsigned s = 0; s < sizeof(depths) / sizeof(depths[0]); ++s) {
        int d = depths[s];
        for (int offset = 0; offset < 3; ++offset) {
            const int8_t *x = a + offset;
            const int8_t *y = b + (offset & 1);
            matrix_vector(x, y, out, ROWS, d);
            for (int r = 0; r < ROWS; ++r)
                expect("GEMV", out[r], reference(x + r*d, y, d, 0));
            matrix_matrix(x, y, out, ROWS, COLS, d);
            for (int r = 0; r < ROWS; ++r)
                for (int c = 0; c < COLS; ++c)
                    expect("GEMM", out[r*COLS + c], reference(x + r*d, y + c*d, d, 0));
            convolution(x, y, out, H, W, d, FILTERS);
            for (int r = 0; r < H-2; ++r) {
                for (int c = 0; c < W-2; ++c) {
                    for (int f = 0; f < FILTERS; ++f) {
                        uint32_t sum = 0;
                        for (int ky = 0; ky < 3; ++ky)
                            for (int kx = 0; kx < 3; ++kx)
                                sum = reference(x + ((r+ky)*W + c+kx)*d,
                                                y + (f*9 + ky*3 + kx)*d, d, sum);
                        expect("convolution", out[(r*(W-2)+c)*FILTERS+f], sum);
                    }
                }
            }
        }
    }
}

int main(void)
{
    for (int i = 0; i < 4096; ++i) {
        a[i] = sample();
        b[i] = sample();
    }
    a[0] = -128;
    b[0] = 127;
    dot_tests();
    nested_tests();
    printf("DOT8 compiler checks: %u assertions, %u failures\n", checks, failures);
    return failures != 0;
}
