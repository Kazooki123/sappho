// =============================================================================
// kernel/drivers/ata.zig — ATA PIO Mode Disk Driver (i386)
// =============================================================================
// ATA PIO (Programmed I/O) is the simplest way to read from a disk.
// No DMA, no IRQs needed — we just poll the status register and read
// data directly from I/O ports. Slow, but dead simple and perfect for
// a legacy kernel reading a small FAT12 volume.
//
// Layout (Primary ATA bus):
//   I/O base: 0x1F0   Control: 0x3F6
//
// Supports:
//   - LBA28 sector reads (up to 128GB, more than enough)
//   - Single sector and multi-sector reads
//   - Drive detection (is a disk even there?)
// =============================================================================

const io = @import("io.zig");

// ==============================
// ATA I/O port map (Primary bus)
// ==============================
const ATA_PRIMARY_BASE    = 0x1F0;
const ATA_PRIMARY_CTRL    = 0x3F6;

const REG_DATA            = ATA_PRIMARY_BASE + 0; // 16-bit data port
const REG_ERROR           = ATA_PRIMARY_BASE + 1; // read: error info
const REG_SECTOR_COUNT    = ATA_PRIMARY_BASE + 2; // sectors to read/write
const REG_LBA_LOW         = ATA_PRIMARY_BASE + 3; // LBA bits 0-7
const REG_LBA_MID         = ATA_PRIMARY_BASE + 4; // LBA bits 8-15
const REG_LBA_HIGH        = ATA_PRIMARY_BASE + 5; // LBA bits 16-23
const REG_DRIVE_HEAD      = ATA_PRIMARY_BASE + 6; // drive select + LBA bits 24-27
const REG_STATUS          = ATA_PRIMARY_BASE + 7; // read: status
const REG_COMMAND         = ATA_PRIMARY_BASE + 7; // write: command

// ATA status register bits
const STATUS_ERR  = 0x01; // Error occurred
const STATUS_DRQ  = 0x08; // Data Request — ready to transfer
const STATUS_SRV  = 0x10; // Overlapped mode service request
const STATUS_DF   = 0x20; // Drive fault
const STATUS_RDY  = 0x40; // Drive ready
const STATUS_BSY  = 0x80; // Busy — do not send commands

// ATA commands
const CMD_READ_SECTORS    = 0x20; // Read sectors with retry (LBA28)
const CMD_IDENTIFY        = 0xEC; // Identify drive

// Drive select: master = 0xE0, slave = 0xF0 (LBA mode, bit 6 set)
const DRIVE_MASTER        = 0xE0;
const DRIVE_SLAVE         = 0xF0;

// Sector size in bytes (always 512 for ATA)
pub const SECTOR_SIZE: usize = 512;

// ================
// Internal helpers
// ================

/// Read the ATA status register (8-bit)
inline fn status() u8 {
    return io.inb(REG_STATUS);
}

/// Waste ~100ns by reading the alternate status register 4 times.
/// Required after sending a command to let the drive set BSY.
inline fn ioDelay() void {
    _ = io.inb(ATA_PRIMARY_CTRL);
    _ = io.inb(ATA_PRIMARY_CTRL);
    _ = io.inb(ATA_PRIMARY_CTRL);
    _ = io.inb(ATA_PRIMARY_CTRL);
}

/// Spin until BSY clears. Returns false on timeout.
fn waitReady() bool {
    var tries: u32 = 0;
    while (tries < 100_000) : (tries += 1) {
        const s = status();
        if ((s & STATUS_BSY) == 0) return true;
    }
    return false; // timeout
}

/// Spin until DRQ sets (data ready to read) or ERR/DF fires.
/// Returns false on error or timeout.
fn waitDRQ() bool {
    var tries: u32 = 0;
    while (tries < 100_000) : (tries += 1) {
        const s = status();
        if ((s & (STATUS_ERR | STATUS_DF)) != 0) return false; // drive error
        if ((s & STATUS_DRQ) != 0) return true;  // ready
    }
    return false; // timeout
}

// ==========
// Public API
// ==========

