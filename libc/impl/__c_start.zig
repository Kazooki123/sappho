export fn __c_start() callconv(.c) noreturn {
    var execname: []const u8 = "";
    {
        var out: extern struct {
            status: u8,
            ptr: [*]const u8,
            len: u64,
        } = undefined;
        // GetExecName
        __syscall(40, 0, @intFromPtr(&out));
        if (out.status == 2) _exit64(1);
        if (out.status == 0) execname = out.ptr[0..out.len];
    }
    var argslen: u64 = undefined;
    // GetArgsLen
    __syscall(41, 0, @intFromPtr(&argslen));
    const argv: [*][*:0]const u8 = @alignCast(@ptrCast(__alloc((argslen + 1) * @sizeOf([*:0]const u8)) orelse _exit64(1)));
    {
        const execnameZ = __alloc(execname.len + 1) orelse _exit64(1);
        @memcpy(execnameZ[0..execname.len], execname);
        execnameZ[execname.len] = 0;
        argv[0] = @ptrCast(execnameZ);
    }
    var i: u64 = 0;
    while (i <= argslen) : (i += 1) {
        var out: extern struct {
            status: u8,
            ptr: [*]const u8,
            len: u64,
        } = undefined;
        // GetArg
        __syscall(42, i, @intFromPtr(&out));
        if (out.status == 2) _exit64(1);
        if (out.status == 0) {
            const argZ = __alloc(out.len + 1) orelse _exit64(1);
            @memcpy(argZ[0..out.len], out.ptr);
            argZ[out.len] = 0;
            argv[i + 1] = @ptrCast(argZ);
        }
    }
    const Env = extern struct {
        name: [*]const u8,
        name_len: u64,
        value: [*]const u8,
        value_len: u64,
    };
    var envs: extern struct {
        envs: [*]const Env,
        len: u64,
    } = undefined;
    // ListEnvs
    __syscall(181, 0, @intFromPtr(&envs));
    const envp: [*:null]?[*:0]const u8 = @alignCast(@ptrCast(__alloc((envs.len + 1) * @sizeOf(?[*:0]const u8)) orelse _exit64(1)));
    i = 0;
    while (i < envs.len) : (i += 1) {
        const env = envs.envs[i];
        const envZ = __alloc(env.name_len + env.value_len + 2) orelse _exit64(1);
        @memcpy(envZ[0..env.name_len], env.name);
        envZ[env.name_len] = '=';
        @memcpy(envZ[env.name_len + 1 .. env.name_len + 1 + env.value_len], env.value);
        envZ[env.name_len + 1 + env.value_len] = 0;
        envp[i] = @ptrCast(envZ);
    }
    envp[envs.len] = null;
    const argc: i64 = @bitCast(argslen + 1);
    const ret = main(@truncate(argc), argv, envp);
    exit(ret);
}

extern fn main(
    argc: c_int,
    argv: [*]const [*:0]const u8,
    envp: [*:null]const ?[*:0]const u8,
) callconv(.c) c_int;

extern fn __syscall(opcode: u64, in: u64, out: u64) callconv(.c) void;
extern fn _exit64(status: u64) callconv(.c) noreturn;
extern fn __alloc(size: u64) callconv(.c) ?[*]u8;
extern fn exit(status: c_int) callconv(.c) noreturn;
