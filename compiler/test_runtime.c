#include "dot8_intrinsics.h"

#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint32_t hardware_sum;
static unsigned clear_calls;
static unsigned mac_calls;
static unsigned read_calls;

void __dot8_clear(void)
{
    assert(clear_calls == 0 && mac_calls == 0 && read_calls == 0);
    ++clear_calls;
    hardware_sum = 0;
}

static int signed_byte(uint64_t word)
{
    int byte = (int)(word & 255);
    return byte < 128 ? byte : byte - 256;
}

void __dot8_mac(uint64_t a, uint64_t b)
{
    assert(clear_calls == 1 && read_calls == 0);
    ++mac_calls;
    for (unsigned lane = 0; lane < 8; ++lane) {
        hardware_sum += (uint32_t)(signed_byte(a) * signed_byte(b));
        a >>= 8;
        b >>= 8;
    }
}

int32_t __dot8_read(void)
{
    assert(clear_calls == 1 && mac_calls > 0 && read_calls == 0);
    ++read_calls;
    int32_t result;
    memcpy(&result, &hardware_sum, sizeof(result));
    return result;
}

enum { WRAP_LENGTH = 300000 };

static void check(int a_offset, int b_offset, int n, int32_t initial)
{
    // The tested range ends at the allocation boundary so ASan detects
    // any widened load that reads beyond the final valid byte.
    int8_t *a = malloc((size_t)(a_offset + n + (n == 0)));
    int8_t *b = malloc((size_t)(b_offset + n + (n == 0)));
    assert(a && b);
    assert((((uintptr_t)a | (uintptr_t)b) & 7) == 0);

    int64_t expected = initial;
    for (int i = 0; i < n; ++i) {
        a[a_offset + i] = n == WRAP_LENGTH ? -128 : (i * 77 + n * 53) % 256 - 128;
        b[b_offset + i] = n == WRAP_LENGTH ? -128 : (i * 15 + n * 94) % 256 - 128;
        expected += a[a_offset + i] * b[b_offset + i];
    }

    clear_calls = mac_calls = read_calls = 0;
    int32_t result = __dot8_i8_dot(a + a_offset, b + b_offset, n, initial);
    assert((uint32_t)result == (uint32_t)expected);
    int prefix = (8 - a_offset) % 8;
    unsigned groups = a_offset == b_offset && n >= prefix ? (unsigned)((n - prefix) / 8) : 0;
    assert(mac_calls == groups);
    assert(clear_calls == (groups != 0));
    assert(read_calls == (groups != 0));

    free(a);
    free(b);
}

int main(void)
{
    assert(__dot8_i8_dot(NULL, NULL, INT32_MIN, INT32_MAX) == INT32_MAX);
    assert(__dot8_i8_dot(NULL, NULL, 0, INT32_MIN) == INT32_MIN);
    assert(clear_calls == 0 && mac_calls == 0 && read_calls == 0);
    for (int a_offset = 0; a_offset < 8; ++a_offset)
        for (int b_offset = 0; b_offset < 8; ++b_offset)
            for (int n = 0; n <= 256; ++n)
                check(a_offset, b_offset, n, n % 2 ? INT32_MIN : INT32_MAX);

    check(0, 0, WRAP_LENGTH, INT32_MAX);
    check(5, 5, WRAP_LENGTH, INT32_MAX);
    check(3, 4, WRAP_LENGTH, INT32_MAX);
    puts("runtime model: 16,453 cases passed");
    return 0;
}
