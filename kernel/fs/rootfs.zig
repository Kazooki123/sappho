// =============================================================================
// kernel/fs/rootfs.zig — Sappho OS Root Filesystem
// =============================================================================
// A synthetic in-memory directory tree. These directories always exist
// regardless of what is on the FAT12 disk. Files inside them come from
// the real disk when mounted.
//
// Directory map:
//   bloom/    executables          (/bin)
//   verse/    config files         (/etc)
//   memory/   runtime data + logs  (/var)
//   muse/     libraries            (/lib)
//   echo/     devices              (/dev)
//   lyric/    user programs        (/usr)
//   shore/    temporary files      (/tmp)
// =============================================================================

const prints = @import("../core/prints.zig");
const vfs    = @import("vfs.zig");


pub const DirKind = enum { dir, file };

pub const RootEntry = struct {
    name:    []const u8,
    kind:    DirKind,
    desc:    []const u8,   // shown in ls -l style
};


pub const root_entries = [_]RootEntry{
    .{ .name = "bloom",  .kind = .dir, .desc = "executables"         },
    .{ .name = "verse",  .kind = .dir, .desc = "configuration"       },
    .{ .name = "memory", .kind = .dir, .desc = "runtime data + logs" },
    .{ .name = "muse",   .kind = .dir, .desc = "libraries"           },
    .{ .name = "echo",   .kind = .dir, .desc = "devices"             },
    .{ .name = "lyric",  .kind = .dir, .desc = "user programs"       },
    .{ .name = "shore",  .kind = .dir, .desc = "temporary files"     },
};


pub fn lsRoot() void {
    const COL_WIDTH = 12;
    var col: usize  = 0;

    for (root_entries) |entry| {
        if (entry.kind == .dir) {
            prints.setColor(.light_cyan, .black);
        } else {
            prints.setColor(.light_grey, .black);
        }

        // Print name + trailing slash for dirs
        prints.print(entry.name);
        if (entry.kind == .dir) prints.putChar('/');

        // Pad to column width
        const name_len = entry.name.len + 1; // +1 for slash
        if (name_len < COL_WIDTH) {
            var pad = COL_WIDTH - name_len;
            while (pad > 0) : (pad -= 1) prints.putChar(' ');
        } else {
            prints.putChar(' ');
        }

        col += 1;

        if (col >= 2) {
            prints.putChar('\n');
            col = 0;
        }
    }

    if (col != 0) prints.putChar('\n');

    prints.setColor(.light_grey, .black);
}


pub fn lsDir(name: []const u8) bool {
    // Find the directory
    var found = false;
    for (root_entries) |entry| {
        if (entry.kind != .dir) continue;
        if (!strEql(entry.name, name)) continue;
        found = true;
        break;
    }
    if (!found) return false;

    // If FAT12 is mounted, show real files from disk filtered by dir name.
    if (vfs.isMounted()) {
        prints.setColor(.dark_grey, .black);
        prints.print("  (disk files for ");
        prints.print(name);
        prints.println("/ not yet indexed)");
        prints.setColor(.light_grey, .black);
    } else {
        prints.setColor(.dark_grey, .black);
        prints.println("  (empty)");
        prints.setColor(.light_grey, .black);
    }

    return true;
}

pub fn resolve(path: []const u8) ?*const RootEntry {
    // Strip leading slash
    const p = if (path.len > 0 and path[0] == '/') path[1..] else path;
    for (&root_entries) |*entry| {
        if (strEql(entry.name, p)) return entry;
    }
    return null;
}

// Helper
fn strEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (x != y) return false;
    return true;
}
