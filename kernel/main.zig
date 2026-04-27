// Test to see if Zig can communicate with assembly after or before GRUB loads

export fn kmain() callconv(.C) void {
    const vga = @as([*]volatile u16, @ptrFromInt(0xB8000));
    const text = "Hello from the Sappho kernel";

    for (text, 0..) |char, i| {
        vga[i] = (@as(u16, 0x0F) << 8) | char;
    }

    while (true) {}
}
