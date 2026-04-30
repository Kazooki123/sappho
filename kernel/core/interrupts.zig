// =============================================================================
// kernel/core/interrupts.zig — IDT, PIC remapping, interrupt dispatch (i386)
// =============================================================================

const prints = @import("prints.zig");
const dbg    = @import("debug.zig");
const panic  = @import("panic.zig");
const io     = @import("../drivers/io.zig");

// ===========================================================
// Register frame pushed by isr.asm stubs — must match exactly
// ===========================================================
pub const Registers = extern struct {
    // Pushed by stub (manual + pusha) — order matches stack layout exactly
    ds:         u32,  // pushed last before call, so sits at top
    edi:        u32,  // pusha pushes: edi, esi, ebp, esp, ebx, edx, ecx, eax
    esi:        u32,
    ebp:        u32,
    esp:        u32,
    ebx:        u32,
    edx:        u32,
    ecx:        u32,
    eax:        u32,
    // Pushed by stub macros
    int_no:     u32,
    err_code:    u32,
    // Pushed by CPU on ring-0 interrupt entry (no ss/useresp — same ring)
    eip:        u32,
    cs:         u32,
    eflags:     u32,
    // NOTE: ss and useresp are NOT pushed in ring-0 interrupts.
    // Adding them here would misalign the entire struct.
};

// ========================
// IDT entry and descriptor
// ========================
const IdtEntry = packed struct {
    offset_low:  u16,
    selector:    u16,
    zero:        u8,
    type_attr:   u8,
    offset_high: u16,
};

const IdtPtr = packed struct {
    limit: u16,
    base:  u32,
};

var idt:     [256]IdtEntry = undefined;
var idt_ptr: IdtPtr        = undefined;

// Imported from idt.asm
extern fn idt_flush(ptr: u32) void;

// Stub tables exported from isr.asm.
// Declared as single u32 — we take &isr_stub_table as the base address
// and index manually, avoiding Zig's array extern ambiguity.
extern var isr_stub_table: u32;
extern var irq_stub_table: u32;

fn isrStub(i: usize) u32 {
    const base: [*]u32 = @ptrCast(&isr_stub_table);
    return base[i];
}

fn irqStub(i: usize) u32 {
    const base: [*]u32 = @ptrCast(&irq_stub_table);
    return base[i];
}

fn setGate(n: u8, offset: u32, selector: u16, type_attr: u8) void {
    idt[n] = IdtEntry{
        .offset_low  = @truncate(offset & 0xFFFF),
        .selector    = selector,
        .zero        = 0,
        .type_attr   = type_attr,
        .offset_high = @truncate((offset >> 16) & 0xFFFF),
    };
}

// ==============================================
// PIC — remap IRQs away from CPU exception range
// ==============================================
// Master PIC: IRQ 0–7  → INT 0x20–0x27
// Slave  PIC: IRQ 8–15 → INT 0x28–0x2F

const PIC1_CMD  = 0x20;
const PIC1_DATA = 0x21;
const PIC2_CMD  = 0xA0;
const PIC2_DATA = 0xA1;
const PIC_EOI   = 0x20;  // End-of-interrupt command

const ICW1_INIT = 0x11;  // Init + expect ICW4
const ICW4_8086 = 0x01;  // 8086 mode

fn picRemap() void {
    // Start init sequence (ICW1)
    io.outb(PIC1_CMD,  ICW1_INIT);
    io.ioWait();
    io.outb(PIC2_CMD,  ICW1_INIT);
    io.ioWait();

    // ICW2: vector offsets
    io.outb(PIC1_DATA, 0x20);  // Master IRQ0-7  → INT 0x20-0x27
    io.ioWait();
    io.outb(PIC2_DATA, 0x28);  // Slave  IRQ8-15 → INT 0x28-0x2F
    io.ioWait();

    // ICW3: cascade wiring
    io.outb(PIC1_DATA, 0x04);  // Master: slave attached to IRQ2
    io.ioWait();
    io.outb(PIC2_DATA, 0x02);  // Slave: cascade identity = 2
    io.ioWait();

    // ICW4: 8086/88 mode
    io.outb(PIC1_DATA, ICW4_8086);
    io.ioWait();
    io.outb(PIC2_DATA, ICW4_8086);
    io.ioWait();

    // Set IRQ masks explicitly — do NOT restore BIOS masks (often 0xFF = all off)
    // Master: unmask IRQ0 (timer, bit0) and IRQ1 (keyboard, bit1) only
    // Slave:  mask everything for now (no slave IRQs needed yet)
    io.outb(PIC1_DATA, 0b11111100);  // 0 = unmasked: IRQ0 + IRQ1
    io.outb(PIC2_DATA, 0b11111111);  // all slave IRQs masked
}

