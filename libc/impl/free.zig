export fn free(ptr: ?[*]u8) callconv(.c) void {
    if (ptr) |p| {
        __free(@ptrCast(p));
        return;
    }
    __free(null);
}

extern fn __free(ptr: ?*anyopaque) callconv(.c) void;
