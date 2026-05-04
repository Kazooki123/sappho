// =============================================================================
// kernel/arch/arm/boot.s — ARM32 kernel entry point
// =============================================================================
// Target: QEMU -machine virt -cpu cortex-a15
//
// QEMU virt boot protocol:
//   CPU starts at 0x40000000 (or wherever the kernel is loaded)
//   r0 = 0
//   r1 = machine type (0xFFFFFFFF for virt)
//   r2 = physical address of device tree blob (DTB)
//
// We:
//   1. Set up a stack
//   2. Zero BSS
//   3. Call kernelMain(r0=0, r1=arch_id, r2=dtb_ptr) in Zig
// =============================================================================

.section .text.boot
.global _start
.extern kernelMain

_start:
    cpsid if

    ldr sp, =_stack_top

    mov r4, r0
    mov r5, r1
    mov r6, r2

    // Zero BSS section
    ldr r0, =_bss_start
    ldr r1, =_bss_end
    mov r2, #0
.zero_bss:
    cmp r0, r1
    bge .bss_done
    str r2, [r0], #4    // store 0, advance r0 by 4
    b   .zero_bss
.bss_done:

    // Restore boot args and call kernelMain
    mov r0, r4          // arg0: always 0
    mov r1, r5          // arg1: machine id
    mov r2, r6          // arg2: dtb address
    bl  kernelMain

.hang:
    wfi                 // Wait For Interrupt (ARM equivalent of hlt)
    b .hang

// Stack — 16KB, in BSS
.section .bss
.align 4
.space 16384
_stack_top:
