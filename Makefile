ASM    = nasm
ZIG    = zig
LD     = ld
QEMU   = qemu-system-i386

ISO    = sappho.iso
KERNEL = kernel.elf

OBJS = multiboot.o gdt.o idt.o isr.o main.o

.PHONY: all iso run clean

all: iso

multiboot.o: boot/multiboot.asm
	$(ASM) -f elf32 $< -o $@

gdt.o: boot/gdt.asm
	$(ASM) -f elf32 $< -o $@

idt.o: boot/idt.asm
	$(ASM) -f elf32 $< -o $@

isr.o: boot/isr.asm
	$(ASM) -f elf32 $< -o $@

main.zig.o: kernel/main.zig
	$(ZIG) build-obj $< -target x86-freestanding-none -O ReleaseSmall

# --- Link ---

$(KERNEL): $(OBJS)
	$(LD) -m elf_i386 -T linker.ld -o $@ $(OBJS)

# --- ISO ---

iso: $(KERNEL)
	mkdir -p iso/boot/grub
	cp $(KERNEL) iso/boot/
	cp boot/grub/grub.cfg iso/boot/grub/
	grub-mkrescue -o $(ISO) iso

# --- Run in QEMU ---

run: iso
	$(QEMU) -cdrom $(ISO)

debug: iso
	$(QEMU) -cdrom $(ISO) -serial stdio -no-reboot -no-shutdown

# --- Clean All ---

clean:
	rm -f $(OBJS) $(KERNEL) $(ISO)
	rm -rf iso/
