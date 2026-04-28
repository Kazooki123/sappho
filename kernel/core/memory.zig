// Tests Memory

const printer = @import("prints.zig");

const heap_start: usize = 0x100000; // 1 Megabyte (MB)
var heap_current: usize = heap_start;

pub fn init() void {
    printer.print("Memory manager initialized...\n");
}

pub fn alloc(size: usize) ?usize {
    const addr = heap_current;
    heap_current += size;
    
    return addr;
}
