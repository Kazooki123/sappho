// =============================================================================
// kernel/core/prints.zig — VGA text mode output (80x25, i386)
// =============================================================================

const screen = @import("../drivers/screen.zig");

pub const setColor = screen.setColor;
pub const clear     = screen.clear;
pub const putChar   = screen.putChar;
pub const print     = screen.print;
pub const println   = screen.println;
pub const printHex  = screen.printHex;
pub const printDec  = screen.printDec;
pub const printk    = screen.printk;
pub const getRow    = screen.getRow;
pub const getCol    = screen.getCol;
