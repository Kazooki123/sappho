; =============================================================================
; kernel/arch/x86/gdt.asm — Global Descriptor Table (i386, flat memory model)
; =============================================================================
; Sets up a minimal flat GDT:
;   0x00 — Null descriptor      (required by CPU)
;   0x08 — Kernel code segment  (ring 0, executable, readable)
;   0x10 — Kernel data segment  (ring 0, writable)
; =============================================================================

section .data

gdt_start:

; --- Null descriptor (8 bytes of zero) ---
gdt_null:
    dd 0x00000000
    dd 0x00000000

; --- Kernel Code Segment ---
; Base=0, Limit=0xFFFFF, 4KB granularity → covers full 4GB
; Type: code, executable, readable, non-conforming
; DPL=0 (ring 0), 32-bit protected mode
gdt_code:
    dw 0xFFFF       ; Limit low 16 bits
    dw 0x0000       ; Base  low 16 bits
    db 0x00         ; Base  mid  8 bits
    db 10011010b    ; Access: present | ring0 | code | executable | readable
    db 11001111b    ; Flags: 4KB gran | 32-bit | + Limit high 4 bits (0xF)
    db 0x00         ; Base  high 8 bits

; --- Kernel Data Segment ---
; Same span as code segment, but writable data, not executable
gdt_data:
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10010010b    ; Access: present | ring0 | data | writable
    db 11001111b
    db 0x00

gdt_end:

; --- GDT Descriptor (fed to lgdt) ---
gdt_descriptor:
    dw gdt_end - gdt_start - 1  ; Size (limit) = total bytes - 1
    dd gdt_start                 ; Linear address of GDT

; Segment selector constants (offset into GDT)
CODE_SEG equ gdt_code - gdt_start   ; = 0x08
DATA_SEG equ gdt_data - gdt_start   ; = 0x10

section .text
global gdt_install

gdt_install:
    lgdt [gdt_descriptor]   ; Load our GDT

    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; Far jump to flush the code segment pipeline
    jmp CODE_SEG:.flush

.flush:
    ret
