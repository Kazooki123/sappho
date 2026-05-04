; =============================================================================
; kernel/arch/x86/boot.asm — Multiboot header + kernel entry point (i386)
; =============================================================================

; -----------------------------------------------------------------------------
; Multiboot header
; -----------------------------------------------------------------------------
section .multiboot
align 4

MULTIBOOT_MAGIC    equ 0x1BADB002
MULTIBOOT_FLAGS    equ 0x00000001
MULTIBOOT_CHECKSUM equ -(MULTIBOOT_MAGIC + MULTIBOOT_FLAGS)

dd MULTIBOOT_MAGIC
dd MULTIBOOT_FLAGS
dd MULTIBOOT_CHECKSUM

; -----------------------------------------------------------------------------
; GDT — inline, guaranteed location, loaded before anything else
; -----------------------------------------------------------------------------
section .data
align 8

gdt:
.null:  dq 0x0000000000000000

.code:                          ; Selector 0x08 — kernel code, ring 0
    dw 0xFFFF                   ; Limit low
    dw 0x0000                   ; Base  low
    db 0x00                     ; Base  mid
    db 10011010b                ; Access: present|ring0|code|exec|readable
    db 11001111b                ; Flags:  4KB gran|32-bit + limit high 0xF
    db 0x00                     ; Base  high

.data_seg:                      ; Selector 0x10 — kernel data, ring 0
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10010010b                ; Access: present|ring0|data|writable
    db 11001111b
    db 0x00

.end:

gdt_descriptor:
    dw gdt.end - gdt - 1        ; Limit
    dd gdt                      ; Base

CODE_SEG equ 0x08
DATA_SEG equ 0x10

; -----------------------------------------------------------------------------
; BSS: 16KB kernel stack
; -----------------------------------------------------------------------------
section .bss
align 16

stack_bottom:
    resb 16384
stack_top:

; -----------------------------------------------------------------------------
; Entry point
; -----------------------------------------------------------------------------
section .text
global _start
extern kernelMain

_start:
    cli

    ; Save multiboot registers IMMEDIATELY before we touch anything
    ; eax = multiboot magic (0x2BADB002)
    ; ebx = multiboot info pointer
    mov edi, eax                ; save magic  in edi (caller-saved, safe)
    mov esi, ebx                ; save info   in esi (caller-saved, safe)

    ; Load our GDT
    lgdt [gdt_descriptor]

    ; Reload data segments
    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; Far jump to flush CS pipeline — does NOT touch edi/esi
    jmp CODE_SEG:.reload_cs
.reload_cs:

    ; Set up stack AFTER segment reload
    mov esp, stack_top

    ; Push args for kernelMain(mb_magic: u32, mb_info: u32)
    ; C calling convention: last pushed = first arg (leftmost)
    ; So: push mb_info first, then mb_magic on top
    push esi                    ; arg2: mb_info  (ebx)
    push edi                    ; arg1: mb_magic (eax) ← sits at [esp], first param

    call kernelMain

.hang:
    cli
    hlt
    jmp .hang
