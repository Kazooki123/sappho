export fn memset(dest: [*]u8, c: c_int, n: u64) callconv(.C) [*]u8 {
    const c_byte: u8 = blk: {
        const c2: i8 = @truncate(c);
        break :blk @bitCast(c2);
    };
    @memset(dest[0..n], c_byte);
    return dest;
}
