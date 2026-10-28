// dot8.h - the coprocessor's three instructions as C functions.
//
// On RISC-V each function is one raw instruction, written with the
// assembler's standard .insn directive. Nothing in GCC, the assembler, or
// the linker is changed.
//
// When this file is compiled for anything other than RISC-V (for example a
// laptop), or with -DDOT8_MODEL, the same three functions are plain C that
// do the same math. That lets everyone test kernels without a simulator.
//
// Instruction encoding: RISC-V R-type with the custom-0 opcode (0x0B).
//   funct7 picks the operation: 0 clear, 1 multiply-accumulate, 2 read.
//   funct3 carries Rocket's xd, xs1, xs2 bits (bit 2, bit 1, bit 0):
//   does the instruction write rd, read rs1, read rs2.
//
//   clear  funct3 = 0b000  no registers used
//   mac    funct3 = 0b011  reads rs1 and rs2
//   read   funct3 = 0b100  writes rd

#ifndef DOT8_H
#define DOT8_H

#include <stdint.h>

#if defined(__riscv) && !defined(DOT8_MODEL)

// total = 0
static inline void dot8_clear(void)
{
    __asm__ volatile (".insn r 0x0B, 0, 0, x0, x0, x0");
}

// total = total + w0*x0 + w1*x1 + ... + w7*x7
// w and x each hold eight signed 8-bit numbers, number 0 in the low byte.
static inline void dot8_mac(uint64_t w, uint64_t x)
{
    __asm__ volatile (".insn r 0x0B, 3, 1, x0, %0, %1" : : "r"(w), "r"(x));
}

// returns total
static inline int32_t dot8_read(void)
{
    int64_t total;
    __asm__ volatile (".insn r 0x0B, 4, 2, %0, x0, x0" : "=r"(total));
    return (int32_t)total;
}

#else

// Plain C model of the same instructions.
static int32_t dot8_model_total;

static inline void dot8_clear(void)
{
    dot8_model_total = 0;
}

static inline void dot8_mac(uint64_t w, uint64_t x)
{
    for (int i = 0; i < 8; i++) {
        int8_t a = (int8_t)(w >> (8 * i));
        int8_t b = (int8_t)(x >> (8 * i));
        dot8_model_total += a * b;
    }
}

static inline int32_t dot8_read(void)
{
    return dot8_model_total;
}

#endif

// Load eight 8-bit numbers as one 64-bit word.
// The address must be a multiple of 8: Rocket traps on misaligned loads.
typedef uint64_t __attribute__((may_alias)) dot8_word_t;

static inline uint64_t dot8_load(const int8_t *p)
{
    return *(const dot8_word_t *)p;
}

#endif
