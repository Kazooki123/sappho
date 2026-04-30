// =============================================================================
// kernel/main.zig — Kernel entry point
// Booted by GRUB via multiboot (boot/multiboot.asm → calls kernelMain)
// =============================================================================

const prints     = @import("core/prints.zig");
const dbg        = @import("core/debug.zig");
const interrupts = @import("core/interrupts.zig");
const panic      = @import("core/panic.zig");
const keyboard   = @import("drivers/keyboards.zig");
const memory     = @import("mem/memory.zig");
const shell      = @import("shell/shell.zig");
// const serial     = @import("drivers/serial.zig");


// Hook Zig's @panic into the kernel panic screen
pub const panic_fn = panic.zigPanic;

const MULTIBOOT_MAGIC: u32 = 0x2BADB002;

export fn kernelMain(mb_magic: u32, mb_info: u32) callconv(.c) noreturn {
    dbg.checkpoint(0x01);   // "CP:01" — we entered kernelMain

    prints.setColor(.light_grey, .black);
    prints.clear();
    dbg.checkpoint(0x02);   // "CP:02" — VGA clear OK

    if (mb_magic != MULTIBOOT_MAGIC) {
        prints.println("FATAL: Not booted by a multiboot loader!");
        while (true) asm volatile ("hlt");
    }

    prints.println("Sappho OS - booting...");
    prints.print("  Multiboot info at: ");
    prints.printHex(mb_info);
    prints.print("\n");
    dbg.checkpoint(0x03);   // "CP:03" — prints working

    prints.print("  [*] Installing IDT and remapping PIC... ");
    interrupts.install();
    prints.println("OK");
    dbg.checkpoint(0x04);   // "CP:04" — IDT + PIC OK

    prints.print("  [*] Installing keyboard driver...       ");
    keyboard.install();
    prints.println("OK");
    dbg.checkpoint(0x05);   // "CP:05" — keyboard OK

    prints.print("  [*] Initialising memory allocator...   ");
    memory.init();
    prints.println("OK");
    dbg.checkpoint(0x06);   // "CP:06" — memory OK

    prints.println("");
    prints.setColor(.light_green, .black);
    prints.println("System ready. Type 'help' for commands.");
    prints.setColor(.light_grey, .black);
    prints.println("================================================================================");
    dbg.checkpoint(0x07);   // "CP:07" — about to enter shell

    shell.run();
}
