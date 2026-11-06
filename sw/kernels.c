// kernels.c - plain and coprocessor versions of each benchmark kernel.

#include "kernels.h"
#include "dot8.h"

// ---------------------------------------------------------------------------
// DOT
// ---------------------------------------------------------------------------

int32_t dot_base(const int8_t *a, const int8_t *b, int n)
{
    int32_t sum = 0;
    for (int i = 0; i < n; i++) {
        sum += a[i] * b[i];
    }
    return sum;
}

int32_t dot_dot8(const int8_t *a, const int8_t *b, int n)
{
    dot8_clear();
    for (int i = 0; i < n; i += 8) {
        dot8_mac(dot8_load(a + i), dot8_load(b + i));
    }
    return dot8_read();
}

// ---------------------------------------------------------------------------
// GEMV
// ---------------------------------------------------------------------------

void gemv_base(const int8_t *W, const int8_t *x, int32_t *y, int rows, int cols)
{
    for (int r = 0; r < rows; r++) {
        y[r] = dot_base(W + r * cols, x, cols);
    }
}

void gemv_dot8(const int8_t *W, const int8_t *x, int32_t *y, int rows, int cols)
{
    for (int r = 0; r < rows; r++) {
        y[r] = dot_dot8(W + r * cols, x, cols);
    }
}

// ---------------------------------------------------------------------------
// GEMM
// ---------------------------------------------------------------------------

void gemm_base(const int8_t *A, const int8_t *Bt, int32_t *C, int M, int N, int K)
{
    for (int m = 0; m < M; m++) {
        for (int n = 0; n < N; n++) {
            C[m * N + n] = dot_base(A + m * K, Bt + n * K, K);
        }
    }
}

void gemm_dot8(const int8_t *A, const int8_t *Bt, int32_t *C, int M, int N, int K)
{
    for (int m = 0; m < M; m++) {
        for (int n = 0; n < N; n++) {
            C[m * N + n] = dot_dot8(A + m * K, Bt + n * K, K);
        }
    }
}

// ---------------------------------------------------------------------------
// 3x3 convolution (channels last)
// ---------------------------------------------------------------------------

void conv3x3_base(const int8_t *in, const int8_t *w, int32_t *out, int H, int W, int C, int F)
{
    int OH = H - 2;
    int OW = W - 2;
    for (int y = 0; y < OH; y++) {
        for (int x = 0; x < OW; x++) {
            for (int f = 0; f < F; f++) {
                int32_t sum = 0;
                for (int ky = 0; ky < 3; ky++) {
                    for (int kx = 0; kx < 3; kx++) {
                        const int8_t *pin = in + ((y + ky) * W + (x + kx)) * C;
                        const int8_t *pw  = w + ((f * 3 + ky) * 3 + kx) * C;
                        sum += dot_base(pin, pw, C);
                    }
                }
                out[(y * OW + x) * F + f] = sum;
            }
        }
    }
}

void conv3x3_dot8(const int8_t *in, const int8_t *w, int32_t *out, int H, int W, int C, int F)
{
    int OH = H - 2;
    int OW = W - 2;
    for (int y = 0; y < OH; y++) {
        for (int x = 0; x < OW; x++) {
            for (int f = 0; f < F; f++) {
                // One running total covers all nine filter positions.
                dot8_clear();
                for (int ky = 0; ky < 3; ky++) {
                    for (int kx = 0; kx < 3; kx++) {
                        const int8_t *pin = in + ((y + ky) * W + (x + kx)) * C;
                        const int8_t *pw  = w + ((f * 3 + ky) * 3 + kx) * C;
                        for (int c = 0; c < C; c += 8) {
                            dot8_mac(dot8_load(pin + c), dot8_load(pw + c));
                        }
                    }
                }
                out[(y * OW + x) * F + f] = dot8_read();
            }
        }
    }
}

// ---------------------------------------------------------------------------
// FIR filter
// ---------------------------------------------------------------------------

