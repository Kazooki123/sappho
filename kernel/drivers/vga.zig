// =============================================================================
// kernel/drivers/vga.zig — Raw VGA hardware layer (text mode, 80x25)
// =============================================================================
// This file owns the hardware details: port addresses, color encoding,
// and cursor control via the VGA CRT controller registers.
// screen.zig sits on top of this and handles all the logic.
// https://en.wikipedia.org/wiki/Video_Graphics_Array
// =============================================================================

const io = @import("io.zig");

// VGA CRT controller ports
const VGA_CTRL_REG  = 0x3D4;  // Index register (select which CRT register)
const VGA_DATA_REG  = 0x3D5;  // Data register  (read/write selected register)

// CRT register indices we care about
const VGA_CURSOR_HIGH = 0x0E;  // High byte of cursor position
const VGA_CURSOR_LOW  = 0x0F;  // Low byte  of cursor position
const VGA_CURSOR_START = 0x0A; // Cursor start scanline (bit 5 = disable)
const VGA_CURSOR_END   = 0x0B; // Cursor end scanline

pub const WIDTH  : usize = 80;
pub const HEIGHT : usize = 25;
pub const BUFFER : [*]volatile u16 = @ptrFromInt(0xB8000);

// Colors
pub const Color = enum(u4) {
    black        = 0,
    blue         = 1,
    green        = 2,
    cyan         = 3,
    red          = 4,
    magenta      = 5,
    brown        = 6,
    light_grey   = 7,
    dark_grey    = 8,
    light_blue   = 9,
    light_green  = 10,
    light_cyan   = 11,
    light_red    = 12,
    light_mag    = 13,
    yellow       = 14,
    white        = 15,
};

/// Pack a foreground + background color into a single attribute byte
pub inline fn makeAttr(fg: Color, bg: Color) u8 {
    return (@as(u8, @intFromEnum(bg)) << 4) | @as(u8, @intFromEnum(fg));
}

/// Pack a character + attribute into a VGA cell word
pub inline fn makeCell(char: u8, attr: u8) u16 {
    return (@as(u16, attr) << 8) | @as(u16, char);
}

// Hardware cursor
/// Move the blinking hardware cursor to (row, col)
pub fn moveCursor(row: usize, col: usize) void {
    const pos: u16 = @intCast(row * WIDTH + col);
    io.outb(VGA_CTRL_REG, VGA_CURSOR_HIGH);
    io.outb(VGA_DATA_REG, @intCast((pos >> 8) & 0xFF));
    io.outb(VGA_CTRL_REG, VGA_CURSOR_LOW);
    io.outb(VGA_DATA_REG, @intCast(pos & 0xFF));
}

/// Enable the hardware cursor with a given scanline range (e.g. 14–15 = underline)
pub fn enableCursor(start_line: u8, end_line: u8) void {
    io.outb(VGA_CTRL_REG, VGA_CURSOR_START);
    io.outb(VGA_DATA_REG, (io.inb(VGA_DATA_REG) & 0xC0) | start_line);
    io.outb(VGA_CTRL_REG, VGA_CURSOR_END);
    io.outb(VGA_DATA_REG, (io.inb(VGA_DATA_REG) & 0xE0) | end_line);
}

/// Hide the hardware cursor (set bit 5 of cursor start register)
pub fn disableCursor() void {
    io.outb(VGA_CTRL_REG, VGA_CURSOR_START);
    io.outb(VGA_DATA_REG, 0x20);
}
