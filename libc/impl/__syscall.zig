export fn __syscall(opcode: u64, in: u64, out: u64) callconv(.c) void {
    asm volatile (
        \\ syscall
        :
        : [op] "{rdi}" (opcode),
          [in] "{rsi}" (in),
          [out] "{rdx}" (out),
        : "rcx", "r11", "memory"
    );
}
