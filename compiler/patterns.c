// Ordinary C expressions compiled with and without DOT8 recognition.
#include "dot8_intrinsics.h"

int32_t product_sum(const int8_t *a, const int8_t *b, int n)
{
    int32_t sum = 0;
    for (int i = 0; i < n; ++i)
        sum += a[i] * b[i];
    return sum;
}

uint32_t wrapping_sum(const int8_t *a, const int8_t *b, int n, uint32_t sum)
{
    for (int i = 0; i < n; ++i)
        sum += (uint32_t)(b[i] * a[i]);
    return sum;
}

void matrix_vector(const int8_t *matrix, const int8_t *x, int32_t *out,
                   int rows, int cols)
{
    for (int row = 0; row < rows; ++row) {
        int32_t sum = 0;
        for (int col = 0; col < cols; ++col)
            sum += matrix[row * cols + col] * x[col];
        out[row] = sum;
    }
}

void matrix_matrix(const int8_t *a, const int8_t *bt, int32_t *out,
                   int rows, int cols, int depth)
{
    for (int row = 0; row < rows; ++row) {
        for (int col = 0; col < cols; ++col) {
            const int8_t *left = a + row * depth;
            const int8_t *right = bt + col * depth;
            int32_t sum = 0;
            for (int k = 0; k < depth; ++k)
                sum += left[k] * right[k];
            out[row * cols + col] = sum;
        }
    }
}

void convolution(const int8_t *in, const int8_t *weights, int32_t *out,
                 int height, int width, int channels, int filters)
{
    for (int y = 0; y < height - 2; ++y) {
        for (int x = 0; x < width - 2; ++x) {
            for (int f = 0; f < filters; ++f) {
                int32_t sum = 0;
                for (int ky = 0; ky < 3; ++ky) {
                    for (int kx = 0; kx < 3; ++kx) {
                        const int8_t *pixel = in + ((y + ky) * width + x + kx) * channels;
                        const int8_t *weight = weights + ((f * 3 + ky) * 3 + kx) * channels;
                        for (int c = 0; c < channels; ++c)
                            sum += pixel[c] * weight[c];
                    }
                }
                out[(y * (width - 2) + x) * filters + f] = sum;
            }
        }
    }
}

int32_t explicit_session(uint64_t a, uint64_t b)
{
    __dot8_clear();
    __dot8_mac(a, b);
    __dot8_mac(a, b);
    return __dot8_read();
}

int32_t explicit_and_scalar(uint64_t a, uint64_t b, const int8_t *x, int n)
{
    __dot8_clear();
    __dot8_mac(a, b);
    int32_t sum = 0;
    for (int i = 0; i < n; ++i)
        sum += x[i] * x[i];
    return __dot8_read() + sum;
}

int32_t volatile_input(const volatile int8_t *a, const int8_t *b, int n)
{
    int32_t sum = 0;
    for (int i = 0; i < n; ++i)
        sum += a[i] * b[i];
    return sum;
}

int32_t strided_input(const int8_t *a, const int8_t *b, int n)
{
    int32_t sum = 0;
    for (int i = 0; i < n; ++i)
        sum += a[2 * i] * b[i];
    return sum;
}

int32_t unsigned_input(const uint8_t *a, const uint8_t *b, int n)
{
    int32_t sum = 0;
    for (int i = 0; i < n; ++i)
        sum += a[i] * b[i];
    return sum;
}

int32_t writes_output(int8_t *a, const int8_t *b, int n)
{
    int32_t sum = 0;
    for (int i = 0; i < n; ++i) {
        sum += a[i] * b[i];
        a[i] = 0;
    }
    return sum;
}

int32_t inclusive_bound(const int8_t *a, const int8_t *b, int last)
{
    int32_t sum = 0;
    for (int i = 0; i <= last; ++i)
        sum += a[i] * b[i];
    return sum;
}
