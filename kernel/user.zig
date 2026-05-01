// =============================================================================
// kernel/user.zig — User session layer (Sappho OS)
// =============================================================================
// Provides a lightweight user identity system that runs entirely in ring 0.
// No syscalls or paging required — this is a session layer, not Unix users.
//
// Features:
//   - Static user table (up to MAX_USERS)
//   - Password hashing via djb2 (no plaintext storage)
//   - Permission flags: root / guest
//   - Active session tracking (one user logged in at a time)
//   - Shell integration: prompt shows "username@sappho> "
// =============================================================================

const prints = @import("core/prints.zig");
const screen  = @import("drivers/screen.zig");
const kb      = @import("drivers/keyboards.zig");

// ================
// Permission flags
// ================
pub const Perm = struct {
    pub const NONE  : u8 = 0x00;
    pub const GUEST : u8 = 0x01;  // read-only shell, no halt
    pub const USER  : u8 = 0x03;  // guest + file access
    pub const ROOT  : u8 = 0xFF;  // all permissions
};

// ===========
// User record
// ===========
pub const User = struct {
    username:  [32]u8,
    pass_hash: u32,     // djb2 hash of password
    perms:     u8,
    active:    bool,
};

// =============================================================
// djb2 hash — fast, simple, good enough for a kernel user table
// =============================================================
fn djb2(str: []const u8) u32 {
    var hash: u32 = 5381;
    for (str) |c| {
        hash = ((hash << 5) +% hash) +% @as(u32, c);
    }
    return hash;
}

// ===================================
// User table — static, no heap needed
// ===================================
pub const MAX_USERS = 8;
var users: [MAX_USERS]User = init: {
    var table: [MAX_USERS]User = undefined;
    for (&table) |*u| {
        u.active    = false;
        u.perms     = Perm.NONE;
        u.pass_hash = 0;
        for (&u.username) |*c| c.* = 0;
    }
    break :init table;
};

var user_count: usize = 0;

// ==================================
// Session — currently logged-in user
// ==================================
var current_user: ?*User = null;

// ==================================
// Init — seed the default user table
// Called once from main.zig
// ==================================
pub fn init() void {
    addUser("root",  "root",  Perm.ROOT)  catch {};
    addUser("guest", "guest", Perm.GUEST) catch {};
}

// =======================
// Add a user to the table
// =======================
pub const UserError = error { TableFull, NameTooLong };

pub fn addUser(username: []const u8, password: []const u8, perms: u8) UserError!void {
    if (user_count >= MAX_USERS)   return UserError.TableFull;
    if (username.len > 31)         return UserError.NameTooLong;

    var u = &users[user_count];
    for (&u.username) |*c| c.* = 0;
    for (username, 0..) |c, i| u.username[i] = c;
    u.pass_hash = djb2(password);
    u.perms     = perms;
    u.active    = true;
    user_count += 1;
}

// ==========================================================
// Login — returns true and sets session if credentials match
// ==========================================================
pub fn login(username: []const u8, password: []const u8) bool {
    const hash = djb2(password);

    for (users[0..user_count]) |*u| {
        if (!u.active) continue;

        // Compare username
        var name_len: usize = 0;
        while (name_len < 31 and u.username[name_len] != 0) name_len += 1;
        if (name_len != username.len) continue;

        var match = true;
        for (username, 0..) |c, i| {
            if (u.username[i] != c) { match = false; break; }
        }
        if (!match) continue;

        // Compare hash
        if (u.pass_hash != hash) return false;

        current_user = u;
        return true;
    }
    return false;
}

pub fn logout() void {
    current_user = null;
}

// ===============
// Session queries
// ===============
pub fn isLoggedIn() bool {
    return current_user != null;
}

pub fn currentUsername() []const u8 {
    if (current_user) |u| {
        var len: usize = 0;
        while (len < 31 and u.username[len] != 0) len += 1;
        return u.username[0..len];
    }
    return "?";
}

pub fn hasPermission(perm: u8) bool {
    const u = current_user orelse return false;
    return (u.perms & perm) == perm;
}

pub fn isRoot() bool {
    return hasPermission(Perm.ROOT);
}

// ==========================================================================
// Login prompt — called from shell before run()
// Blocks until valid credentials entered. Max 3 attempts then guest session.
// ==========================================================================
pub fn loginPrompt() void {
    prints.setColor(.light_cyan, .black);
    prints.println("================================================================================");
    prints.println("                        Welcome to Sappho OS");
    prints.println("================================================================================");
    prints.setColor(.light_grey, .black);

    var attempts: u8 = 0;
    while (attempts < 3) : (attempts += 1) {
        prints.setColor(.light_green, .black);
        prints.print("login: ");
        prints.setColor(.light_grey, .black);
        var uname_buf: [32]u8 = undefined;
        const uname = readLine(&uname_buf);

        prints.setColor(.light_green, .black);
        prints.print("password: ");
        prints.setColor(.light_grey, .black);
        var pass_buf: [64]u8 = undefined;
        const pass = readLineNoEcho(&pass_buf);
        prints.putChar('\n');

        if (login(uname, pass)) {
            prints.setColor(.light_green, .black);
            prints.print("Welcome, ");
            prints.print(currentUsername());
            if (isRoot()) prints.print(" (root)");
            prints.println("!");
            prints.setColor(.light_grey, .black);
            return;
        }

        prints.setColor(.light_red, .black);
        prints.println("Login incorrect.");
        prints.setColor(.light_grey, .black);
    }

    prints.setColor(.yellow, .black);
    prints.println("Too many attempts. Logging in as guest.");
    prints.setColor(.light_grey, .black);
    _ = login("guest", "guest");
}

// =======================================================================
// Internal line readers (duplicated from shell to avoid circular imports)
// =======================================================================
fn readLine(buf: []u8) []const u8 {
    var len: usize = 0;
    while (true) {
        const c = kb.readChar();
        switch (c) {
            '\n', '\r' => { prints.putChar('\n'); break; },
            0x08 => {
                if (len > 0) { len -= 1; prints.putChar(0x08); }
            },
            0x20...0x7E => {
                if (len < buf.len - 1) {
                    buf[len] = c; len += 1; prints.putChar(c);
                }
            },
            else => {},
        }
    }
    return buf[0..len];
}

fn readLineNoEcho(buf: []u8) []const u8 {
    var len: usize = 0;
    while (true) {
        const c = kb.readChar();
        switch (c) {
            '\n', '\r' => break,
            0x08 => { if (len > 0) len -= 1; },
            0x20...0x7E => {
                if (len < buf.len - 1) { buf[len] = c; len += 1; }
            },
            else => {},
        }
    }
    return buf[0..len];
}
