/* link.ld - memory layout for the RISC-V builds (Rocket simulation and Spike).
 *
 *   0x80000000  program (code, then data from 0x80100000), 16 MB in all
 *               (the Rocket simulation's memory size)
 *   0x60000000  tohost/fromhost: how the program prints and exits
 *
 * tohost and fromhost sit at the start of Rocket's uncached I/O region
 * (0x60000000 - 0x7fffffff), not in normal memory. A store there goes
 * straight out of the core to the simulation harness instead of waiting in
 * the data cache. Spike finds the same two addresses by name, so one
 * program file runs on both.
 */

OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 16M
}

tohost   = 0x60000000;
fromhost = 0x60000040;

/* Two pieces: code (read and execute) and data (read and write). */
PHDRS
{
    code PT_LOAD FLAGS(5);
    data PT_LOAD FLAGS(6);
}

SECTIONS
{
    .text : {
        *(.text.init)
        *(.text .text.*)
    } > RAM :code

    .rodata : ALIGN(8) {
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
    } > RAM :code

    __code_end = .;
    ASSERT(__code_end <= 0x80100000, "the program's code is over 1 MB; move the data start in link.ld")

    /* Data starts at a fixed address, 1 MB in, so the arrays the benchmark
       works on sit at the same addresses in every build (with and without
       the coprocessor). Then both builds see the same cache behavior, and
       "before" and "after" differ only in the code being compared. */
    .data 0x80100000 : {
        *(.data .data.*)
        . = ALIGN(8);
        __global_pointer$ = . + 0x800;
        *(.sdata .sdata.*)
    } > RAM :data

    .bss (NOLOAD) : ALIGN(8) {
        __bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(8);
        __bss_end = .;
    } > RAM :data

    __stack_top = ORIGIN(RAM) + LENGTH(RAM);
}
