// =============================================================================
// kernel/fs/vfs.zig — Virtual Filesystem Layer
// =============================================================================
// The VFS is a thin interface that decouples the shell and kernel from
// any specific filesystem format. Right now only FAT12 sits beneath it,
// but adding a new FS later just means implementing the VfsDriver vtable.
//
// Supported operations:
//   mount()       — initialise the FS driver on the ATA disk
//   ls(path)      — list directory contents
//   open(path)    — open a file, returns a FileHandle
//   read(handle)  — read the full file into a caller buffer
//   close(handle) — release the handle
// =============================================================================

const fat12 = @import("fat12.zig");
const fat32 = @import("fat32.zig");
const prints = @import("../core/prints.zig");

// =============================================================================
// Public types
// =============================================================================

pub const FileType = enum { file, dir };

/// A directory entry visible to the rest of the kernel
pub const DirEntry = struct {
    name:     [12]u8,   // 8.3 name, null-terminated, e.g. "HELLO   TXT"
    kind:     FileType,
    size:     u32,      // bytes (0 for directories)
    cluster:  u16,      // first FAT cluster
};

/// An open file handle
pub const FileHandle = struct {
    cluster: u16,       // starting cluster
    size:    u32,       // file size in bytes
    valid:   bool,      // false = handle not in use
};

pub const MAX_HANDLES = 8;
var handles: [MAX_HANDLES]FileHandle = [_]FileHandle{
    .{ .cluster = 0, .size = 0, .valid = false },
} ** MAX_HANDLES;

// ===========
// Mount state
// ===========
pub const FsType = enum { none, fat12, fat32 };
var mounted:    bool   = false;
var active_fs:  FsType = .none;

pub fn setMounted(val: bool) void { mounted = val; }
pub fn activeFs() FsType { return active_fs; }

/// Mount the primary ATA disk — tries FAT32 first, falls back to FAT12.
pub fn mount() bool {
    if (fat32.init()) {
        mounted   = true;
        active_fs = .fat32;
        return true;
    }
    if (fat12.init()) {
        mounted   = true;
        active_fs = .fat12;
        return true;
    }
    return false;
}

pub fn isMounted() bool {
    return mounted;
}

// =================
// Directory listing
// =================

/// List the root directory. Calls `callback` for each entry found.
/// callback receives a *const DirEntry — copy what you need.
pub fn ls(callback: *const fn (entry: *const DirEntry) void) bool {
    if (!mounted) return false;
    return switch (active_fs) {
        .fat32 => fat32.listRoot(callback),
        .fat12 => fat12.listRoot(callback),
        .none  => false,
    };
}

// ========================
// File open / read / close
// ========================

/// Open a file by 8.3 name (e.g. "HELLO   TXT").
/// Name should be exactly 11 chars, space-padded, no dot.
/// Returns a handle index, or null if not found / no free handles.
pub fn open(name: []const u8) ?usize {
    if (!mounted) return null;

    var entry: DirEntry = undefined;
    const found = switch (active_fs) {
        .fat32 => fat32.findFile(name, &entry),
        .fat12 => fat12.findFile(name, &entry),
        .none  => false,
    };
    if (!found) return null;
    if (entry.kind != .file) return null;

    // Find a free handle slot
    for (&handles, 0..) |*h, i| {
        if (!h.valid) {
            h.cluster = entry.cluster;
            h.size    = entry.size;
            h.valid   = true;
            return i;
        }
    }
    return null; // all handles in use
}

/// Read the full contents of an open file into buf.
/// Returns the number of bytes read, or 0 on error.
pub fn read(handle: usize, buf: [*]u8, buf_size: usize) usize {
    if (handle >= MAX_HANDLES) return 0;
    const h = &handles[handle];
    if (!h.valid) return 0;

    const to_read = @min(h.size, @as(u32, @intCast(buf_size)));
    if (!fat12.readFile(h.cluster, h.size, buf, to_read)) return 0;
    return to_read;
}

/// Close a file handle
pub fn close(handle: usize) void {
    if (handle < MAX_HANDLES) {
        handles[handle].valid = false;
    }
}

// =====================
// Helpers for the shell
// =====================

/// Format a DirEntry name back into "FILENAME.EXT" display form
pub fn formatName(entry: *const DirEntry, out: []u8) usize {
    var i: usize = 0;
    // Name part (up to 8 chars, strip trailing spaces)
    var n: usize = 0;
    while (n < 8 and entry.name[n] != ' ' and entry.name[n] != 0) : (n += 1) {
        if (i < out.len) { out[i] = entry.name[n]; i += 1; }
    }
    // Extension part (up to 3 chars)
    var ext_has_content = false;
    for (8..11) |e| {
        if (entry.name[e] != ' ' and entry.name[e] != 0) { ext_has_content = true; break; }
    }
    if (ext_has_content) {
        if (i < out.len) { out[i] = '.'; i += 1; }
        var e: usize = 8;
        while (e < 11 and entry.name[e] != ' ' and entry.name[e] != 0) : (e += 1) {
            if (i < out.len) { out[i] = entry.name[e]; i += 1; }
        }
    }
    if (i < out.len) out[i] = 0;
    return i;
}
