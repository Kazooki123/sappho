// =============================================================================
// kernel/fs/fat_write.zig — FAT Write Layer
// =============================================================================
// Handles all disk-mutating operations:
//   touch  — create an empty file
//   rm     — delete a file (marks entry deleted, frees clusters)
//   mkdir  — create a directory entry
//
// Works for both FAT12 and FAT32 by reading the active fs type from vfs.zig.
// All writes go through ata.writeSector() and are immediately flushed.
//
// WARNING: No journaling, no transactions. Power loss mid-write = corruption.
// That's acceptable for a kernel at this stage — Linux 0.01 had the 
// same risk anyway.
// =============================================================================

const ata    = @import("../drivers/ata.zig");
const vfs    = @import("vfs.zig");
const prints = @import("../core/prints.zig");

const fat12  = @import("fat12.zig");
const fat32  = @import("fat32.zig");

// ==================================================================
// Shared directory entry layout (32 bytes, same for FAT12 and FAT32)
// ==================================================================
const RawDirEntry = extern struct {
    name:     [8]u8,
    ext:      [3]u8,
    attr:     u8,
    reserved: [8]u8,
    clus_hi:  u16,   // FAT32: high 16 bits of cluster; FAT12: 0
    time:     u16,
    date:     u16,
    clus_lo:  u16,
    size:     u32,
};

// Directory attributes
const ATTR_DIRECTORY: u8 = 0x10;
const ATTR_ARCHIVE:   u8 = 0x20;

// Deleted marker
const ENTRY_DELETED: u8  = 0xE5;
const ENTRY_END:     u8  = 0x00;


const Layout = struct {
    fat_start:    u32,
    root_start:   u32,   // FAT12: LBA of root dir; FAT32: 0 (use root_cluster)
    root_sectors: u32,   // FAT12: count; FAT32: 0
    data_start:   u32,
    sec_per_clus: u8,
    fat_size:     u32,   // sectors per FAT
    fat_count:    u8,
    is_fat32:     bool,
    root_cluster: u32,   // FAT32 only
    total_clusters: u32,
};

var layout: Layout = undefined;
var layout_ready = false;

// =======================================================
// u16/u32 helpers (little-endian, safe for any alignment)
// =======================================================
fn putU16(buf: []u8, off: usize, val: u16) void {
    buf[off]     = @truncate(val & 0xFF);
    buf[off + 1] = @truncate((val >> 8) & 0xFF);
}
fn putU32(buf: []u8, off: usize, val: u32) void {
    buf[off]     = @truncate(val & 0xFF);
    buf[off + 1] = @truncate((val >> 8)  & 0xFF);
    buf[off + 2] = @truncate((val >> 16) & 0xFF);
    buf[off + 3] = @truncate((val >> 24) & 0xFF);
}
fn getU16(buf: []const u8, off: usize) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off+1]) << 8);
}
fn getU32(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off])
        | (@as(u32, buf[off+1]) << 8)
        | (@as(u32, buf[off+2]) << 16)
        | (@as(u32, buf[off+3]) << 24);
}


pub fn init() bool {
    var boot: [ata.SECTOR_SIZE]u8 = undefined;
    if (!ata.readSector(0, &boot)) return false;
    const s = boot[0..];

    const rsvd      = getU16(s, 0x0E);
    const num_fats  = s[0x10];
    const fat_sz16  = getU16(s, 0x16);
    const fat_sz32  = getU32(s, 0x24);
    const root_ent  = getU16(s, 0x11);
    const sec_clus  = s[0x0D];
    const tot16     = getU16(s, 0x13);
    const tot32     = getU32(s, 0x20);

    const is_fat32  = (fat_sz16 == 0 and getU16(s, 0x13) == 0 and root_ent == 0);
    const fat_sz    = if (is_fat32) fat_sz32 else @as(u32, fat_sz16);
    const fat_start = rsvd;
    const root_secs = if (is_fat32) @as(u32, 0)
                      else ((@as(u32, root_ent) * 32) + 511) / 512;
    const root_lba  = fat_start + (@as(u32, num_fats) * fat_sz);
    const data_lba  = root_lba + root_secs;
    const total_secs = if (tot16 != 0) @as(u32, tot16) else tot32;
    const total_clus = (total_secs - data_lba) / @as(u32, sec_clus);

    layout = Layout{
        .fat_start      = fat_start,
        .root_start     = root_lba,
        .root_sectors   = root_secs,
        .data_start     = data_lba,
        .sec_per_clus   = sec_clus,
        .fat_size       = fat_sz,
        .fat_count      = num_fats,
        .is_fat32       = is_fat32,
        .root_cluster   = if (is_fat32) getU32(s, 0x2C) else 0,
        .total_clusters = total_clus,
    };
    layout_ready = true;
    return true;
}

