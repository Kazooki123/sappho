pub fn inb(port: u16) u8 {
    var value: u8 = 0;
    
    asm volatile (
        \\inb %[port], %[value]
        : [value] "={al}" (value)
        : [port] "{dx}" (port)
    );
    
    return value;
}

pub fn outb(port: u16, value: u8) void {
    asm volatile (
        \\outb %[value]. %[port]
        :
        : [value] "{al}" (value),
          [port] "{dx}" (port)
    );
}
