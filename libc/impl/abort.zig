export fn abort() callconv(.c) noreturn {
    exit64(1);
}

extern fn exit64(exit_code: u64) callconv(.c) noreturn;
