// =============================================================================
// kernel/arch/arm/uart.zig — PL011 UART Driver
// =============================================================================
// On ARM (QEMU virt machine), there is no VGA at 0xB8000.
// The primary output device is the PL011 UART at 0x09000000.
// This is ARM's equivalent of the x86 serial port — simple, reliable,
// and QEMU pipes it to stdio with: -serial mon:stdio
//
// PL011 registers (base 0x09000000):
//   +0x00  UARTDR    — data register (read: receive, write: transmit)
//   +0x18  UARTFR    — flag register (bit 5: TXFF = transmit buffer full)
//   +0x24  UARTIBRD  — integer baud rate divisor
//   +0x28  UARTFBRD  — fractional baud rate divisor
//   +0x2C  UARTLCR_H — line control (data bits, parity, stop bits)
//   +0x30  UARTCR    — control register (enable TX/RX)
// =============================================================================

const BASE: usize = 0x09000000;

// Register offsets
const DR    : usize = 0x00;  // Data register
const FR    : usize = 0x18;  // Flag register
const IBRD  : usize = 0x24;  // Integer baud rate
const FBRD  : usize = 0x28;  // Fractional baud rate
const LCR_H : usize = 0x2C;  // Line control
const CR    : usize = 0x30;  // Control

// Flag register bits
const FR_TXFF: u32 = 1 << 5; // Transmit FIFO full

fn reg(offset: usize) *volatile u32 {
    return @ptrFromInt(BASE + offset);
}

// =============================================================================
// init — configure 115200 8N1
// Clock assumed: 24MHz (QEMU virt default for PL011)
// Baud = 115200 → divisor = 24000000 / (16 * 115200) = 13.02
// IBRD = 13, FBRD = round(0.02 * 64) = 1
// =============================================================================
pub fn init() void {
    reg(CR).* = 0;

    reg(IBRD).* = 13;
    reg(FBRD).* = 1;

    // 8 bits, no parity, 1 stop bit, FIFO enable
    reg(LCR_H).* = (0b11 << 5) | (1 << 4);

    reg(CR).* = (1 << 0) | (1 << 8) | (1 << 9);
}

// ======
// Output
// ======
fn putChar(c: u8) void {
    while ((reg(FR).* & FR_TXFF) != 0) {}  // spin while TX buffer full
    reg(DR).* = c;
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

pub fn printHex(val: u32) void {
    const digits = "0123456789ABCDEF";
    print("0x");
    var i: u6 = 32;
    while (i > 0) {
        i -= 4;
        const shift: u5 = @intCast(i);
        putChar(digits[@intCast((val >> shift) & 0xF)]);
    }
}

pub fn printDec(val: u32) void {
    if (val == 0) { putChar('0'); return; }
    var buf: [10]u8 = undefined;
    var len: usize = 0;
    var v = val;
    while (v > 0) : (v /= 10) {
        buf[len] = @as(u8, @intCast(v % 10)) + '0';
        len += 1;
    }
    var j = len;
    while (j > 0) { j -= 1; putChar(buf[j]); }
}
