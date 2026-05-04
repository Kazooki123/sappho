export fn exit(status: c_int) callconv(.c) noreturn {
    exit64(@intCast(status));
}

extern fn exit64(status: u64) callconv(.c) noreturn;
