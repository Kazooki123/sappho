export fn mallocset(size: u64, c: c_int) callconv(.C) ?[*]u8 {
    const c_i8: i8 = @truncate(c);
    const c_u8: u8 = @bitCast(c_i8);
    const ptr = __alloc(size);
    if (ptr) |p| {
        @memset(p[0..size], c_u8);
    }
    return ptr;
}

extern fn __alloc(size: u64) callconv(.C) ?[*]u8;
