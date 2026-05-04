export fn memmove(dest: [*]u8, src: [*]const u8, n: u64) callconv(.C) [*]u8 {
    if (@intFromPtr(dest) < @intFromPtr(src)) {
        @import("std").mem.copyForwards(u8, dest[0..n], src[0..n]);
    } else {
        @import("std").mem.copyBackwards(u8, dest[0..n], src[0..n]);
    }
    return dest;
}
