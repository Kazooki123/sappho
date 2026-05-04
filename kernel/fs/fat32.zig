// =============================================================================
// kernel/fs/fat32.zig — FAT32 Filesystem Driver
// =============================================================================
// FAT32 vs FAT12 key differences:
//
//   1. Cluster entries are 32-bit (only 28 bits used, top 4 masked)
//   2. Root directory lives in the data area as a normal cluster chain
//      starting at BPB_RootClus (usually cluster 2)
//   3. FAT can be very large — we cache it in sliding 32-sector windows
//   4. BPB has an extended section starting at 0x24
//   5. EOC marker is >= 0x0FFFFFF8
//
// Disk layout:
//   Sector 0:        Boot sector (BPB)
//   Sectors 1..R:    Reserved (FSInfo at sector 1 usually)
//   Sectors R..R+F:  FAT region (two copies, we read first only)
//   Sector R+F+:     Data area — cluster 2 onward, includes root dir
// =============================================================================

const ata    = @import("../drivers/ata.zig");
const vfs    = @import("vfs.zig");
const prints = @import("../core/prints.zig");


const BPB_BytsPerSec = 0x0B;
const BPB_SecPerClus = 0x0D;
const BPB_RsvdSecCnt = 0x0E;
const BPB_NumFATs    = 0x10;
const BPB_TotSec16   = 0x13;
const BPB_FATSz16    = 0x16;
const BPB32_FATSz32  = 0x24;
const BPB32_FSVer    = 0x2A;
const BPB32_RootClus = 0x2C;

fn u8At(s: []const u8, o: usize) u8  { return s[o]; }
fn u16At(s: []const u8, o: usize) u16 {
    return @as(u16, s[o]) | (@as(u16, s[o+1]) << 8);
}
fn u32At(s: []const u8, o: usize) u32 {
    return @as(u32, s[o])
        | (@as(u32, s[o+1]) << 8)
        | (@as(u32, s[o+2]) << 16)
        | (@as(u32, s[o+3]) << 24);
}


const RawDirEntry = extern struct {
    name:     [8]u8,
    ext:      [3]u8,
    attr:     u8,
    reserved: [8]u8,
    clus_hi:  u16,
    time:     u16,
    date:     u16,
    clus_lo:  u16,
    size:     u32,
};

const ATTR_VOLUME_ID : u8 = 0x08;
const ATTR_DIRECTORY : u8 = 0x10;
const ATTR_HIDDEN    : u8 = 0x02;
const ATTR_SYSTEM    : u8 = 0x04;
const ATTR_LFN       : u8 = 0x0F;


fn isEOC(c: u32) bool  { return (c & 0x0FFFFFFF) >= 0x0FFFFFF8; }
fn isFree(c: u32) bool { return (c & 0x0FFFFFFF) == 0; }

var fat_start:    u32 = 0;
var data_start:   u32 = 0;
var root_cluster: u32 = 0;
var sec_per_clus: u8  = 0;
var fat_size:     u32 = 0;

const FAT_CACHE_SECS = 32;
var fat_cache:  [FAT_CACHE_SECS * ata.SECTOR_SIZE]u8 = undefined;
var cache_base: u32  = 0;
var cache_ok:   bool = false;

fn loadFatWindow(sec: u32) bool {
    if (cache_ok and sec >= cache_base and sec < cache_base + FAT_CACHE_SECS)
        return true;
    cache_base = sec;
    cache_ok   = false;
    const n = @min(@as(u32, FAT_CACHE_SECS), fat_size -| sec);
    for (0..n) |i| {
        var buf: [ata.SECTOR_SIZE]u8 = undefined;
        if (!ata.readSector(fat_start + sec + @as(u32, @intCast(i)), &buf))
            return false;
        const off = i * ata.SECTOR_SIZE;
        for (0..ata.SECTOR_SIZE) |b| fat_cache[off + b] = buf[b];
    }
    cache_ok = true;
    return true;
}

fn fatEntry(cluster: u32) u32 {
    const byte_off = cluster * 4;
    const fat_sec  = byte_off / ata.SECTOR_SIZE;
    const in_sec   = byte_off % ata.SECTOR_SIZE;
    if (!loadFatWindow(@intCast(fat_sec))) return 0x0FFFFFFF;
    const cache_off = (fat_sec - cache_base) * ata.SECTOR_SIZE + in_sec;
    return u32At(fat_cache[0..], cache_off) & 0x0FFFFFFF;
}

fn clusterToLba(cluster: u32) u32 {
    return data_start + (cluster - 2) * @as(u32, sec_per_clus);
}


