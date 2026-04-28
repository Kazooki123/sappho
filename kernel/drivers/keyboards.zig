const io = @import("io.zig");
const printer = @import("../core/prints.zig");

pub fn init() void {
    printer.print("Keyboard driver initialized..\n");
}

pub fn readScancode() u8 {
    return io.inb(0x60);
}
