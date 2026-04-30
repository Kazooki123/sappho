// =============================================================================
// kernel/core/debug.zig — Bare VGA debug output
// =============================================================================
// Writes DIRECTLY to 0xB8000 with no dependencies — no stack frames,
// no imports, no function pointers. Survives situations where the normal
// print stack would itself crash.
//
// Use debugAt(row, col, str) to stamp a message at a fixed screen position
// so it doesn't scroll away before you can read it.
// =============================================================================

const VGA: [*]volatile u16 = @ptrFromInt(0xB8000);
const W = 80;

// White on blue — visually distinct from normal kernel output
const ATTR: u16 = 0x1F00;

pub fn charAt(row: usize, col: usize, char: u8) void {
    VGA[row * W + col] = ATTR | @as(u16, char);
}

pub fn at(row: usize, col: usize, str: []const u8) void {
    for (str, 0..) |c, i| {
        if (col + i >= W) break;
        VGA[row * W + col + i] = ATTR | @as(u16, c);
    }
}

pub fn hexAt(row: usize, col: usize, val: u32) void {
    const digits = "0123456789ABCDEF";
    at(row, col, "0x");
    var i: u6 = 32;
    var c: usize = col + 2;
    while (i > 0) {
        i -= 4;
        const shift: u5 = @intCast(i);
        const nibble: usize = @intCast((val >> shift) & 0xF);
        if (c < W) VGA[row * W + c] = ATTR | @as(u16, digits[nibble]);
        c += 1;
    }
}

// Stamp a checkpoint — call these like breadcrumbs through boot
// Row 24 (bottom row) is ideal so it doesn't interfere with normal output
pub fn checkpoint(id: u8) void {
    // Bottom-right corner: "CP:XX"
    const digits = "0123456789ABCDEF";
    VGA[24 * W + 74] = ATTR | 'C';
    VGA[24 * W + 75] = ATTR | 'P';
    VGA[24 * W + 76] = ATTR | ':';
    VGA[24 * W + 77] = ATTR | digits[(id >> 4) & 0xF];
    VGA[24 * W + 78] = ATTR | digits[id & 0xF];
}
