/* ===========================================================================
   linker.ld — Sappho OS kernel linker script (i386, GRUB multiboot)
   ===========================================================================
   Kernel loads at 1MB (0x100000). GRUB puts us in 32-bit protected mode
   with a flat address space — no paging yet, physical = virtual.
   =========================================================================== */

ENTRY(_start)

SECTIONS
{
    /* Load the kernel at the 1MB mark */
    . = 1M;

    /* -----------------------------------------------------------------------
       .multiboot — must be very first thing in the image so GRUB finds the
       magic header within the first 8KB
       ----------------------------------------------------------------------- */
    .multiboot :
    {
        *(.multiboot)
    }

    .text ALIGN(4K) :
    {
        *(.text)
        *(.text.*)
    }

    .rodata ALIGN(4K) :
    {
        *(.rodata)
        *(.rodata.*)
    }

    .data ALIGN(4K) :
    {
        *(.data)
        *(.data.*)
    }

    /* -----------------------------------------------------------------------
       .bss — uninitialised globals (zeroed by us at boot, or by GRUB)
       We export _bss_start / _bss_end so the kernel can zero it explicitly
       if needed, and _kernel_end so memory.zig knows where to start the heap.
       ----------------------------------------------------------------------- */
    .bss ALIGN(4K) :
    {
        _bss_start = .;
        *(.bss)
        *(.bss.*)
        *(COMMON)           /* uninitialised C/Zig globals */
        _bss_end = .;
    }

    /* _kernel_end marks the first free byte after the kernel image.
       mem/memory.zig uses this as the heap base address.            */
    _kernel_end = ALIGN(4K);
}
