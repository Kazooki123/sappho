export fn __free(ptr: ?*anyopaque) callconv(.c) void {
    if (ptr) |p| {
        const in: extern struct {
            ptr: ?*anyopaque,
        } = .{ .ptr = @ptrFromInt(@as(u64, @intFromPtr(p)) - @sizeOf(u64)) };
        // Free
        __syscall(35, @intFromPtr(&in), 0);
    }
}

extern fn __syscall(opcode: u64, in: u64, out: u64) callconv(.c) void;
