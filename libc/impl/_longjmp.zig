const jmp_buf = [8]u8;

export fn _longjmp(env: *jmp_buf, val: i32) callconv(.C) noreturn {
    asm volatile (
        \\ # Restaura registradores
        \\ movq 0(%[buf]), %%rbx
        \\ movq 8(%[buf]), %%rbp
        \\ movq 16(%[buf]), %%r12
        \\ movq 24(%[buf]), %%r13
        \\ movq 32(%[buf]), %%r14
        \\ movq 40(%[buf]), %%r15
        \\
        \\ # Restaura o Stack Pointer
        \\ movq 48(%[buf]), %%rsp
        \\
        \\ # Prepara o valor de retorno (se val for 0, usa 1)
        \\ movl %[val], %%eax
        \\ testl %%eax, %%eax
        \\ jnz 1f
        \\ incl %%eax
        \\ 1:
        \\
        \\ # Pula para o RIP salvo
        \\ jmp *56(%[buf])
        :
        : [buf] "r" (env),
          [val] "r" (val),
        : "memory"
    );
    unreachable;
}
