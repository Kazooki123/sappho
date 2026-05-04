// =============================================================================
// kernel/arch/detect.zig — Comptime architecture detection
// =============================================================================
// Use this anywhere in the kernel to branch on architecture at compile time.
// The unused branch is completely eliminated — zero runtime cost.
// =============================================================================

const builtin = @import("builtin");

pub const Arch = enum { x86, arm };

pub const current: Arch = switch (builtin.cpu.arch) {
    .x86         => .x86,
    .arm         => .arm,
    else         => @compileError(
        "Sappho OS: unsupported architecture. Supported: x86 (i386), arm (Cortex-A)",
    ),
};

pub const is_x86 : bool = current == .x86;
pub const is_arm : bool = current == .arm;


pub const name: []const u8 = switch (current) {
    .x86 => "i386",
    .arm => "arm32",
};
