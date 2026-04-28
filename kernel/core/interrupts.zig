const printer = @import("prints.zig");

const IdtEntry = packed struct {
    offset_low: u16,
    selector: u16,
    zero: u8,
    type_attr: u8,
    offset_high: u16,
};

const IdtPtr = packed struct {
  limit: u16,
  base: u32,
};

extern fn load_idt(ptr: *const IdtPtr) void;
extern fn isr_default() void;

var idt: [256]IdtEntry = undefined;
var idt_ptr: IdtPtr = undefined;

fn setGate(index: usize, handler: usize) void {
    idt[index] = IdtEntry{
        .offset_low = @intCast(handler & 0xFFFF),
        .selector = 0x08,
        .zero = 0,
        .type_attr = 0x8E,
        .offset_high = @intCast((handler >> 16) & 0xFFFF),
    };
}

pub fn init() void {
    const handler_addr = @intFromPtr(isr_default);
    
    for (0..256) |i| {
        setGate(i, handler_addr);
    }
    
    idt_ptr = IdtPtr{
        .limit = @sizeOf(@TypeOf(idt)) - 1,
        .base = @intFromPtr(&idt),
    };
    
    load_idt(&idt_ptr);
    
    printer.print("IDT initialized..\n");
}

