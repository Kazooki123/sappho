// =============================================================================
// libc/libc.zig — Sappho libc root (re-exports all modules)
// =============================================================================
// Usage from anywhere in the kernel:
//   const libc = @import("../libc/libc.zig");
//   libc.string.strlen(...)
//   libc.stdio.printf(...)
//   libc.stdlib.atoi(...)
//   libc.assert.assert(...)
// =============================================================================

pub const string = @import("include/string.zig");
pub const stdio = @import("include/stdio.zig");
pub const stdlib = @import("include/stdlib.zig");
pub const assert = @import("include/assert.zig");
