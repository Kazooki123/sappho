const io = @import("io.zig");

// PIT Channel 2 is connected to the PC Speaker.
const PIT_CH2_PORT   = 0x42;
const PIT_CMD_PORT   = 0x43;
const SPEAKER_PORT   = 0x61;
const INTERNAL_FREQ  = 1193182;


pub const Note = struct {
    pub const C4  : u32 = 262;
    pub const D4  : u32 = 294;
    pub const E4  : u32 = 330;
    pub const F4  : u32 = 349;
    pub const G4  : u32 = 392;
    pub const A4  : u32 = 440;
    pub const B4  : u32 = 494;
    pub const C5  : u32 = 523;

    // Classic beep frequencies
    pub const BEEP_LOW  : u32 = 440;
    pub const BEEP_MID  : u32 = 880;
    pub const BEEP_HIGH : u32 = 1760;
    pub const ERROR     : u32 = 200;   // low buzz
    pub const CONFIRM   : u32 = 1000;  // mid beep
};

pub fn play(frequency: u32) void {
    if (frequency == 0) return;

    const divisor = @as(u16, @truncate(INTERNAL_FREQ / frequency));

    // Command PIT Channel 2: square wave, mode 3, binary
    io.outb(PIT_CMD_PORT, 0xB6);

    // Divisor: low byte then high byte
    io.outb(PIT_CH2_PORT, @as(u8, @truncate(divisor)));
    io.outb(PIT_CH2_PORT, @as(u8, @truncate(divisor >> 8)));

    // Enable speaker (bits 0 and 1 of port 0x61)
    const tmp = io.inb(SPEAKER_PORT);
    if (tmp & 3 != 3) {
        io.outb(SPEAKER_PORT, tmp | 3);
    }
}

pub fn stop() void {
    const tmp = io.inb(SPEAKER_PORT) & 0xFC;
    io.outb(SPEAKER_PORT, tmp);
}

// ~roughly calibrated for i386 QEMU — adjust multiplier for real hardware
fn delay(ms: u32) void {
    var i: u32 = 0;
    while (i < ms) : (i += 1) {
        var j: u32 = 0;
        while (j < 100000) : (j += 1) {
            asm volatile ("nop");
        }
    }
}

pub fn beep(frequency: u32, ms: u32) void {
    play(frequency);
    delay(ms);
    stop();
}

pub fn bootChime() void {
    beep(Note.E4, 80);
    delay(20);
    beep(Note.G4, 80);
    delay(20);
    beep(Note.C5, 120);
}

pub fn errorBuzz() void {
    beep(Note.ERROR, 150);
}

pub fn confirmBeep() void {
    beep(Note.CONFIRM, 60);
}
