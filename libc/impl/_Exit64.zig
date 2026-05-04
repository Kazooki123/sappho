export fn _Exit64(status: u64) callconv(.c) noreturn {
    _exit64(status);
}

extern fn _exit64(status: u64) callconv(.c) noreturn;
