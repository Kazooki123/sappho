const vga = @import("../drivers/vga.zig");

pub fn print(text: []const u8) void {
    for (text) |char| {
        vga.putChar(char);
    }
}
