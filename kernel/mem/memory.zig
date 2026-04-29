// =============================================================================
// kernel/mem/memory.zig — Physical heap allocator (i386, no paging)
// =============================================================================
// Two-stage allocator:
//
//   Stage 1 — Bump allocator
//     A simple "high-water mark" pointer that starts right after the kernel
//     image (_kernel_end, provided by linker.ld) and advances on each alloc.
//     Zero fragmentation, zero overhead, but memory is never reclaimed.
//     Perfect for boot-time allocations that live forever (IDT, page tables…)
//
//   Stage 2 — Free-list allocator  (kmalloc / kfree)
//     A singly-linked list of free blocks carved out of the bump region.
//     Each block carries a small header so kfree() can return memory.
//     Adjacent free blocks are coalesced on free to fight fragmentation.
//
// Memory layout after boot:
//
//   0x00100000  ← kernel image loaded here by GRUB
//   ...
//   _kernel_end ← first free byte (page-aligned by linker.ld)
//   [heap]      ← HEAP_SIZE bytes managed by this file
//   _heap_end
//
// =============================================================================

const prints = @import("../core/prints.zig");

// Linker symbols — we only ever take their ADDRESS via &symbol, never read their value.
extern var _kernel_end: u8;
extern var _bss_start:  u8;
extern var _bss_end:    u8;

// =============================================================================
// Heap config
// =============================================================================
const HEAP_SIZE    : usize = 4 * 1024 * 1024;  // 4 MiB heap
const ALIGN        : usize = 8;                 // all allocations are 8-byte aligned
const MIN_SPLIT    : usize = 32;                // don't split a block smaller than this

// =============================================================================
// Free-list block header
// Every allocation (free or in-use) is preceded by this header.
// =============================================================================
const BlockHeader = extern struct {
    size: usize,              // payload size in bytes (NOT including header)
    free: bool,               // true  = available,  false = in use
    next: ?*BlockHeader,      // next block in the list (null = last)
};

const HEADER_SIZE = @sizeOf(BlockHeader);

// =============================================================================
// Allocator state
// =============================================================================
var heap_start: usize = 0;
var heap_end:   usize = 0;
var bump_ptr:   usize = 0;        // current top of bump region
var free_list:  ?*BlockHeader = null;

var total_allocated: usize = 0;
var total_freed:     usize = 0;

// =============================================================================
// Alignment helpers
// =============================================================================
fn alignUp(addr: usize, alignment: usize) usize {
    return (addr + alignment - 1) & ~(alignment - 1);
}

// =============================================================================
// init — called once from main.zig before any allocation
// =============================================================================
pub fn init() void {
    // BSS is zeroed by GRUB for us — skip the manual zero to avoid
    // writing to potentially sensitive memory regions at boot.

    // Heap starts at the first page boundary after the kernel image.
    // _kernel_end is a linker symbol — &_kernel_end gives the address.
    heap_start = alignUp(@intFromPtr(&_kernel_end), 4096);
    heap_end   = heap_start + HEAP_SIZE;

    // Sanity check: heap must start above 1MB and be reasonable
    // (catches a bad _kernel_end from a broken link)
    if (heap_start < 0x100000 or heap_start > 0x40000000) {
        // Fallback: place heap at a known-safe address (4MB mark)
        heap_start = 0x400000;
        heap_end   = heap_start + HEAP_SIZE;
    }

    // Seed the free list with one block covering the whole heap.
    // We do NOT zero the heap — BlockHeader fields are set explicitly below.
    const first: *BlockHeader = @ptrFromInt(heap_start);
    first.size = HEAP_SIZE - HEADER_SIZE;
    first.free = true;
    first.next = null;
    free_list  = first;

    bump_ptr = heap_end; // bump allocator starts at end (unused for now)
}

