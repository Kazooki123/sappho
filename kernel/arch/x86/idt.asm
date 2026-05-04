; =============================================================================
; kernel/arch/x86/idt.asm — Interrupt Descriptor Table loader (i386)
; =============================================================================
; This file only contains the low-level IDT register load (lidt).
; The actual IDT entries (256 gates) are built in Zig (interrupts.zig)
; and passed here via idt_install(), which calls idt_flush().
; =============================================================================

section .text
global idt_flush

; void idt_flush(u32 idt_ptr_address);
; Called from Zig with a pointer to our IdtPtr struct { limit, base }
idt_flush:
    mov eax, [esp + 4]   ; First argument: pointer to IdtPtr
    lidt [eax]           ; Load IDT register
    ret
