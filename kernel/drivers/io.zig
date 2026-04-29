// =============================================================================
// kernel/drivers/io.zig — x86 port I/O (inb / outb / io_wait)
// =============================================================================

pub inline fn outb(port: u16, value: u8) void {
    asm volatile ("outb %[val], %[port]"
        :
        : [port] "N{dx}" (port),
          [val]  "{al}"  (value),
    );
}

pub inline fn inb(port: u16) u8 {
    return asm volatile ("inb %[port], %[ret]"
        : [ret] "={al}" (-> u8),
        : [port] "N{dx}" (port),
    );
}

pub inline fn outw(port: u16, value: u16) void {
    asm volatile ("outw %[val], %[port]"
        :
        : [port] "N{dx}" (port),
          [val]  "{ax}"  (value),
    );
}

pub inline fn inw(port: u16) u16 {
    return asm volatile ("inw %[port], %[ret]"
        : [ret] "={ax}" (-> u16),
        : [port] "N{dx}" (port),
    );
}

/// Small I/O delay — write to unused port 0x80 (POST code port)
/// Use after outb when hardware needs time to respond
pub inline fn ioWait() void {
    outb(0x80, 0);
}
