export fn memcpy(dest: [*]u8, src: [*]const u8, n: u64) callconv(.C) [*]u8 {
    @memcpy(dest[0..n], src[0..n]);
    return dest;
}
