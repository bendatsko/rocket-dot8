// rt.c - the small runtime for the RISC-V builds.
//
// There is no C library on the RISC-V side. This file provides what the
// benchmark and the compiler need: printf and snprintf, exit, a trap report,
// and memset/memcpy/memmove/memcmp/strlen. Because nothing else is linked
// in, any RISC-V GCC works (Linux package, Homebrew, xPack, ...).
//
// Printing and exiting use HTIF, the standard mechanism of RISC-V
// simulators: the program writes a 64-bit command to the address "tohost".
//   print character c:  (1 << 56) | (1 << 48) | c
//   exit with code n:   (n << 1) | 1
// Spike handles these itself. In the Rocket simulation, tohost is in the
// uncached I/O region (see link.ld) and rocket/harness/tb_rocket.v handles
// them.

#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include "stdio.h"

extern volatile uint64_t tohost;
extern volatile uint64_t fromhost;

// Read a control register (CSR). This is "csrr v, num" written as a raw
// .insn line so that every assembler accepts it. The CSR number goes in a
// signed 12-bit field, hence the sign conversion.
#define CSR_READ(num) ({                                            \
    unsigned long v_;                                               \
    __asm__ volatile (".insn i 0x73, 2, %0, x0, %1"                 \
                      : "=r"(v_) : "i"((((num) ^ 0x800) - 0x800))); \
    v_; })

#define CSR_MEPC   0x341
#define CSR_MCAUSE 0x342
#define CSR_MTVAL  0x343

// ---------------------------------------------------------------------------
// HTIF
// ---------------------------------------------------------------------------

static void htif_send(uint64_t cmd)
{
    // Wait until the simulator has taken the previous command.
    while (tohost != 0) {
        if (fromhost != 0) {
            fromhost = 0;
        }
    }
    tohost = cmd;
}

int putchar(int c)
{
    htif_send((1ULL << 56) | (1ULL << 48) | (uint8_t)c);
    return (uint8_t)c;
}

void rt_exit(int code) __attribute__((noreturn));
void rt_exit(int code)
{
    htif_send(((uint64_t)(uint32_t)code << 1) | 1);
    for (;;) {
    }
}

void rt_trap(void) __attribute__((noreturn));
void rt_trap(void)
{
    unsigned long cause = CSR_READ(CSR_MCAUSE);
    unsigned long epc   = CSR_READ(CSR_MEPC);
    unsigned long tval  = CSR_READ(CSR_MTVAL);

    printf("\nTRAP: mcause=%lu mepc=0x%lx mtval=0x%lx\n", cause, epc, tval);
    if (cause == 2) {
        printf("  illegal instruction: if mtval is a dot8 instruction (low 7 bits 0x0b),\n"
               "  the coprocessor is not attached to this core\n");
    }
    else if (cause == 4 || cause == 6) {
        printf("  misaligned load or store: dot8_load() needs an 8-byte aligned address\n");
    }
    else if (cause == 5 || cause == 7) {
        printf("  load or store to an address with no memory behind it\n");
    }
    rt_exit(3);
}

// ---------------------------------------------------------------------------
// printf
// ---------------------------------------------------------------------------
// Supports: %d %i %u %x %X %c %s %p %%, the flags - 0 and #, a width
// (a number or *), a precision for %s, and the l, ll, z, h length letters.

typedef struct {
    char  *buf;    // NULL means "print to the console"
    size_t size;   // size of buf
    size_t len;    // characters produced so far
} out_t;

static void out_char(out_t *o, char c)
{
    if (o->buf == NULL) {
        putchar(c);
    }
    else if (o->len + 1 < o->size) {
        o->buf[o->len] = c;
    }
    o->len++;
}

static void out_repeat(out_t *o, char c, int n)
{
    for (int i = 0; i < n; i++) {
        out_char(o, c);
    }
}

// Writes the digits of v into the end of tmp, returns a pointer to the first.
static char *to_digits(unsigned long v, unsigned base, int upper, char *end)
{
    const char *digits = upper ? "0123456789ABCDEF" : "0123456789abcdef";
    char *p = end;
    do {
        *--p = digits[v % base];
        v /= base;
    } while (v != 0);
    return p;
}

// Prints prefix (sign or "0x") and body inside a field of the given width.
static void out_field(out_t *o, const char *prefix, const char *body, int body_len,
                      int width, int left, int zero)
{
    int prefix_len = 0;
    while (prefix[prefix_len] != '\0') {
        prefix_len++;
    }
    int pad = width - prefix_len - body_len;
    if (pad < 0) {
        pad = 0;
    }

    if (!left && !zero) {
        out_repeat(o, ' ', pad);
    }
    for (int i = 0; i < prefix_len; i++) {
        out_char(o, prefix[i]);
    }
    if (!left && zero) {
        out_repeat(o, '0', pad);
    }
    for (int i = 0; i < body_len; i++) {
        out_char(o, body[i]);
    }
    if (left) {
        out_repeat(o, ' ', pad);
    }
}