// =============================================================================
// Bump allocator — fast, permanent allocations (no free)
// =============================================================================
pub fn bumpAlloc(size: usize) ?[*]u8 {
    const aligned_size = alignUp(size, ALIGN);
    if (bump_ptr + aligned_size > heap_end) return null;
    const ptr = bump_ptr;
    bump_ptr += aligned_size;
    return @ptrFromInt(ptr);
}

// =============================================================================
// kmalloc — general heap allocation
// =============================================================================
pub fn kmalloc(size: usize) ?[*]u8 {
    if (size == 0) return null;
    const needed = alignUp(size, ALIGN);

    // Walk the free list — first-fit strategy
    var block = free_list;
    while (block) |b| : (block = b.next) {
        if (!b.free or b.size < needed) continue;

        // Split the block if there's enough room for a new header + MIN_SPLIT
        if (b.size >= needed + HEADER_SIZE + MIN_SPLIT) {
            const new_addr = @intFromPtr(b) + HEADER_SIZE + needed;
            const new_block: *BlockHeader = @ptrFromInt(new_addr);
            new_block.size = b.size - needed - HEADER_SIZE;
            new_block.free = true;
            new_block.next = b.next;

            b.size = needed;
            b.next = new_block;
        }

        b.free = false;
        total_allocated += b.size;

        // Return pointer to payload (just past the header)
        const payload_addr = @intFromPtr(b) + HEADER_SIZE;
        return @ptrFromInt(payload_addr);
    }

    return null;  // out of memory
}

// =============================================================================
// kfree — return memory to the free list, coalesce adjacent free blocks
// =============================================================================
pub fn kfree(ptr: [*]u8) void {
    if (@intFromPtr(ptr) == 0) return;

    // Recover the header sitting just before the payload
    const header_addr = @intFromPtr(ptr) - HEADER_SIZE;
    const block: *BlockHeader = @ptrFromInt(header_addr);

    if (block.free) return;  // double-free guard

    block.free = true;
    total_freed += block.size;

    // Coalesce: merge with next block if it's also free
    coalesce();
}

fn coalesce() void {
    var block = free_list;
    while (block) |b| : (block = b.next) {
        if (!b.free) continue;
        if (b.next) |next| {
            if (next.free) {
                // Absorb 'next' into 'b'
                b.size += HEADER_SIZE + next.size;
                b.next = next.next;
                // Don't advance — re-check b against its new next
                continue;
            }
        }
    }
}

// =============================================================================
// Stats — useful to call from shell's "mem" command
// =============================================================================
pub const MemStats = struct {
    heap_base:       usize,
    heap_size:       usize,
    total_allocated: usize,
    total_freed:     usize,
    free_blocks:     usize,
    largest_free:    usize,
};

pub fn stats() MemStats {
    var free_blocks: usize = 0;
    var largest_free: usize = 0;
    var block = free_list;
    while (block) |b| : (block = b.next) {
        if (b.free) {
            free_blocks += 1;
            if (b.size > largest_free) largest_free = b.size;
        }
    }
    return MemStats{
        .heap_base       = heap_start,
        .heap_size       = HEAP_SIZE,
        .total_allocated = total_allocated,
        .total_freed     = total_freed,
        .free_blocks     = free_blocks,
        .largest_free    = largest_free,
    };
}

pub fn printStats() void {
    const s = stats();
    prints.print("  Heap base  : "); prints.printHex(@intCast(s.heap_base));  prints.print("\n");
    prints.print("  Heap size  : "); prints.printDec(@intCast(s.heap_size / 1024)); prints.println(" KB");
    prints.print("  Allocated  : "); prints.printDec(@intCast(s.total_allocated)); prints.println(" B");
    prints.print("  Freed      : "); prints.printDec(@intCast(s.total_freed));      prints.println(" B");
    prints.print("  Free blocks: "); prints.printDec(@intCast(s.free_blocks));      prints.print("\n");
    prints.print("  Largest free block: "); prints.printDec(@intCast(s.largest_free)); prints.println(" B");
}
