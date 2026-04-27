ASM=nasm
ZIG=zig
LD=ls
QEMU=qemu-system-i386

all: iso

kernel:
 $(ASM) -f elf32 boot/multiboot.asm -o multiboot.o
 $(ZIG) build-obj kernel/main.zig -target x86-linux -O ReleaseSmall
 $(LD) -m i386pe -T linker.ld -o kernel.bin multiboot.o main.o

iso: kernel
 mkdir -p iso/boot/grub
 cp kernel.bin iso/boot/
 cp boot/grub/grub.cfg iso/boot/grub/
 grub-mkrescue -o sappho.iso iso

run: iso
 $(QEMU) -cdrom sappho.iso

clean:
 rm -f *.o *.bin *.iso
 rm -rf iso/boot
 
