export fn __print(s: [*]const u8, len: u64) callconv(.C) void {
    {
        const in: u64 = 0xffffffffffffffff - 1;
        var out: u8 = undefined;
        // IsFdValid
        __syscall(117, @intFromPtr(&in), @intFromPtr(&out));
        if (out != 0) {
            const Input = extern struct {
                fd: u64,
                buf: [*]const u8,
                buflen: u64,
            };
            const Output = extern struct {
                status: u8,
                vfserror: u8,
                len: u64,
            };
            var written_len: u64 = 0;
            while (written_len < len) {
                const in2: Input = .{
                    .fd = in,
                    .buf = s,
                    .buflen = len,
                };
                var out2: Output = undefined;
                // VfsWrite
                __syscall(49, @intFromPtr(&in2), @intFromPtr(&out2));
                if (out2.status != 0) _exit64(1);
                written_len += out2.len;
            }
            return;
        }
    }
    {
        var out: u8 = undefined;
        // IsTextFramebufferEnabled
        __syscall(0, 0, @intFromPtr(&out));
        if (out == 0) _exit64(1);
    }
    const in: extern struct {
        buf: [*]const u8,
        len: u64,
    } = .{
        .buf = s,
        .len = len,
    };
    // TextFramebufferWrite
    __syscall(1, @intFromPtr(&in), 0);
}

extern fn __syscall(opcode: u64, in: u64, out: u64) callconv(.c) void;
extern fn _exit64(status: u64) callconv(.c) noreturn;
