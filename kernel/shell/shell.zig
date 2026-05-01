// =============================================================================
// kernel/shell/shell.zig — Interactive kernel shell (Sappho OS)
// =============================================================================
// 
// Built-in commands:
//   help    — list commands
//   clear   — clear the screen
//   echo    — echo arguments back
//   mem     — print heap statistics
//   halt    — halt the CPU
// =============================================================================

const prints  = @import("../core/prints.zig");
const dbg     = @import("../core/debug.zig");
const vfs     = @import("../fs/vfs.zig");
const user    = @import("../user.zig");
const kb      = @import("../drivers/keyboards.zig");
const memory  = @import("../mem/memory.zig");
const screen  = @import("../drivers/screen.zig");
const vga     = @import("../drivers/vga.zig");

// ===========
// Line buffer
// ===========
const MAX_LINE = 256;
var line_buf: [MAX_LINE]u8 = undefined;
var line_len: usize = 0;

// ======
// Prompt
// ======
fn drawPrompt() void {
    prints.setColor(.light_green, .black);
    prints.print(user.currentUsername());
    prints.setColor(.light_grey, .black);
    prints.print("@sappho");
    if (user.isRoot()) {
        prints.setColor(.light_red, .black);
        prints.print("# ");
    } else {
        prints.setColor(.light_cyan, .black);
        prints.print("> ");
    }
    prints.setColor(.light_grey, .black);
}

// ==========================================
// Read one line from keyboard into line_buf
// Handles: printable chars, backspace, Enter
// ==========================================
fn readLine() []const u8 {
    line_len = 0;

    while (true) {
        const c = kb.readChar();

        switch (c) {
            '\n', '\r' => {
                prints.putChar('\n');
                break;
            },
            0x08 => { // Backspace
                if (line_len > 0) {
                    line_len -= 1;
                    prints.putChar(0x08);
                }
            },
            0x20...0x7E => {
                if (line_len < MAX_LINE - 1) {
                    line_buf[line_len] = c;
                    line_len += 1;
                    prints.putChar(c);
                }
            },
            else => {},
        }
    }

    return line_buf[0..line_len];
}

// =======================================
// String helpers (no std in freestanding)
// =======================================
fn strEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (x != y) return false;
    return true;
}

/// Returns the first word and the remainder (trimmed of leading spaces)
fn splitFirst(input: []const u8) struct { cmd: []const u8, rest: []const u8 } {
    var i: usize = 0;

    while (i < input.len and input[i] == ' ') i += 1;
    const start = i;

    while (i < input.len and input[i] != ' ') i += 1;
    const cmd = input[start..i];

    while (i < input.len and input[i] == ' ') i += 1;
    return .{ .cmd = cmd, .rest = input[i..] };
}

// =========================
// Built-in command handlers
// =========================
fn cmdHelp() void {
    prints.setColor(.yellow, .black);
    prints.println("Sappho OS — available commands:");
    prints.setColor(.light_grey, .black);
    prints.println("  help    show this message");
    prints.println("  clear   clear the screen");
    prints.println("  echo    echo arguments to screen");
    prints.println("  mem     show heap memory statistics");
    prints.println("  halt    halt the CPU");
    prints.println("  ls      list files on disk");
    prints.println("  cat     print file contents  (cat HELLO   TXT)");
    prints.println("  whoami  show current user");
    prints.println("  logout  log out and return to login prompt");
}

fn cmdClear() void {
    prints.setColor(.light_grey, .black);
    prints.clear();
}

fn cmdEcho(args: []const u8) void {
    prints.println(args);
}

fn cmdMem() void {
    prints.setColor(.light_cyan, .black);
    prints.println("Memory statistics:");
    prints.setColor(.light_grey, .black);
    memory.printStats();
}

fn cmdHalt() void {
    if (!user.hasPermission(user.Perm.ROOT)) {
        prints.setColor(.light_red, .black);
        prints.println("Permission denied. Only root can halt.");
        prints.setColor(.light_grey, .black);
        return;
    }
    prints.setColor(.light_red, .black);
    prints.println("Halting CPU. Goodbye.");
    while (true) {
        asm volatile ("cli");
        asm volatile ("hlt");
    }
}

