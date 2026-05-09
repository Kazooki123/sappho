# =============================================================================
# Sappho OS — Makefile
# =============================================================================
# Usage:
#   make          → build sappho.iso
#   make run      → build + launch in QEMU
#   make debug    → build + launch with serial on stdio
#   make clean    → remove all build artefacts
# =============================================================================

ASM  = nasm
ZIG  = zig
LD   = ld
QEMU = qemu-system-i386

ISO    = sappho.iso
KERNEL = kernel.elf
DISK   = disk.img

OBJS = boot.o idt.o gdt.o isr.o main.o

.PHONY: all iso run debug clean

all: iso

boot.o: boot/boot.asm
	$(ASM) -f elf32 $< -o $@

gdt.o: kernel/arch/x86/gdt.asm
	$(ASM) -f elf32 $< -o $@

idt.o: kernel/arch/x86/idt.asm
	$(ASM) -f elf32 $< -o $@

isr.o: kernel/arch/x86/isr.asm
	$(ASM) -f elf32 $< -o $@

main.o: kernel/main.zig
	$(ZIG) build-obj \
		-Mroot=kernel/main.zig \
		-Mlibc=libc/libc.zig \
		-target x86-freestanding-none \
		-mcpu=i386 \
		-O ReleaseSmall \
		-femit-bin=main.o

$(KERNEL): $(OBJS)
	$(LD) -m elf_i386 -T linker.ld -o $@ $(OBJS)

iso: $(KERNEL)
	mkdir -p iso/boot/grub
	cp $(KERNEL) iso/boot/kernel.elf
	cp boot/grub/grub.cfg iso/boot/grub/grub.cfg
	grub-mkrescue -o $(ISO) iso

run: iso
	$(QEMU) -boot d \
		-cdrom $(ISO) \
		-drive file=$(DISK),format=raw,if=ide,index=0,media=disk \
		-audiodev dsound,id=snd0 \
		-machine pcspk-audiodev=snd0

# If dsound doesn't work on your system, try:
# -audiodev sdl,id=snd0 -machine pcspk-audiodev=snd0
# or on Linux:
# -audiodev pa,id=snd0 -machine pcspk-audiodev=snd0 \
		$(AUDIO)

run-silent: iso
	$(QEMU) -boot d \
		-cdrom $(ISO) \
		-drive file=$(DISK),format=raw,if=ide,index=0,media=disk
		
debug: iso
	$(QEMU) -boot d \
		-cdrom $(ISO) \
		-drive file=$(DISK),format=raw,if=ide,index=0,media=disk \
		$(AUDIO) \
		-serial stdio \
		-no-reboot \
		-no-shutdown

clean:
	rm -f $(OBJS) $(KERNEL) $(ISO)
	rm -rf iso/
