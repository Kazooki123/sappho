// =============================================================================
// kernel/drivers/keyboard.zig — PS/2 Keyboard Driver (IRQ1, i386)
// =============================================================================
// Converts set-1 scancodes → ASCII, stores keystrokes in a circular buffer.
// Register keyboard_irq_handler with IRQ 1 from interrupts.zig.
// =============================================================================

const io        = @import("io.zig");
const interrupts = @import("../core/interrupts.zig");

const KB_DATA_PORT = 0x60;

// ====================================================
// Scancode → ASCII table (US QWERTY, set 1, unshifted)
// Index = scancode, value = ASCII (0 = no mapping)
// ====================================================
const scancode_table = [128]u8{
    0,   27,  '1', '2', '3', '4', '5', '6', '7', '8',  // 0x00–0x09
    '9', '0', '-', '=', '\x08', '\t',                    // 0x0A–0x0F (BS, TAB)
    'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p',  // 0x10–0x19
    '[', ']', '\n', 0,                                    // 0x1A–0x1D (Enter, Ctrl)
    'a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', ';',  // 0x1E–0x27
    '\'', '`', 0,  '\\',                                  // 0x28–0x2B (LShift)
    'z', 'x', 'c', 'v', 'b', 'n', 'm', ',', '.', '/',  // 0x2C–0x35
    0,   '*', 0,   ' ',                                   // 0x36–0x39 (RShift, *, Alt, Space)
    // 0x3A–0x7F: function keys, numpad, etc. — all unmapped for now
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
};

const scancode_table_shifted = [128]u8{
    0,   27,  '!', '@', '#', '$', '%', '^', '&', '*',
    '(', ')', '_', '+', '\x08', '\t',
    'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P',
    '{', '}', '\n', 0,
    'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ':',
    '"', '~', 0,  '|',
    'Z', 'X', 'C', 'V', 'B', 'N', 'M', '<', '>', '?',
    0,   '*', 0,   ' ',
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
};

// ========================
// Circular keyboard buffer
// ========================
const BUF_SIZE = 256;

var buf:       [BUF_SIZE]u8 = undefined;
var buf_head:  usize = 0;  // next write position
var buf_tail:  usize = 0;  // next read  position

var shift_held: bool = false;
var caps_lock:  bool = false;

fn bufPush(c: u8) void {
    const next = (buf_head + 1) % BUF_SIZE;
    if (next == buf_tail) return;  // buffer full, drop keystroke
    buf[buf_head] = c;
    buf_head = next;
}

/// Read one character from the keyboard buffer. Returns null if empty.
pub fn getChar() ?u8 {
    if (buf_tail == buf_head) return null;
    const c = buf[buf_tail];
    buf_tail = (buf_tail + 1) % BUF_SIZE;
    return c;
}

/// Block until a character is available
pub fn readChar() u8 {
    while (true) {
        if (getChar()) |c| return c;
        asm volatile ("hlt");  // wait for next interrupt, saves CPU
    }
}


const SC_UP    : u8 = 0x48;
const SC_DOWN  : u8 = 0x50;
const SC_LEFT  : u8 = 0x4B;
const SC_RIGHT : u8 = 0x4D;
const SC_DEL   : u8 = 0x53;

// Pseudo-codes injected into the buffer for special keys
// Must match verse.zig KEY_* constants
const PSEUDO_UP    : u8 = 0x80;
const PSEUDO_DOWN  : u8 = 0x81;
const PSEUDO_LEFT  : u8 = 0x82;
const PSEUDO_RIGHT : u8 = 0x83;
const PSEUDO_DEL   : u8 = 0x84;

// =============================================================
// IRQ1 handler — called by irq_common_handler in interrupts.zig
// =============================================================
pub fn handler() void {
    const scancode = io.inb(KB_DATA_PORT);
    const released = (scancode & 0x80) != 0;
    const code     = scancode & 0x7F;

    // Track shift keys (scancodes 0x2A = LShift, 0x36 = RShift)
    if (code == 0x2A or code == 0x36) {
        shift_held = !released;
        return;
    }

    // Caps Lock toggle on press only
    if (code == 0x3A and !released) {
        caps_lock = !caps_lock;
        return;
    }

    // Ignore key releases for everything else
    if (released) return;

    switch (code) {
        SC_UP    => { bufPush(PSEUDO_UP);    return; },
        SC_DOWN  => { bufPush(PSEUDO_DOWN);  return; },
        SC_LEFT  => { bufPush(PSEUDO_LEFT);  return; },
        SC_RIGHT => { bufPush(PSEUDO_RIGHT); return; },
        SC_DEL   => { bufPush(PSEUDO_DEL);   return; },
        else     => {},
    }

    // Translate scancode → ASCII
    if (code >= 128) return;

    const use_upper = shift_held != caps_lock;  // XOR: shift toggles caps
    const ascii = if (use_upper) scancode_table_shifted[code] else scancode_table[code];

    if (ascii != 0) bufPush(ascii);
}

// =============================
// Install — register with IRQ 1
// =============================
pub fn install() void {
    interrupts.registerIrq(1, handler);
}
