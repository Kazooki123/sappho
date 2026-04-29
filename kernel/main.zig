// =============================================================================
// kernel/main.zig — Kernel entry point
// Booted by GRUB via multiboot (boot/multiboot.asm → calls kernelMain)
// =============================================================================

const prints     = @import("core/prints.zig");
const interrupts = @import("core/interrupts.zig");
const panic      = @import("core/panic.zig");
const keyboard   = @import("drivers/keyboards.zig");
const memory     = @import("mem/memory.zig");
const shell      = @import("shell/shell.zig");


// Hook Zig's @panic into the kernel panic screen
pub const panic_fn = panic.zigPanic;

const MULTIBOOT_MAGIC: u32 = 0x2BADB002;

export fn kernelMain(mb_magic: u32, mb_info: u32) callconv(.c) noreturn {
    prints.setColor(.light_grey, .black);
    prints.clear();

    // Verify we were actually booted by a multiboot-compliant loader
    if (mb_magic != MULTIBOOT_MAGIC) {
        prints.println("FATAL: Not booted by a multiboot loader!");
        while (true) asm volatile ("hlt");
    }

    prints.println("Sappho OS — booting...");
    prints.print("  Multiboot info at: ");
    prints.printHex(mb_info);
    prints.print("\n");

    // --- IDT + PIC ---
    prints.print("  [*] Installing IDT and remapping PIC... ");
    interrupts.install();
    prints.println("OK");

    // --- Keyboard ---
    prints.print("  [*] Installing keyboard driver...       ");
    keyboard.install();
    prints.println("OK");

    // --- Memory ---
    prints.print("  [*] Initializing memory allocator...   ");
    memory.init();
    prints.println("OK");

    // --- Ready ---
    prints.println("");
    prints.setColor(.light_green, .black);
    prints.println("System ready. Type 'help' for commands.");
    prints.setColor(.light_grey, .black);
    prints.println("================================================================================");

    // --- Shell ---
    shell.run();
}
