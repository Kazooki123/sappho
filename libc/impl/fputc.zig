const FILE = u64;

export fn fputc(c: c_char, file: *FILE) callconv(.C) c_int {
    return putc(c, file);
}

extern fn putc(c: c_char, file: *FILE) callconv(.C) c_int;
