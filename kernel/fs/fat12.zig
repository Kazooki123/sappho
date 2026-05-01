// =============================================================================
// kernel/fs/fat12.zig — FAT12 Filesystem Driver
// =============================================================================
// FAT12 disk layout (floppy / small disk image):
//
//   Sector 0:       Boot sector (BPB — BIOS Parameter Block)
//   Sectors 1..F:   FAT table (two copies, we only read the first)
//   After FATs:     Root directory (fixed size, 32 bytes per entry)
//   After root dir: Data area (clusters 2, 3, 4…)
//
// A cluster chain in the FAT looks like:
//   FAT[2] = 0x003  → cluster 2 → next is cluster 3
//   FAT[3] = 0xFFF  → cluster 3 → end of chain (EOF)
//
// 12-bit entries means every pair of FAT bytes encodes 1.5 entries —
// even clusters use the low 12 bits, odd clusters use the high 12 bits.
// =============================================================================

const ata    = @import("../drivers/ata.zig");
const memory = @import("../mem/memory.zig");
const vfs    = @import("vfs.zig");
const prints = @import("../core/prints.zig");

// ========================================================================
// BPB field readers — read directly from raw sector bytes by offset.
// This avoids ALL packed struct / alignment / Zig casting issues and works
// regardless of which mkfs.fat version wrote the boot sector.
// Offsets are fixed by the FAT specification.
// ========================================================================
fn bpbU8(s: []const u8, off: usize) u8 {
    return s[off];
}
fn bpbU16(s: []const u8, off: usize) u16 {
    return @as(u16, s[off]) | (@as(u16, s[off + 1]) << 8);
}
fn bpbU32(s: []const u8, off: usize) u32 {
    return @as(u32, s[off])
        | (@as(u32, s[off + 1]) << 8)
        | (@as(u32, s[off + 2]) << 16)
        | (@as(u32, s[off + 3]) << 24);
}

// BPB offsets (FAT spec, identical for FAT12/16/32 up to 0x24)
const BPB_BytsPerSec  = 0x0B;  // u16
const BPB_SecPerClus  = 0x0D;  // u8
const BPB_RsvdSecCnt  = 0x0E;  // u16 — reserved sectors (FAT starts here)
const BPB_NumFATs     = 0x10;  // u8
const BPB_RootEntCnt  = 0x11;  // u16
const BPB_TotSec16    = 0x13;  // u16
const BPB_FATSz16     = 0x16;  // u16 — sectors per FAT
const BPB_TotSec32    = 0x20;  // u32

// ==================================
// Directory entry — exactly 32 bytes
// ==================================
const DirEntry32 = extern struct {
    name:       [8]u8,      // 0x00  filename (space-padded)
    ext:        [3]u8,      // 0x08  extension (space-padded)
    attr:       u8,         // 0x0B  attributes
    reserved:   [10]u8,     // 0x0C  reserved / creation time (ignored)
    time:       u16,        // 0x16  last modified time
    date:       u16,        // 0x18  last modified date
    cluster:    u16,        // 0x1A  first cluster
    size:       u32,        // 0x1C  file size in bytes
};

// Directory entry attribute flags
const ATTR_READ_ONLY = 0x01;
const ATTR_HIDDEN    = 0x02;
const ATTR_SYSTEM    = 0x04;
const ATTR_VOLUME_ID = 0x08;
const ATTR_DIRECTORY = 0x10;
const ATTR_ARCHIVE   = 0x20;
const ATTR_LFN       = 0x0F;

// ========================================
// Driver state (computed from BPB on init)
// ========================================
var fat_start:    u32 = 0;   // LBA of first FAT sector
var root_start:   u32 = 0;   // LBA of root directory
var data_start:   u32 = 0;   // LBA of cluster 2 (first data cluster)
var sec_per_clus: u8  = 0;   // sectors per cluster
var root_sectors: u32 = 0;   // sectors occupied by root directory