pub fn init() bool {
    var boot: [ata.SECTOR_SIZE]u8 = undefined;
    if (!ata.readSector(0, &boot)) return false;

    const s = boot[0..];

    const bytes_per_sec = u16At(s, BPB_BytsPerSec);
    const fat_count     = u8At(s,  BPB_NumFATs);
    const fat_sz16      = u16At(s, BPB_FATSz16);
    const tot_sec16     = u16At(s, BPB_TotSec16);
    const root_ent_cnt  = u16At(s, 0x11);
    const rsvd_secs     = u16At(s, BPB_RsvdSecCnt);
    const fat_sz32      = u32At(s, BPB32_FATSz32);
    const fs_ver        = u16At(s, BPB32_FSVer);

    if (bytes_per_sec != 512) {
        prints.println("    [fat32] FAIL: bytes_per_sec != 512");
        return false;
    }
    // FAT32 has these three fields as zero
    if (fat_sz16 != 0 or tot_sec16 != 0 or root_ent_cnt != 0) {
        prints.println("    [fat32] not FAT32 (FAT12/16 signature found)");
        return false;
    }
    if (fat_sz32 == 0) {
        prints.println("    [fat32] FAIL: FATSz32 == 0");
        return false;
    }
    if (fs_ver != 0x0000) {
        prints.println("    [fat32] FAIL: unsupported version");
        return false;
    }

    sec_per_clus = u8At(s, BPB_SecPerClus);
    root_cluster = u32At(s, BPB32_RootClus);
    fat_size     = fat_sz32;
    fat_start    = rsvd_secs;
    data_start   = fat_start + (@as(u32, fat_count) * fat_sz32);

    prints.print("    [fat32] RootClus="); prints.printDec(root_cluster);
    prints.print(" DataStart=");           prints.printDec(data_start);
    prints.print("\n");

    return true;
}

fn walkDir(
    start: u32,
    name_filter: ?[]const u8,
    out: ?*vfs.DirEntry,
    callback: ?*const fn (entry: *const vfs.DirEntry) void,
) bool {
    var cluster = start;

    while (!isEOC(cluster) and !isFree(cluster)) {
        const lba = clusterToLba(cluster);

        for (0..sec_per_clus) |si| {
            var sec: [ata.SECTOR_SIZE]u8 = undefined;
            if (!ata.readSector(lba + @as(u32, @intCast(si)), &sec)) return false;

            var off: usize = 0;
            while (off < ata.SECTOR_SIZE) : (off += 32) {
                const raw: *const RawDirEntry =
                    @ptrCast(@alignCast(sec[off .. off + 32].ptr));

                if (raw.name[0] == 0x00) return true;
                if (raw.name[0] == 0xE5) continue;
                if (raw.attr & ATTR_LFN == ATTR_LFN) continue;
                if (raw.attr & ATTR_VOLUME_ID != 0)  continue;
                if (raw.attr & ATTR_HIDDEN    != 0)  continue;
                if (raw.attr & ATTR_SYSTEM    != 0)  continue;

                // Build VFS entry
                var entry: vfs.DirEntry = undefined;
                for (0..8)  |i| entry.name[i] = raw.name[i];
                for (8..11) |i| entry.name[i] = raw.ext[i - 8];
                entry.name[11] = 0;
                entry.kind    = if (raw.attr & ATTR_DIRECTORY != 0) .dir else .file;
                entry.size    = raw.size;
                entry.cluster = @intCast(
                    (@as(u32, raw.clus_hi) << 16) | @as(u32, raw.clus_lo)
                );

                // Filter mode — looking for a specific file
                if (name_filter) |filter| {
                    if (filter.len >= 11) {
                        var match = true;
                        for (0..11) |i| {
                            if (entry.name[i] != filter[i]) {
                                match = false;
                                break;
                            }
                        }
                        if (match) {
                            if (out) |o| o.* = entry;
                            return true;
                        }
                    }
                    continue;
                }

                if (callback) |cb| cb(&entry);
            }
        }

        cluster = fatEntry(cluster);
    }

    // If we were searching and got here, not found
    return if (name_filter != null) false else true;
}


// Public API — mirrors fat12.zig so vfs.zig can call either driver

pub fn listRoot(callback: *const fn (entry: *const vfs.DirEntry) void) bool {
    return walkDir(root_cluster, null, null, callback);
}

pub fn findFile(name: []const u8, out: *vfs.DirEntry) bool {
    return walkDir(root_cluster, name, out, null);
}

pub fn readFile(start_cluster: u16, size: u32, buf: [*]u8, buf_size: u32) bool {
    var cluster: u32 = start_cluster;
    var written: u32 = 0;
    const to_read = @min(size, buf_size);

    while (!isEOC(cluster) and !isFree(cluster) and written < to_read) {
        const lba = clusterToLba(cluster);
        for (0..sec_per_clus) |si| {
            if (written >= to_read) break;
            var sec: [ata.SECTOR_SIZE]u8 = undefined;
            if (!ata.readSector(lba + @as(u32, @intCast(si)), &sec)) return false;
            const remaining = to_read - written;
            const copy_len  = @min(ata.SECTOR_SIZE, @as(usize, @intCast(remaining)));
            for (0..copy_len) |b| buf[written + b] = sec[b];
            written += @intCast(copy_len);
        }
        cluster = fatEntry(cluster);
    }
    return true;
}
