export fn realloc(ptr: ?[*]u8, size: u64) callconv(.c) ?[*]u8 {
    if (size == 0) {
        __free(ptr);
        return null;
    }
    if (ptr) |p| {
        const new_ptr = __alloc(size);
        if (new_ptr) |np| {
            const size_old = __alloc_size(p);
            const cp_size = @min(size_old, size);
            @memcpy(np[0..cp_size], p[0..cp_size]);
            __free(p);
            return new_ptr;
        }
        return null;
    }
    return __alloc(size);
}

extern fn __alloc(size: u64) callconv(.c) ?[*]u8;
extern fn __free(ptr: ?*anyopaque) callconv(.c) void;
extern fn __alloc_size(ptr: ?*anyopaque) callconv(.c) u64;
