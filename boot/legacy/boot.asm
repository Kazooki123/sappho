; Sappho Kernel Bootloader!
; NASM syntax
; 16-bit real modeee
; Not used it anymore, archived

[org 0x7c00]
[bits 16]


start:
        cli
        xor ax, ax
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 0x7C00
        sti

        mov si, message

print:
        lodsb
        cmp al, 0
        je halt

        mov ah, 0x0E
        int 0x10
        jmp print

halt:
        cli
        hlt

message db 'Hello from Sappho!!', 0

times 510-($-$$) db 0
 dw 0xAA55

