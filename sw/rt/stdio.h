// stdio.h - the few printing functions the RISC-V builds provide (rt/rt.c).
//
// The RISC-V builds use no C library, so this file stands in for the real
// <stdio.h>. The Makefile puts rt/ on the include path only for RISC-V;
// laptop builds use the normal <stdio.h>.

#ifndef RT_STDIO_H
#define RT_STDIO_H

#include <stdarg.h>
#include <stddef.h>

int printf(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
int snprintf(char *buf, size_t size, const char *fmt, ...) __attribute__((format(printf, 3, 4)));
int vprintf(const char *fmt, va_list ap);
int vsnprintf(char *buf, size_t size, const char *fmt, va_list ap);
int putchar(int c);
int puts(const char *s);

#endif
