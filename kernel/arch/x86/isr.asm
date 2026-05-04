; =============================================================================
; kernel/arch/x86/isr.asm — ISR & IRQ stubs (i386)
; =============================================================================
; Each CPU exception (INT 0–31) and hardware IRQ (remapped to INT 32–47)
; needs a tiny assembly stub that:
;   1. Pushes a consistent stack frame (error code + interrupt number)
;   2. Calls the common Zig handler: isr_common_handler / irq_common_handler
;
; Some exceptions push an error code automatically; for those that don't
; we push a dummy 0 to keep the frame uniform.
; =============================================================================

; Imported Zig handlers (defined in interrupts.zig, exported as C callconv)
extern isr_common_handler
extern irq_common_handler

global isr_stub_table
global irq_stub_table

; ======
; Macros
; ======

; Exception WITHOUT an error code — push dummy 0 dword, then int number dword
; MUST be dword (dd) not byte — keeps stack 4-byte aligned for pusha + Registers struct
%macro ISR_NOERR 1
isr%1:
    push dword 0      ; dummy error code (32-bit)
    push dword %1     ; interrupt number (32-bit)
    jmp isr_common_stub
%endmacro

; Exception WITH an error code already pushed by CPU (32-bit) — push int number
%macro ISR_ERR 1
isr%1:
    push dword %1     ; interrupt number (32-bit)
    jmp isr_common_stub
%endmacro

; Hardware IRQ stub — push dummy 0 + remapped IRQ number (both 32-bit)
%macro IRQ 2
irq%1:
    push dword 0      ; dummy error code (32-bit)
    push dword %2     ; interrupt number (32-bit)
    jmp irq_common_stub
%endmacro

; ==============================
; CPU Exception stubs (INT 0–31)
; ==============================
; Exceptions that push error codes: 8, 10, 11, 12, 13, 14, 17, 21, 29, 30

ISR_NOERR  0   ; #DE  Divide Error
ISR_NOERR  1   ; #DB  Debug
ISR_NOERR  2   ;      NMI
ISR_NOERR  3   ; #BP  Breakpoint
ISR_NOERR  4   ; #OF  Overflow
ISR_NOERR  5   ; #BR  Bound Range Exceeded
ISR_NOERR  6   ; #UD  Invalid Opcode
ISR_NOERR  7   ; #NM  Device Not Available
ISR_ERR    8   ; #DF  Double Fault         (error code = 0 always)
ISR_NOERR  9   ;      Coprocessor Overrun (legacy, never fires)
ISR_ERR   10   ; #TS  Invalid TSS
ISR_ERR   11   ; #NP  Segment Not Present
ISR_ERR   12   ; #SS  Stack-Segment Fault
ISR_ERR   13   ; #GP  General Protection Fault
ISR_ERR   14   ; #PF  Page Fault
ISR_NOERR 15   ;      Reserved
ISR_NOERR 16   ; #MF  x87 FPU Exception
ISR_ERR   17   ; #AC  Alignment Check
ISR_NOERR 18   ; #MC  Machine Check
ISR_NOERR 19   ; #XM  SIMD Exception
ISR_NOERR 20   ; #VE  Virtualization Exception
ISR_ERR   21   ; #CP  Control Protection
ISR_NOERR 22
ISR_NOERR 23
ISR_NOERR 24
ISR_NOERR 25
ISR_NOERR 26
ISR_NOERR 27
ISR_NOERR 28
ISR_ERR   29   ; #VC  VMM Exception
ISR_ERR   30   ; #SX  Security Exception
ISR_NOERR 31   ;      Reserved

; ======================================================
; Hardware IRQ stubs (remapped: IRQ0→INT32, IRQ15→INT47)
; ======================================================

IRQ  0, 32   ; PIT Timer
IRQ  1, 33   ; PS/2 Keyboard
IRQ  2, 34   ; Cascade (never fires to CPU)
IRQ  3, 35   ; COM2
IRQ  4, 36   ; COM1
IRQ  5, 37   ; LPT2
IRQ  6, 38   ; Floppy
IRQ  7, 39   ; LPT1 / Spurious
IRQ  8, 40   ; CMOS RTC
IRQ  9, 41   ; Free / legacy SCSI
IRQ 10, 42   ; Free
IRQ 11, 43   ; Free
IRQ 12, 44   ; PS/2 Mouse
IRQ 13, 45   ; FPU / Coprocessor
IRQ 14, 46   ; Primary ATA
IRQ 15, 47   ; Secondary ATA

; ====================================================================
; Common stub — saves full register state, calls Zig handler, restores
; ====================================================================

section .text

isr_common_stub:
    pusha               ; Push: edi, esi, ebp, esp, ebx, edx, ecx, eax

    mov eax, 0          ; Clear upper bits before loading ds
    mov ax, ds
    push eax            ; Save data segment as full dword

    mov ax, 0x10        ; Load kernel data segment (GDT offset 0x10)
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    push esp            ; Pass pointer to registers struct as argument
    call isr_common_handler
    add esp, 4          ; Clean up argument

    pop eax             ; Restore original data segment
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    popa                ; Restore general purpose registers
    add esp, 8          ; Clean error code + interrupt number off stack
    iret                ; Return from interrupt (pops eip, cs, eflags)

irq_common_stub:
    pusha

    mov eax, 0
    mov ax, ds
    push eax            ; Save data segment as full dword

    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    push esp
    call irq_common_handler
    add esp, 4

    pop eax
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    popa
    add esp, 8
    iret

; =====================================================
; Stub pointer tables (used by Zig to populate the IDT)
; =====================================================

section .data

isr_stub_table:
    dd isr0,  isr1,  isr2,  isr3,  isr4,  isr5,  isr6,  isr7
    dd isr8,  isr9,  isr10, isr11, isr12, isr13, isr14, isr15
    dd isr16, isr17, isr18, isr19, isr20, isr21, isr22, isr23
    dd isr24, isr25, isr26, isr27, isr28, isr29, isr30, isr31

irq_stub_table:
    dd irq0,  irq1,  irq2,  irq3,  irq4,  irq5,  irq6,  irq7
    dd irq8,  irq9,  irq10, irq11, irq12, irq13, irq14, irq15
