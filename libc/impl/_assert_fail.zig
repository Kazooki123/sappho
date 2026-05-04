export fn _assert_fail() callconv(.c) noreturn {
    _exit64(1);
}

extern fn _exit64(exit_code: u64) callconv(.c) noreturn;
