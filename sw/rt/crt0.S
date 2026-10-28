// crt0.S - the first instructions the program runs, before main().
//
// Sets up the stack, clears global variables, then calls main().
// When main() returns, its return value becomes the exit code.
//
// CSR (control register) instructions are written as .insn lines with the
// raw encoding, because some older assemblers reject the plain names.
//   .insn i 0x73, 1, x0, t0, 0x305   is   csrw mtvec, t0
//   .insn i 0x73, 2, x0, t0, 0x300   is   csrs mstatus, t0

    .section .text.init, "ax", @progbits
    .globl _start
_start:
    .option push
    .option norelax
    la      gp, __global_pointer$
    .option pop
    la      sp, __stack_top

    // Any trap (bad address, unknown instruction, ...) goes to trap_entry.
    la      t0, trap_entry
    .insn i 0x73, 1, x0, t0, 0x305

    // Turn on the floating-point unit (mstatus.FS = 1), so that any
    // floating-point instruction the compiler emits does not trap.
    li      t0, 0x2000
    .insn i 0x73, 2, x0, t0, 0x300

    // Clear .bss (global variables that start at zero).
    la      t0, __bss_start
    la      t1, __bss_end
1:  bgeu    t0, t1, 2f
    sd      zero, 0(t0)
    addi    t0, t0, 8
    j       1b
2:
    call    main
    call    rt_exit             // a0 still holds main's return value
3:  j       3b

    // Traps: report what happened (rt.c) and stop with exit code 3.
    .align  2
trap_entry:
    la      sp, __stack_top
    call    rt_trap
4:  j       4b
