// wave.c - a dot product of 64 numbers, for the waveform picture in the
// README (tools/waves.py records it on the simulated Rocket cores). Each
// version runs twice; the picture shows the second run, with the code and the
// data already in the caches, as in the benchmark's long loops.
// DESIGN=baseline runs only the plain version, on the stock core; otherwise
// the plain version runs first, then the dot8 version, and the answers must
// match.

#include <stdint.h>
#include "kernels.h"

#define N 64

static int8_t a[N] __attribute__((aligned(8)));
static int8_t b[N] __attribute__((aligned(8)));
volatile int32_t plain, with_dot8;

int main(void)
{
    for (int i = 0; i < N; i++) {
        a[i] = (int8_t)(3 * i - 90);
        b[i] = (int8_t)(5 - 2 * i);
    }
    for (int run = 0; run < 2; run++) {
        plain = dot_base(a, b, N);
    }
#ifdef BASELINE
    return 0;
#else
    for (int run = 0; run < 2; run++) {
        with_dot8 = dot_dot8(a, b, N);
    }
    return plain == with_dot8 ? 0 : 1;
#endif
}