pub fn sendEOI(irq: u8) void {
    if (irq >= 8) io.outb(PIC2_CMD, PIC_EOI);
    io.outb(PIC1_CMD, PIC_EOI);
}

// ===================================================
// IRQ handler table — register your own handlers here
// ===================================================
pub const IrqHandler = *const fn () void;
var irq_handlers: [16]?IrqHandler = [_]?IrqHandler{null} ** 16;

pub fn registerIrq(irq: u8, handler: IrqHandler) void {
    irq_handlers[irq] = handler;
}

// =================================
// Exception names for panic display
// =================================
const exception_names = [32][]const u8{
    "Divide Error",              // 0
    "Debug",                     // 1
    "Non-Maskable Interrupt",    // 2
    "Breakpoint",                // 3
    "Overflow",                  // 4
    "Bound Range Exceeded",      // 5
    "Invalid Opcode",            // 6
    "Device Not Available",      // 7
    "Double Fault",              // 8
    "Coprocessor Segment Overrun", // 9
    "Invalid TSS",               // 10
    "Segment Not Present",       // 11
    "Stack-Segment Fault",       // 12
    "General Protection Fault",  // 13
    "Page Fault",                // 14
    "Reserved",                  // 15
    "x87 FP Exception",          // 16
    "Alignment Check",           // 17
    "Machine Check",             // 18
    "SIMD FP Exception",         // 19
    "Virtualization Exception",  // 20
    "Control Protection",        // 21
    "Reserved", "Reserved", "Reserved", "Reserved", "Reserved", "Reserved",
    "Reserved",                  // 28
    "VMM Exception",             // 29
    "Security Exception",        // 30
    "Reserved",                  // 31
};

// ===============================================
// C-callable handlers (called from isr.asm stubs)
// ===============================================
export fn isr_common_handler(regs: *Registers) callconv(.c) void {
    const n = regs.int_no;
    // Stamp exception number in top-right corner before anything else
    dbg.checkpoint(@truncate(0xE0 | (n & 0x1F)));
    dbg.hexAt(0, 50, regs.eip);   // show faulting EIP on row 0
    if (n < 32) {
        panic.kernelPanic(exception_names[n], regs);
    }
}

export fn irq_common_handler(regs: *Registers) callconv(.c) void {
    const irq: u8 = @truncate(regs.int_no - 32);

    // Spurious IRQ guard — IRQ7 and IRQ15 can fire spuriously on 8259.
    // Check the In-Service Register before handling.
    if (irq == 7) {
        io.outb(PIC1_CMD, 0x0B); // Read ISR
        if ((io.inb(PIC1_CMD) & 0x80) == 0) return; // not real, discard
    }
    if (irq == 15) {
        io.outb(PIC2_CMD, 0x0B);
        if ((io.inb(PIC2_CMD) & 0x80) == 0) {
            io.outb(PIC1_CMD, PIC_EOI); // ACK master only
            return;
        }
    }

    if (irq_handlers[irq]) |handler| {
        handler();
    }

    sendEOI(irq);
}

// ====================================
// Install the IDT — call from main.zig
// ====================================
pub fn install() void {
    idt_ptr = IdtPtr{
        .limit = @as(u16, @sizeOf(@TypeOf(idt))) - 1,
        .base  = @intFromPtr(&idt),
    };

    // Wire all 32 CPU exception stubs
    for (0..32) |i| {
        setGate(@intCast(i), isrStub(i), 0x08, 0x8E);
    }

    // Wire all 16 hardware IRQ stubs (offset to 0x20–0x2F)
    for (0..16) |i| {
        setGate(@as(u8, @intCast(i)) + 32, irqStub(i), 0x08, 0x8E);
    }

    // Remap PIC before enabling interrupts
    picRemap();

    // Load the IDT register
    idt_flush(@intFromPtr(&idt_ptr));

    // Enable interrupts
    asm volatile ("sti");
}
