export fn puts(s: [*]const u8) callconv(.C) c_int {
    __print(s, strlen(s));
    __print("\n", 1);
    return 0;
}

extern fn strlen(s: [*]const u8) u64;
extern fn __print(s: [*]const u8, len: u64) void;