void fir_base(const int8_t *x, const int8_t *h, int32_t *y, int n_out, int taps)
{
    for (int n = 0; n < n_out; n++) {
        y[n] = dot_base(x + n, h, taps);
    }
}

// The window x[n .. n+taps-1] usually does not start on an 8-byte boundary,
// and Rocket cannot load a misaligned 64-bit word. So we keep 8 shifted copies
// of the taps: copy s has s zeros in front. Output n then reads the aligned
// window that starts at n - (n % 8) with copy (n % 8). Each copy is 8 entries
// longer than the taps, so every output pays for one extra multiply-accumulate
// group of zeros. That cost is part of what this benchmark measures.
#define FIR_MAX_TAPS 256

static int8_t fir_shifted[8][FIR_MAX_TAPS + 8] __attribute__((aligned(8)));

void fir_dot8(const int8_t *x, const int8_t *h, int32_t *y, int n_out, int taps)
{
    int len = taps + 8;

    for (int s = 0; s < 8; s++) {
        for (int k = 0; k < len; k++) {
            fir_shifted[s][k] = 0;
        }
        for (int k = 0; k < taps; k++) {
            fir_shifted[s][k + s] = h[k];
        }
    }

    for (int n = 0; n < n_out; n++) {
        int s = n % 8;
        const int8_t *window = x + (n - s);
        y[n] = dot_dot8(window, fir_shifted[s], len);
    }
}

// ---------------------------------------------------------------------------
// Neural network: 784 -> 128 (ReLU) -> 10
// ---------------------------------------------------------------------------

static int32_t mlp_sums[MLP_HIDDEN];
static int8_t mlp_hidden[MLP_HIDDEN] __attribute__((aligned(8)));

// Bias, rescale back to 8 bits, ReLU. Same code for both versions.
static void mlp_requantize(const mlp_t *net, int8_t *hidden)
{
    for (int i = 0; i < MLP_HIDDEN; i++) {
        int32_t v = (mlp_sums[i] + net->b1[i]) >> net->shift;
        if (v < 0) {
            v = 0;
        }
        if (v > 127) {
            v = 127;
        }
        hidden[i] = (int8_t)v;
    }
}

// Bias, then the index of the largest output. Same code for both versions.
static int mlp_argmax(const mlp_t *net, int32_t *outputs)
{
    int best = 0;
    for (int i = 0; i < MLP_OUT; i++) {
        outputs[i] += net->b2[i];
        if (outputs[i] > outputs[best]) {
            best = i;
        }
    }
    return best;
}

void mlp_layer1_base(const mlp_t *net, const int8_t *image, int8_t *hidden)
{
    gemv_base(net->w1, image, mlp_sums, MLP_HIDDEN, MLP_IN);
    mlp_requantize(net, hidden);
}

void mlp_layer1_dot8(const mlp_t *net, const int8_t *image, int8_t *hidden)
{
    gemv_dot8(net->w1, image, mlp_sums, MLP_HIDDEN, MLP_IN);
    mlp_requantize(net, hidden);
}

int mlp_layer2_base(const mlp_t *net, const int8_t *hidden, int32_t *outputs)
{
    gemv_base(net->w2, hidden, outputs, MLP_OUT, MLP_HIDDEN);
    return mlp_argmax(net, outputs);
}

int mlp_layer2_dot8(const mlp_t *net, const int8_t *hidden, int32_t *outputs)
{
    gemv_dot8(net->w2, hidden, outputs, MLP_OUT, MLP_HIDDEN);
    return mlp_argmax(net, outputs);
}

int mlp_base(const mlp_t *net, const int8_t *image, int32_t *outputs)
{
    mlp_layer1_base(net, image, mlp_hidden);
    return mlp_layer2_base(net, mlp_hidden, outputs);
}

int mlp_dot8(const mlp_t *net, const int8_t *image, int32_t *outputs)
{
    mlp_layer1_dot8(net, image, mlp_hidden);
    return mlp_layer2_dot8(net, mlp_hidden, outputs);
}
