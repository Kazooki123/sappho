export fn __alloc(size: u64) callconv(.c) ?[*]u8 {
    var out: extern struct {
        ptr: *anyopaque,
        success: u8,
    } = undefined;
    // Alloc
    __syscall(34, size + @sizeOf(u64), @intFromPtr(&out));
    if (out.success == 1) {
        const size_ptr: *u64 = @alignCast(@ptrCast(out.ptr));
        size_ptr.* = size;
        const ptr: u64 = @intFromPtr(out.ptr);
        return @ptrFromInt(ptr + @sizeOf(u64));
    }
    return null;
}

extern fn __syscall(opcode: u64, in: u64, out: u64) callconv(.c) void;
