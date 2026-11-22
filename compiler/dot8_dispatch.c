#include "dot8_packed.h"

// This is linked privately into each optimized translation unit and inlined
// at recognized reductions. Keep the general implementation out of line so
// the compiler can specialize this small branch and packed loop independently.
__attribute__((always_inline))
int32_t __dot8_i8_dot_dispatch(const int8_t *a, const int8_t *b,
                              int32_t n, int32_t initial)
{
    if (n < 8 || (((uintptr_t)a | (uintptr_t)b | (uint32_t)n) & 7) != 0)
        return __dot8_i8_dot(a, b, n, initial);

    __dot8_clear();
    // Short reductions can consume the remainder of the four-word chunk
    // directly. This avoids setting up two loop bounds for 1-3 MACs.
    if (n < 32) {
        if ((n & 16) != 0) {
            dot8_accumulate_pair(a, b);
            a += 16;
            b += 16;
        }
        if ((n & 8) != 0)
            __dot8_mac(dot8_load_aligned(a), dot8_load_aligned(b));
    } else {
        dot8_accumulate_aligned(a, b, n);
    }

    // Preserve 32-bit wrapping semantics regardless of the initial sum.
    uint32_t bits = (uint32_t)initial + (uint32_t)__dot8_read();
    int32_t result;
    __builtin_memcpy(&result, &bits, sizeof(result));
    return result;
}