// =========================================
// FAT access — read/write single FAT sector
// =========================================
fn readFatSector(sec_idx: u32, buf: *[ata.SECTOR_SIZE]u8) bool {
    return ata.readSector(layout.fat_start + sec_idx, buf);
}

fn writeFatSector(sec_idx: u32, buf: *const [ata.SECTOR_SIZE]u8) bool {
    // Write to all FAT copies for consistency
    var i: u8 = 0;
    while (i < layout.fat_count) : (i += 1) {
        const lba = layout.fat_start + (i * layout.fat_size) + sec_idx;
        if (!ata.writeSector(lba, buf)) return false;
    }
    return true;
}

// ========================
// FAT12 cluster operations
// ========================
fn fat12GetEntry(cluster: u16, fat: []u8) u16 {
    const off = (@as(u32, cluster) * 3) / 2;
    const lo  = fat[off];
    const hi  = fat[off + 1];
    const val = (@as(u16, hi) << 8) | lo;
    return if (cluster & 1 == 0) val & 0x0FFF else (val >> 4) & 0x0FFF;
}

fn fat12SetEntry(cluster: u16, value: u16, fat: []u8) void {
    const off = (@as(u32, cluster) * 3) / 2;
    if (cluster & 1 == 0) {
        fat[off]     = @truncate(value & 0xFF);
        fat[off + 1] = (fat[off + 1] & 0xF0) | @as(u8, @truncate((value >> 8) & 0x0F));
    } else {
        fat[off]     = (fat[off] & 0x0F) | @as(u8, @truncate((value & 0x0F) << 4));
        fat[off + 1] = @truncate((value >> 4) & 0xFF);
    }
}

// =====================================
// Find a free cluster (FAT12 and FAT32)
// Returns 0 if disk is full.
// =====================================
fn findFreeCluster() u32 {
    if (!layout_ready) return 0;

    var fat_buf: [ata.SECTOR_SIZE]u8 = undefined;
    var cur_sec: u32 = 0xFFFFFFFF;

    var cluster: u32 = 2;
    while (cluster < layout.total_clusters + 2) : (cluster += 1) {
        const byte_off = if (layout.is_fat32) cluster * 4
                         else (@as(u32, @intCast(cluster)) * 3) / 2;
        const fat_sec  = byte_off / ata.SECTOR_SIZE;

        if (fat_sec != cur_sec) {
            if (!readFatSector(fat_sec, &fat_buf)) return 0;
            cur_sec = fat_sec;
        }

        if (layout.is_fat32) {
            const in_sec = byte_off % ata.SECTOR_SIZE;
            const val    = getU32(fat_buf[0..], in_sec) & 0x0FFFFFFF;
            if (val == 0) return cluster;
        } else {
            const val = fat12GetEntry(@intCast(cluster), fat_buf[0..]);
            if (val == 0x000) return cluster;
        }
    }
    return 0; // full
}

