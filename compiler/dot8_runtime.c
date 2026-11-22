#include "dot8_packed.h"

int32_t __dot8_i8_dot(const int8_t *a, const int8_t *b, int32_t n, int32_t initial)
{
    if (n <= 0)
        return initial;

    uint32_t sum = (uint32_t)initial;
    uintptr_t a_address = (uintptr_t)a;
    uintptr_t b_address = (uintptr_t)b;
    int32_t prefix = (int32_t)((-a_address) & 7);

    // Advancing both pointers by the same amount can align both only when
    // their offsets match. Skip CLEAR/READ if fewer than eight bytes remain.
    if (((a_address ^ b_address) & 7) == 0 && n - prefix >= 8) {
        for (int32_t i = 0; i < prefix; ++i)
            sum += (uint32_t)(a[i] * b[i]);
        a += prefix;
        b += prefix;
        n -= prefix;

        int32_t packed = n & ~7;
        __dot8_clear();
        dot8_accumulate_aligned(a, b, packed);
        sum += (uint32_t)__dot8_read();
        a += packed;
        b += packed;
        n -= packed;
    }

    // Finish the tail or handle the full range when alignment precludes DOT8.
    for (int32_t i = 0; i < n; ++i)
        sum += (uint32_t)(a[i] * b[i]);

    int32_t result;
    __builtin_memcpy(&result, &sum, sizeof(result));
    return result;
}
