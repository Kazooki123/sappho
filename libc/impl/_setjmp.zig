const jmp_buf = [8]u8;

export fn _setjmp(env: *jmp_buf) callconv(.C) i32 {
    return asm volatile (
        \\ # Salva registradores preservados (callee-saved)
        \\ movq %%rbx, 0(%[buf])
        \\ movq %%rbp, 8(%[buf])
        \\ movq %%r12, 16(%[buf])
        \\ movq %%r13, 24(%[buf])
        \\ movq %%r14, 32(%[buf])
        \\ movq %%r15, 40(%[buf])
        \\
        \\ # Salva o Stack Pointer (RSP) original (antes da chamada)
        \\ leaq 8(%%rsp), %%rdx
        \\ movq %%rdx, 48(%[buf])
        \\
        \\ # Salva o Return Address (RIP) que está no topo da pilha
        \\ movq (%%rsp), %%rdx
        \\ movq %%rdx, 56(%[buf])
        \\
        \\ # Retorna 0
        \\ xorl %%eax, %%eax
        : [ret] "={eax}" (-> i32),
        : [buf] "r" (env),
        : "rdx", "memory"
    );
}
