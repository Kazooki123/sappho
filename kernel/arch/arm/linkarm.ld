/* =============================================================================
   kernel/arch/arm/linkarm.ld — ARM32 linker script (QEMU virt)
   =============================================================================
   QEMU virt loads the kernel at 0x40000000.
   We put .text.boot first so _start is the very first byte QEMU jumps to.
   ============================================================================= */

ENTRY(_start)

SECTIONS
{
    . = 0x40000000;

    /* Boot code must be first — QEMU jumps to load address directly */
    .text.boot :
    {
        *(.text.boot)
    }

    .text :
    {
        *(.text)
        *(.text.*)
    }

    .rodata ALIGN(4) :
    {
        *(.rodata)
        *(.rodata.*)
    }

    .data ALIGN(4) :
    {
        *(.data)
        *(.data.*)
    }

    .bss ALIGN(4) :
    {
        _bss_start = .;
        *(.bss)
        *(.bss.*)
        *(COMMON)
        _bss_end = .;
    }

    _kernel_end = ALIGN(4096);
}
