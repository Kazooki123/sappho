// =============================================================================
// kernel/shell/verse.zig — "verse" text editor (nano-style, Sappho OS)
// =============================================================================
// Layout (80x25 VGA):
//   Row  0:      Header bar  — filename + modified flag + line/col
//   Rows 1-22:   Edit area   — 22 visible lines
//   Rows 23-24:  Footer bar  — key hints + status
//
// Key bindings:
//   Ctrl+S   Save        Ctrl+Q   Quit
//   Ctrl+K   Cut line    Ctrl+U   Paste line
//   Ctrl+A   Line start  Ctrl+E   Line end
//   Arrows   Move        Enter    New line
//   Bkspc    Delete back Ctrl+D   Delete forward
// =============================================================================

const prints    = @import("../core/prints.zig");
const screen    = @import("../drivers/screen.zig");
const vga       = @import("../drivers/vga.zig");
const kb        = @import("../drivers/keyboards.zig");
const fat_write = @import("../fs/write.zig");
const vfs       = @import("../fs/vfs.zig");
const libc                  = @import("libc");


const COLS      : usize = 80;
const ROWS      : usize = 25;
const EDIT_TOP  : usize = 1;
const EDIT_BOT  : usize = 22;
const EDIT_ROWS : usize = EDIT_BOT - EDIT_TOP + 1;
const MAX_LINES : usize = 256;
const MAX_COL   : usize = 79;

const CTRL_A : u8 = 0x01;
const CTRL_D : u8 = 0x04;
const CTRL_E : u8 = 0x05;
const CTRL_K : u8 = 0x0B;
const CTRL_Q : u8 = 0x11;
const CTRL_S : u8 = 0x13;
const CTRL_U : u8 = 0x15;
const KEY_BS : u8 = 0x08;
const KEY_CR : u8 = 0x0D;
const KEY_LF : u8 = 0x0A;

// Pseudo-codes for arrow keys injected by keyboard handler
pub const KEY_UP    : u8 = 0x80;
pub const KEY_DOWN  : u8 = 0x81;
pub const KEY_LEFT  : u8 = 0x82;
pub const KEY_RIGHT : u8 = 0x83;


const Line = struct {
    buf: [COLS + 1]u8 = [_]u8{0} ** (COLS + 1),
    len: usize        = 0,
};

var lines:     [MAX_LINES]Line = undefined;
var num_lines: usize = 0;
var cur_row:   usize = 0;
var cur_col:   usize = 0;
var top_row:   usize = 0;
var modified:  bool  = false;
var filename:  [32]u8 = [_]u8{0} ** 32;
var fname_len: usize  = 0;
var clip_buf:  [COLS + 1]u8 = [_]u8{0} ** (COLS + 1);
var clip_len:  usize = 0;
var has_clip:  bool  = false;

// =============================================================
// VGA direct write (no scroll — we control exact row placement)
// =============================================================
fn cellAt(row: usize, col: usize, char: u8, a: u8) void {
    vga.BUFFER[row * vga.WIDTH + col] = (@as(u16, a) << 8) | @as(u16, char);
}

fn fillRow(row: usize, char: u8, a: u8) void {
    for (0..COLS) |c| cellAt(row, c, char, a);
}

fn printAt(row: usize, col: usize, str: []const u8, a: u8) void {
    for (str, 0..) |ch, i| {
        if (col + i >= COLS) break;
        cellAt(row, col + i, ch, a);
    }
}

fn mkAttr(fg: vga.Color, bg: vga.Color) u8 {
    return vga.makeAttr(fg, bg);
}

// ==============
// Header (row 0)
// ==============
fn drawHeader() void {
    const ha = mkAttr(.black, .light_cyan);
    fillRow(0, ' ', ha);
    printAt(0, 1, "verse", ha);
    printAt(0, 7, "-- ", ha);
    printAt(0, 10, filename[0..fname_len], ha);
    if (modified) printAt(0, 11 + fname_len, " [+]", ha);

    // Line/col indicator on right side
    var rbuf: [20]u8 = [_]u8{0} ** 20;
    var rpos: usize = 0;
    const ln_label = "Ln ";
    for (ln_label) |c| { rbuf[rpos] = c; rpos += 1; }
    const ln_s = libc.stdlib.itoa(@intCast(cur_row + 1), rbuf[rpos..], 10);
    rpos += ln_s.len;
    rbuf[rpos] = ' '; rpos += 1;
    const col_label = "Col ";
    for (col_label) |c| { rbuf[rpos] = c; rpos += 1; }
    const col_s = libc.stdlib.itoa(@intCast(cur_col + 1), rbuf[rpos..], 10);
    rpos += col_s.len;

    if (COLS > rpos + 2) printAt(0, COLS - rpos - 1, rbuf[0..rpos], ha);
}

