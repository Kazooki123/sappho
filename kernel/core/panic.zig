const printer = @import("prints.zig");

pub fn panic(message: []const u8) noreturn {
    printer.print("\nKERNEL PANIC:\n");
    printer.print(message);
    printer.print("\nSYS HALTED.\n");
    
    while (true) {}
}
