// =============================================================================
// kernel/drivers/screen.zig — Terminal logic (scroll, print, color)
// =============================================================================
// screen.zig is the stateful terminal layer.
// vga.zig owns the hardware; screen.zig owns rows, columns, scrolling,
// and everything the rest of the kernel calls to put text on screen.
//
// prints.zig re-exports the public API of this file so the rest of the
// kernel keeps using prints.print() / prints.println() unchanged.
// =============================================================================

const vga = @import("vga.zig");

// Terminal state
var row:  usize = 0;
var col:  usize = 0;
var attr: u8    = vga.makeAttr(.light_grey, .black);

pub fn setColor(fg: vga.Color, bg: vga.Color) void {
    attr = vga.makeAttr(fg, bg);
}

pub fn getColor() u8 {
    return attr;
}

pub fn clear() void {
    const blank = vga.makeCell(' ', attr);
    for (0..vga.HEIGHT) |r| {
        for (0..vga.WIDTH) |c| {
            vga.BUFFER[r * vga.WIDTH + c] = blank;
        }
    }
    row = 0;
    col = 0;
    vga.enableCursor(14, 15);  // underline-style cursor
    vga.moveCursor(0, 0);
}

fn scroll() void {
    const blank = vga.makeCell(' ', attr);

    for (1..vga.HEIGHT) |r| {
        for (0..vga.WIDTH) |c| {
            vga.BUFFER[(r - 1) * vga.WIDTH + c] = vga.BUFFER[r * vga.WIDTH + c];
        }
    }
    for (0..vga.WIDTH) |c| {
        vga.BUFFER[(vga.HEIGHT - 1) * vga.WIDTH + c] = blank;
    }

    row = vga.HEIGHT - 1;
}

// Write a single character to the terminal
pub fn putChar(char: u8) void {
    switch (char) {
        '\n' => {
            col = 0;
            row += 1;
        },
        '\r' => {
            col = 0;
        },
        '\t' => {
            // Snap to next 8-column tab stop
            col = (col + 8) & ~@as(usize, 7);
        },
        0x08 => { // Backspace — erase previous cell
            if (col > 0) {
                col -= 1;
            } else if (row > 0) {
                row -= 1;
                col = vga.WIDTH - 1;
            }
            vga.BUFFER[row * vga.WIDTH + col] = vga.makeCell(' ', attr);
        },
        else => {
            vga.BUFFER[row * vga.WIDTH + col] = vga.makeCell(char, attr);
            col += 1;
        },
    }

    // Wrap columns
    if (col >= vga.WIDTH) {
        col = 0;
        row += 1;
    }

    // Scroll if we've gone past the last row
    if (row >= vga.HEIGHT) {
        scroll();
    }

    // Keep hardware cursor in sync
    vga.moveCursor(row, col);
}

pub fn print(str: []const u8) void {
    for (str) |c| putChar(c);
}

pub fn println(str: []const u8) void {
    print(str);
    putChar('\n');
}

// Formatted helpers — printHex, printDec, printk
// (Kept here so prints.zig can thin-wrap them)
pub fn printHex(value: u32) void {
    const digits = "0123456789ABCDEF";
    print("0x");
    var i: u6 = 32;
    while (i > 0) {
        i -= 4;
        const shift: u5 = @intCast(i);
        const nibble: usize = @intCast((value >> shift) & 0xF);
        putChar(digits[nibble]);
    }
}

pub fn printDec(value: u32) void {
    if (value == 0) { putChar('0'); return; }
    var buf: [10]u8 = undefined;
    var len: usize = 0;
    var v = value;
    while (v > 0) : (v /= 10) {
        buf[len] = @as(u8, @intCast(v % 10)) + '0';
        len += 1;
    }
    var j = len;
    while (j > 0) {
        j -= 1;
        putChar(buf[j]);
    }
}

/// Minimal printk — supports %s %d %x
pub fn printk(comptime fmt: []const u8, args: anytype) void {
    comptime var i = 0;
    comptime var arg_idx = 0;
    inline while (i < fmt.len) {
        if (fmt[i] == '%' and i + 1 < fmt.len) {
            switch (fmt[i + 1]) {
                's' => { print(args[arg_idx]);    arg_idx += 1; i += 2; },
                'd' => { printDec(args[arg_idx]); arg_idx += 1; i += 2; },
                'x' => { printHex(args[arg_idx]); arg_idx += 1; i += 2; },
                else => { putChar(fmt[i]); i += 1; },
            }
        } else {
            putChar(fmt[i]);
            i += 1;
        }
    }
}

// =============================================================================
// Cursor position query (useful for shell prompt placement)
// =============================================================================
pub fn getRow() usize { return row; }
pub fn getCol() usize { return col; }
