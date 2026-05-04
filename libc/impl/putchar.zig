export fn putchar(c: c_char) callconv(.C) c_int {
    __print(@ptrCast(&c), 1);
    return 0;
}

extern fn __print(buf: [*]const u8, len: u64) void;
