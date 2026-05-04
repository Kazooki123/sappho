// =============================================================================
// kernel/arch/arm/main.zig — ARM32 kernel entry point
// =============================================================================
// On ARM we have no VGA, no PIC, no ATA ports.
// Output goes to PL011 UART → QEMU stdio (-serial mon:stdio)
//
// Shared with i386:
//   memory.zig, user.zig, shell (future), fs/ (future)
//
// ARM-specific:
//   uart.zig    (replaces vga/screen/prints)
//   boot.s      (replaces boot.asm)
// =============================================================================

const uart   = @import("uart.zig");
const memory = @import("../../mem/memory.zig");
const arch   = @import("../../arch/detect.zig");

// Zig panic handler — goes to UART on ARM
pub fn panic(msg: []const u8, _: ?*@import("std").builtin.StackTrace, _: ?usize) noreturn {
    uart.println("!!! KERNEL PANIC !!!");
    uart.println(msg);
    while (true) {
        asm volatile ("wfi");
    }
}


export fn kernelMain(r0: u32, machine_id: u32, dtb_ptr: u32) callconv(.C) noreturn {
    _ = r0;

    uart.init();

    uart.println("========================================");
    uart.println("  Sappho OS -- ARM32 boot");
    uart.println("========================================");

    uart.print("  Arch       : "); uart.println(arch.name);
    uart.print("  Machine ID : "); uart.printHex(machine_id); uart.println("");
    uart.print("  DTB ptr    : "); uart.printHex(dtb_ptr);    uart.println("");

    uart.print("  [*] Initialising memory... ");
    memory.init();
    uart.println("OK");

    uart.println("");
    uart.println("ARM32 boot successful!");
    uart.println("Shell coming soon (needs virtio keyboard driver).");
    uart.println("Type anything and press Enter:");

    while (true) {
        // Poll UART receive (FR bit 4 = RXFE = receive FIFO empty)
        const FR_RXFE: u32 = 1 << 4;
        const fr_reg: *volatile u32 = @ptrFromInt(0x09000018);
        const dr_reg: *volatile u32 = @ptrFromInt(0x09000000);

        if ((fr_reg.* & FR_RXFE) == 0) {
            const c: u8 = @truncate(dr_reg.*);
            // Echo back
            uart.print(&[_]u8{c});
            if (c == '\r') uart.println("");
        }

        asm volatile ("wfi");
    }
}
