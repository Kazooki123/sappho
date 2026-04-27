# Sappho Kernel (v0.1)

A Zig written Kernel with a bootloader (typically **assembly** ofc)

> [!IMPORTANT]
> This kernel is currently on development and ongoing changed,
> This project is also in its' bootloader phase.

## Setup

- **Prerequisites**:

- Zig (0.14 and above)
- NASM (Netwide Assembler)
- make
- git (obviously)
- grub-common lib (comes with `grub-mkrescue` & `grub-file`)
- ld (linker)
- Qemu or VirtualBox (Qemu is recommended)

1. Build

> [!WARNING]
> Errors may occur, and its either make or im too stupid for make :p

```bash
  make
```

2. Test

With **Qemu!**

> [!NOTE]
> I usually recommend using the `i386` architecture as this is an early development phase of the kernel, if you want to expand it though feel free to contribute!! Always welcome <3

```
  qemu-system-i386 -cdrom sappho.iso
```

**Note that this README may or will changed as the projects grows.**

## Contribution

I'm really glad and appreciated for your interest and plans of contribution for this kernel project <3 It's a hobby one, but who knows maybe
i can use this as a project for my college/university for a degree, thank you so much!! You're free to fork, send a PR, and make an Issue of
this project, just make sure to read the **License first.**

## License

The Sappho Kernel is under the license of **aGPL 3** (Afferno General Public License 3)

That's All! Made with love of course :3

