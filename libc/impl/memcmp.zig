export fn memcmp(a: [*]const u8, b: [*]const u8, n: u64) callconv(.C) c_int {
    switch (@import("std").mem.order(u8, a[0..n], b[0..n])) {
        .eq => return 0,
        .lt => return -1,
        .gt => return 1,
    }
}
