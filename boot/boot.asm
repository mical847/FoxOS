
; FoxOS BIOS bootloader
; NASM, 16-bit real mode
bits 16
org 0x7C00

%ifdef ISO_BOOT
%define ISO_DISK_IMAGE_LBA 35
%endif

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti

    mov [boot_drive], dl
%ifdef ISO_BOOT
    mov byte [0x0500], 1
%else
    mov byte [0x0500], 0
%endif

    ; Check BIOS INT 13h extensions
    mov ah, 0x41
    mov bx, 0x55AA
    int 0x13
    jc disk_error

    cmp bx, 0xAA55
    jne disk_error

    test cx, 1
    jz disk_error

%ifdef ISO_BOOT
    call load_iso_payload
    jc disk_error
%else
    ; Load the kernel below physical address 0x20000.
    mov si, disk_packet
    mov dl, [boot_drive]
    mov ah, 0x42
    int 0x13
    jc disk_error

    ; Load the read-only initramfs to physical address 0x20000.
    mov si, initramfs_packet
    mov dl, [boot_drive]
    mov ah, 0x42
    int 0x13
    jc disk_error
%endif

    jmp 0x0800:0x0000

%ifdef ISO_BOOT
load_iso_payload:
    mov si, iso_kernel_first_packet
    call read_iso_packet
    jc .error

    push ds
    push es
    mov ax, 0x1000
    mov ds, ax
    xor ax, ax
    mov es, ax
    mov si, 0x0200
    mov di, 0x8000
    mov cx, 0x7E00
    rep movsb
    pop es
    pop ds

    mov si, iso_kernel_second_packet
    call read_iso_packet
    jc .error

    push ds
    push es
    mov ax, 0x1800
    mov ds, ax
    mov ax, 0x0FE0
    mov es, ax
    xor si, si
    xor di, di
    mov cx, 0x8000
    rep movsb
    pop es
    pop ds

    mov si, iso_initramfs_packet
    call read_iso_packet
    jc .error

    push ds
    push es
    mov ax, 0x3000
    mov ds, ax
    mov ax, 0x2000
    mov es, ax
    mov si, 0x0200
    xor di, di
    mov cx, 0xC000
    rep movsb
    pop es
    pop ds
    clc
    ret
.error:
    stc
    ret

read_iso_packet:
    mov dl, [boot_drive]
    mov ah, 0x42
    int 0x13
    ret
%endif

disk_error:
    mov si, error_msg

.print:
    lodsb
    test al, al
    jz .halt
    mov ah, 0x0E
    int 0x10
    jmp .print

.halt:
    cli
    hlt
    jmp .halt

boot_drive db 0

%ifdef ISO_BOOT
iso_kernel_first_packet:
    db 0x10, 0
    dw 16
    dw 0
    dw 0x1000
    dq ISO_DISK_IMAGE_LBA

iso_kernel_second_packet:
    db 0x10, 0
    dw 16
    dw 0
    dw 0x1800
    dq ISO_DISK_IMAGE_LBA + 16

iso_initramfs_packet:
    db 0x10, 0
    dw 25
    dw 0
    dw 0x3000
    dq ISO_DISK_IMAGE_LBA + 32
%else
disk_packet:
    db 0x10
    db 0
    dw 127
    dw 0x0000
    dw 0x0800
    dq 1

initramfs_packet:
    db 0x10
    db 0
    dw 96
    dw 0x0000
    dw 0x2000
    dq 129
%endif

error_msg db "FoxOS: BIOS disk error", 0

times 510-($-$$) db 0
dw 0xAA55
