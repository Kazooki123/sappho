export fn __alloc_size(ptr: ?*anyopaque) callconv(.c) u64 {
    if (ptr) |p| {
        const p2: u64 = @intFromPtr(p);
        const size_ptr: *u64 = @ptrFromInt(p2 - @sizeOf(u64));
        return size_ptr.*;
    }
    return 0;
}