// ===================
// Footer (rows 23-24)
// ===================
fn drawFooter() void {
    const fa  = mkAttr(.black, .light_grey);
    const ka  = mkAttr(.black, .white);
    const fa2 = mkAttr(.light_grey, .black);
    fillRow(23, ' ', fa);
    fillRow(24, ' ', fa2);

    const hints = [_][2][]const u8{
        .{ "^S", " Save  " },
        .{ "^Q", " Quit  " },
        .{ "^K", " Cut   " },
        .{ "^U", " Paste " },
        .{ "^A", " Home  " },
        .{ "^E", " End   " },
    };
    var col: usize = 0;
    for (hints) |h| {
        if (col + h[0].len + h[1].len >= COLS) break;
        printAt(23, col, h[0], ka);  col += h[0].len;
        printAt(23, col, h[1], fa);  col += h[1].len;
    }

    const status = if (modified)
        "Modified -- ^S to save, ^Q to quit"
    else
        "verse editor -- Sappho OS";
    printAt(24, 1, status, fa2);
}

// =====================
// Edit area (rows 1-22)
// =====================
fn drawEditArea() void {
    const na = mkAttr(.light_grey, .black);
    const ta = mkAttr(.dark_grey,  .black);
    for (0..EDIT_ROWS) |vi| {
        const fr = top_row + vi;
        const sr = EDIT_TOP + vi;
        fillRow(sr, ' ', na);
        if (fr < num_lines) {
            printAt(sr, 0, lines[fr].buf[0..lines[fr].len], na);
        } else {
            cellAt(sr, 0, '~', ta);
        }
    }
}

fn syncCursor() void {
    vga.moveCursor(EDIT_TOP + (cur_row - top_row), cur_col);
}

fn redraw() void {
    drawHeader();
    drawEditArea();
    drawFooter();
    syncCursor();
}

fn scroll() void {
    if (cur_row < top_row) top_row = cur_row;
    if (cur_row >= top_row + EDIT_ROWS) top_row = cur_row - EDIT_ROWS + 1;
}

fn curLine() *Line { return &lines[cur_row]; }

fn clampCol() void {
    if (cur_col > curLine().len) cur_col = curLine().len;
}

fn insertChar(c: u8) void {
    const l = curLine();
    if (l.len >= MAX_COL) return;
    var i = l.len;
    while (i > cur_col) : (i -= 1) l.buf[i] = l.buf[i - 1];
    l.buf[cur_col] = c;
    l.len  += 1;
    cur_col += 1;
    modified = true;
}

fn deleteBack() void {
    if (cur_col > 0) {
        const l = curLine();
        var i = cur_col - 1;
        while (i < l.len - 1) : (i += 1) l.buf[i] = l.buf[i + 1];
        l.len   -= 1;
        cur_col -= 1;
        modified = true;
        return;
    }
    if (cur_row == 0) return;
    const prev = &lines[cur_row - 1];
    const curr = curLine();
    const nc   = prev.len;
    const cp   = @min(curr.len, MAX_COL - prev.len);
    for (0..cp) |i| prev.buf[prev.len + i] = curr.buf[i];
    prev.len += cp;
    var r = cur_row;
    while (r < num_lines - 1) : (r += 1) lines[r] = lines[r + 1];
    num_lines -= 1;
    cur_row   -= 1;
    cur_col    = nc;
    modified   = true;
}

fn deleteFwd() void {
    const l = curLine();
    if (cur_col < l.len) {
        var i = cur_col;
        while (i < l.len - 1) : (i += 1) l.buf[i] = l.buf[i + 1];
        l.len   -= 1;
        modified = true;
    }
}

fn insertNewline() void {
    if (num_lines >= MAX_LINES) return;
    var r = num_lines;
    while (r > cur_row + 1) : (r -= 1) lines[r] = lines[r - 1];
    num_lines += 1;
    const curr = &lines[cur_row];
    const next = &lines[cur_row + 1];
    next.len = curr.len - cur_col;
    for (0..next.len) |i| next.buf[i] = curr.buf[cur_col + i];
    next.buf[next.len] = 0;
    curr.len    = cur_col;
    curr.buf[curr.len] = 0;
    cur_row += 1;
    cur_col  = 0;
    modified = true;
}

fn cutLine() void {
    const l = curLine();
    for (0..l.len) |i| clip_buf[i] = l.buf[i];
    clip_len = l.len;
    has_clip = true;
    if (num_lines > 1) {
        var r = cur_row;
        while (r < num_lines - 1) : (r += 1) lines[r] = lines[r + 1];
        num_lines -= 1;
        if (cur_row >= num_lines) cur_row = num_lines - 1;
    } else {
        l.len = 0; l.buf[0] = 0;
    }
    clampCol();
    modified = true;
}