// FAT table cached in memory — up to 12 sectors × 512 = 6KB, very manageable
const MAX_FAT_SECTORS = 12;
var fat_cache: [MAX_FAT_SECTORS * ata.SECTOR_SIZE]u8 = undefined;
var fat_cache_valid = false;

// ==========================================
// init — read BPB, compute layout, cache FAT
// ==========================================
pub fn init() bool {
    var boot_sector: [ata.SECTOR_SIZE]u8 = undefined;

    if (!ata.readSector(0, &boot_sector)) return false;

    const s = boot_sector[0..];

    // Read BPB fields directly from raw bytes — no struct casting
    const bytes_per_sec  = bpbU16(s, BPB_BytsPerSec);
    const fat_count      = bpbU8 (s, BPB_NumFATs);
    const secs_per_fat   = bpbU16(s, BPB_FATSz16);
    const root_entry_cnt = bpbU16(s, BPB_RootEntCnt);
    const reserved_secs  = bpbU16(s, BPB_RsvdSecCnt);

    // Dump BPB values so we can see exactly what was read
    prints.print("    [fat12] bytes_per_sec=");  prints.printDec(bytes_per_sec);
    prints.print(" fat_count=");                  prints.printDec(fat_count);
    prints.print(" secs_per_fat=");               prints.printDec(secs_per_fat);
    prints.print(" root_entry_cnt=");             prints.printDec(root_entry_cnt);
    prints.print(" reserved_secs=");              prints.printDec(reserved_secs);
    prints.print(" ");

    // Validate
    if (bytes_per_sec != 512) {
        prints.println("    [fat12] FAIL: bytes_per_sec != 512");
        return false;
    }
    if (fat_count == 0) {
        prints.println("    [fat12] FAIL: fat_count == 0");
        return false;
    }
    if (secs_per_fat == 0) {
        prints.println("    [fat12] FAIL: secs_per_fat == 0");
        return false;
    }

    // Compute layout
    sec_per_clus = bpbU8(s, BPB_SecPerClus);
    fat_start    = reserved_secs;
    root_start   = fat_start + (@as(u32, fat_count) * @as(u32, secs_per_fat));
    root_sectors = ((@as(u32, root_entry_cnt) * 32) + 511) / 512;
    data_start   = root_start + root_sectors;

    // Cache the first FAT copy
    const fat_secs = @min(@as(usize, secs_per_fat), MAX_FAT_SECTORS);
    for (0..fat_secs) |i| {
        var sec_buf: [ata.SECTOR_SIZE]u8 = undefined;
        if (!ata.readSector(fat_start + @as(u32, @intCast(i)), &sec_buf)) return false;
        const off = i * ata.SECTOR_SIZE;
        for (0..ata.SECTOR_SIZE) |b| fat_cache[off + b] = sec_buf[b];
    }
    fat_cache_valid = true;

    return true;
}

// ===========================
// FAT12 cluster chain helpers
// ===========================

/// Read a 12-bit FAT entry for the given cluster number
fn fatEntry(cluster: u16) u16 {
    if (!fat_cache_valid) return 0xFFF;
    const offset = (@as(u32, cluster) * 3) / 2;
    if (offset + 1 >= fat_cache.len) return 0xFFF;

    const lo = fat_cache[offset];
    const hi = fat_cache[offset + 1];
    const val: u16 = (@as(u16, hi) << 8) | @as(u16, lo);

    // Even cluster → low 12 bits; odd cluster → high 12 bits
    return if (cluster & 1 == 0)
        val & 0x0FFF
    else
        (val >> 4) & 0x0FFF;
}

fn isEOF(cluster: u16) bool {
    return cluster >= 0xFF8;
}

fn isFree(cluster: u16) bool {
    return cluster == 0x000;
}

/// Convert cluster number to starting LBA sector
fn clusterToLba(cluster: u16) u32 {
    return data_start + (@as(u32, cluster - 2) * @as(u32, sec_per_clus));
}

