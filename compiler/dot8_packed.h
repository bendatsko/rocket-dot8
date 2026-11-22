#ifndef ROCKET_DOT8_PACKED_H
#define ROCKET_DOT8_PACKED_H

#include "dot8_intrinsics.h"

static inline uint64_t dot8_load_aligned(const int8_t *ptr)
{
    // Copy object bytes without violating C aliasing. The alignment proof
    // from the caller allows this to become a single 64-bit load.
    uint64_t packed;
    __builtin_memcpy(&packed, __builtin_assume_aligned(ptr, 8), sizeof(packed));
    return packed;
}

static inline void dot8_accumulate_pair(const int8_t *a, const int8_t *b)
{
    uint64_t a0 = dot8_load_aligned(a);
    uint64_t b0 = dot8_load_aligned(b);
    uint64_t a1 = dot8_load_aligned(a + 8);
    uint64_t b1 = dot8_load_aligned(b + 8);
    __dot8_mac(a0, b0);
    __dot8_mac(a1, b1);
}

// Requires aligned pointers and a nonnegative multiple of eight bytes. The
// caller owns CLEAR and READ. Advance by four packed words per back edge,
// issuing independent loads in pairs to keep register pressure low.
static inline __attribute__((always_inline)) void
dot8_accumulate_aligned(const int8_t *a, const int8_t *b, int32_t n)
{
    const int8_t *end = a + n;
    const int8_t *blocks_end = a + (n & ~31);
    while (a != blocks_end) {
        dot8_accumulate_pair(a, b);
        dot8_accumulate_pair(a + 16, b + 16);
        a += 32;
        b += 32;
    }
    while (a != end) {
        __dot8_mac(dot8_load_aligned(a), dot8_load_aligned(b));
        a += 8;
        b += 8;
    }
}

#endif
