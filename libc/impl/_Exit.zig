export fn _Exit(status: c_int) callconv(.c) noreturn {
    _exit64(@intCast(status));
}

extern fn _exit64(status: u64) callconv(.c) noreturn;
