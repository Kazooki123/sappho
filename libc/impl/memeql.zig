export fn memeql(a: [*]const u8, b: [*]const u8, n: u64) callconv(.C) c_int {
    return if (@import("std").mem.eql(u8, a[0..n], b[0..n])) 1 else 0;
}
