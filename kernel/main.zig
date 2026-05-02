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
const dbg        = @import("core/debug.zig");
const user       = @import("user.zig");
const ata        = @import("drivers/ata.zig");
const vfs        = @import("fs/vfs.zig");
const fat12      = @import("fs/fat12.zig");

pub const panic_fn = panic.zigPanic;

const MULTIBOOT_MAGIC: u32 = 0x2BADB002;

export fn kernelMain(mb_magic: u32, mb_info: u32) callconv(.c) noreturn {
    dbg.checkpoint(0x01);   // "CP:01" — we entered kernelMain

    prints.setColor(.light_grey, .black);
    prints.clear();
    dbg.checkpoint(0x02);   // "CP:02" — VGA clear OK

    // Show what we actually received before checking
    dbg.hexAt(1, 0, mb_magic);   // row 1: actual magic received
    dbg.hexAt(2, 0, mb_info);    // row 2: info ptr received

    if (mb_magic != MULTIBOOT_MAGIC) {
        prints.println("FATAL: Not booted by a multiboot loader!");
        prints.print("Got magic: ");
        prints.printHex(mb_magic);
        prints.print("  Expected: ");
        prints.printHex(MULTIBOOT_MAGIC);
        prints.print("");
        while (true) asm volatile ("hlt");
        panic_fn();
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

    prints.print("  [*] Initializing memory allocator...    ");
    memory.init();
    prints.println("OK");
    dbg.checkpoint(0x06);   // "CP:06" — memory OK
    
    prints.print("  [*] Detecting ATA Disk...               ");
    if (ata.detect()) {
        prints.println("OK");
        dbg.checkpoint(0x07);
        
        prints.print("  [*] Mounting FAT12 volume...        ");
        if (fat12.init()) {
            vfs.setMounted(true);
            prints.println("OK");
        } else {
            prints.setColor(.yellow, .black);
            prints.println("FAILED (No FAT12 Volume)");
            prints.setColor(.light_grey, .black);
        }
    } else {
        prints.setColor(.yellow, .black);
        prints.println("NOT FOUND (ls/cat unavailable)");
        prints.setColor(.light_grey, .black);
    }
    dbg.checkpoint(0x08);

    prints.print("  [*] Initializing user table...         ");
    user.init();
    prints.println("OK");
    dbg.checkpoint(0x09);
    
    prints.println("");
    prints.setColor(.light_green, .black);
    prints.println("Boot Complete.");
    prints.setColor(.light_grey, .black);
    prints.println("================================================================================");
    dbg.checkpoint(0x0A);   // "CP:07" — about to enter shell

    user.loginPrompt();
    shell.run();
}
