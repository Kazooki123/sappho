export fn memchr(s: [*]const u8, c: c_int, n: u64) callconv(.C) ?[*]const u8 {
    const c_byte: u8 = blk: {
        const c2: i8 = @truncate(c);
        break :blk @bitCast(c2);
    };
    for (0..n) |i| {
        if (s[i] == c_byte) {
            const s_u64: u64 = @intFromPtr(s);
            const s2: [*]const u8 = @ptrFromInt(s_u64 + i);
            return s2;
        }
    }
    return null;
}
