; =============================================================================
; boot/multiboot.asm — Multiboot header + kernel entry point (i386)
; =============================================================================
; GRUB reads the multiboot header, loads the kernel ELF, then jumps to _start.
; =============================================================================

; -----------------------------------------------------------------------------
; Multiboot header (first 8KB of the kernel image)
; -----------------------------------------------------------------------------
section .multiboot
align 4

MULTIBOOT_MAGIC    equ 0x1BADB002
MULTIBOOT_FLAGS    equ 0x00000001   ; bit 0: align loaded modules on page boundaries
MULTIBOOT_CHECKSUM equ -(MULTIBOOT_MAGIC + MULTIBOOT_FLAGS)

dd MULTIBOOT_MAGIC
dd MULTIBOOT_FLAGS
dd MULTIBOOT_CHECKSUM

; -----------------------------------------------------------------------------
; BSS: reserve a 16KB kernel stack
; -----------------------------------------------------------------------------
section .bss
align 16

stack_bottom:
    resb 16384          ; 16 KiB — plenty for early kernel + interrupt frames
stack_top:

; -----------------------------------------------------------------------------
; Entry point
; -----------------------------------------------------------------------------
section .text
global _start
extern kernelMain       ; exported from kernel/main.zig

_start:
    cli                         ; disable interrupts until IDT is ready

    ; Set up our own stack — GRUB's esp is undefined / unreliable
    mov esp, stack_top

    ; Multiboot passes useful info in registers:
    ;   eax = 0x2BADB002 (magic, proves we were booted by a multiboot loader)
    ;   ebx = physical address of multiboot info struct
    ; Push them as arguments in case kernelMain ever wants them (C calling conv)
    push ebx                    ; arg2: multiboot info pointer
    push eax                    ; arg1: multiboot magic

    call kernelMain             ; jump into Zig — should never return

; If kernelMain somehow returns, halt forever
.hang:
    cli
    hlt
    jmp .hang