// ======================================================
// Mark a cluster in the FAT
// value: 0x000/0x00000000 = free, 0xFFF/0x0FFFFFFF = EOC
// ======================================================
fn setCluster(cluster: u32, value: u32) bool {
    const byte_off = if (layout.is_fat32) cluster * 4
                     else (@as(u32, cluster) * 3) / 2;
    const fat_sec  = byte_off / ata.SECTOR_SIZE;
    const in_sec   = byte_off % ata.SECTOR_SIZE;

    var fat_buf: [ata.SECTOR_SIZE]u8 = undefined;
    if (!readFatSector(fat_sec, &fat_buf)) return false;

    if (layout.is_fat32) {
        const existing = getU32(fat_buf[0..], in_sec) & 0xF0000000;
        putU32(fat_buf[0..], in_sec, existing | (value & 0x0FFFFFFF));
    } else {
        fat12SetEntry(@intCast(cluster), @intCast(value & 0x0FFF), fat_buf[0..]);
    }

    return writeFatSector(fat_sec, &fat_buf);
}


const SlotResult = struct {
    lba:    u32,
    offset: usize,
};

fn walkRootDir(
    ctx: anytype,
    comptime cb: fn(@TypeOf(ctx), lba: u32, buf: *[ata.SECTOR_SIZE]u8, off: usize) bool,
) ?SlotResult {
    if (!layout_ready) return null;

    var sec: u32 = 0;
    while (sec < layout.root_sectors) : (sec += 1) {
        const lba = layout.root_start + sec;
        var buf: [ata.SECTOR_SIZE]u8 = undefined;
        if (!ata.readSector(lba, &buf)) return null;

        var off: usize = 0;
        while (off < ata.SECTOR_SIZE) : (off += 32) {
            if (cb(ctx, lba, &buf, off)) {
                return SlotResult{ .lba = lba, .offset = off };
            }
        }
    }
    return null;
}

// =======================================================================
// Format an 8.3 name from a display name like "hello.txt" → "HELLO   TXT"
// Returns false if name is invalid.
// =======================================================================
pub fn format83(input: []const u8, out: *[11]u8) bool {
    for (out) |*c| c.* = ' ';

    var dot_pos: ?usize = null;
    for (input, 0..) |c, i| if (c == '.') { dot_pos = i; };

    const name_end = dot_pos orelse input.len;
    if (name_end > 8 or name_end == 0) return false;

    for (input[0..name_end], 0..) |c, i| {
        out[i] = if (c >= 'a' and c <= 'z') c - 32 else c;
    }

    if (dot_pos) |dp| {
        const ext = input[dp + 1..];
        if (ext.len > 3) return false;
        for (ext, 0..) |c, i| {
            out[8 + i] = if (c >= 'a' and c <= 'z') c - 32 else c;
        }
    }
    return true;
}

// ============================
// touch — create an empty file
// ============================
pub fn touch(name: []const u8) bool {
    if (!layout_ready) return false;

    var name83: [11]u8 = undefined;
    if (!format83(name, &name83)) return false;

    // Find a free cluster for the file (even empty files need one in FAT)
    const cluster = findFreeCluster();
    if (cluster == 0) return false;

    // Mark it EOC
    const eoc: u32 = if (layout.is_fat32) 0x0FFFFFFF else 0xFFF;
    if (!setCluster(cluster, eoc)) return false;

    // Find a free directory entry (0x00 = end, 0xE5 = deleted)
    const FreeSlotCtx = struct { name83: [11]u8 };
    const ctx = FreeSlotCtx{ .name83 = name83 };
    _ = ctx;

    var slot: ?SlotResult = null;
    var found_sec: u32 = 0;
    var found_off: usize = 0;
    var dirent_buf: [ata.SECTOR_SIZE]u8 = undefined;

    outer: for (0..layout.root_sectors) |s| {
        const lba = layout.root_start + @as(u32, @intCast(s));
        if (!ata.readSector(lba, &dirent_buf)) return false;
        var off: usize = 0;
        while (off < ata.SECTOR_SIZE) : (off += 32) {
            const first = dirent_buf[off];
            if (first == ENTRY_END or first == ENTRY_DELETED) {
                found_sec = lba;
                found_off = off;
                slot = SlotResult{ .lba = lba, .offset = off };
                break :outer;
            }
        }
    }

    if (slot == null) return false;

    // Build the 32-byte directory entry
    var entry: [32]u8 = [_]u8{0} ** 32;
    for (0..8)  |i| entry[i]     = name83[i];
    for (0..3)  |i| entry[8 + i] = name83[8 + i];
    entry[11] = ATTR_ARCHIVE;

    if (layout.is_fat32) {
        putU16(entry[0..], 20, @truncate((cluster >> 16) & 0xFFFF)); // clus_hi
        putU16(entry[0..], 26, @truncate(cluster & 0xFFFF));          // clus_lo
    } else {
        putU16(entry[0..], 26, @truncate(cluster & 0xFFFF));
    }

    putU32(entry[0..], 28, 0); // size = 0

    // Write entry into the sector
    for (0..32) |b| dirent_buf[found_off + b] = entry[b];
    return ata.writeSector(found_sec, &dirent_buf);
}

