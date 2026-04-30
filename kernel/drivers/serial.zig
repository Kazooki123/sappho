// =============================================================================
// kernel/drivers/serial.zig — COM1 serial debug output (QEMU -serial stdio)
// =============================================================================
// Use `zig build debug` to see this output in your terminal.
// Serial survives triple faults — use this when VGA goes DARK.
// =============================================================================

const io = @import("io.zig");

const COM1 = 0x3F8;

pub fn init() void {
    io.outb(COM1 + 1, 0x00); // Disable interrupts
    io.outb(COM1 + 3, 0x80); // Enable DLAB (baud rate divisor mode)
    io.outb(COM1 + 0, 0x03); // Baud divisor low  = 3 → 38400 baud
    io.outb(COM1 + 1, 0x00); // Baud divisor high = 0
    io.outb(COM1 + 3, 0x03); // 8 bits, no parity, one stop bit
    io.outb(COM1 + 2, 0xC7); // Enable FIFO, clear, 14-byte threshold
    io.outb(COM1 + 4, 0x0B); // IRQs enabled, RTS/DSR set
}

fn putChar(c: u8) void {
    // Wait until transmit buffer is empty (bit 5 of Line Status Register)
    while ((io.inb(COM1 + 5) & 0x20) == 0) {}
    io.outb(COM1, c);
}

pub fn print(str: []const u8) void {
    for (str) |c| {
        if (c == '\n') putChar('\r');
        putChar(c);
    }
}

pub fn println(str: []const u8) void {
    print(str);
    putChar('\r');
    putChar('\n');
}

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
    while (j > 0) { j -= 1; putChar(buf[j]); }
}
