global isr_default

section .text

isr_default:
    cli
    
.hang:
    hlt
    jmp .hang
