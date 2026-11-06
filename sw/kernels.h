// kernels.h - the benchmark kernels.
//
// Every kernel comes in two versions with the same inputs and outputs:
//   *_base   plain C, one multiply-accumulate at a time (the stock core)
//   *_dot8   the same math using the coprocessor, eight at a time
// Both use exact integer math, so their outputs must match bit for bit.
//
// Data layout rules for the dot8 versions:
//   - all arrays start on an 8-byte boundary
//   - the length being summed over is a multiple of 8

#ifndef KERNELS_H
#define KERNELS_H

#include <stdint.h>

// DOT (BLAS level 1): returns a[0]*b[0] + ... + a[n-1]*b[n-1]
int32_t dot_base(const int8_t *a, const int8_t *b, int n);
int32_t dot_dot8(const int8_t *a, const int8_t *b, int n);

// GEMV (BLAS level 2): y = W x
//   W is rows x cols, stored row by row. x has cols entries, y has rows.
void gemv_base(const int8_t *W, const int8_t *x, int32_t *y, int rows, int cols);
void gemv_dot8(const int8_t *W, const int8_t *x, int32_t *y, int rows, int cols);

// GEMM (BLAS level 3): C = A B
//   A is M x K (row by row). B is passed transposed as Bt, N x K (row by row),
//   so each output is a dot product of two contiguous rows.
//   C is M x N (row by row).
void gemm_base(const int8_t *A, const int8_t *Bt, int32_t *C, int M, int N, int K);
void gemm_dot8(const int8_t *A, const int8_t *Bt, int32_t *C, int M, int N, int K);

// 2-D convolution, 3x3 filters, no padding, stride 1.
//   in  is H x W x C (channels last, the TensorFlow Lite layout)
//   w   is F x 3 x 3 x C (F filters)
//   out is (H-2) x (W-2) x F
//   C must be a multiple of 8 for the dot8 version.
void conv3x3_base(const int8_t *in, const int8_t *w, int32_t *out, int H, int W, int C, int F);
void conv3x3_dot8(const int8_t *in, const int8_t *w, int32_t *out, int H, int W, int C, int F);

// FIR filter: y[n] = h[0]*x[n] + h[1]*x[n+1] + ... + h[taps-1]*x[n+taps-1]
//   x needs n_out + taps - 1 samples (plus 8 extra readable bytes for dot8).
//   taps must be a multiple of 8 for the dot8 version.
void fir_base(const int8_t *x, const int8_t *h, int32_t *y, int n_out, int taps);
void fir_dot8(const int8_t *x, const int8_t *h, int32_t *y, int n_out, int taps);

// Neural network from the proposal: 784 inputs -> 128 hidden (ReLU) -> 10 outputs.
// sw/mnist_net.h has trained weights for it (made by tools/mnist/train.py).
#define MLP_IN     784
#define MLP_HIDDEN 128
#define MLP_OUT    10

typedef struct {
    const int8_t  *w1;   // MLP_HIDDEN x MLP_IN
    const int32_t *b1;   // MLP_HIDDEN
    const int8_t  *w2;   // MLP_OUT x MLP_HIDDEN
    const int32_t *b2;   // MLP_OUT
    int shift;           // hidden values are (sum + bias) >> shift, then clamped to 0..127
} mlp_t;

// Layer 1: hidden = clamp((w1 image + b1) >> shift, 0, 127), MLP_HIDDEN values.
void mlp_layer1_base(const mlp_t *net, const int8_t *image, int8_t *hidden);
void mlp_layer1_dot8(const mlp_t *net, const int8_t *image, int8_t *hidden);

// Layer 2: outputs = w2 hidden + b2, MLP_OUT values.
//   Returns the predicted digit (index of the largest output, the first on a tie).
int mlp_layer2_base(const mlp_t *net, const int8_t *hidden, int32_t *outputs);
int mlp_layer2_dot8(const mlp_t *net, const int8_t *hidden, int32_t *outputs);

// Both layers, one image. Returns the predicted digit.
int mlp_base(const mlp_t *net, const int8_t *image, int32_t *outputs);
int mlp_dot8(const mlp_t *net, const int8_t *image, int32_t *outputs);

#endif