static int format(out_t *o, const char *fmt, va_list ap)
{
    char tmp[32];
    char *end = tmp + sizeof tmp;

    for (; *fmt != '\0'; fmt++) {
        if (*fmt != '%') {
            out_char(o, *fmt);
            continue;
        }
        fmt++;

        int left = 0;
        int zero = 0;
        int alt = 0;
        for (;;) {
            if (*fmt == '-') {
                left = 1;
            }
            else if (*fmt == '0') {
                zero = 1;
            }
            else if (*fmt == '#') {
                alt = 1;
            }
            else if (*fmt != '+' && *fmt != ' ') {
                break;
            }
            fmt++;
        }

        int width = 0;
        if (*fmt == '*') {
            width = va_arg(ap, int);
            if (width < 0) {
                left = 1;
                width = -width;
            }
            fmt++;
        }
        else {
            while (*fmt >= '0' && *fmt <= '9') {
                width = width * 10 + (*fmt - '0');
                fmt++;
            }
        }

        int prec = -1;
        if (*fmt == '.') {
            fmt++;
            prec = 0;
            if (*fmt == '*') {
                prec = va_arg(ap, int);
                fmt++;
            }
            else {
                while (*fmt >= '0' && *fmt <= '9') {
                    prec = prec * 10 + (*fmt - '0');
                    fmt++;
                }
            }
        }

        int is_long = 0;
        while (*fmt == 'l' || *fmt == 'z' || *fmt == 'h') {
            if (*fmt != 'h') {
                is_long = 1;   // long, long long, and size_t are all 64 bits
            }
            fmt++;
        }

        switch (*fmt) {
        case 'd':
        case 'i': {
            long v = is_long ? va_arg(ap, long) : va_arg(ap, int);
            unsigned long u = v < 0 ? 0UL - (unsigned long)v : (unsigned long)v;
            char *p = to_digits(u, 10, 0, end);
            out_field(o, v < 0 ? "-" : "", p, (int)(end - p), width, left, zero);
            break;
        }
        case 'u':
        case 'x':
        case 'X': {
            unsigned long u = is_long ? va_arg(ap, unsigned long) : va_arg(ap, unsigned int);
            unsigned base = (*fmt == 'u') ? 10 : 16;
            const char *prefix = "";
            if (alt && base == 16 && u != 0) {
                prefix = (*fmt == 'X') ? "0X" : "0x";
            }
            char *p = to_digits(u, base, *fmt == 'X', end);
            out_field(o, prefix, p, (int)(end - p), width, left, zero);
            break;
        }
        case 'p': {
            unsigned long u = (unsigned long)va_arg(ap, void *);
            char *p = to_digits(u, 16, 0, end);
            out_field(o, "0x", p, (int)(end - p), width, left, zero);
            break;
        }
        case 'c': {
            char c = (char)va_arg(ap, int);
            out_field(o, "", &c, 1, width, left, 0);
            break;
        }
        case 's': {
            const char *s = va_arg(ap, const char *);
            if (s == NULL) {
                s = "(null)";
            }
            int n = 0;
            while (s[n] != '\0' && (prec < 0 || n < prec)) {
                n++;
            }
            out_field(o, "", s, n, width, left, 0);
            break;
        }
        case '%':
            out_char(o, '%');
            break;
        case '\0':
            return (int)o->len;
        default:
            // Unknown conversion: print it as is.
            out_char(o, '%');
            out_char(o, *fmt);
            break;
        }
    }
    return (int)o->len;
}

int vprintf(const char *fmt, va_list ap)
{
    out_t o = { NULL, 0, 0 };
    return format(&o, fmt, ap);
}

int printf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vprintf(fmt, ap);
    va_end(ap);
    return n;
}

int vsnprintf(char *buf, size_t size, const char *fmt, va_list ap)
{
    out_t o = { buf, size, 0 };
    int n = format(&o, fmt, ap);
    if (size > 0) {
        buf[o.len < size ? o.len : size - 1] = '\0';
    }
    return n;
}

int snprintf(char *buf, size_t size, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, size, fmt, ap);
    va_end(ap);
    return n;
}

int puts(const char *s)
{
    while (*s != '\0') {
        putchar(*s++);
    }
    putchar('\n');
    return 0;
}

// ---------------------------------------------------------------------------
// Memory and string functions. GCC may call these on its own (for example to
// clear an array), so they must exist even if the C code never names them.
// The attribute stops GCC from turning these loops back into calls to
// themselves.
// ---------------------------------------------------------------------------

#define NO_LOOP_TO_CALL __attribute__((optimize("no-tree-loop-distribute-patterns")))

NO_LOOP_TO_CALL void *memset(void *dst, int c, size_t n)
{
    unsigned char *d = dst;
    for (size_t i = 0; i < n; i++) {
        d[i] = (unsigned char)c;
    }
    return dst;
}

NO_LOOP_TO_CALL void *memcpy(void *dst, const void *src, size_t n)
{
    unsigned char *d = dst;
    const unsigned char *s = src;
    for (size_t i = 0; i < n; i++) {
        d[i] = s[i];
    }
    return dst;
}

NO_LOOP_TO_CALL void *memmove(void *dst, const void *src, size_t n)
{
    unsigned char *d = dst;
    const unsigned char *s = src;
    if (d < s) {
        for (size_t i = 0; i < n; i++) {
            d[i] = s[i];
        }
    }
    else {
        for (size_t i = n; i > 0; i--) {
            d[i - 1] = s[i - 1];
        }
    }
    return dst;
}

NO_LOOP_TO_CALL int memcmp(const void *a, const void *b, size_t n)
{
    const unsigned char *x = a;
    const unsigned char *y = b;
    for (size_t i = 0; i < n; i++) {
        if (x[i] != y[i]) {
            return x[i] < y[i] ? -1 : 1;
        }
    }
    return 0;
}

NO_LOOP_TO_CALL size_t strlen(const char *s)
{
    size_t n = 0;
    while (s[n] != '\0') {
        n++;
    }
    return n;
}
