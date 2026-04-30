// =============================================================================
// kernel/core/panic.zig — Kernel panic screen with register dump (i386)
// =============================================================================

const prints = @import("prints.zig");
const serial   = @import("../drivers/serial.zig");
const Registers = @import("interrupts.zig").Registers;

// =============================================================================
// The panic screen
//
// Layout on a 80x25 VGA terminal:
//
//  ┌──────────────────────────────────────────────────────────────────────────┐
//  │                       *** KERNEL PANIC ***                               │
//  │  Exception: General Protection Fault                                     │
//  │  Error Code: 0x00000000                                                  │
//  │                                                                          │
//  │  Registers:                                                              │
//  │  EAX=00000000  EBX=00000000  ECX=00000000  EDX=00000000                  │
//  │  ESI=00000000  EDI=00000000  EBP=00000000  ESP=00000000                  │
//  │  EIP=00000000  CS =00000008  EFLAGS=00000000                             │
//  │  DS =00000010                                                            │
//  │                                                                          │
//  │  The system has halted. You can reboot now.                              │
//  └──────────────────────────────────────────────────────────────────────────┘
// 
// =============================================================================

fn panicHeader() void {
    prints.setColor(.white, .red);
    prints.clear();

    // Top border
    prints.println("================================================================================");
    prints.println("                          *** KERNEL PANIC ***                                  ");
    prints.println("================================================================================");
    prints.print("\n");
}

fn printReg(name: []const u8, value: u32) void {
    prints.print("  ");
    prints.print(name);
    prints.print("=");
    prints.printHex(value);
    prints.print("  ");
}

pub fn kernelPanic(reason: []const u8, regs: *const Registers) noreturn {
    asm volatile ("cli");

    // Serial first — visible even on triple fault
    serial.println("!!! KERNEL PANIC !!!");
    serial.print("Exception: ");
    serial.println(reason);
    serial.print("EIP: "); serial.printHex(regs.eip); serial.println("");
    serial.print("INT: "); serial.printDec(regs.int_no); serial.println("");
    serial.print("ERR: "); serial.printHex(regs.err_code); serial.println("");

    panicHeader();

    prints.print("  Exception : ");
    prints.println(reason);

    prints.print("  Error Code: ");
    prints.printHex(regs.err_code);
    prints.print("\n\n");

    prints.println("  Registers:");
    printReg("EAX", regs.eax); printReg("EBX", regs.ebx);
    printReg("ECX", regs.ecx); printReg("EDX", regs.edx);
    prints.print("\n");
    printReg("ESI", regs.esi); printReg("EDI", regs.edi);
    printReg("EBP", regs.ebp); printReg("ESP", regs.esp);
    prints.print("\n");
    printReg("EIP", regs.eip); printReg("CS ", regs.cs);
    printReg("EFL", regs.eflags);
    prints.print("\n");
    printReg("DS ", regs.ds);
    prints.print("\n\n");

    prints.println("  The system has halted. Please reboot.");
    prints.println("================================================================================");

    // Halt forever
    while (true) {
        asm volatile ("hlt");
    }
}

// =============================================================================
// Zig's panic hook — catches @panic() calls from anywhere in the kernel
// =============================================================================
pub fn zigPanic(msg: []const u8, _: ?*@import("std").builtin.StackTrace, _: ?usize) noreturn {
    asm volatile ("cli");

    serial.println("!!! ZIG PANIC !!!");
    serial.print("Reason: ");
    serial.println(msg);

    prints.setColour(.white, .red);
    prints.clear();
    prints.println("================================================================================");
    prints.println("                          *** KERNEL PANIC ***                                  ");
    prints.println("================================================================================");
    prints.print("\n  Reason: ");
    prints.println(msg);
    prints.print("\n");
    prints.println("  The system has halted. Please reboot.");
    prints.println("================================================================================");

    while (true) {
        asm volatile ("hlt");
    }
}
