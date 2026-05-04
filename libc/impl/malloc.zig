export fn malloc(size: u64) callconv(.c) ?[*]u8 {
    return __alloc(size);
}

extern fn __alloc(size: u64) callconv(.c) ?[*]u8;
