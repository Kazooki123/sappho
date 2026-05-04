const FILE = u64;

export fn fputs(s: [*]const u8, file: *FILE) callconv(.C) c_int {
    const in: extern struct {
        fd: u64,
        buf: [*]const u8,
        buflen: u64,
    } = .{
        .fd = file.*,
        .buf = s,
        .buflen = strlen(s),
    };
    var out: extern struct {
        status: u8,
        vfserror: u8,
        len: u64,
    } = undefined;
    __syscall(49, @intFromPtr(&in), @intFromPtr(&out));
    return if (out.status == 0) 0 else -1;
}

extern fn __syscall(opcode: u64, in: u64, out: u64) void;
extern fn strlen(s: [*]const u8) u64;
