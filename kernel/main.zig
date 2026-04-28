const vga = @import("drivers/vga.zig");
const printer = @import("core/prints.zig");
const memory = @import("core/memory.zig");
const panic_handler = @import("core/panic.zig");
const keyboard = @import("drivers/keyboards.zig");
const interrupts = @import("core/interrupts.zig");

export fn kmain() callconv(.C) void {
    vga.clearScreen();
    
    printer.print("= Welcome to the Sappho Kernel!! =\n");
    printer.print("Sys booted successfully..\n");
    
    memory.init();
    keyboard.init();
    interrupts.init();
    
    // const tests = memory.alloc(64);
    
    // if (tests) |_| {
    //     printer.print("Allocated memory successfully!!\n");
    // } else {
    //     printer.print("Allocation failed! yo memory ASS\n");
    // }
    
    while (true) {}
    
    // panic_handler.panic("Test: Panic Successful.");
}
