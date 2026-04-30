// =============================================================================
// build.zig — Sappho OS build system
// Usage:
//   zig build          → assembles ASM, compiles Zig, links, builds sappho.iso
//   zig build run      → build + launch in QEMU
//   zig build debug    → build + launch with serial piped to stdio
//   zig build clean    → remove all artifacts
// =============================================================================

const std = @import("std");


pub fn build(b: *std.Build) void {

    // -------------------------------------------------------------------------
    // Target: bare-metal i386, freestanding, no libc
    // -------------------------------------------------------------------------
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag   = .freestanding,
        .abi      = .none,
    });

    const asm_sources = [_][]const u8{
        "boot/multiboot.asm",
        "boot/gdt.asm",
        "boot/idt.asm",
        "boot/isr.asm",
    };
    // Object output names: multiboot.o, gdt.o, idt.o, isr.o
    const obj_names = [_][]const u8{
        "multiboot.o",
        "gdt.o",
        "idt.o",
        "isr.o",
    };

    var nasm_steps: [asm_sources.len]*std.Build.Step.Run = undefined;
    for (asm_sources, obj_names, 0..) |src, obj, i| {
        const nasm = b.addSystemCommand(&[_][]const u8{
            "nasm", "-f", "elf32", src, "-o", obj,
        });
        nasm_steps[i] = nasm;
    }

    const zig_obj = b.addObject(.{
        .name             = "main",
        .root_module      = b.createModule(.{
            .root_source_file = b.path("kernel/main.zig"),
            .target           = target,
            .optimize         = .ReleaseSmall,
        }),
    });
    zig_obj.root_module.red_zone    = false;  // required for interrupt handlers
    zig_obj.root_module.stack_check = false;  // no OS to handle stack overflow

    const link = b.addSystemCommand(&[_][]const u8{
        "ld",
        "-m",   "elf_i386",
        "-T",   "linker.ld",
        "-o",   "kernel.elf",
        // Object files — must match NASM output names + Zig object output
        "multiboot.o",
        "gdt.o",
        "idt.o",
        "isr.o",
        "main.o",     // zig build-obj with name "main" produces main.o
    });

    // Wire dependencies: link waits for all NASM steps and the Zig compile
    for (nasm_steps) |ns| link.step.dependOn(&ns.step);
    link.step.dependOn(&zig_obj.step);

    const prep_iso = b.addSystemCommand(&[_][]const u8{
        "sh", "-c",
        "mkdir -p iso/boot/grub && " ++
        "cp kernel.elf iso/boot/kernel.elf && " ++
        "cp boot/grub/grub.cfg iso/boot/grub/grub.cfg",
    });
    prep_iso.step.dependOn(&link.step);

    const mkrescue = b.addSystemCommand(&[_][]const u8{
        "grub-mkrescue", "-o", "sappho.iso", "iso",
    });
    mkrescue.step.dependOn(&prep_iso.step);

    // Default `zig build` target
    b.default_step.dependOn(&mkrescue.step);

    const run_step = b.step("run", "Boot sappho.iso in QEMU");
    const run_cmd  = b.addSystemCommand(&[_][]const u8{
        "qemu-system-i386", "-cdrom", "sappho.iso",
    });
    run_cmd.step.dependOn(&mkrescue.step);
    run_step.dependOn(&run_cmd.step);

    const debug_step = b.step("debug", "Boot in QEMU with serial output on stdio");
    const debug_cmd  = b.addSystemCommand(&[_][]const u8{
        "qemu-system-i386",
        "-cdrom",      "sappho.iso",
        "-serial",     "stdio",
        "-no-reboot",
        "-no-shutdown",
    });
    debug_cmd.step.dependOn(&mkrescue.step);
    debug_step.dependOn(&debug_cmd.step);

    const clean_step = b.step("clean", "Remove all build artifacts");
    const clean_cmd  = b.addSystemCommand(&[_][]const u8{
        "sh", "-c",
        "rm -f kernel.elf sappho.iso multiboot.o gdt.o idt.o isr.o main.o && " ++
        "rm -rf iso/ zig-out/ .zig-cache/",
    });
    clean_step.dependOn(&clean_cmd.step);
}