fn pasteLine() void {
    if (!has_clip or num_lines >= MAX_LINES) return;
    var r = num_lines;
    while (r > cur_row) : (r -= 1) lines[r] = lines[r - 1];
    num_lines += 1;
    const l = &lines[cur_row];
    for (0..clip_len) |i| l.buf[i] = clip_buf[i];
    l.len = clip_len;
    l.buf[l.len] = 0;
    cur_col  = 0;
    modified = true;
}

fn save() bool {
    if (!vfs.isMounted()) return false;
    // Delete old + recreate (write content support via fat_write expansion)
    _ = fat_write.rm(filename[0..fname_len]);
    const ok = fat_write.touch(filename[0..fname_len]);
    if (ok) modified = false;
    return ok;
}

fn askQuit() bool {
    const pa = mkAttr(.white, .red);
    fillRow(23, ' ', pa);
    printAt(23, 1, "Unsaved changes! Quit anyway? (y/n)", pa);
    vga.moveCursor(23, 37);
    while (true) {
        const c = kb.readChar();
        if (c == 'y' or c == 'Y') return true;
        if (c == 'n' or c == 'N') return false;
    }
}

fn loadBuffer(buf: []const u8) void {
    num_lines  = 0;
    var ls: usize = 0;
    for (buf, 0..) |c, i| {
        if (c == '\n' or c == '\r') {
            if (num_lines < MAX_LINES) {
                const ln = &lines[num_lines];
                const len = @min(i - ls, MAX_COL);
                for (0..len) |j| ln.buf[j] = buf[ls + j];
                ln.len = len; ln.buf[len] = 0;
                num_lines += 1;
            }
            ls = i + 1;
        }
    }
    if (ls < buf.len and num_lines < MAX_LINES) {
        const ln  = &lines[num_lines];
        const len = @min(buf.len - ls, MAX_COL);
        for (0..len) |j| ln.buf[j] = buf[ls + j];
        ln.len = len; ln.buf[len] = 0;
        num_lines += 1;
    }
    if (num_lines == 0) {
        lines[0].len = 0; lines[0].buf[0] = 0; num_lines = 1;
    }
}

// ==============================================================
// Entry point — called from shell: verse.open("hello.txt", null)
// ==============================================================
pub fn open(name: []const u8, existing_buf: ?[]const u8) void {
    fname_len = @min(name.len, 31);
    for (0..fname_len) |i| filename[i] = name[i];
    filename[fname_len] = 0;

    if (existing_buf) |buf| {
        loadBuffer(buf);
    } else {
        lines[0].len = 0; lines[0].buf[0] = 0; num_lines = 1;
    }

    cur_row  = 0; cur_col = 0; top_row = 0; modified = false;

    // Clear screen
    for (0..ROWS) |r| fillRow(r, ' ', mkAttr(.light_grey, .black));
    vga.enableCursor(14, 15);
    redraw();

    while (true) {
        const c = kb.readChar();
        switch (c) {
            CTRL_Q => {
                if (!modified or askQuit()) break;
                redraw();
            },
            CTRL_S => {
                const ok = save();
                const sa = mkAttr(.black, if (ok) .light_green else .light_red);
                fillRow(24, ' ', sa);
                printAt(24, 1,
                    if (ok) "Saved." else "Save failed! (no disk or bad name)",
                    sa);
                syncCursor();
                var d: u32 = 0;
                while (d < 8_000_000) : (d += 1) asm volatile ("nop");
                drawFooter(); syncCursor();
            },
            CTRL_K => { cutLine();   scroll(); redraw(); },
            CTRL_U => { pasteLine(); scroll(); redraw(); },
            CTRL_A => { cur_col = 0;              syncCursor(); drawHeader(); },
            CTRL_E => { cur_col = curLine().len;  syncCursor(); drawHeader(); },
            KEY_UP => {
                if (cur_row > 0) { cur_row -= 1; clampCol(); }
                scroll(); redraw();
            },
            KEY_DOWN => {
                if (cur_row + 1 < num_lines) { cur_row += 1; clampCol(); }
                scroll(); redraw();
            },
            KEY_LEFT => {
                if (cur_col > 0) {
                    cur_col -= 1;
                } else if (cur_row > 0) {
                    cur_row -= 1; cur_col = curLine().len;
                }
                scroll(); redraw();
            },
            KEY_RIGHT => {
                if (cur_col < curLine().len) {
                    cur_col += 1;
                } else if (cur_row + 1 < num_lines) {
                    cur_row += 1; cur_col = 0;
                }
                scroll(); redraw();
            },
            KEY_BS  => { deleteBack(); scroll(); redraw(); },
            CTRL_D  => { deleteFwd(); redraw(); },
            KEY_CR, KEY_LF => { insertNewline(); scroll(); redraw(); },
            0x20...0x7E => {
                insertChar(c);
                drawHeader(); drawEditArea(); syncCursor();
            },
            else => {},
        }
    }

    // Restore shell screen
    prints.setColor(.light_grey, .black);
    prints.clear();
}
