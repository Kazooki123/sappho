# Sappho Kernel Manual

In this manual, it shows and teaches you how to build/compile and troubleshoot the **Sappho Kernel**.
From object creation, to **Make**, and to **Disk image creation**.

> [!IMPORTANT]
> There may be missing parts of this manual, and don't worry, they'll be expanded later on ;)

## Building

Step 1:

```bash
zig build-obj kernel/main.zig -target x86-freestanding-none -O ReleaseSmall
```

- Free standing means **bare metal**
- ReleaseSmall means the object file is optimized to be lightweight

Step 2:

```bash
make
```

This handles all the assembly compilation, moving of files, linking, etc.

Step 3:

Disk Creation (Optional)

```bash
dd if=/dev/zero of=disk.img bs=512 count=2880
mkfs.fat -F 12 -n "SAPPHOFS" disk.img

echo "Hello from SapphOS!" > hello.txt
mcopy -i disk.img hello.txt ::HELLO.txt
```

And for verification:

```bash
file disk.img
mdir -i disk.img
```

It should throw:

```txt
disk.img: DOS/MBR boot sector, code offset 0x3c+2, OEM-ID "mkfs.fat", root entries 224, sectors 2880 (volumes <=32 MB), sectors/FAT 9, sectors/track 18, serial number 0x7ab30a13, label: "SAPPHOFS   ", FAT (12 bit), followed by FAT

Volume in drive : is SAPPHOFS
Volume Serial Number is 7AB3-0A13
Directory for ::/

HELLO    TXT        21 2026-05-01  12:11
       1 file                   21 bytes
                         1 457 152 bytes free
```

If not, **create an issue** and explain your results or error encounter.

Step 4:

Running in Qemu (although you are free to use whatever VM you want)

```bash
qemu-system-i386 -boot d -cdrom sappho.iso -drive file=disk.img,format=raw,if=ide,index=0,media=disk
```

And... Boom! Done. Thanks for reading!!