// ======================
// Root directory listing
// ======================
pub fn listRoot(callback: *const fn (entry: *const vfs.DirEntry) void) bool {
    var out: vfs.DirEntry = undefined;

    for (0..root_sectors) |s| {
        var sec: [ata.SECTOR_SIZE]u8 = undefined;
        if (!ata.readSector(root_start + @as(u32, @intCast(s)), &sec)) return false;

        // Each sector holds 512/32 = 16 directory entries
        var e: usize = 0;
        while (e < ata.SECTOR_SIZE) : (e += 32) {
            const raw: *const DirEntry32 = @ptrCast(@alignCast(sec[e..e+32].ptr));

            // 0x00 = no more entries; 0xE5 = deleted
            if (raw.name[0] == 0x00) return true;
            if (raw.name[0] == 0xE5) continue;

            // Skip LFN, volume labels, system/hidden entries
            if (raw.attr & ATTR_LFN    == ATTR_LFN)    continue;
            if (raw.attr & ATTR_VOLUME_ID != 0)         continue;
            if (raw.attr & ATTR_HIDDEN    != 0)         continue;
            if (raw.attr & ATTR_SYSTEM    != 0)         continue;

            // Build VFS entry
            for (0..8)  |i| out.name[i]   = raw.name[i];
            for (8..11) |i| out.name[i]   = raw.ext[i - 8];
            out.name[11] = 0;
            out.kind    = if (raw.attr & ATTR_DIRECTORY != 0) .dir else .file;
            out.size    = raw.size;
            out.cluster = raw.cluster;

            callback(&out);
        }
    }
    return true;
}

// ======================================================================
// Find a file in the root directory by 8.3 name (11 chars, space-padded)
// ======================================================================
pub fn findFile(name: []const u8, out: *vfs.DirEntry) bool {
    if (name.len < 11) return false;

    for (0..root_sectors) |s| {
        var sec: [ata.SECTOR_SIZE]u8 = undefined;
        if (!ata.readSector(root_start + @as(u32, @intCast(s)), &sec)) return false;

        var e: usize = 0;
        while (e < ata.SECTOR_SIZE) : (e += 32) {
            const raw: *const DirEntry32 = @ptrCast(@alignCast(sec[e..e+32].ptr));

            if (raw.name[0] == 0x00) return false;
            if (raw.name[0] == 0xE5) continue;
            if (raw.attr & ATTR_LFN    == ATTR_LFN)  continue;
            if (raw.attr & ATTR_VOLUME_ID != 0)       continue;

            // Compare 8.3 name (8 name bytes + 3 ext bytes)
            var match = true;
            for (0..8)  |i| if (raw.name[i] != name[i]) { match = false; break; };
            if (match) for (0..3) |i| if (raw.ext[i] != name[8 + i]) { match = false; break; };
            if (!match) continue;

            for (0..8)  |i| out.name[i]   = raw.name[i];
            for (8..11) |i| out.name[i]   = raw.ext[i - 8];
            out.name[11] = 0;
            out.kind    = if (raw.attr & ATTR_DIRECTORY != 0) .dir else .file;
            out.size    = raw.size;
            out.cluster = raw.cluster;
            return true;
        }
    }
    return false;
}

// =================================================
// Read file contents by following the cluster chain
// =================================================
pub fn readFile(start_cluster: u16, size: u32, buf: [*]u8, buf_size: u32) bool {
    var cluster = start_cluster;
    var written: u32 = 0;
    const to_read = @min(size, buf_size);

    while (!isEOF(cluster) and written < to_read) {
        const lba = clusterToLba(cluster);

        for (0..sec_per_clus) |s| {
            if (written >= to_read) break;

            var sec: [ata.SECTOR_SIZE]u8 = undefined;
            if (!ata.readSector(lba + @as(u32, @intCast(s)), &sec)) return false;

            const remaining = to_read - written;
            const copy_len = @min(ata.SECTOR_SIZE, @as(usize, @intCast(remaining)));
            for (0..copy_len) |b| buf[written + b] = sec[b];
            written += @intCast(copy_len);
        }

        cluster = fatEntry(cluster);
    }

    return true;
}
