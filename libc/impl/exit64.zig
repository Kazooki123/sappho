export fn exit64(status: u64) callconv(.c) noreturn {
    __c_cleanup();
    _exit64(status);
}

extern fn _exit64(status: u64) callconv(.c) noreturn;
extern fn __c_cleanup() callconv(.c) void;
