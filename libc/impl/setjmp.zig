const jmp_buf = [8]u8;

export fn setjmp(env: *jmp_buf) callconv(.C) i32 {
    return _setjmp(env);
}

extern fn _setjmp(env: *jmp_buf) callconv(.C) i32;
