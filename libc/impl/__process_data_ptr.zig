const process_data = @import("struct.process_data.zig").process_data;

export fn __process_data_ptr() callconv(.c) *process_data {
    return &priv_proc_data;
}

var priv_proc_data: process_data = undefined;
