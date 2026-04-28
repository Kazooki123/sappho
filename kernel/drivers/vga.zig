// Handles Video Graphics Array
// 80x25 of VGA (might expand later)
// https://en.wikipedia.org/wiki/Video_Graphics_Array

const VGA_WIDTH = 80;
const VGA_HEIGHT = 25;
const VGA_MEM = @as([*]volatile u16, @ptrFromInt(0xB8000));

var cursor_row: usize = 0;
var cursor_col: usize = 0;
const color: u8 = 0x0F;

fn makeVgaEntry(char: u8, color_code: u8) u16 {
    return (@as(u16, color_code) << 8) | char;
}

pub fn clearScreen() void {
    for (0..VGA_WIDTH * VGA_HEIGHT) |i| {
        VGA_MEM[i] = makeVgaEntry(' ', color);
    }
    
    cursor_row = 0;
    cursor_col = 0;
}

pub fn putChar(char: u8) void {
    if (char == '\n') {
        cursor_row += 1;
        cursor_col = 0;
        return;
    }
    
    const idx = cursor_row * VGA_WIDTH + cursor_col;
    VGA_MEM[idx] = makeVgaEntry(char, color);
    
    cursor_col += 1;
    
    if (cursor_col >= VGA_WIDTH) {
        cursor_col = 0;
        cursor_row += 1;
    }
    
    if (cursor_row >= VGA_HEIGHT) {
        cursor_row = 0;
    }
}