/// Detect whether the primary master ATA drive exists.
/// Strategy: try IDENTIFY first, fall back to just reading sector 0.
/// QEMU is quirky — some versions fail IDENTIFY but read fine.
pub fn detect() bool {
    // Select primary master (LBA mode)
    io.outb(REG_DRIVE_HEAD, DRIVE_MASTER);
    ioDelay();

    // If status register is 0xFF, no drive on this bus at all
    if (status() == 0xFF) return false;

    // Try IDENTIFY
    io.outb(REG_COMMAND, CMD_IDENTIFY);
    ioDelay();

    const s = status();
    if (s != 0) {
        // Something responded — wait for BSY to clear
        if (waitReady()) {
            // Drain identify data if DRQ is set (don't check mid/high —
            // QEMU sometimes returns non-zero there for valid ATA drives)
            if ((status() & STATUS_DRQ) != 0) {
                for (0..256) |_| _ = io.inw(REG_DATA);
            }
            // Confirm with an actual sector read
            var probe: [SECTOR_SIZE]u8 = undefined;
            return readSector(0, &probe);
        }
    }

    // IDENTIFY failed — try a raw sector 0 read as last resort
    // If we can read sector 0 we have a working disk
    var probe: [SECTOR_SIZE]u8 = undefined;
    return readSector(0, &probe);
}

/// Read `count` sectors starting at LBA `lba` into `buf`.
/// `buf` must be at least count * 512 bytes.
/// Returns true on success.
pub fn readSectors(lba: u32, count: u8, buf: [*]u8) bool {
    if (count == 0) return true;

    // Wait for drive to be free
    if (!waitReady()) return false;

    // LBA28 setup:
    //   REG_DRIVE_HEAD[7:5] = 0b111 (LBA mode) | drive 0
    //   REG_DRIVE_HEAD[3:0] = LBA bits 24-27
    io.outb(REG_DRIVE_HEAD,   DRIVE_MASTER | @as(u8, @truncate((lba >> 24) & 0x0F)));
    io.outb(REG_SECTOR_COUNT, count);
    io.outb(REG_LBA_LOW,      @truncate(lba & 0xFF));
    io.outb(REG_LBA_MID,      @truncate((lba >> 8)  & 0xFF));
    io.outb(REG_LBA_HIGH,     @truncate((lba >> 16) & 0xFF));
    io.outb(REG_COMMAND,      CMD_READ_SECTORS);

    // Read each sector
    var sector: usize = 0;
    while (sector < count) : (sector += 1) {
        ioDelay();

        if (!waitDRQ()) return false;

        // Read 256 words (512 bytes) from the data port
        const base = sector * SECTOR_SIZE;
        var word: usize = 0;
        while (word < 256) : (word += 1) {
            const data = io.inw(REG_DATA);
            buf[base + word * 2]     = @truncate(data & 0xFF);
            buf[base + word * 2 + 1] = @truncate((data >> 8) & 0xFF);
        }
    }

    return true;
}

/// Convenience: read exactly one sector into a 512-byte buffer
pub fn readSector(lba: u32, buf: *[SECTOR_SIZE]u8) bool {
    return readSectors(lba, 1, buf);
}

// =========
// Write API
// =========

const CMD_WRITE_SECTORS = 0x30;


pub fn writeSectors(lba: u32, count: u8, buf: [*]const u8) bool {
    if (count == 0) return true;
    if (!waitReady()) return false;

    io.outb(REG_DRIVE_HEAD,   DRIVE_MASTER | @as(u8, @truncate((lba >> 24) & 0x0F)));
    io.outb(REG_SECTOR_COUNT, count);
    io.outb(REG_LBA_LOW,      @truncate(lba & 0xFF));
    io.outb(REG_LBA_MID,      @truncate((lba >> 8)  & 0xFF));
    io.outb(REG_LBA_HIGH,     @truncate((lba >> 16) & 0xFF));
    io.outb(REG_COMMAND,      CMD_WRITE_SECTORS);

    var sector: usize = 0;
    while (sector < count) : (sector += 1) {
        ioDelay();
        if (!waitDRQ()) return false;

        const base = sector * SECTOR_SIZE;
        var word: usize = 0;
        while (word < 256) : (word += 1) {
            const lo: u16 = buf[base + word * 2];
            const hi: u16 = buf[base + word * 2 + 1];
            io.outw(REG_DATA, lo | (hi << 8));
        }
    }

    // Flush write cache — commit to disk
    io.outb(REG_COMMAND, 0xE7);
    if (!waitReady()) return false;

    return true;
}

pub fn writeSector(lba: u32, buf: *const [SECTOR_SIZE]u8) bool {
    return writeSectors(lba, 1, buf);
}