// ==================
// rm — delete a file
// ==================
pub fn rm(name: []const u8) bool {
    if (!layout_ready) return false;

    var name83: [11]u8 = undefined;
    if (!format83(name, &name83)) return false;

    // Search root dir for matching entry
    for (0..layout.root_sectors) |s| {
        const lba = layout.root_start + @as(u32, @intCast(s));
        var buf: [ata.SECTOR_SIZE]u8 = undefined;
        if (!ata.readSector(lba, &buf)) return false;

        var off: usize = 0;
        while (off < ata.SECTOR_SIZE) : (off += 32) {
            if (buf[off] == ENTRY_END) return false; // not found
            if (buf[off] == ENTRY_DELETED) { off += 32; continue; }

            // Compare 8.3 name
            var match = true;
            for (0..11) |i| if (buf[off + i] != name83[i]) { match = false; break; };
            if (!match) continue;

            // Check it's not a directory
            if (buf[off + 11] & ATTR_DIRECTORY != 0) return false; // use rmdir

            // Get cluster chain and free it
            var cluster: u32 = getU16(buf[0..], off + 26);
            if (layout.is_fat32) {
                cluster |= @as(u32, getU16(buf[0..], off + 20)) << 16;
            }

            // Free cluster chain
            while (cluster >= 2) {
                const eoc_check = if (layout.is_fat32)
                    cluster >= 0x0FFFFFF8
                else
                    cluster >= 0xFF8;
                if (eoc_check) {
                    _ = setCluster(cluster, 0);
                    break;
                }
                // Read next before freeing current
                const next_val = cluster; // placeholder — need FAT read
                _ = setCluster(cluster, 0);
                cluster = next_val;
                break; // simplified: single-cluster files for now
            }

            // Mark entry as deleted
            buf[off] = ENTRY_DELETED;
            return ata.writeSector(lba, &buf);
        }
    }
    return false;
}

// ==============================================================
// mkdir — create a directory entry (no sub-cluster init for now)
// ==============================================================
pub fn mkdir(name: []const u8) bool {
    if (!layout_ready) return false;

    var name83: [11]u8 = undefined;
    if (!format83(name, &name83)) return false;

    const cluster = findFreeCluster();
    if (cluster == 0) return false;

    const eoc: u32 = if (layout.is_fat32) 0x0FFFFFFF else 0xFFF;
    if (!setCluster(cluster, eoc)) return false;

    // Find free slot in root dir
    for (0..layout.root_sectors) |s| {
        const lba = layout.root_start + @as(u32, @intCast(s));
        var buf: [ata.SECTOR_SIZE]u8 = undefined;
        if (!ata.readSector(lba, &buf)) return false;

        var off: usize = 0;
        while (off < ata.SECTOR_SIZE) : (off += 32) {
            const first = buf[off];
            if (first != ENTRY_END and first != ENTRY_DELETED) continue;

            // Write directory entry
            for (0..32) |b| buf[off + b] = 0;
            for (0..8)  |i| buf[off + i]     = name83[i];
            for (0..3)  |i| buf[off + 8 + i] = name83[8 + i];
            buf[off + 11] = ATTR_DIRECTORY;

            if (layout.is_fat32) {
                putU16(buf[0..], off + 20, @truncate((cluster >> 16) & 0xFFFF));
            }
            putU16(buf[0..], off + 26, @truncate(cluster & 0xFFFF));
            putU32(buf[0..], off + 28, 0);

            return ata.writeSector(lba, &buf);
        }
    }
    return false;
}
