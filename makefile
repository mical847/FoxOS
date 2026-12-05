
NASM = nasm
QEMU ?= qemu-system-x86_64
CC ?= gcc
LD ?= ld
OBJCOPY ?= objcopy
PYTHON ?= python3
USER_LDFLAGS ?= -s --gc-sections
USER_CFLAGS = -m64 -march=x86-64 -ffreestanding -fno-pic -fno-pie \
	-fno-stack-protector -fno-builtin -fno-asynchronous-unwind-tables \
	-fno-unwind-tables -ffunction-sections -fdata-sections \
	-mno-red-zone -mno-sse -mno-mmx \
	-Iuserland/include -Os -Wall -Wextra -Werror
APP_SOURCES := $(wildcard apps/*.asm)
SHELL_SOURCES := $(wildcard shell/*.asm)

.PHONY: all iso add-image run run-iso test format clean clear

all: build/foxos.iso

build:
	mkdir -p build/userland

build/boot.bin: boot/boot.asm | build
	$(NASM) -f bin boot/boot.asm -o build/boot.bin
	test "$$(stat -c%s build/boot.bin)" -eq 512

build/boot-iso.bin: boot/boot.asm | build
	$(NASM) -D ISO_BOOT=1 -f bin boot/boot.asm -o $@
	test "$$(stat -c%s $@)" -eq 512

build/userland/libc.o: userland/libc.c userland/libc.h \
		userland/include/unistd.h userland/include/errno.h \
		userland/include/fcntl.h userland/include/sys/stat.h \
		userland/include/dirent.h userland/include/sys/types.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/malloc.o: userland/malloc.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/crt0.o: userland/crt0.c userland/include/unistd.h \
		userland/include/sys/types.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/posix_hello.o: userland/posix_hello.c \
		userland/libc.h \
		userland/include/unistd.h userland/include/sys/types.h \
		userland/include/errno.h userland/include/fcntl.h \
		userland/include/stdio.h userland/include/dirent.h \
		userland/include/sys/stat.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/shell.o: userland/init.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/hello.o: userland/hello.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/args.o: userland/args.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/copy.o: userland/copy.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/preempt.o: userland/preempt.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/gui.o: userland/gui.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/bmp.o: userland/bmp.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/userland/png.o: userland/png.c userland/libc.h | build
	$(CC) $(USER_CFLAGS) -c $< -o $@

build/test-bmp: tests/test_bmp.c userland/bmp.c userland/libc.h | build
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -Iuserland \
		tests/test_bmp.c userland/bmp.c -o $@

build/malloc-test.o: userland/malloc.c userland/libc.h | build
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -Iuserland \
		-DFOXOS_MALLOC_TEST -DFOXOS_MALLOC_TEST_HEAP_SIZE=8192 \
		-Dmalloc=fox_malloc -Dfree=fox_free \
		-Dcalloc=fox_calloc -Drealloc=fox_realloc -c $< -o $@

build/test-malloc: tests/test_malloc.c build/malloc-test.o userland/libc.h | build
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -Iuserland \
		tests/test_malloc.c build/malloc-test.o -o $@

build/test-shell-paths: tests/test_shell_paths.c userland/init.c \
		userland/libc.h | build
	$(CC) $(USER_CFLAGS) -no-pie -Wl,--gc-sections -o $@ $<

build/test-png: tests/test_png.c userland/png.c userland/libc.h | build
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -Iuserland \
		tests/test_png.c userland/png.c -o $@

build/png-fixtures/.stamp: tools/mkpng.py | build
	mkdir -p build/png-fixtures
	$(PYTHON) tools/mkpng.py build/png-fixtures --test-fixtures
	touch $@

test: build/test-bmp build/test-png build/test-malloc \
		build/test-shell-paths build/png-fixtures/.stamp
	./build/test-bmp
	./build/test-malloc
	./build/test-shell-paths
	./build/test-png build/png-fixtures/valid.png \
		build/png-fixtures/fixed.png \
		build/png-fixtures/stored.png \
		build/png-fixtures/rgb.png \
		build/png-fixtures/gray.png \
		build/png-fixtures/gray-alpha.png \
		build/png-fixtures/bad-crc.png \
		build/png-fixtures/bad-zlib.png \
		build/png-fixtures/unsupported.png \
		build/png-fixtures/truncated.png \
		build/png-fixtures/oversized.png \
		build/png-fixtures/interlaced.png \
		build/png-fixtures/too-large.png \
		build/png-fixtures/palette-1.png \
		build/png-fixtures/palette-2.png \
		build/png-fixtures/palette-4.png \
		build/png-fixtures/palette-8.png \
		build/png-fixtures/palette-8-opaque.png \
		build/png-fixtures/palette-missing-plte.png \
		build/png-fixtures/palette-bad-index.png \
		build/png-fixtures/palette-empty-trns.png \
		build/png-fixtures/interlaced-rgb.png \
		build/png-fixtures/interlaced-gray.png \
		build/png-fixtures/interlaced-gray-alpha.png \
		build/png-fixtures/bad-interlace.png \
		build/png-fixtures/interlaced-palette.png \
		build/png-fixtures/interlaced-tiny.png \
		build/png-fixtures/interlaced-small.png
	$(PYTHON) tests/test_foxfs_put.py
	$(PYTHON) tests/test_mkiso.py

build/sample.bmp: tools/mkbmp.py | build
	$(PYTHON) tools/mkbmp.py $@

build/sample.png: tools/mkpng.py | build
	$(PYTHON) tools/mkpng.py $@

build/shell.elf: build/userland/shell.o build/userland/libc.o build/userland/malloc.o userland/linker.ld
	$(LD) $(USER_LDFLAGS) -T userland/linker.ld -o $@ build/userland/shell.o build/userland/libc.o build/userland/malloc.o

build/hello.elf: build/userland/hello.o build/userland/libc.o build/userland/malloc.o userland/linker.ld
	$(LD) $(USER_LDFLAGS) -T userland/linker.ld -o $@ build/userland/hello.o build/userland/libc.o build/userland/malloc.o

build/args.elf: build/userland/args.o build/userland/libc.o build/userland/malloc.o userland/linker.ld
	$(LD) $(USER_LDFLAGS) -T userland/linker.ld -o $@ build/userland/args.o build/userland/libc.o build/userland/malloc.o

build/copy.elf: build/userland/copy.o build/userland/libc.o build/userland/malloc.o userland/linker.ld
	$(LD) $(USER_LDFLAGS) -T userland/linker.ld -o $@ build/userland/copy.o build/userland/libc.o build/userland/malloc.o

build/preempt.elf: build/userland/preempt.o build/userland/libc.o build/userland/malloc.o userland/linker.ld
	$(LD) $(USER_LDFLAGS) -T userland/linker.ld -o $@ build/userland/preempt.o build/userland/libc.o build/userland/malloc.o

build/posix-hello.elf: build/userland/posix_hello.o build/userland/crt0.o \
		build/userland/libc.o build/userland/malloc.o userland/linker.ld
	$(LD) $(USER_LDFLAGS) -T userland/linker.ld -o $@ \
		build/userland/crt0.o build/userland/posix_hello.o \
		build/userland/libc.o build/userland/malloc.o

build/gui.elf: build/userland/gui.o build/userland/bmp.o build/userland/png.o build/userland/libc.o build/userland/malloc.o userland/linker.ld
	$(LD) $(USER_LDFLAGS) -T userland/linker.ld -o $@ build/userland/gui.o build/userland/bmp.o build/userland/png.o build/userland/libc.o build/userland/malloc.o

build/initramfs.bin: tools/mkinitramfs.py build/shell.elf build/hello.elf build/args.elf build/copy.elf build/preempt.elf build/gui.elf build/sample.bmp build/sample.png userland/welcome.txt
	$(PYTHON) tools/mkinitramfs.py $@ shell=build/shell.elf hello=build/hello.elf args=build/args.elf copy=build/copy.elf preempt=build/preempt.elf gui=build/gui.elf welcome.txt=userland/welcome.txt sample.bmp=build/sample.bmp sample.png=build/sample.png
	test "$$(stat -c%s $@)" -eq 49152

build/foxfs.bin: tools/mkfoxfs.py | build
	$(PYTHON) tools/mkfoxfs.py $@
	test "$$(stat -c%s $@)" -eq 5120

build/kernel.bin: kernel/kernel.asm kernel/fs.asm $(SHELL_SOURCES) $(APP_SOURCES) build/initramfs.bin | build
	$(NASM) -f bin kernel/kernel.asm -o build/kernel.bin
	test "$$(stat -c%s build/kernel.bin)" -le 65024

build/foxos.img: build/boot.bin build/kernel.bin build/initramfs.bin \
		build/foxfs.bin build/posix-hello.elf tools/foxfs_put.py
	@if [ ! -e $@ ]; then \
		dd if=/dev/zero of=$@ bs=512 count=2880; \
		dd if=build/foxfs.bin of=$@ bs=512 seek=225 conv=notrunc; \
	fi
	dd if=build/boot.bin of=build/foxos.img conv=notrunc
	dd if=build/kernel.bin of=build/foxos.img bs=512 seek=1 conv=notrunc
	dd if=build/initramfs.bin of=build/foxos.img bs=512 seek=129 conv=notrunc
	$(PYTHON) tools/foxfs_put.py build/foxos.img \
		posix-hello=build/posix-hello.elf

build/foxos.iso: build/boot-iso.bin build/foxos.img tools/mkiso.py
	$(PYTHON) tools/mkiso.py build/foxos.img build/boot-iso.bin $@

iso: build/foxos.iso

add-image: build/foxos.img
	@test -n "$(IMAGE)" || { \
		echo "Usage: make add-image IMAGE=path/to/image [NAME=foxos-name]" >&2; \
		exit 2; \
	}
	$(PYTHON) tools/add_image.py build/foxos.img "$(IMAGE)" $(if $(strip $(NAME)),--name "$(NAME)",)
	$(MAKE) build/foxos.iso

format: build/foxos.img build/foxfs.bin build/posix-hello.elf
	dd if=/dev/zero of=build/foxos.img bs=512 seek=225 count=2655 conv=notrunc
	dd if=build/foxfs.bin of=build/foxos.img bs=512 seek=225 conv=notrunc
	$(PYTHON) tools/foxfs_put.py build/foxos.img \
		posix-hello=build/posix-hello.elf
	$(MAKE) build/foxos.iso

run: build/foxos.img
	@if command -v $(QEMU) >/dev/null 2>&1; then \
		$(QEMU) \
			-drive format=raw,file=$(CURDIR)/build/foxos.img,if=ide \
			-m 128M; \
	elif command -v flatpak-spawn >/dev/null 2>&1 && \
		flatpak-spawn --host sh -lc 'command -v $(QEMU) >/dev/null 2>&1'; then \
		flatpak-spawn --host $(QEMU) \
			-drive format=raw,file=$(CURDIR)/build/foxos.img,if=ide \
			-m 128M; \
	else \
		echo "QEMU not found. Install qemu-system-x86 on the host or set QEMU=/path/to/qemu-system-x86_64." >&2; \
		exit 127; \
	fi

run-iso: build/foxos.iso
	@if command -v $(QEMU) >/dev/null 2>&1; then \
		$(QEMU) \
			-drive format=raw,file=$(CURDIR)/build/foxos.img,if=ide,index=0 \
			-cdrom $(CURDIR)/build/foxos.iso \
			-boot d \
			-m 128M; \
	elif command -v flatpak-spawn >/dev/null 2>&1 && \
		flatpak-spawn --host sh -lc 'command -v $(QEMU) >/dev/null 2>&1'; then \
		flatpak-spawn --host $(QEMU) \
			-drive format=raw,file=$(CURDIR)/build/foxos.img,if=ide,index=0 \
			-cdrom $(CURDIR)/build/foxos.iso \
			-boot d \
			-m 128M; \
	else \
		echo "QEMU not found. Install qemu-system-x86 on the host or set QEMU=/path/to/qemu-system-x86_64." >&2; \
		exit 127; \
	fi

clean:
	rm -rf build

clear: clean
