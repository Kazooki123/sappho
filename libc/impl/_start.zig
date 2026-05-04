export fn _start() callconv(.Naked) noreturn {
    asm volatile (
        \\ call __c_start
        \\ 1: jmp 1b
    );
}

extern fn __c_start() callconv(.c) noreturn;