fn cmdWhoami() void {
    prints.setColor(.light_green, .black);
    prints.print(user.currentUsername());
    prints.setColor(.light_grey, .black);
    if (user.isRoot()) {
        prints.println(" (root)");
    } else {
        prints.println("");
    }
}

fn cmdLogout() void {
    prints.setColor(.yellow, .black);
    prints.println("Logging out...");
    prints.setColor(.light_grey, .black);
    user.logout();
    
    user.loginPrompt();
}

fn lsCallback(entry: *const vfs.DirEntry) void {
    var name_buf: [16]u8 = undefined;
    const len = vfs.formatName(entry, &name_buf);
    prints.setColor(if (entry.kind == .dir) .light_cyan else .light_grey, .black);
    prints.print(name_buf[0..len]);
    if (entry.kind == .dir) {
        prints.print("/");
    } else {
        // Pad and show size
        var pad: usize = 14 -| len;
        while (pad > 0) : (pad -= 1) prints.putChar(' ');
        prints.printDec(entry.size);
        prints.print(" B");
    }
    prints.putChar(' ');
    prints.setColor(.light_grey, .black);
}

fn cmdLs() void {
    if (!vfs.isMounted()) {
        prints.setColor(.light_red, .black);
        prints.println("No filesystem mounted.");
        prints.setColor(.light_grey, .black);
        return;
    }
    prints.setColor(.yellow, .black);
    prints.println("Root directory:");
    prints.setColor(.light_grey, .black);
    _ = vfs.ls(lsCallback);
}

// File read buffer — 32KB max for cat
var cat_buf: [32 * 1024]u8 = undefined;

fn cmdCat(args: []const u8) void {
    if (args.len < 11) {
        prints.setColor(.light_red, .black);
        prints.println("Usage: cat NAME    EXT  (11 chars, space-padded, no dot)");
        prints.setColor(.light_grey, .black);
        return;
    }
    const handle = vfs.open(args[0..11]) orelse {
        prints.setColor(.light_red, .black);
        prints.println("File not found.");
        prints.setColor(.light_grey, .black);
        return;
    };
    defer vfs.close(handle);
    const bytes = vfs.read(handle, &cat_buf, cat_buf.len);
    if (bytes == 0) {
        prints.println("(empty or unreadable)");
        return;
    }
    prints.print(cat_buf[0..bytes]);
    prints.putChar(' ');
}

fn cmdUnknown(cmd: []const u8) void {
    prints.setColor(.light_red, .black);
    prints.print("unknown command: ");
    prints.println(cmd);
    prints.setColor(.light_grey, .black);
    prints.println("type 'help' for a list of commands.");
}

// ========
// Dispatch
// ========
fn dispatch(input: []const u8) void {
    // Ignore blank lines
    if (input.len == 0) return;

    const parsed = splitFirst(input);
    const cmd    = parsed.cmd;
    const args   = parsed.rest;

    if (strEql(cmd, "help"))       cmdHelp()
    else if (strEql(cmd, "clear")) cmdClear()
    else if (strEql(cmd, "echo"))  cmdEcho(args)
    else if (strEql(cmd, "mem"))   cmdMem()
    else if (strEql(cmd, "halt"))  cmdHalt()
    else if (strEql(cmd, "ls"))    cmdLs()
    else if (strEql(cmd, "cat"))    cmdCat(args)
    else if (strEql(cmd, "whoami")) cmdWhoami()
    else if (strEql(cmd, "logout")) cmdLogout()
    else                           cmdUnknown(cmd);
}

// ============
// Shell banner
// ============
fn banner() void {
    prints.setColor(.light_mag, .black);
    prints.println("================================================================================");
    prints.println("         Sappho OS  //  type 'help' for available commands");
    prints.println("================================================================================");
    prints.setColor(.light_grey, .black);
    prints.print("\n");
}

// ======================================================
// run — entry point, called from main.zig, never returns
// ======================================================
pub fn run() noreturn {
    dbg.checkpoint(0x08);   // CP:08 — shell run() entered
    banner();
    dbg.checkpoint(0x09);   // CP:09 — banner drawn
    drawPrompt();
    dbg.checkpoint(0x0A);   // CP:0A — prompt drawn, about to hlt in readLine
    while (true) {
        const input = readLine();
        dbg.checkpoint(0x0B); // CP:0B — got a line back from keyboard
        dispatch(input);
        drawPrompt();
    }
}
