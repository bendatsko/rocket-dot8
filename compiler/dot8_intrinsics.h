#ifndef ROCKET_DOT8_INTRINSICS_H
#define ROCKET_DOT8_INTRINSICS_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Compiler entry points lowered by the DOT8 LLVM pass on little-endian RV64.
// Keep the single accumulator exclusive between CLEAR and READ. Callers must
// finish a reduction before calling code that may use another DOT8 reduction.
void __dot8_clear(void) __attribute__((nothrow));
void __dot8_mac(uint64_t a, uint64_t b) __attribute__((nothrow));
int32_t __dot8_read(void) __attribute__((nothrow));

// Entry point used by the loop pass. Accepts byte-aligned inputs, a signed
// length, and an initial sum. Accumulation is modulo 2^32.
int32_t __dot8_i8_dot(const int8_t *a, const int8_t *b, int32_t n,
                     int32_t initial) __attribute__((nothrow));

#ifdef __cplusplus
}
#endif

#endif
