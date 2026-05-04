export fn stpcpy(dest: [*]u8, src: [*]const u8) callconv(.C) [*]u8 {
    var i: u64 = 0;
    while (src[i] != 0) : (i += 1) {
        dest[i] = src[i];
    }
    dest[i] = 0;
    const dest_u64: u64 = @intFromPtr(dest);
    return @ptrFromInt(dest_u64 + i);
}
