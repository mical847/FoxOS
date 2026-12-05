; FoxOS - 64-bit kernel with a VBE desktop and shell
; NASM flat binary, loaded at physical address 0x8000

bits 16
org 0x8000

entry:
    cli
    cld
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00

    ; Capture the BIOS 8x16 font before entering VBE graphics mode.
    mov ax, 0x0003
    int 0x10
    mov ax, 0x1130
    mov bh, 6
    int 0x10
    push ds
    push es
    mov ax, es
    mov ds, ax
    mov si, bp
    mov ax, 0x5000
    mov es, ax
    xor di, di
    mov cx, 4096
    rep movsb
    pop es
    pop ds
    call setup_vbe_mode

    ; Enable A20.
    in al, 0x92
    or al, 2
    and al, 0xFE
    out 0x92, al

    ; Verify CPUID availability.
    pushfd
    pop eax
    mov ecx, eax
    xor eax, 1 << 21
    push eax
    popfd
    pushfd
    pop eax
    push ecx
    popfd
    xor eax, ecx
    test eax, 1 << 21
    jz cpu_error

    ; Check extended CPUID support and long mode.
    mov eax, 0x80000000
    cpuid
    cmp eax, 0x80000001
    jb cpu_error

    mov eax, 0x80000001
    cpuid
    test edx, 1 << 29
    jz cpu_error

    ; Clear page tables.
    mov edi, 0x1000
    xor eax, eax
    mov ecx, 3072
    rep stosd

    ; PML4[0] -> PDPT, PDPT[0] -> page directory.
    mov dword [0x1000], 0x2007
    mov dword [0x2000], 0x3007

    ; Identity-map the first 1 GiB using 2 MiB pages.
    mov edi, 0x3000
    mov eax, 0x83
    mov ecx, 512
.map_pages:
    mov [edi], eax
    mov dword [edi + 4], 0
    add eax, 0x200000
    add edi, 8
    loop .map_pages
    cmp byte [0x60FF], 1
    jne .no_framebuffer_mapping
    mov eax, [0x6028]
    and eax, 0xFFE00000
    or eax, 0x83
    mov [0x3FC0], eax
    mov dword [0x3FC4], 0
.no_framebuffer_mapping:
    ; The kernel narrows user access to 4-4.125 MiB using 4 KiB pages.
    mov dword [0x3010], 0x400087

    lgdt [gdt_pointer]

    mov eax, cr4
    or eax, 1 << 5
    mov cr4, eax

    mov eax, 0x1000
    mov cr3, eax

    mov ecx, 0xC0000080
    rdmsr
    or eax, 1 << 8
    wrmsr

    mov eax, cr0
    or eax, 0x80000001
    mov cr0, eax
    jmp 0x08:long_mode

setup_vbe_mode:
    push es
    mov byte [0x60FF], 0
    mov ax, 0x0600
    mov es, ax
    xor di, di
    mov ax, 0x4F01
    mov cx, 0x0117
    int 0x10
    cmp ax, 0x004F
    jne .done
    cmp word [es:di + 18], 1024
    jne .done
    cmp word [es:di + 20], 768
    jne .done
    cmp byte [es:di + 25], 16
    jne .done
    cmp byte [es:di + 27], 6
    jne .done
    cmp dword [es:di + 40], 0
    je .done
    mov ax, 0x4F02
    mov bx, 0x4117
    int 0x10
    cmp ax, 0x004F
    jne .done
    mov byte [0x60FF], 1
.done:
    pop es
    ret

cpu_error:
    cli
.error_halt:
    hlt
    jmp .error_halt

align 8
gdt_start:
    dq 0
    dq 0x00AF9A000000FFFF
    dq 0x00CF92000000FFFF
    dq 0x00AFFA000000FFFF
    dq 0x00CFF2000000FFFF
    dw 103
    dw 0
    db 0
    db 0x89
    db 0
    db 0
    dd 0
    dd 0
tss_descriptor equ gdt_start + 5 * 8
gdt_end:

gdt_pointer:
    dw gdt_end - gdt_start - 1
    dd gdt_start

bits 64
default abs

%define PROCESS_COUNT 4
%define PROCESS_SIZE 80
%define PROCESS_STACK_BASE 0x180000
%define FD_COUNT 11
%define FD_ENTRY_SIZE 32
%define PIPE_COUNT 4
%define PIPE_SIZE 1072
%define FRAMEBUFFER_VIRTUAL 0x3F000000
%define FONT_PHYSICAL 0x50000
%define TERMINAL_WINDOW_WIDTH 704
%define TERMINAL_WINDOW_HEIGHT 500
%define TERMINAL_SAVE_WIDTH (TERMINAL_WINDOW_WIDTH + 4)
%define TERMINAL_SAVE_HEIGHT (TERMINAL_WINDOW_HEIGHT + 4)
%define TERMINAL_SAVE_BUFFER 0x500000
%define TERMINAL_RENDER_BUFFER 0x600000
%define TERMINAL_RENDER_PITCH (TERMINAL_SAVE_WIDTH * 2)
%define ABOUT_WINDOW_WIDTH 704
%define ABOUT_WINDOW_HEIGHT 432
%define ABOUT_SAVE_BUFFER 0x700000
%define ABOUT_RENDER_BUFFER 0x1000000
%define GUI_MAX_WINDOWS 4
%define GUI_WINDOW_WIDTH 704
%define GUI_WINDOW_HEIGHT 500
%define GUI_MIN_WIDTH 200
%define GUI_MIN_HEIGHT 120
%define GUI_BUFFER_BASE 0x1300000
%define GUI_SLOT_STRIDE 0x200000
%define GUI_RENDER_OFFSET 0x100000
%define GUI_CONTENT_X 12
%define GUI_CONTENT_Y 42
%define GUI_CONTENT_WIDTH 680
%define GUI_CONTENT_HEIGHT 446
%define GUI_TITLE_MAX 31
%define GUI_TEXT_MAX 80
%define WM_WINDOW_NONE 0
%define WM_WINDOW_TERMINAL 1
%define WM_WINDOW_ABOUT 2
%define WM_WINDOW_GUI_FIRST 3
%define WM_WINDOW_LAST (WM_WINDOW_GUI_FIRST + GUI_MAX_WINDOWS - 1)
%define WM_STACK_COUNT WM_WINDOW_LAST
%define FOX_GUI_EVENT_KEY 1
%define FOX_GUI_EVENT_MOUSE_BUTTON 2
%define FOX_GUI_EVENT_CLOSE 3
%define FOX_GUI_EVENT_FOCUS 4
%define FOX_GUI_EVENT_BLUR 5
%define FOX_GUI_EVENT_RESIZE 6
%define FOX_GUI_MOD_SHIFT 1
%define FS_ENTRY_COUNT 128
%define FS_ENTRY_SIZE 32
%define FS_TYPE_FILE 2
%define FS_DELETED_MARKER 0xD7
%define CWD_PATH_BUFFER_SIZE (FS_ENTRY_COUNT * 21 + 2)
%define FS_HEADER_SECTOR 225
%define FS_DATA_START 235
%define FS_DATA_SECTORS 2645
%define ISO_DISK_IMAGE_LBA 35

%macro WRITE_TEXT 3
    mov edi, %1
    mov byte [text_attr], %2
    mov rsi, %3
    call write_text
%endmacro

%macro FILL_RECT 5
    mov edi, %1
    mov esi, %2
    mov edx, %3
    mov ecx, %4
    mov r8d, %5
    call fill_rect
%endmacro

%macro DRAW_TEXT 5
    mov edi, %1
    mov esi, %2
    mov edx, %3
    mov r8d, %4
    mov rcx, %5
    call draw_string
%endmacro

long_mode:
    cld
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov fs, ax
    mov gs, ax

    mov rsp, 0x90000
    mov al, [0x500]
    mov [cd_boot_mode], al
    xor rbp, rbp
    call setup_user_pages
    call setup_framebuffer
    mov rax, tss
    mov word [tss_descriptor + 2], ax
    shr rax, 16
    mov byte [tss_descriptor + 4], al
    shr rax, 8
    mov byte [tss_descriptor + 7], al
    shr rax, 8
    mov dword [tss_descriptor + 8], eax
    mov qword [tss + 4], 0x90000
    mov word [tss + 102], 104
    mov ax, 0x28
    ltr ax
    call setup_syscall_gate
    call setup_timer
    call setup_mouse
    call fs_mount

    mov byte [screen_mode], 0
    mov dword [mouse_x], 512
    mov dword [mouse_y], 384
    call draw_desktop
    call draw_mouse_cursor
    jmp user_program_finished

setup_user_pages:
    mov dword [0x3010], 0x4007
    mov edi, 0x4000
    mov eax, 0x400007
    mov ecx, 32
.user_pages:
    mov [rdi], eax
    mov dword [rdi + 4], 0
    add eax, 0x1000
    add rdi, 8
    loop .user_pages

    mov eax, 0x420003
    mov ecx, 480
.kernel_pages:
    mov [rdi], eax
    mov dword [rdi + 4], 0
    add eax, 0x1000
    add rdi, 8
    loop .kernel_pages

    mov rax, cr3
    mov cr3, rax
    ret

user_program_finished:
    mov rsp, 0x90000
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov byte [process_kind], 0
    cmp byte [screen_mode], 1
    jne .show_desktop
    cmp byte [graphics_ready], 1
    jne .show_text_terminal
    call draw_desktop
    call draw_mouse_cursor
    jmp keyboard_loop
.show_text_terminal:
    mov byte [screen_mode], 1
    call terminal_screen
    jmp keyboard_loop
.show_desktop:
    call draw_desktop
    call draw_mouse_cursor
    jmp keyboard_loop

keyboard_loop:
    call mouse_service
    cmp byte [graphics_ready], 1
    jne .wait_for_key
.wait_for_key:
    mov eax, [keyboard_head]
    cmp eax, [keyboard_tail]
    jne .key_available
    sti
    hlt
    jmp keyboard_loop
.key_available:
    mov ebx, [keyboard_tail]
    mov eax, ebx
    and eax, 255
    movzx eax, byte [keyboard_buffer + rax]
    inc ebx
    mov [keyboard_tail], ebx

    cmp al, 0x2A
    je .shift_down
    cmp al, 0x36
    je .shift_down
    test al, 0x80
    jnz .key_release
    cmp al, 0xE0
    je keyboard_loop

    cmp al, 0x3B
    je .show_terminal
    cmp al, 0x3C
    je .show_desktop
    cmp al, 0x3D
    je .launch_c_shell
    cmp byte [screen_mode], 1
    jne keyboard_loop
    cmp byte [graphics_ready], 1
    jne .terminal_key
    push rax
    call erase_mouse_cursor
    pop rax
.terminal_key:
    call terminal_key
    cmp byte [graphics_ready], 1
    jne keyboard_loop
    call draw_mouse_cursor
    jmp keyboard_loop

.shift_down:
    mov byte [shift_down], 1
    jmp keyboard_loop
.key_release:
    and al, 0x7F
    cmp al, 0x2A
    je .shift_up
    cmp al, 0x36
    je .shift_up
    jmp keyboard_loop
.shift_up:
    mov byte [shift_down], 0
    jmp keyboard_loop

.show_terminal:
    mov byte [applications_menu_open], 0
    cmp byte [graphics_ready], 1
    jne .show_text_terminal
    mov byte [terminal_visible], 1
    mov byte [wm_drag_window], 0
    mov al, WM_WINDOW_TERMINAL
    call wm_raise_window
    call draw_desktop
    call draw_mouse_cursor
    jmp keyboard_loop
.show_text_terminal:
    call terminal_screen
    jmp keyboard_loop

.show_desktop:
    mov byte [applications_menu_open], 0
    mov byte [terminal_visible], 0
    mov byte [wm_drag_window], 0
    cmp byte [welcome_visible], 0
    je .desktop_focus_none
    mov al, WM_WINDOW_ABOUT
    jmp .set_desktop_focus
.desktop_focus_none:
    mov al, WM_WINDOW_NONE
.set_desktop_focus:
    call wm_raise_window
    call draw_desktop
    call draw_mouse_cursor
    jmp keyboard_loop
.launch_c_shell:
    cmp byte [screen_mode], 0
    jne keyboard_loop
    mov byte [applications_menu_open], 0
    call launch_c_shell
    jmp keyboard_loop

setup_syscall_gate:
    mov rax, syscall_entry
    mov word [idt + 0x80 * 16], ax
    mov word [idt + 0x80 * 16 + 2], 0x08
    mov byte [idt + 0x80 * 16 + 4], 0
    mov byte [idt + 0x80 * 16 + 5], 0xEE
    shr rax, 16
    mov word [idt + 0x80 * 16 + 6], ax
    shr rax, 16
    mov dword [idt + 0x80 * 16 + 8], eax
    mov dword [idt + 0x80 * 16 + 12], 0
    lidt [idt_pointer]
    ret

setup_timer:
    mov rax, timer_irq
    mov word [idt + 32 * 16], ax
    mov word [idt + 32 * 16 + 2], 0x08
    mov byte [idt + 32 * 16 + 4], 0
    mov byte [idt + 32 * 16 + 5], 0x8E
    shr rax, 16
    mov word [idt + 32 * 16 + 6], ax
    shr rax, 16
    mov dword [idt + 32 * 16 + 8], eax
    mov dword [idt + 32 * 16 + 12], 0

    mov rax, keyboard_irq
    mov word [idt + 33 * 16], ax
    mov word [idt + 33 * 16 + 2], 0x08
    mov byte [idt + 33 * 16 + 4], 0
    mov byte [idt + 33 * 16 + 5], 0x8E
    shr rax, 16
    mov word [idt + 33 * 16 + 6], ax
    shr rax, 16
    mov dword [idt + 33 * 16 + 8], eax
    mov dword [idt + 33 * 16 + 12], 0

    mov al, 0x11
    out 0x20, al
    out 0xA0, al
    mov al, 0x20
    out 0x21, al
    mov al, 0x28
    out 0xA1, al
    mov al, 0x04
    out 0x21, al
    mov al, 0x02
    out 0xA1, al
    mov al, 0x01
    out 0x21, al
    out 0xA1, al
    mov al, 0xFC
    out 0x21, al
    mov al, 0xFF
    out 0xA1, al

    mov al, 0x36
    out 0x43, al
    mov ax, 11932
    out 0x40, al
    mov al, ah
    out 0x40, al
    ret

setup_mouse:
    push rbx
    cmp byte [graphics_ready], 1
    jne .done
    mov ecx, 0x10000
.wait_input:
    in al, 0x64
    test al, 2
    jz .enable_aux
    loop .wait_input
    jmp .done
.enable_aux:
    mov al, 0xA8
    out 0x64, al
    mov ecx, 0x10000
.wait_read_command:
    in al, 0x64
    test al, 2
    jz .read_command
    loop .wait_read_command
    jmp .done
.read_command:
    mov al, 0x20
    out 0x64, al
    mov ecx, 0x10000
.wait_command_byte:
    in al, 0x64
    test al, 1
    jnz .get_command_byte
    loop .wait_command_byte
    jmp .done
.get_command_byte:
    in al, 0x60
    or al, 2
    and al, 0xDF
    mov bl, al
    mov ecx, 0x10000
.wait_write_command:
    in al, 0x64
    test al, 2
    jz .write_command
    loop .wait_write_command
    jmp .done
.write_command:
    mov al, 0x60
    out 0x64, al
    mov ecx, 0x10000
.wait_command_data:
    in al, 0x64
    test al, 2
    jz .send_command_data
    loop .wait_command_data
    jmp .done
.send_command_data:
    mov al, bl
    out 0x60, al
    mov ecx, 0x10000
.wait_mouse_prefix:
    in al, 0x64
    test al, 2
    jz .send_mouse_prefix
    loop .wait_mouse_prefix
    jmp .done
.send_mouse_prefix:
    mov al, 0xD4
    out 0x64, al
    mov ecx, 0x10000
.wait_mouse_command:
    in al, 0x64
    test al, 2
    jz .send_mouse_command
    loop .wait_mouse_command
    jmp .done
.send_mouse_command:
    mov al, 0xF4
    out 0x60, al
    mov ecx, 0x10000
.wait_mouse_ack:
    in al, 0x64
    test al, 1
    jnz .check_mouse_ack
    loop .wait_mouse_ack
    jmp .done
.check_mouse_ack:
    in al, 0x60
    cmp al, 0xFA
    jne .done
    mov rax, mouse_irq
    mov word [idt + 44 * 16], ax
    mov word [idt + 44 * 16 + 2], 0x08
    mov byte [idt + 44 * 16 + 4], 0
    mov byte [idt + 44 * 16 + 5], 0x8E
    shr rax, 16
    mov word [idt + 44 * 16 + 6], ax
    shr rax, 16
    mov dword [idt + 44 * 16 + 8], eax
    mov dword [idt + 44 * 16 + 12], 0
    mov al, 0xF8
    out 0x21, al
    mov al, 0xEF
    out 0xA1, al
.done:
    pop rbx
    ret

keyboard_irq:
    cld
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    in al, 0x60
    movzx ebx, al
    mov eax, [keyboard_head]
    mov ecx, eax
    sub ecx, [keyboard_tail]
    cmp ecx, 256
    jae .acknowledge
    mov ecx, eax
    and ecx, 255
    mov [keyboard_buffer + rcx], bl
    inc eax
    mov [keyboard_head], eax

    xor ecx, ecx
.wake_reader:
    cmp ecx, PROCESS_COUNT
    jae .acknowledge
    mov rdx, rcx
    imul rdx, rdx, PROCESS_SIZE
    cmp qword [process_table + rdx], 4
    jne .next_reader
    mov qword [process_table + rdx], 1
    jmp .acknowledge
.next_reader:
    inc ecx
    jmp .wake_reader

.acknowledge:
    mov al, 0x20
    out 0x20, al
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    iretq

mouse_irq:
    cld
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    in al, 0x60
    movzx ebx, byte [mouse_packet_index]
    cmp ebx, 0
    jne .packet_data
    test al, 8
    jz .acknowledge
.packet_data:
    mov [mouse_packet + rbx], al
    inc ebx
    cmp ebx, 3
    jb .save_index
    mov byte [mouse_packet_index], 0
    mov al, [mouse_packet]
    mov bl, al
    test al, 0x40
    jnz .vertical_delta
    movsx eax, byte [mouse_packet + 1]
    add [mouse_x], eax
    cmp dword [mouse_x], 0
    jge .clamp_x_high
    mov dword [mouse_x], 0
    jmp .vertical_delta
.clamp_x_high:
    cmp dword [mouse_x], 1016
    jle .vertical_delta
    mov dword [mouse_x], 1016
.vertical_delta:
    test bl, 0x80
    jnz .update_buttons
    movsx eax, byte [mouse_packet + 2]
    sub [mouse_y], eax
    cmp dword [mouse_y], 0
    jge .clamp_y_high
    mov dword [mouse_y], 0
    jmp .update_buttons
.clamp_y_high:
    cmp dword [mouse_y], 756
    jle .update_buttons
    mov dword [mouse_y], 756
.update_buttons:
    mov al, bl
    and al, 7
    mov cl, [mouse_buttons]
    test al, 1
    jz .store_buttons
    test cl, 1
    jnz .store_buttons
    mov byte [mouse_click], 1
.store_buttons:
    mov [mouse_buttons], al
    mov byte [mouse_event], 1
    jmp .acknowledge
.save_index:
    mov [mouse_packet_index], bl
.acknowledge:
    mov al, 0x20
    out 0xA0, al
    out 0x20, al
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    iretq

timer_irq:
    cld
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    inc qword [timer_ticks]
    mov al, 0x20
    out 0x20, al

    test byte [rsp + 128], 3
    jz .return
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov [process_table + rbx + 24], rsp
    mov qword [process_table + rbx + 48], 1
    call schedule_process
.return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    iretq

enter_user_mode:
    mov ax, 0x23
    mov ds, ax
    mov es, ax
    push qword 0x23
    push qword 0x41FFD8
    pushfq
    or qword [rsp], 1 << 9
    push qword 0x1B
    push qword [user_entry]
    iretq

launch_c_shell:
    mov ax, 0x0720
    mov edi, 0xB8000
    mov ecx, 2000
    rep stosw
    mov qword [user_cursor], 0
    cmp byte [graphics_ready], 1
    jne .load_shell
    call clear_framebuffer
    FILL_RECT 0, 0, 1024, 36, 0x2104
    DRAW_TEXT 14, 10, 0xFFFF, 0x2104, shell_window_title
    mov byte [text_attr], 0x0F
    mov qword [user_cursor], 240
.load_shell:
    mov rsi, shell_name
    jmp launch_user_program

launch_user_program:
    mov dword [current_process], 0
    mov rdi, process_cwd
    xor eax, eax
    mov ecx, PROCESS_COUNT
    rep stosq
    call load_elf
    jc system_halt
    mov rdi, process_table
    xor eax, eax
    mov ecx, PROCESS_COUNT * PROCESS_SIZE / 8
    rep stosq
    mov rdi, fd_table
    xor eax, eax
    mov ecx, PROCESS_COUNT * FD_COUNT * FD_ENTRY_SIZE / 8
    rep stosq
    mov rdi, pipe_table
    mov ecx, PIPE_COUNT * PIPE_SIZE / 8
    rep stosq
    mov qword [process_table], 1
    mov qword [process_table + 8], 1
    mov qword [process_table + 16], 0
    mov qword [next_process_id], 2
    mov dword [current_process], 0
    mov qword [tss + 4], PROCESS_STACK_BASE + 0x4000
    mov byte [process_kind], 1
    jmp enter_user_mode

syscall_entry:
    cld
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    cmp rax, 1
    je .write
    cmp rax, 0
    je .read
    cmp rax, 2
    je .open
    cmp rax, 3
    je .close
    cmp rax, 22
    je .pipe
    cmp rax, 33
    je .dup2
    cmp rax, 39
    je .getpid
    cmp rax, 57
    je .fork
    cmp rax, 59
    je .exec
    cmp rax, 60
    je .exit
    cmp rax, 61
    je .wait
    cmp rax, 96
    je .ticks
    cmp rax, 24
    je .yield
    cmp rax, 4
    je .stat
    cmp rax, 5
    je .fstat
    cmp rax, 8
    je .lseek
    cmp rax, 82
    je .rename
    cmp rax, 78
    je .readdir
    cmp rax, 79
    je .getcwd
    cmp rax, 80
    je .chdir
    cmp rax, 83
    je .mkdir
    cmp rax, 84
    je .rmdir
    cmp rax, 87
    je .unlink
    cmp rax, 100
    je .gui_open
    cmp rax, 101
    je .gui_fill_rect
    cmp rax, 102
    je .gui_draw_text
    cmp rax, 103
    je .gui_poll_event
    cmp rax, 104
    je .gui_close
    cmp rax, 105
    je .gui_blit_rgb565
    cmp rax, 106
    je .gui_blit_rgb565_strided
    mov rax, -38
    jmp .return

.write:
    mov rax, rsi
    cmp rax, 0x400000
    jb .bad_pointer
    add rax, rdx
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov r12, rsi
    mov r13, rdx
    xor r14d, r14d
    mov rax, [rsp + 72]
    cmp rax, FD_COUNT
    jae .bad_descriptor
    imul rax, rax, FD_ENTRY_SIZE
    mov ebx, [current_process]
    imul rbx, rbx, FD_COUNT * FD_ENTRY_SIZE
    lea r15, [fd_table + rbx + rax]
    cmp qword [r15], 0
    je .write_console
    cmp qword [r15], 5
    je .write_disk_file
    cmp qword [r15], 3
    jne .bad_descriptor
    mov rax, [r15 + 8]
    cmp rax, PIPE_COUNT
    jae .bad_descriptor
    imul rax, rax, PIPE_SIZE
    lea r15, [pipe_table + rax]
.write_pipe:
    test r13, r13
    jz .write_done
    cmp qword [r15 + 8], 0
    je .pipe_broken
    cmp qword [r15 + 40], 1024
    jae .pipe_full
    mov rax, [r15 + 32]
    mov bl, [r12]
    mov [r15 + rax + 48], bl
    inc rax
    and eax, 1023
    mov [r15 + 32], rax
    inc qword [r15 + 40]
    inc r12
    dec r13
    inc r14
    jmp .write_pipe
.pipe_full:
    test r14, r14
    jnz .write_done
    mov rax, -11
    jmp .return
.pipe_broken:
    test r14, r14
    jnz .write_done
    mov rax, -32
    jmp .return
.write_console:
    cmp qword [rsp + 72], 1
    je .write_next
    cmp qword [rsp + 72], 2
    jne .bad_descriptor
.write_next:
    test r13, r13
    jz .write_done
    mov al, [r12]
    inc r12
    dec r13
    inc r14
    call console_putc
    jmp .write_next
.write_done:
    mov rax, r14
    jmp .return

.write_disk_file:
    cmp byte [fs_atapi_mode], 1
    je .read_only_filesystem
    cmp qword [r15 + 16], 0
    je .bad_descriptor
    mov rdi, [r15 + 8]
    call fs_entry_from_id
    test rax, rax
    jz .bad_descriptor
    mov rdx, rax
    mov rsi, r15
    mov rdi, r12
    mov rcx, r13
    call fs_write_file
    jmp .return

.open:
    mov r14, [rsp + 80]
    cmp r14, 6
    ja .open_bad_flags
    mov qword [fs_open_flags], 0
    mov qword [fs_open_create], 0
    mov qword [fs_open_truncate], 0
    test r14, r14
    jz .open_flags_ready
    cmp r14, 6
    je .open_create_readonly
    mov qword [fs_open_flags], 1
    cmp r14, 1
    je .open_create_truncate
    cmp r14, 2
    je .open_flags_ready
    cmp r14, 3
    je .open_create
    cmp r14, 4
    je .open_truncate
    cmp r14, 5
    je .open_create_truncate
    jmp .open_bad_flags
.open_create_readonly:
    mov qword [fs_open_create], 1
    jmp .open_flags_ready
.open_create:
    mov qword [fs_open_create], 1
    jmp .open_flags_ready
.open_truncate:
    mov qword [fs_open_truncate], 1
    jmp .open_flags_ready
.open_create_truncate:
    mov qword [fs_open_create], 1
    mov qword [fs_open_truncate], 1
.open_flags_ready:
    cmp byte [fs_atapi_mode], 1
    jne .open_path_ready
    test r14, r14
    jnz .open_readonly_error
.open_path_ready:
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    call fs_resolve
    jnc .open_disk_entry
    cmp byte [fs_missing_final], 1
    jne .no_entry
    mov rdi, [rsp + 72]
    call find_file
    jnc .open_initramfs_found
    cmp qword [fs_open_create], 0
    je .no_entry
    jmp .open_create_disk_file
.open_initramfs_found:
    cmp qword [fs_open_flags], 0
    jne .open_readonly_error
    mov r13, rax
    mov [fs_open_size], rdx
    mov qword [fs_open_kind], 1
    jmp .open_allocate_fd
.open_create_disk_file:
    mov rdi, [rsp + 72]
    mov al, 2
    call fs_create_entry
    jc .open_storage_error
    mov rdi, rax
    call fs_entry_id
    mov r13, rax
    mov qword [fs_open_kind], 5
    jmp .open_allocate_fd
.open_disk_entry:
    test rax, rax
    jz .open_root_path
    cmp byte [rax + 20], 1
    je .open_directory
    cmp byte [rax + 20], 2
    jne .no_entry
    cmp qword [fs_open_truncate], 0
    je .open_disk_file
    mov r13, rax
    mov rdi, r13
    call fs_truncate_file
    jc .open_storage_error
    mov rax, [fs_entry_pointer]
.open_disk_file:
    mov rdi, rax
    call fs_entry_id
    mov r13, rax
    mov qword [fs_open_kind], 5
    jmp .open_allocate_fd
.open_directory:
    cmp qword [fs_open_flags], 0
    jne .open_is_directory
    mov rdi, rax
    call fs_entry_id
    mov r13, rax
    mov qword [fs_open_kind], 6
    jmp .open_allocate_fd
.open_root_directory:
    xor r13d, r13d
    mov qword [fs_open_kind], 6
    jmp .open_allocate_fd
.open_root_path:
    cmp qword [fs_open_flags], 0
    jne .open_root_write
    jmp .open_root_directory
.open_root_write:
    mov rax, -21
    jmp .return
.open_is_directory:
    mov rax, -21
    jmp .return
.open_storage_error:
    mov rax, -5
    jmp .return
.open_readonly_error:
    mov rax, -30
    jmp .return
.open_bad_flags:
    mov rax, -22
    jmp .return
.open_allocate_fd:
    mov eax, [current_process]
    imul rax, rax, FD_COUNT * FD_ENTRY_SIZE
    lea r12, [fd_table + rax + 3 * FD_ENTRY_SIZE]
    mov ebx, 3
.open_slot:
    cmp qword [r12], 0
    je .open_found
    add r12, FD_ENTRY_SIZE
    inc ebx
    cmp ebx, 11
    jb .open_slot
    mov rax, -24
    jmp .return
.open_found:
    mov rax, [fs_open_kind]
    mov [r12], rax
    mov [r12 + 8], r13
    mov qword [r12 + 16], 0
    cmp rax, 1
    jne .open_not_initramfs
    mov rdx, [fs_open_size]
    mov [r12 + 16], rdx
    jmp .open_fd_ready
.open_not_initramfs:
    cmp rax, 5
    jne .open_fd_ready
    mov rdx, [fs_open_flags]
    mov [r12 + 16], rdx
.open_fd_ready:
    mov qword [r12 + 24], 0
    mov eax, ebx
    jmp .return

.close:
    mov rax, [rsp + 72]
    cmp rax, FD_COUNT
    jae .bad_descriptor
    imul rax, rax, FD_ENTRY_SIZE
    mov ebx, [current_process]
    imul rbx, rbx, FD_COUNT * FD_ENTRY_SIZE
    lea r12, [fd_table + rbx + rax]
    cmp qword [r12], 4
    je .bad_descriptor
    cmp qword [r12], 0
    je .close_standard
    mov rdi, r12
    call release_fd_entry
    jc .storage_unavailable
    xor eax, eax
    jmp .return
.close_standard:
    cmp qword [rsp + 72], 3
    jae .bad_descriptor
    mov qword [r12], 4
    xor eax, eax
    jmp .return

.pipe:
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000 - 8
    ja .bad_pointer
    mov r12, rdi
    mov eax, [current_process]
    imul rax, rax, FD_COUNT * FD_ENTRY_SIZE
    lea r13, [fd_table + rax + 3 * FD_ENTRY_SIZE]
    mov ebx, 3
    mov r14d, -1
    mov r15d, -1
.pipe_fd_scan:
    cmp qword [r13], 0
    je .pipe_fd_free
    cmp qword [r13], 4
    je .pipe_fd_free
    jmp .pipe_fd_next
.pipe_fd_free:
    cmp r14d, -1
    jne .pipe_second_fd
    mov r14d, ebx
    jmp .pipe_fd_next
.pipe_second_fd:
    mov r15d, ebx
    jmp .pipe_fds_ready
.pipe_fd_next:
    add r13, FD_ENTRY_SIZE
    inc ebx
    cmp ebx, FD_COUNT
    jb .pipe_fd_scan
    mov rax, -24
    jmp .return
.pipe_fds_ready:
    xor ebx, ebx
    mov r13, pipe_table
.pipe_slot_scan:
    cmp qword [r13], 0
    je .pipe_slot_found
    add r13, PIPE_SIZE
    inc ebx
    cmp ebx, PIPE_COUNT
    jb .pipe_slot_scan
    mov rax, -24
    jmp .return
.pipe_slot_found:
    mov qword [r13], 1
    mov qword [r13 + 8], 1
    mov qword [r13 + 16], 1
    mov qword [r13 + 24], 0
    mov qword [r13 + 32], 0
    mov qword [r13 + 40], 0
    mov eax, [current_process]
    imul rax, rax, FD_COUNT * FD_ENTRY_SIZE
    mov rdx, r14
    shl rdx, 5
    lea rdi, [fd_table + rax + rdx]
    mov qword [rdi], 2
    mov [rdi + 8], rbx
    mov rdx, r15
    shl rdx, 5
    lea rdi, [fd_table + rax + rdx]
    mov qword [rdi], 3
    mov [rdi + 8], rbx
    mov [r12], r14d
    mov [r12 + 4], r15d
    xor eax, eax
    jmp .return

.dup2:
    mov rax, [rsp + 72]
    cmp rax, FD_COUNT
    jae .bad_descriptor
    mov rdx, [rsp + 80]
    cmp rdx, FD_COUNT
    jae .bad_descriptor
    cmp rax, rdx
    je .dup_same
    mov ebx, [current_process]
    imul rbx, rbx, FD_COUNT * FD_ENTRY_SIZE
    imul rax, rax, FD_ENTRY_SIZE
    imul rdx, rdx, FD_ENTRY_SIZE
    lea r13, [fd_table + rbx + rax]
    lea r12, [fd_table + rbx + rdx]
    cmp qword [r13], 4
    je .bad_descriptor
    cmp qword [r12], 0
    je .dup_copy
    cmp qword [r12], 4
    je .dup_copy
    mov rdi, r12
    call release_fd_entry
    jc .storage_unavailable
.dup_copy:
    mov rsi, r13
    mov rdi, r12
    mov ecx, FD_ENTRY_SIZE / 8
    rep movsq
    cmp qword [r12], 2
    je .dup_reader
    cmp qword [r12], 3
    je .dup_writer
    mov rax, [rsp + 80]
    jmp .return
.dup_reader:
    mov rax, [r12 + 8]
    imul rax, rax, PIPE_SIZE
    inc qword [pipe_table + rax + 8]
    mov rax, [rsp + 80]
    jmp .return
.dup_writer:
    mov rax, [r12 + 8]
    imul rax, rax, PIPE_SIZE
    inc qword [pipe_table + rax + 16]
    mov rax, [rsp + 80]
    jmp .return
.dup_same:
    mov rax, [rsp + 72]
    jmp .return

.getpid:
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov rax, [process_table + rbx + 8]
    jmp .return

.ticks:
    mov rax, [timer_ticks]
    jmp .return

.stat:
    cmp byte [fs_ready], 0
    je .storage_unavailable
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    mov rax, [rsp + 80]
    cmp rax, 0x400000
    jb .bad_pointer
    add rax, 16
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov rax, [rsp + 80]
    mov [fs_stat_buffer], rax
    mov rdi, [rsp + 72]
    call fs_resolve
    jc .stat_initramfs
    mov rdi, [fs_stat_buffer]
    test rax, rax
    jz .stat_root
    movzx edx, byte [rax + 20]
    mov [rdi], rdx
    mov edx, [rax + 25]
    mov [rdi + 8], rdx
    xor eax, eax
    jmp .return
.stat_root:
    mov qword [rdi], 1
    mov qword [rdi + 8], 0
    xor eax, eax
    jmp .return
.stat_initramfs:
    cmp byte [fs_missing_final], 1
    jne .no_entry
    mov rdi, [rsp + 72]
    call find_file
    jc .no_entry
    mov rdi, [fs_stat_buffer]
    mov qword [rdi], 2
    mov [rdi + 8], rdx
    xor eax, eax
    jmp .return

.chdir:
    cmp byte [fs_ready], 1
    jne .storage_unavailable
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    cmp byte [rdi], 0
    je .no_entry
    call fs_resolve
    jc .chdir_missing
    test rax, rax
    jz .chdir_success
    cmp byte [rax + 20], 1
    jne .not_directory
.chdir_success:
    mov eax, [current_process]
    mov [process_cwd + rax * 8], rdx
    xor eax, eax
    jmp .return
.chdir_missing:
    cmp byte [fs_missing_final], 1
    je .chdir_missing_final
    cmp byte [fs_not_directory], 1
    je .not_directory
    jmp .no_entry
.chdir_missing_final:
    mov rdi, [rsp + 72]
    call find_file
    jnc .not_directory
    jmp .no_entry

.getcwd:
    cmp byte [fs_ready], 1
    jne .storage_unavailable
    mov r12, [rsp + 72]
    mov r13, [rsp + 80]
    cmp r12, 0x400000
    jb .bad_pointer
    cmp r12, 0x420000
    jae .bad_pointer
    test r13, r13
    jz .getcwd_range
    mov rax, r12
    add rax, r13
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    lea r14, [fs_cwd_buffer + CWD_PATH_BUFFER_SIZE - 1]
    mov byte [r14], 0
    mov eax, [current_process]
    mov r15, [process_cwd + rax * 8]
    xor ebx, ebx
.getcwd_component:
    test r15, r15
    jz .getcwd_root
    cmp ebx, FS_ENTRY_COUNT
    jae .storage_error
    mov rdi, r15
    call fs_entry_from_id
    test rax, rax
    jz .getcwd_missing
    cmp byte [rax + 31], FS_DELETED_MARKER
    je .getcwd_missing
    mov r8, rax
    xor ecx, ecx
.getcwd_name_length:
    cmp ecx, 20
    jae .storage_error
    cmp byte [r8 + rcx], 0
    je .getcwd_name_ready
    inc ecx
    jmp .getcwd_name_length
.getcwd_name_ready:
    test ecx, ecx
    jz .storage_error
    test ebx, ebx
    jz .getcwd_copy_name
    dec r14
    cmp r14, fs_cwd_buffer
    jb .getcwd_range
    mov byte [r14], '/'
.getcwd_copy_name:
    mov esi, ecx
.getcwd_copy_name_loop:
    test esi, esi
    jz .getcwd_parent
    dec esi
    dec r14
    cmp r14, fs_cwd_buffer
    jb .getcwd_range
    mov al, [r8 + rsi]
    mov [r14], al
    jmp .getcwd_copy_name_loop
.getcwd_parent:
    movzx r15d, word [r8 + 29]
    inc ebx
    jmp .getcwd_component
.getcwd_root:
    dec r14
    cmp r14, fs_cwd_buffer
    jb .getcwd_range
    mov byte [r14], '/'
    mov rax, fs_cwd_buffer + CWD_PATH_BUFFER_SIZE
    sub rax, r14
    cmp r13, rax
    jb .getcwd_range
    mov rsi, r14
    mov rdi, r12
    mov rcx, rax
    rep movsb
    mov rax, r12
    jmp .return
.getcwd_missing:
    mov rax, -2
    jmp .return
.getcwd_range:
    mov rax, -34
    jmp .return

.fstat:
    mov rdi, [rsp + 80]
    cmp rdi, 0x400000
    jb .bad_pointer
    mov rax, rdi
    add rax, 16
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov rax, [rsp + 72]
    cmp rax, FD_COUNT
    jae .bad_descriptor
    imul rax, rax, FD_ENTRY_SIZE
    mov ebx, [current_process]
    imul rbx, rbx, FD_COUNT * FD_ENTRY_SIZE
    lea r12, [fd_table + rbx + rax]
    mov rax, [r12]
    cmp rax, 1
    je .fstat_initramfs
    cmp rax, 5
    je .fstat_disk
    cmp rax, 6
    je .fstat_directory
    jmp .bad_descriptor
.fstat_initramfs:
    mov rdi, [rsp + 80]
    mov qword [rdi], 2
    mov rax, [r12 + 16]
    mov [rdi + 8], rax
    xor eax, eax
    jmp .return
.fstat_disk:
    mov rdi, [r12 + 8]
    call fs_entry_from_id
    test rax, rax
    jz .bad_descriptor
    mov rdi, [rsp + 80]
    movzx edx, byte [rax + 20]
    mov [rdi], rdx
    mov edx, [rax + 25]
    mov [rdi + 8], rdx
    xor eax, eax
    jmp .return
.fstat_directory:
    mov rdi, [rsp + 80]
    mov qword [rdi], 1
    mov qword [rdi + 8], 0
    xor eax, eax
    jmp .return

.lseek:
    mov rax, [rsp + 72]
    cmp rax, FD_COUNT
    jae .bad_descriptor
    imul rax, rax, FD_ENTRY_SIZE
    mov ebx, [current_process]
    imul rbx, rbx, FD_COUNT * FD_ENTRY_SIZE
    lea r12, [fd_table + rbx + rax]
    mov rax, [r12]
    cmp rax, 1
    je .lseek_file
    cmp rax, 5
    je .lseek_file
    cmp qword [rsp + 72], 3
    jb .lseek_not_seekable
    cmp rax, 2
    je .lseek_not_seekable
    cmp rax, 3
    je .lseek_not_seekable
    cmp rax, 6
    je .lseek_not_seekable
    jmp .bad_descriptor
.lseek_file:
    mov r13, [rsp + 80]
    mov r15, [rsp + 88]
    cmp r15, 0
    je .lseek_from_start
    cmp r15, 1
    je .lseek_from_current
    cmp r15, 2
    je .lseek_from_end
    jmp .lseek_invalid
.lseek_from_start:
    mov rax, r13
    test rax, rax
    js .lseek_invalid
    jmp .lseek_store
.lseek_from_current:
    mov rax, [r12 + 24]
    add rax, r13
    jo .lseek_invalid
    test rax, rax
    js .lseek_invalid
    jmp .lseek_store
.lseek_from_end:
    cmp qword [r12], 1
    je .lseek_initramfs_size
    mov rdi, [r12 + 8]
    call fs_entry_from_id
    test rax, rax
    jz .bad_descriptor
    mov eax, [rax + 25]
    jmp .lseek_add_offset
.lseek_initramfs_size:
    mov rax, [r12 + 16]
.lseek_add_offset:
    add rax, r13
    jo .lseek_invalid
    test rax, rax
    js .lseek_invalid
.lseek_store:
    mov [r12 + 24], rax
    jmp .return
.lseek_invalid:
    mov rax, -22
    jmp .return
.lseek_not_seekable:
    mov rax, -29
    jmp .return

.mkdir:
    cmp byte [fs_ready], 0
    je .storage_unavailable
    cmp byte [fs_atapi_mode], 1
    je .read_only_filesystem
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    call fs_resolve
    jnc .already_exists
    cmp byte [fs_missing_final], 0
    je .mkdir_invalid_parent
    mov rdi, [rsp + 72]
    call find_file
    jnc .already_exists
    mov al, 1
    call fs_create_entry
    jc .storage_full
    xor eax, eax
    jmp .return
.mkdir_invalid_parent:
    cmp byte [fs_not_directory], 1
    je .not_directory
    jmp .no_entry
.already_exists:
    mov rax, -17
    jmp .return
.storage_full:
    mov rax, -28
    jmp .return
.storage_unavailable:
    mov rax, -5
    jmp .return

.rmdir:
    cmp byte [fs_ready], 0
    je .storage_unavailable
    cmp byte [fs_atapi_mode], 1
    je .read_only_filesystem
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    call fs_resolve
    jnc .rmdir_found
    cmp byte [fs_missing_final], 1
    je .rmdir_missing_final
    cmp byte [fs_not_directory], 1
    je .not_directory
    jmp .no_entry
.rmdir_missing_final:
    mov rdi, [rsp + 72]
    call find_file
    jnc .not_directory
    jmp .no_entry
.rmdir_found:
    test rax, rax
    jz .rmdir_busy
    cmp byte [rax + 20], 1
    jne .not_directory
    mov r13, rdx
    xor ebx, ebx
.rmdir_check_cwd:
    cmp ebx, PROCESS_COUNT
    jae .rmdir_check_empty_start
    cmp [process_cwd + rbx * 8], r13
    je .rmdir_busy
    inc ebx
    jmp .rmdir_check_cwd
.rmdir_check_empty_start:
    xor ebx, ebx
.rmdir_check_empty:
    cmp ebx, FS_ENTRY_COUNT
    jae .rmdir_remove
    mov eax, ebx
    shl rax, 5
    lea rdx, [fs_table + rax]
    cmp byte [rdx + 20], 0
    je .rmdir_empty_next
    cmp byte [rdx + 31], FS_DELETED_MARKER
    je .rmdir_empty_next
    movzx eax, word [rdx + 29]
    cmp rax, r13
    je .rmdir_not_empty
.rmdir_empty_next:
    inc ebx
    jmp .rmdir_check_empty
.rmdir_remove:
    mov rdi, r13
    call fs_entry_from_id
    test rax, rax
    jz .storage_error
    mov byte [rax + 31], FS_DELETED_MARKER
    call fs_sync_metadata
    jc .storage_error
    call fs_reap_deleted_entries
    jc .storage_error
    xor eax, eax
    jmp .return
.rmdir_busy:
    mov rax, -16
    jmp .return
.rmdir_not_empty:
    mov rax, -39
    jmp .return
.not_directory:
    mov rax, -20
    jmp .return

.unlink:
    cmp byte [fs_ready], 1
    jne .storage_unavailable
    cmp byte [fs_atapi_mode], 1
    je .read_only_filesystem
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    call fs_resolve
    jc .unlink_missing
    test rax, rax
    jz .unlink_is_directory
    cmp byte [rax + 20], 1
    je .unlink_is_directory
    cmp byte [rax + 20], FS_TYPE_FILE
    jne .no_entry
    mov byte [rax + 31], FS_DELETED_MARKER
    call fs_sync_metadata
    jc .storage_error
    call fs_reap_deleted_entries
    jc .storage_error
    xor eax, eax
    jmp .return
.unlink_missing:
    cmp byte [fs_missing_final], 1
    jne .no_entry
    mov rdi, [rsp + 72]
    call find_file
    jnc .read_only_filesystem
    jmp .no_entry
.unlink_is_directory:
    mov rax, -21
    jmp .return
.read_only_filesystem:
    mov rax, -30
    jmp .return
.storage_error:
    mov rax, -5
    jmp .return

.rename:
    cmp byte [fs_ready], 1
    jne .storage_unavailable
    cmp byte [fs_atapi_mode], 1
    je .read_only_filesystem
    mov rdi, [rsp + 72]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    call fs_resolve
    jc .rename_source_missing
    test rax, rax
    jz .rename_busy
    cmp byte [rax + 20], 1
    je .rename_source_valid
    cmp byte [rax + 20], FS_TYPE_FILE
    jne .rename_invalid
.rename_source_valid:
    mov [fs_rename_source_id], rdx
    mov rdi, [rsp + 80]
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    call fs_resolve
    jc .rename_target_missing
    test rax, rax
    jz .rename_busy
    mov [fs_rename_target_id], rdx
    jmp .rename_save_target
.rename_target_missing:
    cmp byte [fs_missing_final], 1
    jne .no_entry
    mov qword [fs_rename_target_id], 0
    mov rax, [fs_parent_id]
    mov [fs_rename_parent_id], rax
    lea rsi, [fs_name_buffer]
    lea rdi, [fs_rename_name]
    mov ecx, 20
    rep movsb
    mov rdi, [rsp + 80]
    call find_file
    jnc .read_only_filesystem
    jmp .rename_target_saved
.rename_save_target:
    mov rax, [fs_parent_id]
    mov [fs_rename_parent_id], rax
    lea rsi, [fs_name_buffer]
    lea rdi, [fs_rename_name]
    mov ecx, 20
    rep movsb
.rename_target_saved:
    mov rax, [fs_rename_target_id]
    cmp rax, [fs_rename_source_id]
    je .rename_success
    mov rdi, [fs_rename_source_id]
    call fs_entry_from_id
    test rax, rax
    jz .storage_error
    mov r12, rax
    cmp byte [r12 + 20], 1
    jne .rename_target_type
    mov r14, [fs_rename_parent_id]
    mov ecx, FS_ENTRY_COUNT
.rename_check_cycle:
    test r14, r14
    jz .rename_target_type
    cmp r14, [fs_rename_source_id]
    je .rename_invalid
    mov rdi, r14
    call fs_entry_from_id
    test rax, rax
    jz .storage_error
    movzx r14d, word [rax + 29]
    dec ecx
    jnz .rename_check_cycle
    test r14, r14
    jnz .rename_invalid
.rename_target_type:
    cmp qword [fs_rename_target_id], 0
    je .rename_apply
    mov rdi, [fs_rename_target_id]
    call fs_entry_from_id
    test rax, rax
    jz .storage_error
    mov r13, rax
    mov al, [r12 + 20]
    cmp al, 1
    je .rename_source_directory
    cmp byte [r13 + 20], 1
    je .rename_is_directory
    cmp byte [r13 + 20], FS_TYPE_FILE
    jne .rename_invalid
    jmp .rename_apply
.rename_source_directory:
    cmp byte [r13 + 20], 1
    jne .rename_not_directory
    mov rax, [fs_rename_target_id]
    xor ecx, ecx
.rename_check_cwd:
    cmp ecx, PROCESS_COUNT
    jae .rename_check_target_empty
    cmp [process_cwd + rcx * 8], rax
    je .rename_busy
    inc ecx
    jmp .rename_check_cwd
.rename_check_target_empty:
    xor ebx, ebx
.rename_check_empty:
    cmp ebx, FS_ENTRY_COUNT
    jae .rename_apply
    mov eax, ebx
    shl rax, 5
    lea rdx, [fs_table + rax]
    cmp byte [rdx + 20], 0
    je .rename_empty_next
    cmp byte [rdx + 31], FS_DELETED_MARKER
    je .rename_empty_next
    movzx eax, word [rdx + 29]
    cmp rax, [fs_rename_target_id]
    je .rename_directory_not_empty
.rename_empty_next:
    inc ebx
    jmp .rename_check_empty
.rename_apply:
    cmp qword [fs_rename_target_id], 0
    je .rename_update_source
    mov byte [r13 + 31], FS_DELETED_MARKER
.rename_update_source:
    lea rsi, [fs_rename_name]
    mov rdi, r12
    mov ecx, 20
    rep movsb
    mov rax, [fs_rename_parent_id]
    mov [r12 + 29], ax
    call fs_sync_metadata
    jc .storage_error
    call fs_reap_deleted_entries
    jc .storage_error
.rename_success:
    xor eax, eax
    jmp .return
.rename_source_missing:
    cmp byte [fs_missing_final], 1
    jne .no_entry
    mov rdi, [rsp + 72]
    call find_file
    jnc .read_only_filesystem
    jmp .no_entry
.rename_directory_not_empty:
    mov rax, -39
    jmp .return
.rename_is_directory:
    mov rax, -21
    jmp .return
.rename_not_directory:
    mov rax, -20
    jmp .return
.rename_busy:
    mov rax, -16
    jmp .return
.rename_invalid:
    mov rax, -22
    jmp .return

.readdir:
    cmp byte [fs_ready], 0
    je .storage_unavailable
    mov rax, [rsp + 72]
    cmp rax, FD_COUNT
    jae .bad_descriptor
    imul rax, rax, FD_ENTRY_SIZE
    mov ebx, [current_process]
    imul rbx, rbx, FD_COUNT * FD_ENTRY_SIZE
    lea r12, [fd_table + rbx + rax]
    cmp qword [r12], 6
    jne .bad_descriptor
    cmp qword [rsp + 88], 32
    jb .bad_pointer
    mov r13, [rsp + 80]
    cmp r13, 0x400000
    jb .bad_pointer
    mov rax, r13
    add rax, 32
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov r14, [r12 + 8]
.readdir_next:
    mov r15, [r12 + 24]
    cmp r15, FS_ENTRY_COUNT
    jae .readdir_initramfs
    inc qword [r12 + 24]
    mov rax, r15
    shl rax, 5
    lea rbx, [fs_table + rax]
    cmp byte [rbx + 20], 0
    je .readdir_next
    cmp byte [rbx + 31], FS_DELETED_MARKER
    je .readdir_next
    movzx eax, word [rbx + 29]
    cmp rax, r14
    jne .readdir_next
    mov rdi, r13
    xor eax, eax
    mov ecx, 4
    rep stosq
    lea rdi, [r13]
    lea rsi, [rbx]
    mov eax, r15d
    inc eax
    mov [rdi], eax
    mov al, [rsi + 20]
    mov [rdi + 4], al
    add rdi, 5
    mov ecx, 20
    rep movsb
    mov eax, 32
    jmp .return
.readdir_initramfs:
    test r14, r14
    jnz .read_empty
    mov r9, 0x20000
    mov rax, 0x3130305346584F46
    cmp [r9], rax
    jne .read_empty
    mov r10d, [r9 + 8]
    cmp r10d, 32
    ja .read_empty
    mov r11d, [r9 + 12]
    cmp r11d, 49152
    ja .read_empty
    mov eax, r10d
    imul eax, 48
    add eax, 16
    cmp eax, r11d
    ja .read_empty
.readdir_initramfs_next:
    mov r15, [r12 + 24]
    sub r15, FS_ENTRY_COUNT
    cmp r15, r10
    jae .read_empty
    inc qword [r12 + 24]
    mov rax, r15
    imul rax, 48
    lea r8, [r9 + rax + 16]
    xor edx, edx
.readdir_name_check:
    cmp edx, 27
    jae .readdir_initramfs_next
    cmp byte [r8 + rdx], 0
    je .readdir_name_valid
    inc edx
    jmp .readdir_name_check
.readdir_name_valid:
    test edx, edx
    jz .readdir_initramfs_next
    xor ecx, ecx
.readdir_duplicate_scan:
    cmp ecx, FS_ENTRY_COUNT
    jae .readdir_emit_initramfs
    mov eax, ecx
    shl rax, 5
    lea rbx, [fs_table + rax]
    cmp byte [rbx + 20], 0
    je .readdir_duplicate_next
    cmp byte [rbx + 31], FS_DELETED_MARKER
    je .readdir_duplicate_next
    cmp word [rbx + 29], 0
    jne .readdir_duplicate_next
    xor edx, edx
.readdir_duplicate_compare:
    cmp edx, 20
    jae .readdir_duplicate_next
    mov al, [rbx + rdx]
    cmp al, [r8 + rdx]
    jne .readdir_duplicate_next
    test al, al
    jz .readdir_initramfs_next
    inc edx
    jmp .readdir_duplicate_compare
.readdir_duplicate_next:
    inc ecx
    jmp .readdir_duplicate_scan
.readdir_emit_initramfs:
    mov rdi, r13
    xor eax, eax
    mov ecx, 4
    rep stosq
    mov eax, r15d
    or eax, 0x80000000
    mov [r13], eax
    mov byte [r13 + 4], FS_TYPE_FILE
    lea rdi, [r13 + 5]
    mov rsi, r8
    mov ecx, 27
    rep movsb
    mov eax, 32
    jmp .return

.read:
    mov rax, [rsp + 72]
    cmp rax, FD_COUNT
    jae .bad_descriptor
    imul rax, rax, FD_ENTRY_SIZE
    mov ebx, [current_process]
    imul rbx, rbx, FD_COUNT * FD_ENTRY_SIZE
    lea r12, [fd_table + rbx + rax]
    cmp qword [r12], 4
    je .bad_descriptor
    mov rax, [r12]
    cmp rax, 2
    je .read_pipe
    cmp rax, 5
    jne .read_check_initramfs
    cmp qword [r12 + 16], 1
    je .bad_descriptor
    jmp .read_file_validate
.read_check_initramfs:
    cmp rax, 1
    je .read_file_validate
    cmp rax, 6
    je .bad_descriptor
    cmp qword [rsp + 72], 0
    je .read_keyboard
    jmp .bad_descriptor
.read_file_validate:
    mov r13, [rsp + 80]
    mov r14, [rsp + 88]
    test r14, r14
    jz .read_empty
    mov rax, r13
    cmp rax, 0x400000
    jb .bad_pointer
    add rax, r14
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    cmp qword [r12], 5
    jne .read_initramfs_file
    mov rdi, [r12 + 8]
    call fs_entry_from_id
    test rax, rax
    jz .bad_descriptor
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call fs_read_file
    jmp .return
.read_initramfs_file:
    jmp .read_file

.read_keyboard:
    mov r12, [rsp + 80]
    mov r13, [rsp + 88]
    test r13, r13
    jz .read_empty
    mov rax, r12
    cmp rax, 0x400000
    jb .bad_pointer
    add rax, r13
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    xor r14d, r14d

.read_key:
    mov eax, [keyboard_tail]
    cmp eax, [keyboard_head]
    je .read_block
    mov ebx, eax
    and ebx, 255
    movzx eax, byte [keyboard_buffer + rbx]
    inc dword [keyboard_tail]
    cmp al, 0x2A
    je .read_shift_down
    cmp al, 0x36
    je .read_shift_down
    cmp al, 0xAA
    je .read_shift_up
    cmp al, 0xB6
    je .read_shift_up
    test al, 0x80
    jnz .read_key
    cmp al, 0xE0
    je .read_key
    cmp al, 0x1C
    je .read_enter
    cmp al, 0x0E
    je .read_backspace
    movzx ebx, al
    cmp ebx, 127
    ja .read_key
    cmp byte [shift_down], 0
    je .read_unshifted
    cmp bl, 0x2B
    je .read_pipe_character
    cmp bl, 0x27
    je .read_colon_character
.read_unshifted:
    mov al, [keymap + rbx]
    test al, al
    jz .read_key
    jmp .read_store_character
.read_pipe_character:
    mov al, '|'
    jmp .read_store_character
.read_colon_character:
    mov al, ':'
.read_store_character:
    mov [r12 + r14], al
    inc r14
    call console_putc
    cmp r14, r13
    jb .read_key
    jmp .read_done

.read_backspace:
    test r14, r14
    jz .read_key
    dec r14
    mov byte [r12 + r14], 0
    mov al, 8
    call console_putc
    jmp .read_key
.read_shift_down:
    mov byte [shift_down], 1
    jmp .read_key
.read_shift_up:
    mov byte [shift_down], 0
    jmp .read_key

.read_block:
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov qword [process_table + rbx], 4
    mov qword [process_table + rbx + 40], 1
    mov [process_table + rbx + 24], rsp
    mov [process_table + rbx + 56], r12
    mov [process_table + rbx + 64], r13
    mov [process_table + rbx + 72], r14
    call schedule_process

.read_resume:
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov qword [process_table + rbx + 40], 0
    mov r12, [process_table + rbx + 56]
    mov r13, [process_table + rbx + 64]
    mov r14, [process_table + rbx + 72]
    jmp .read_key

.read_enter:
    mov byte [r12 + r14], 10
    inc r14
    mov al, 10
    call console_putc
.read_done:
    mov rax, r14
    jmp .return
.read_file:
    mov rax, [r12 + 24]
    cmp rax, [r12 + 16]
    jae .read_empty
    mov r15, [r12 + 16]
    sub r15, rax
    cmp r15, r14
    cmova r15, r14
    mov rsi, [r12 + 8]
    add rsi, rax
    mov rdi, r13
    mov rcx, r15
    rep movsb
    add [r12 + 24], r15
    mov rax, r15
    jmp .return
.read_pipe:
    mov rax, [r12 + 8]
    cmp rax, PIPE_COUNT
    jae .bad_descriptor
    imul rax, rax, PIPE_SIZE
    lea r15, [pipe_table + rax]
    mov r13, [rsp + 80]
    mov r14, [rsp + 88]
    test r14, r14
    jz .read_empty
    mov rax, r13
    cmp rax, 0x400000
    jb .bad_pointer
    add rax, r14
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    cmp qword [r15 + 40], 0
    jne .read_pipe_data
    cmp qword [r15 + 16], 0
    je .read_empty
    mov rax, -11
    jmp .return
.read_pipe_data:
    xor ebx, ebx
.read_pipe_loop:
    cmp rbx, r14
    jae .read_pipe_done
    cmp qword [r15 + 40], 0
    je .read_pipe_done
    mov rax, [r15 + 24]
    mov dl, [r15 + rax + 48]
    mov [r13 + rbx], dl
    inc rax
    and eax, 1023
    mov [r15 + 24], rax
    dec qword [r15 + 40]
    inc rbx
    jmp .read_pipe_loop
.read_pipe_done:
    mov rax, rbx
    jmp .return
.read_empty:
    xor eax, eax
    jmp .return
.bad_descriptor:
    mov rax, -9
    jmp .return

.no_entry:
    mov rax, -2
    jmp .return

.bad_pointer:
    mov rax, -14
    jmp .return

.exec:
    mov rdi, [rsp + 80]
    mov rsi, [rsp + 88]
    call copy_exec_arguments
    jc .bad_arguments
    mov rdi, [rsp + 40]
    call copy_exec_environment
    jc .bad_arguments
    mov rsi, [rsp + 72]
    cmp rsi, 0x400000
    jb .bad_pointer
    cmp rsi, 0x420000
    jae .bad_pointer
    call load_elf
    jc .exec_not_found
    call setup_user_arguments
    mov byte [process_kind], 2
    mov rsp, 0x90000
    jmp enter_user_mode
.exec_not_found:
    mov rax, -2
    jmp .return
.bad_arguments:
    mov rax, -22
    jmp .return

.exit:
    call gui_release_process_windows
    call close_process_fds
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov eax, [current_process]
    mov qword [process_cwd + rax * 8], 0
    call fs_reap_deleted_entries
    cmp qword [process_table + rbx + 16], 0
    je .exit_root
    mov r12, [process_table + rbx + 16]
    mov qword [process_table + rbx], 3
    xor r13d, r13d
.wake_parent:
    cmp r13d, PROCESS_COUNT
    jae .schedule_exit
    mov r14, r13
    imul r14, r14, PROCESS_SIZE
    cmp qword [process_table + r14], 2
    jne .next_parent
    cmp qword [process_table + r14 + 8], r12
    jne .next_parent
    mov qword [process_table + r14], 1
    mov rax, [process_table + rbx + 8]
    mov [process_table + r14 + 32], rax
    mov qword [process_table + rbx], 0
    jmp .schedule_exit
.next_parent:
    inc r13d
    jmp .wake_parent
.schedule_exit:
    call schedule_process
.exit_root:
    mov qword [process_table + rbx], 0
    mov byte [process_kind], 0
    mov rsp, 0x90000
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    jmp user_program_finished

.fork:
    call fork_process
    jmp .return

.wait:
    call wait_process
    test rax, rax
    js .return
    jmp syscall_entry.return

.yield:
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov qword [process_table + rbx], 1
    mov [process_table + rbx + 24], rsp
    call schedule_process

.gui_open:
    mov rdi, [rsp + 72]
    mov rsi, [rsp + 80]
    mov rdx, [rsp + 88]
    call gui_open_window
    jmp .return
.gui_fill_rect:
    mov rdi, [rsp + 72]
    call gui_fill_rectangle
    jmp .return
.gui_draw_text:
    mov rdi, [rsp + 72]
    call gui_draw_text_line
    jmp .return
.gui_poll_event:
    mov rdi, [rsp + 72]
    mov rsi, [rsp + 80]
    call gui_poll_window_event
    jmp .return
.gui_close:
    mov rdi, [rsp + 72]
    call gui_close_window
    jmp .return
.gui_blit_rgb565:
    mov rdi, [rsp + 72]
    call gui_blit_rgb565
    jmp .return
.gui_blit_rgb565_strided:
    mov rdi, [rsp + 72]
    call gui_blit_rgb565_strided
    jmp .return

.return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    iretq

gui_open_window:
    push rbx
    push r12
    push r13
    push r14
    cmp byte [graphics_ready], 1
    jne .no_graphics
    cmp rsi, GUI_MIN_WIDTH
    jb .invalid
    cmp rsi, GUI_WINDOW_WIDTH
    ja .invalid
    cmp rdx, GUI_MIN_HEIGHT
    jb .invalid
    cmp rdx, GUI_WINDOW_HEIGHT
    ja .invalid
    mov [gui_open_width], esi
    mov [gui_open_height], edx
    xor r13d, r13d
.find_slot:
    cmp r13d, GUI_MAX_WINDOWS
    jae .busy
    cmp qword [gui_window_owner_pid + r13 * 8], 0
    je .slot_ready
    inc r13d
    jmp .find_slot
.slot_ready:
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    mov r12, rdi
    mov eax, r13d
    shl rax, 5
    lea rbx, [gui_titles + rax]
    xor ecx, ecx
.copy_title:
    mov rax, r12
    add rax, rcx
    jc .bad_pointer
    cmp rax, 0x420000
    jae .bad_pointer
    mov al, [r12 + rcx]
    mov [rbx + rcx], al
    test al, al
    jz .title_ready
    cmp ecx, GUI_TITLE_MAX
    jae .too_long
    inc ecx
    jmp .copy_title
.title_ready:
    test ecx, ecx
    jz .invalid
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov rax, [process_table + rbx + 8]
    mov [gui_window_owner_pid + r13 * 8], rax
    mov byte [gui_window_visible + r13], 1
    mov byte [gui_close_pending + r13], 0
    mov byte [gui_focus_state + r13], 0
    mov byte [gui_resize_pending + r13], 0
    mov byte [gui_event_pending_type + r13 * 4], 0
    mov eax, [gui_open_width]
    mov [gui_window_width + r13 * 4], eax
    mov eax, [gui_open_height]
    mov [gui_window_height + r13 * 4], eax
    mov eax, r13d
    imul eax, eax, 40
    add eax, 160
    mov [gui_window_x + r13 * 4], eax
    mov eax, r13d
    imul eax, eax, 32
    add eax, 90
    mov [gui_window_y + r13 * 4], eax
    mov eax, [gui_next_handle]
    test eax, eax
    jnz .handle_ready
    mov eax, 1
.handle_ready:
    mov [gui_window_handles + r13 * 4], eax
    mov [gui_return_handle], eax
    inc eax
    mov [gui_next_handle], eax
    mov [gui_active_slot], r13d
    mov eax, r13d
    add eax, WM_WINDOW_GUI_FIRST
    mov [wm_active_window], al
    call wm_raise_window
    mov byte [gui_clear_client], 1
    call gui_render_frame
    mov byte [gui_clear_client], 0
    call draw_desktop
    call draw_mouse_cursor
    mov eax, [gui_return_handle]
    jmp .done
.no_graphics:
    mov rax, -19
    jmp .done
.busy:
    mov rax, -16
    jmp .done
.bad_pointer:
    mov rax, -14
    jmp .done
.too_long:
    mov rax, -36
    jmp .done
.invalid:
    mov rax, -22
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

gui_lookup_handle:
    test edi, edi
    jz .not_found
    mov eax, [current_process]
    imul rax, rax, PROCESS_SIZE
    mov r8, [process_table + rax + 8]
    xor ecx, ecx
.search:
    cmp ecx, GUI_MAX_WINDOWS
    jae .not_found
    cmp [gui_window_handles + rcx * 4], edi
    je .found
    inc ecx
    jmp .search
.found:
    cmp [gui_window_owner_pid + rcx * 8], r8
    jne .permission
    mov eax, ecx
    ret
.not_found:
    mov rax, -9
    ret
.permission:
    mov rax, -13
    ret

gui_fill_rectangle:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, 0x400000
    jb .bad_pointer
    mov rax, rdi
    add rax, 24
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov r12, rdi
    mov edi, [r12]
    call gui_lookup_handle
    test eax, eax
    js .done
    mov [gui_active_slot], eax
    cmp byte [gui_window_visible + rax], 1
    jne .closed
    mov r13d, [r12 + 4]
    mov r14d, [r12 + 8]
    mov r15d, [r12 + 12]
    mov ebx, [r12 + 16]
    test r15d, r15d
    jz .invalid
    test ebx, ebx
    jz .invalid
    mov eax, [gui_active_slot]
    mov eax, [gui_window_width + rax * 4]
    sub eax, GUI_CONTENT_X * 2
    mov edx, r13d
    add edx, r15d
    jc .invalid
    cmp edx, eax
    ja .invalid
    mov eax, [gui_active_slot]
    mov eax, [gui_window_height + rax * 4]
    sub eax, GUI_CONTENT_Y + 12
    mov edx, r14d
    add edx, ebx
    jc .invalid
    cmp edx, eax
    ja .invalid
    call gui_begin_render
    mov eax, [gui_active_slot]
    mov edi, [gui_window_x + rax * 4]
    add edi, GUI_CONTENT_X
    add edi, r13d
    mov eax, [gui_active_slot]
    mov esi, [gui_window_y + rax * 4]
    add esi, GUI_CONTENT_Y
    add esi, r14d
    mov edx, r15d
    mov ecx, ebx
    movzx r8d, word [r12 + 20]
    call fill_rect
    call gui_end_render
    xor eax, eax
    jmp .done
.bad_pointer:
    mov rax, -14
    jmp .done
.closed:
    mov rax, -32
    jmp .done
.invalid:
    mov rax, -22
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

gui_draw_text_line:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, 0x400000
    jb .bad_pointer
    mov rax, rdi
    add rax, 24
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov r12, rdi
    mov edi, [r12]
    call gui_lookup_handle
    test eax, eax
    js .done
    mov [gui_active_slot], eax
    cmp byte [gui_window_visible + rax], 1
    jne .closed
    mov r13d, [r12 + 4]
    mov r14d, [r12 + 8]
    movzx r15d, word [r12 + 12]
    movzx ebx, word [r12 + 14]
    mov rdi, [r12 + 16]
    cmp r13d, GUI_CONTENT_WIDTH
    jae .invalid
    mov eax, r14d
    add eax, 16
    jc .invalid
    mov edx, [gui_active_slot]
    mov edx, [gui_window_height + rdx * 4]
    sub edx, GUI_CONTENT_Y + 12
    cmp eax, edx
    ja .invalid
    cmp rdi, 0x400000
    jb .bad_pointer
    cmp rdi, 0x420000
    jae .bad_pointer
    xor ecx, ecx
.copy_text:
    mov rax, rdi
    add rax, rcx
    jc .bad_pointer
    cmp rax, 0x420000
    jae .bad_pointer
    mov al, [rdi + rcx]
    test al, al
    jz .text_ready
    cmp al, 10
    je .invalid
    cmp ecx, GUI_TEXT_MAX
    jae .too_long
    mov [gui_text_buffer + rcx], al
    inc ecx
    jmp .copy_text
.text_ready:
    mov byte [gui_text_buffer + rcx], 0
    mov eax, ecx
    shl eax, 3
    add eax, r13d
    jc .invalid
    mov edx, [gui_active_slot]
    mov edx, [gui_window_width + rdx * 4]
    sub edx, GUI_CONTENT_X * 2
    cmp eax, edx
    ja .invalid
    call gui_begin_render
    mov eax, [gui_active_slot]
    mov edi, [gui_window_x + rax * 4]
    add edi, GUI_CONTENT_X
    add edi, r13d
    mov eax, [gui_active_slot]
    mov esi, [gui_window_y + rax * 4]
    add esi, GUI_CONTENT_Y
    add esi, r14d
    mov edx, r15d
    mov r8d, ebx
    mov rcx, gui_text_buffer
    call draw_string
    call gui_end_render
    xor eax, eax
    jmp .done
.bad_pointer:
    mov rax, -14
    jmp .done
.closed:
    mov rax, -32
    jmp .done
.too_long:
    mov rax, -36
    jmp .done
.invalid:
    mov rax, -22
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

gui_blit_rgb565:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, 0x400000
    jb .bad_pointer
    mov rax, rdi
    add rax, 32
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov r12, rdi
    mov edi, [r12]
    call gui_lookup_handle
    test eax, eax
    js .done
    mov [gui_active_slot], eax
    cmp byte [gui_window_visible + rax], 1
    jne .closed
    mov ebx, [r12 + 4]
    mov r13d, [r12 + 8]
    mov r14d, [r12 + 12]
    mov r15d, [r12 + 16]
    test r14d, r14d
    jz .invalid
    test r15d, r15d
    jz .invalid
    cmp r14d, GUI_CONTENT_WIDTH
    ja .invalid
    cmp r15d, GUI_CONTENT_HEIGHT
    ja .invalid
    mov [gui_blit_source_width], r14d
    mov rax, [r12 + 24]
    mov [gui_blit_pixels], rax
    mov rdi, [gui_blit_pixels]
    cmp rdi, 0x400000
    jb .bad_pointer
    mov eax, r14d
    imul rax, r15
    shl rax, 1
    mov rdx, rdi
    add rdx, rax
    jc .bad_pointer
    cmp rdx, 0x420000
    ja .bad_pointer

    mov eax, [gui_active_slot]
    mov eax, [gui_window_width + rax * 4]
    sub eax, GUI_CONTENT_X * 2
    cmp ebx, eax
    jae .empty
    sub eax, ebx
    cmp r14d, eax
    jbe .width_ready
    mov r14d, eax
.width_ready:
    mov [gui_blit_copy_width], r14d
    mov eax, [gui_active_slot]
    mov eax, [gui_window_height + rax * 4]
    sub eax, GUI_CONTENT_Y + 12
    cmp r13d, eax
    jae .empty
    sub eax, r13d
    cmp r15d, eax
    jbe .height_ready
    mov r15d, eax
.height_ready:
    mov [gui_blit_copy_height], r15d
    mov dword [gui_blit_row], 0
    call gui_begin_render
.copy_row:
    mov eax, [gui_blit_row]
    cmp eax, [gui_blit_copy_height]
    jae .finish
    imul eax, [gui_blit_source_width]
    shl eax, 1
    mov rsi, [gui_blit_pixels]
    add rsi, rax
    mov eax, [gui_active_slot]
    mov edx, [gui_window_y + rax * 4]
    add edx, GUI_CONTENT_Y
    add edx, r13d
    add edx, [gui_blit_row]
    sub edx, [wm_render_y]
    add edx, 2
    imul edx, [framebuffer_pitch]
    mov rax, [framebuffer_address]
    add rax, rdx
    mov edx, [gui_active_slot]
    mov edx, [gui_window_x + rdx * 4]
    add edx, GUI_CONTENT_X
    add edx, ebx
    sub edx, [wm_render_x]
    add edx, 2
    shl edx, 1
    add rax, rdx
    mov rdi, rax
    mov ecx, [gui_blit_copy_width]
    rep movsw
    inc dword [gui_blit_row]
    jmp .copy_row
.finish:
    call gui_end_render
    xor eax, eax
    jmp .done
.empty:
    xor eax, eax
    jmp .done
.bad_pointer:
    mov rax, -14
    jmp .done
.closed:
    mov rax, -32
    jmp .done
.invalid:
    mov rax, -22
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

gui_blit_rgb565_strided:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, 0x400000
    jb .bad_pointer
    mov rax, rdi
    add rax, 32
    jc .bad_pointer
    cmp rax, 0x420000
    ja .bad_pointer
    mov r12, rdi
    mov edi, [r12]
    call gui_lookup_handle
    test eax, eax
    js .done
    mov [gui_active_slot], eax
    cmp byte [gui_window_visible + rax], 1
    jne .closed
    mov ebx, [r12 + 4]
    mov r13d, [r12 + 8]
    mov r14d, [r12 + 12]
    mov r15d, [r12 + 16]
    test r14d, r14d
    jz .invalid
    test r15d, r15d
    jz .invalid
    cmp r14d, GUI_CONTENT_WIDTH
    ja .invalid
    cmp r15d, GUI_CONTENT_WIDTH
    ja .invalid
    mov rax, [r12 + 24]
    mov [gui_blit_pixels], rax
    cmp rax, 0x400000
    jb .bad_pointer
    mov rdx, r14
    shl rdx, 1
    add rdx, rax
    jc .bad_pointer
    cmp rdx, 0x420000
    ja .bad_pointer

    mov eax, [gui_active_slot]
    mov eax, [gui_window_width + rax * 4]
    sub eax, GUI_CONTENT_X * 2
    cmp ebx, eax
    jae .empty
    mov [gui_blit_available_width], eax
    mov eax, [gui_active_slot]
    mov eax, [gui_window_height + rax * 4]
    sub eax, GUI_CONTENT_Y + 12
    cmp r13d, eax
    jae .empty

    mov dword [gui_blit_row], 0
    call gui_begin_render
.pixel:
    mov eax, [gui_blit_row]
    cmp eax, r14d
    jae .finish
    imul eax, r15d
    add eax, ebx
    mov [gui_blit_dest_x], eax
    cmp eax, [gui_blit_available_width]
    jae .next_pixel

    mov eax, [gui_blit_row]
    mov rsi, [gui_blit_pixels]
    lea rsi, [rsi + rax * 2]
    mov eax, [gui_active_slot]
    mov edx, [gui_window_y + rax * 4]
    add edx, GUI_CONTENT_Y
    add edx, r13d
    sub edx, [wm_render_y]
    add edx, 2
    imul edx, [framebuffer_pitch]
    mov rdi, [framebuffer_address]
    add rdi, rdx
    mov eax, [gui_active_slot]
    mov edx, [gui_window_x + rax * 4]
    add edx, GUI_CONTENT_X
    add edx, [gui_blit_dest_x]
    sub edx, [wm_render_x]
    add edx, 2
    shl edx, 1
    add rdi, rdx
    mov ax, [rsi]
    mov [rdi], ax
.next_pixel:
    inc dword [gui_blit_row]
    jmp .pixel
.finish:
    call gui_end_render
    xor eax, eax
    jmp .done
.empty:
    xor eax, eax
    jmp .done
.bad_pointer:
    mov rax, -14
    jmp .done
.closed:
    mov rax, -32
    jmp .done
.invalid:
    mov rax, -22
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

gui_poll_window_event:
    push rbx
    push r12
    mov r12, rsi
    mov edi, edi
    call gui_lookup_handle
    test eax, eax
    js .done
    mov [gui_active_slot], eax
    mov [gui_poll_slot], eax
    cmp r12, 0x400000
    jb .bad_pointer
    mov rdx, r12
    add rdx, 20
    jc .bad_pointer
    cmp rdx, 0x420000
    ja .bad_pointer
    mov [gui_event_pointer], r12
    mov dword [gui_event_type], 0
    mov dword [gui_event_key], 0
    mov dword [gui_event_x], 0
    mov dword [gui_event_y], 0
    mov dword [gui_event_modifiers], 0
    call mouse_service
    mov eax, [gui_poll_slot]
    mov [gui_active_slot], eax
    mov eax, [gui_active_slot]
    cmp byte [gui_close_pending + rax], 1
    je .close_event
    cmp byte [gui_resize_pending + rax], 1
    jne .check_pending
    mov byte [gui_resize_pending + rax], 0
    mov dword [gui_event_type], FOX_GUI_EVENT_RESIZE
    mov edx, [gui_window_width + rax * 4]
    sub edx, GUI_CONTENT_X * 2
    mov [gui_event_x], edx
    mov edx, [gui_window_height + rax * 4]
    sub edx, GUI_CONTENT_Y + 12
    mov [gui_event_y], edx
    jmp .return_event
.check_pending:
    cmp dword [gui_event_pending_type + rax * 4], 0
    je .check_focus
    mov edx, [gui_event_pending_type + rax * 4]
    mov [gui_event_type], edx
    mov edx, [gui_event_pending_x + rax * 4]
    mov [gui_event_x], edx
    mov edx, [gui_event_pending_y + rax * 4]
    mov [gui_event_y], edx
    mov dword [gui_event_pending_type + rax * 4], 0
    jmp .return_event
.check_focus:
    mov eax, [gui_active_slot]
    add eax, WM_WINDOW_GUI_FIRST
    cmp [wm_focused_window], al
    sete al
    movzx eax, al
    mov edx, [gui_active_slot]
    cmp al, [gui_focus_state + rdx]
    je .read_key
    mov [gui_focus_state + rdx], al
    test al, al
    jz .blur_event
    mov dword [gui_event_type], FOX_GUI_EVENT_FOCUS
    jmp .return_event
.blur_event:
    mov dword [gui_event_type], FOX_GUI_EVENT_BLUR
    jmp .return_event
.read_key:
    mov eax, [gui_active_slot]
    add eax, WM_WINDOW_GUI_FIRST
    cmp [wm_focused_window], al
    jne .no_event
.read_next_key:
    mov eax, [keyboard_tail]
    cmp eax, [keyboard_head]
    je .no_event
    mov ebx, eax
    and ebx, 255
    movzx eax, byte [keyboard_buffer + rbx]
    inc dword [keyboard_tail]
    cmp al, 0x2A
    je .shift_down
    cmp al, 0x36
    je .shift_down
    cmp al, 0xAA
    je .shift_up
    cmp al, 0xB6
    je .shift_up
    test al, 0x80
    jnz .read_next_key
    cmp al, 0xE0
    je .read_next_key
    cmp al, 0x1C
    je .key_enter
    cmp al, 0x0E
    je .key_backspace
    cmp al, 0x01
    je .key_escape
    movzx ebx, al
    cmp ebx, 127
    ja .read_next_key
    mov al, [keymap + rbx]
    test al, al
    jz .read_next_key
    movzx eax, al
    jmp .key_ready
.key_enter:
    mov eax, 10
    jmp .key_ready
.key_backspace:
    mov eax, 8
    jmp .key_ready
.key_escape:
    mov eax, 27
.key_ready:
    mov dword [gui_event_type], FOX_GUI_EVENT_KEY
    mov [gui_event_key], eax
    cmp byte [shift_down], 0
    je .return_event
    mov dword [gui_event_modifiers], FOX_GUI_MOD_SHIFT
    jmp .return_event
.shift_down:
    mov byte [shift_down], 1
    jmp .read_next_key
.shift_up:
    mov byte [shift_down], 0
    jmp .read_next_key
.close_event:
    mov dword [gui_event_type], FOX_GUI_EVENT_CLOSE
    mov eax, [gui_active_slot]
    mov byte [gui_close_pending + rax], 0
.return_event:
    mov rdi, [gui_event_pointer]
    mov eax, [gui_event_type]
    mov [rdi], eax
    mov eax, [gui_event_key]
    mov [rdi + 4], eax
    mov eax, [gui_event_x]
    mov [rdi + 8], eax
    mov eax, [gui_event_y]
    mov [rdi + 12], eax
    mov eax, [gui_event_modifiers]
    mov [rdi + 16], eax
    mov eax, 1
    jmp .done
.no_event:
    xor eax, eax
    jmp .done
.bad_pointer:
    mov rax, -14
.done:
    pop r12
    pop rbx
    ret

gui_close_window:
    call gui_lookup_handle
    test eax, eax
    js .done
    mov [gui_active_slot], eax
    mov byte [gui_window_visible + rax], 0
    mov byte [gui_close_pending + rax], 0
    mov byte [gui_resize_pending + rax], 0
    mov byte [gui_focus_state + rax], 0
    mov dword [gui_event_pending_type + rax * 4], 0
    mov dword [gui_window_handles + rax * 4], 0
    mov qword [gui_window_owner_pid + rax * 8], 0
    mov ecx, eax
    add ecx, WM_WINDOW_GUI_FIRST
    cmp [wm_drag_window], cl
    jne .not_dragging
    mov byte [wm_drag_window], WM_WINDOW_NONE
    mov byte [wm_drag_mode], 0
.not_dragging:
    cmp [wm_top_window], cl
    jne .redraw
    call wm_focus_fallback_window
.redraw:
    call draw_desktop
    call draw_mouse_cursor
    xor eax, eax
.done:
    ret

gui_release_process_windows:
    mov eax, [current_process]
    imul rax, rax, PROCESS_SIZE
    mov rax, [process_table + rax + 8]
    mov [gui_cleanup_pid], rax
    mov byte [gui_cleanup_changed], 0
    mov byte [gui_cleanup_top_changed], 0
    xor ecx, ecx
.release_loop:
    cmp ecx, GUI_MAX_WINDOWS
    jae .release_done
    cmp [gui_window_owner_pid + rcx * 8], rax
    jne .next
    mov byte [gui_window_visible + rcx], 0
    mov byte [gui_close_pending + rcx], 0
    mov byte [gui_focus_state + rcx], 0
    mov byte [gui_resize_pending + rcx], 0
    mov dword [gui_event_pending_type + rcx * 4], 0
    mov dword [gui_window_handles + rcx * 4], 0
    mov qword [gui_window_owner_pid + rcx * 8], 0
    mov eax, ecx
    add eax, WM_WINDOW_GUI_FIRST
    cmp [wm_drag_window], al
    jne .check_top
    mov byte [wm_drag_window], WM_WINDOW_NONE
    mov byte [wm_drag_mode], 0
.check_top:
    cmp [wm_top_window], al
    jne .changed
    mov byte [gui_cleanup_top_changed], 1
.changed:
    mov byte [gui_cleanup_changed], 1
.next:
    inc ecx
    mov rax, [gui_cleanup_pid]
    jmp .release_loop
.release_done:
    cmp byte [gui_cleanup_changed], 0
    je .done
    cmp byte [gui_cleanup_top_changed], 0
    je .redraw
    call wm_focus_fallback_window
.redraw:
    call draw_desktop
    call draw_mouse_cursor
.done:
    ret

gui_render_frame:
    call gui_begin_render
    mov eax, [gui_active_slot]
    mov ebx, [gui_window_x + rax * 4]
    mov r12d, [gui_window_y + rax * 4]
    mov r13d, [gui_window_width + rax * 4]
    mov r14d, [gui_window_height + rax * 4]
    lea edi, [rbx - 2]
    lea esi, [r12 - 2]
    lea edx, [r13 + 4]
    lea ecx, [r14 + 4]
    mov r8d, 0x7BEF
    call fill_rect
    cmp byte [gui_clear_client], 1
    jne .draw_title_bar
    mov edi, ebx
    mov esi, r12d
    mov edx, r13d
    mov ecx, r14d
    mov r8d, 0x0000
    call fill_rect
.draw_title_bar:
    mov edi, ebx
    mov esi, r12d
    mov edx, r13d
    mov ecx, 36
    mov r8d, 0x3186
    call fill_rect
    lea edi, [rbx + 12]
    lea esi, [r12 + 10]
    mov edx, 0xFFFF
    mov r8d, 0x3186
    mov eax, [gui_active_slot]
    shl rax, 5
    lea rcx, [gui_titles + rax]
    call draw_string
    lea edi, [rbx + r13 - 30]
    lea esi, [r12 + 6]
    mov edx, 24
    mov ecx, 24
    mov r8d, 0xF800
    call fill_rect
    lea edi, [rbx + r13 - 23]
    lea esi, [r12 + 10]
    mov edx, 0xFFFF
    mov r8d, 0xF800
    mov rcx, terminal_close_label
    call draw_string
    lea edi, [rbx + r13 - 7]
    lea esi, [r12 + r14 - 14]
    mov edx, 2
    mov ecx, 2
    mov r8d, 0xFFFF
    call fill_rect
    lea edi, [rbx + r13 - 11]
    lea esi, [r12 + r14 - 10]
    mov edx, 2
    mov ecx, 2
    mov r8d, 0xFFFF
    call fill_rect
    lea edi, [rbx + r13 - 15]
    lea esi, [r12 + r14 - 6]
    mov edx, 2
    mov ecx, 2
    mov r8d, 0xFFFF
    call fill_rect
    call gui_end_render
    ret

gui_begin_render:
    mov eax, [gui_active_slot]
    add eax, WM_WINDOW_GUI_FIRST
    mov [wm_active_window], al
    call wm_load_active_geometry
    mov eax, [gui_active_slot]
    mov edx, [gui_window_x + rax * 4]
    mov [wm_render_x], edx
    mov edx, [gui_window_y + rax * 4]
    mov [wm_render_y], edx
    mov rax, [framebuffer_address]
    mov [terminal_saved_framebuffer], rax
    mov eax, [framebuffer_pitch]
    mov [terminal_saved_pitch], eax
    mov eax, [gui_active_slot]
    imul rax, GUI_SLOT_STRIDE
    add rax, GUI_BUFFER_BASE + GUI_RENDER_OFFSET
    mov [framebuffer_address], rax
    mov dword [framebuffer_pitch], TERMINAL_RENDER_PITCH
    mov byte [window_rendering], 1
    ret

gui_end_render:
    mov byte [window_rendering], 0
    mov rax, [terminal_saved_framebuffer]
    mov [framebuffer_address], rax
    mov eax, [terminal_saved_pitch]
    mov [framebuffer_pitch], eax
    cmp byte [gui_suppress_blit], 1
    je .done
    mov eax, [gui_active_slot]
    cmp byte [gui_window_visible + rax], 1
    jne .done
    add eax, WM_WINDOW_GUI_FIRST
    cmp [wm_top_window], al
    jne .done
    call erase_mouse_cursor
    call blit_active_window
    call draw_mouse_cursor
.done:
    ret

release_fd_entry:
    mov rax, [rdi]
    cmp rax, 2
    je .release_reader
    cmp rax, 3
    je .release_writer
    jmp .clear
.release_reader:
    mov rdx, [rdi + 8]
    imul rdx, rdx, PIPE_SIZE
    cmp qword [pipe_table + rdx + 8], 0
    je .clear
    dec qword [pipe_table + rdx + 8]
    jmp .release_check
.release_writer:
    mov rdx, [rdi + 8]
    imul rdx, rdx, PIPE_SIZE
    cmp qword [pipe_table + rdx + 16], 0
    je .clear
    dec qword [pipe_table + rdx + 16]
.release_check:
    cmp qword [pipe_table + rdx + 8], 0
    jne .clear
    cmp qword [pipe_table + rdx + 16], 0
    jne .clear
    mov qword [pipe_table + rdx], 0
.clear:
    cmp qword [rdi], 5
    je .clear_fs_handle
    cmp qword [rdi], 6
    je .clear_fs_handle
    mov qword [rdi], 0
    mov qword [rdi + 8], 0
    mov qword [rdi + 16], 0
    mov qword [rdi + 24], 0
    clc
    ret
.clear_fs_handle:
    mov qword [rdi], 0
    mov qword [rdi + 8], 0
    mov qword [rdi + 16], 0
    mov qword [rdi + 24], 0
    cmp byte [fs_atapi_mode], 1
    je .clear_fs_handle_read_only
    call fs_reap_deleted_entries
    ret
.clear_fs_handle_read_only:
    clc
    ret

fs_reap_deleted_entries:
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15
    cmp byte [fs_ready], 1
    jne .done
    mov byte [fs_reap_changed], 0
    xor ebx, ebx
.entry:
    cmp ebx, FS_ENTRY_COUNT
    jae .persist
    mov eax, ebx
    shl rax, 5
    lea r12, [fs_table + rax]
    cmp byte [r12 + 31], FS_DELETED_MARKER
    jne .next_entry
    mov eax, ebx
    inc eax
    mov [fs_reap_entry_id], rax
    xor r13d, r13d
.process:
    cmp r13d, PROCESS_COUNT
    jae .reap_entry
    mov eax, r13d
    imul rax, FD_COUNT * FD_ENTRY_SIZE
    lea r15, [fd_table + rax]
    mov ecx, FD_COUNT
.descriptor:
    mov rax, [r15]
    cmp rax, 5
    je .check_descriptor
    cmp rax, 6
    jne .next_descriptor
.check_descriptor:
    mov rax, [r15 + 8]
    cmp rax, [fs_reap_entry_id]
    je .next_entry
.next_descriptor:
    add r15, FD_ENTRY_SIZE
    loop .descriptor
    inc r13d
    jmp .process
.reap_entry:
    cmp byte [r12 + 20], 1
    je .clear_entry
    cmp byte [r12 + 20], FS_TYPE_FILE
    jne .next_entry
    movzx eax, word [r12 + 21]
    movzx ecx, word [r12 + 23]
    call fs_release_extent
.clear_entry:
    mov rdi, r12
    xor eax, eax
    mov ecx, FS_ENTRY_SIZE / 8
    rep stosq
    mov byte [fs_reap_changed], 1
.next_entry:
    inc ebx
    jmp .entry
.persist:
    cmp byte [fs_reap_changed], 1
    jne .done
    call fs_sync_metadata
    jmp .return
.done:
    clc
.return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

close_process_fds:
    mov eax, [current_process]
    imul rax, rax, FD_COUNT * FD_ENTRY_SIZE
    lea rdi, [fd_table + rax]
    mov ecx, FD_COUNT
.close_next_fd:
    cmp qword [rdi], 0
    je .close_fd_done
    cmp qword [rdi], 4
    je .close_fd_done
    call release_fd_entry
.close_fd_done:
    add rdi, FD_ENTRY_SIZE
    loop .close_next_fd
    ret

fork_process:
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov r12, process_table
    xor r13d, r13d
.find_slot:
    cmp qword [r12], 0
    je .slot_found
    add r12, PROCESS_SIZE
    inc r13d
    cmp r13d, PROCESS_COUNT
    jb .find_slot
    mov rax, -11
    ret
.slot_found:
    mov rax, [next_process_id]
    inc qword [next_process_id]
    mov [r12 + 8], rax
    mov rdx, [process_table + rbx + 8]
    mov [r12 + 16], rdx
    mov qword [r12 + 32], 0
    mov qword [r12], 1
    mov eax, [current_process]
    mov rdx, [process_cwd + rax * 8]
    mov [process_cwd + r13 * 8], rdx

    mov rax, r13
    shl rax, 21
    add rax, 0x800000
    mov rdi, rax
    mov rsi, 0x400000
    mov ecx, 0x4000
    rep movsq

    mov eax, [current_process]
    imul rax, rax, FD_COUNT * FD_ENTRY_SIZE
    lea rsi, [fd_table + rax]
    mov rax, r13
    imul rax, rax, FD_COUNT * FD_ENTRY_SIZE
    lea rdi, [fd_table + rax]
    mov ecx, FD_COUNT * FD_ENTRY_SIZE / 8
    rep movsq
    mov eax, r13d
    imul rax, rax, FD_COUNT * FD_ENTRY_SIZE
    lea r15, [fd_table + rax]
    mov ecx, FD_COUNT
.inherit_fd:
    cmp qword [r15], 2
    je .inherit_reader
    cmp qword [r15], 3
    je .inherit_writer
    jmp .inherit_next
.inherit_reader:
    mov rax, [r15 + 8]
    imul rax, rax, PIPE_SIZE
    inc qword [pipe_table + rax + 8]
    jmp .inherit_next
.inherit_writer:
    mov rax, [r15 + 8]
    imul rax, rax, PIPE_SIZE
    inc qword [pipe_table + rax + 16]
.inherit_next:
    add r15, FD_ENTRY_SIZE
    loop .inherit_fd

    lea rsi, [rsp + 8]
    mov rax, [tss + 4]
    sub rax, rsi
    mov rcx, rax
    mov rdx, r13
    inc rdx
    shl rdx, 14
    add rdx, PROCESS_STACK_BASE
    sub rdx, rcx
    mov [r12 + 24], rdx
    mov rdi, rdx
    rep movsb

    mov rax, [r12 + 8]
    ret

wait_process:
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    mov r12, [process_table + rbx + 8]
    xor r13d, r13d
    xor r14d, r14d
.scan_children:
    cmp r13d, PROCESS_COUNT
    jae .scan_done
    mov r15, r13
    imul r15, r15, PROCESS_SIZE
    cmp qword [process_table + r15], 0
    je .next_child
    cmp qword [process_table + r15 + 16], r12
    jne .next_child
    mov r14d, 1
    cmp qword [process_table + r15], 3
    jne .next_child
    mov rax, [process_table + r15 + 8]
    mov qword [process_table + r15], 0
    ret
.next_child:
    inc r13d
    jmp .scan_children
.scan_done:
    test r14d, r14d
    jz .no_children
    mov qword [process_table + rbx], 2
    lea rax, [rsp + 8]
    mov [process_table + rbx + 24], rax
    call schedule_process
.no_children:
    mov rax, -10
    ret

schedule_process:
    mov ecx, [current_process]
    inc ecx
    xor r13d, r13d
.find_runnable:
    cmp r13d, PROCESS_COUNT
    jae .no_other
    cmp ecx, PROCESS_COUNT
    jb .index_ready
    xor ecx, ecx
.index_ready:
    mov r14, rcx
    imul r14, r14, PROCESS_SIZE
    cmp qword [process_table + r14], 1
    je .switch
    inc ecx
    inc r13d
    jmp .find_runnable

.no_other:
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    cmp qword [process_table + rbx], 2
    jne .no_runnable
    mov qword [process_table + rbx], 1
    mov qword [process_table + rbx + 32], -10
    mov ecx, [current_process]
    jmp .index_ready
.no_runnable:
    sti
    hlt
    cli
    mov ecx, [current_process]
    inc ecx
    xor r13d, r13d
    jmp .find_runnable

.switch:
    cmp ecx, [current_process]
    je .same_process

    mov r15d, ecx
    mov ebx, [current_process]
    imul rbx, rbx, PROCESS_SIZE
    cmp qword [process_table + rbx], 0
    je .restore_selected
    cmp qword [process_table + rbx], 3
    je .restore_selected

    mov rax, 0x800000
    mov edx, [current_process]
    shl rdx, 21
    add rax, rdx
    mov rdi, rax
    mov rsi, 0x400000
    mov ecx, 0x4000
    rep movsq

.restore_selected:
    mov ecx, r15d
    mov [current_process], ecx
    mov r14, rcx
    imul r14, r14, PROCESS_SIZE
    add r14, process_table
    mov ecx, [current_process]
    shl rcx, 21
    mov rsi, 0x800000
    add rsi, rcx
    mov rdi, 0x400000
    mov ecx, 0x4000
    rep movsq
    jmp .selected

.same_process:
    mov r14, rcx
    imul r14, r14, PROCESS_SIZE
    add r14, process_table
.selected:
    mov ecx, [current_process]
    inc ecx
    shl rcx, 14
    add rcx, PROCESS_STACK_BASE
    mov [tss + 4], rcx
    cmp qword [r14 + 48], 0
    jne .timer_context
    cmp qword [r14 + 40], 1
    je .keyboard_context
    mov rax, [r14 + 32]
    jmp .restore_context
.timer_context:
    mov qword [r14 + 48], 0
    mov qword [r14 + 32], 0
    mov rsp, [r14 + 24]
    jmp timer_irq.return
.keyboard_context:
    mov rsp, [r14 + 24]
    jmp syscall_entry.read_resume
.restore_context:
    mov qword [r14 + 32], 0
    mov rsp, [r14 + 24]
    jmp syscall_entry.return

copy_exec_arguments:
    cmp rsi, 1
    jb .invalid
    cmp rsi, 8
    ja .invalid
    mov r12, rsi
    mov r13, rdi
    cmp r13, 0x400000
    jb .invalid
    mov rax, r12
    shl rax, 3
    add rax, r13
    jc .invalid
    cmp rax, 0x420000
    ja .invalid
    mov [exec_argc], r12
    mov qword [exec_data_size], 0
    xor r14d, r14d
.argument:
    mov r15, [r13 + r14 * 8]
    cmp r15, 0x400000
    jb .invalid
    cmp r15, 0x420000
    jae .invalid
    mov rbx, [exec_data_size]
.character:
    cmp r15, 0x420000
    jae .invalid
    cmp rbx, 1024
    jae .invalid
    mov al, [r15]
    mov [exec_arg_data + rbx], al
    inc r15
    inc rbx
    test al, al
    jnz .character
    mov [exec_data_size], rbx
    inc r14
    cmp r14, r12
    jb .argument
    clc
    ret
.invalid:
    stc
    ret

copy_exec_environment:
    mov qword [exec_envc], 0
    mov qword [exec_env_size], 0
    test rdi, rdi
    jz .valid
    cmp rdi, 0x400000
    jb .invalid
    cmp rdi, 0x420000
    jae .invalid
    mov r13, rdi
    xor r14d, r14d
.entry:
    cmp r14, 8
    ja .invalid
    lea rax, [r13 + r14 * 8]
    cmp rax, 0x420000
    jae .invalid
    mov r15, [rax]
    test r15, r15
    jz .valid
    cmp r14, 8
    jae .invalid
    cmp r15, 0x400000
    jb .invalid
    cmp r15, 0x420000
    jae .invalid
    mov rbx, [exec_env_size]
.character:
    cmp r15, 0x420000
    jae .invalid
    cmp rbx, 1024
    jae .invalid
    mov al, [r15]
    mov [exec_env_data + rbx], al
    inc r15
    inc rbx
    test al, al
    jnz .character
    mov [exec_env_size], rbx
    inc r14
    mov [exec_envc], r14
    jmp .entry
.valid:
    clc
    ret
.invalid:
    stc
    ret

setup_user_arguments:
    mov rdi, 0x41E100
    lea rsi, [exec_arg_data]
    mov rcx, [exec_data_size]
    rep movsb

    mov r12, [exec_argc]
    xor r13d, r13d
    xor r14d, r14d
    mov rdi, 0x41E000
.pointer:
    cmp r14, r12
    jae .done
    mov rax, 0x41E100
    add rax, r13
    mov [rdi + r14 * 8], rax
.string_end:
    cmp byte [exec_arg_data + r13], 0
    je .next_argument
    inc r13
    jmp .string_end
.next_argument:
    inc r13
    inc r14
    jmp .pointer
.done:
    mov qword [rdi + r14 * 8], 0

    mov rdi, 0x41E500
    lea rsi, [exec_env_data]
    mov rcx, [exec_env_size]
    rep movsb

    mov r12, [exec_envc]
    xor r13d, r13d
    xor r14d, r14d
    mov rdi, 0x41DF00
.environment_pointer:
    cmp r14, r12
    jae .environment_done
    mov rax, 0x41E500
    add rax, r13
    mov [rdi + r14 * 8], rax
.environment_string_end:
    cmp byte [exec_env_data + r13], 0
    je .next_environment
    inc r13
    jmp .environment_string_end
.next_environment:
    inc r13
    inc r14
    jmp .environment_pointer
.environment_done:
    mov qword [rdi + r14 * 8], 0
    mov rdi, r12
    mov rdx, 0x41DF00
    mov rsi, 0x41E000
    mov rdi, [exec_argc]
    ret

find_file:
    cmp byte [fs_ready], 1
    jne .path_ready
    cmp qword [fs_parent_id], 0
    jne .not_found
    cmp byte [fs_missing_final], 1
    jne .not_found
    lea r8, [fs_name_buffer]
    jmp .validate_archive
.path_ready:
    mov r8, rdi
    cmp byte [r8], '/'
    jne .validate_archive
    inc r8
.validate_archive:
    mov r9, 0x20000
    mov rax, [r9]
    mov rdx, 0x3130305346584F46
    cmp rax, rdx
    jne .not_found
    mov r10d, [r9 + 8]
    cmp r10d, 32
    ja .not_found
    test r10d, r10d
    jz .not_found
    mov eax, [r9 + 12]
    cmp rax, 49152
    ja .not_found
    mov r15, r10
    imul r15, 48
    add r15, 16
    cmp r15, rax
    ja .not_found
    lea r11, [r9 + 16]
.entry:
    test r10d, r10d
    jz .not_found
    xor edi, edi
.name:
    cmp edi, 32
    jae .next_entry
    lea rax, [r8 + rdi]
    cmp rax, 0x420000
    jae .not_found
    mov al, [r8 + rdi]
    cmp al, [r11 + rdi]
    jne .next_entry
    test al, al
    jz .found
    inc edi
    jmp .name
.next_entry:
    add r11, 48
    dec r10d
    jmp .entry
.found:
    mov rax, [r11 + 32]
    mov rdx, [r11 + 40]
    cmp rax, r15
    jb .not_found
    mov rcx, rax
    add rcx, rdx
    jc .not_found
    mov esi, [r9 + 12]
    cmp rcx, rsi
    ja .not_found
    add rax, r9
    clc
    ret
.not_found:
    stc
    ret

%include "kernel/fs.asm"

load_elf:
    mov byte [elf_load_count], 0
    mov byte [elf_entry_found], 0
    cmp byte [fs_ready], 1
    jne .initramfs
    mov rdi, rsi
    call fs_resolve
    jc .try_initramfs
    test rax, rax
    jz .invalid
    cmp byte [rax + 20], 2
    jne .invalid
    mov rdi, rax
    call fs_stage_file
    jc .invalid
    jmp .file_ready
.try_initramfs:
    cmp byte [fs_missing_final], 1
    jne .invalid
    cmp qword [fs_parent_id], 0
    jne .invalid
.initramfs:
    mov rdi, rsi
    call find_file
    jc .invalid
.file_ready:
    mov [elf_file], rax
    mov [elf_size], rdx
    cmp rdx, 64
    jb .invalid
    cmp dword [rax], 0x464C457F
    jne .invalid
    cmp byte [rax + 4], 2
    jne .invalid
    cmp byte [rax + 5], 1
    jne .invalid
    cmp byte [rax + 6], 1
    jne .invalid
    cmp word [rax + 16], 2
    jne .invalid
    cmp word [rax + 18], 62
    jne .invalid
    mov rdx, [rax + 24]
    cmp rdx, 0x400000
    jb .invalid
    cmp rdx, 0x420000
    jae .invalid
    mov [user_entry], rdx
    mov r8, [rax + 32]
    movzx r9d, word [rax + 54]
    movzx r10d, word [rax + 56]
    cmp r9d, 56
    jne .invalid
    cmp r10d, 32
    ja .invalid
    test r10d, r10d
    jz .invalid
    mov rax, r9
    imul rax, r10
    jo .invalid
    add rax, r8
    jc .invalid
    cmp rax, [elf_size]
    ja .invalid

    mov edi, 0x400000
    xor eax, eax
    mov ecx, 0x4000
    rep stosq

    mov rbx, [elf_file]
    lea r11, [rbx + r8]
.program_header:
    test r10d, r10d
    jz .loaded
    cmp dword [r11], 1
    jne .next_program_header

    mov rax, [r11 + 16]
    cmp rax, 0x400000
    jb .invalid
    mov rdx, [r11 + 40]
    test rdx, rdx
    jz .next_program_header
    inc byte [elf_load_count]
    add rax, rdx
    jc .invalid
    cmp rax, 0x420000
    ja .invalid
    mov rcx, [r11 + 32]
    cmp rcx, rdx
    ja .invalid
    test dword [r11 + 4], 1
    jz .not_executable_segment
    mov rax, [user_entry]
    cmp rax, [r11 + 16]
    jb .not_executable_segment
    cmp rax, [r11 + 16]
    je .entry_in_segment
    mov rdx, [r11 + 40]
    add rdx, [r11 + 16]
    cmp rax, rdx
    jae .not_executable_segment
.entry_in_segment:
    mov byte [elf_entry_found], 1
.not_executable_segment:
    mov rdi, [r11 + 16]
    mov rsi, [r11 + 8]
    mov rcx, [r11 + 32]
    mov rax, rsi
    add rax, rcx
    jc .invalid
    cmp rax, [elf_size]
    ja .invalid
    add rsi, rbx
    rep movsb

    mov rcx, [r11 + 40]
    sub rcx, [r11 + 32]
    xor eax, eax
    rep stosb

.next_program_header:
    add r11, r9
    dec r10d
    jmp .program_header
.loaded:
    cmp byte [elf_load_count], 0
    je .invalid
    cmp byte [elf_entry_found], 1
    jne .invalid
    clc
    ret
.invalid:
    stc
    ret

console_putc:
    cmp al, 10
    je .newline
    cmp al, 8
    je .backspace
    cmp al, 13
    je .done

    mov rdi, [user_cursor]
    cmp rdi, 2000
    jae .scroll
    mov [text_character], al
    mov [text_cell], edi
    cmp byte [graphics_ready], 1
    jne .store_text_cell
    call draw_graphics_text_cell
    mov edi, [text_cell]
.store_text_cell:
    mov al, [text_character]
    shl rdi, 1
    mov ah, 0x0F
    mov [0xB8000 + rdi], ax
    shr rdi, 1
    inc rdi
    mov [user_cursor], rdi
    cmp rdi, 2000
    jb .done
    jmp .scroll

.newline:
    mov rax, [user_cursor]
    xor edx, edx
    mov ecx, 80
    div rcx
    inc rax
    imul rax, rax, 80
    mov [user_cursor], rax
    cmp rax, 2000
    jb .done
    jmp .scroll

.backspace:
    mov rdi, [user_cursor]
    test rdi, rdi
    jz .done
    dec rdi
    mov [user_cursor], rdi
    mov [text_cell], edi
    mov byte [text_character], ' '
    cmp byte [graphics_ready], 1
    jne .clear_text_cell
    call draw_graphics_text_cell
    mov rdi, [user_cursor]
.clear_text_cell:
    shl rdi, 1
    mov word [0xB8000 + rdi], 0x0720
    ret

.scroll:
    cmp byte [graphics_ready], 1
    jne .scroll_text
    mov rsi, [framebuffer_address]
    mov rdi, rsi
    mov eax, [framebuffer_pitch]
    shl eax, 4
    add rsi, rax
    mov ecx, [framebuffer_pitch]
    imul ecx, 16 * 24
    shr ecx, 3
    rep movsq
    mov edi, [framebuffer_pitch]
    imul edi, 16 * 24
    add rdi, [framebuffer_address]
    mov eax, [framebuffer_pitch]
    shr eax, 1
    mov ecx, eax
    mov eax, 0
    rep stosw
    mov qword [user_cursor], 1920
    ret
.scroll_text:
    mov rsi, 0xB80A0
    mov rdi, 0xB8000
    mov ecx, 1920
    rep movsw
    mov edi, 0xB8F00
    mov ax, 0x0720
    mov ecx, 80
    rep stosw
    mov qword [user_cursor], 1920
.done:
    ret

setup_framebuffer:
    mov byte [graphics_ready], 0
    cmp byte [0x60FF], 1
    jne .done
    cmp word [0x6010], 2048
    jb .done
    cmp word [0x6012], 1024
    jne .done
    cmp word [0x6014], 768
    jne .done
    movzx eax, word [0x6010]
    mov [framebuffer_pitch], eax
    movzx eax, word [0x6012]
    mov [framebuffer_width], eax
    movzx eax, word [0x6014]
    mov [framebuffer_height], eax
    mov eax, [0x6028]
    mov edx, eax
    and eax, 0x001FFFFF
    mov ecx, [framebuffer_pitch]
    imul ecx, [framebuffer_height]
    add ecx, eax
    cmp ecx, 0x200000
    ja .done
    mov eax, edx
    and eax, 0x001FFFFF
    add rax, FRAMEBUFFER_VIRTUAL
    mov [framebuffer_address], rax
    mov byte [graphics_ready], 1
.done:
    ret

fill_rect:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov r13d, esi
    cmp byte [window_rendering], 0
    je .coordinates_ready
    sub r12d, [wm_render_x]
    add r12d, 2
    sub r13d, [wm_render_y]
    add r13d, 2
.coordinates_ready:
    mov r14d, edx
    mov r15d, ecx
    mov ebx, r8d
.row:
    test r15d, r15d
    jz .done
    mov eax, r13d
    imul eax, [framebuffer_pitch]
    add rax, [framebuffer_address]
    mov edx, r12d
    shl rdx, 1
    mov edi, edx
    add rdi, rax
    mov ecx, r14d
    mov eax, ebx
    rep stosw
    inc r13d
    dec r15d
    jmp .row
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

draw_glyph:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov r13d, esi
    cmp byte [window_rendering], 0
    je .coordinates_ready
    sub r12d, [wm_render_x]
    add r12d, 2
    sub r13d, [wm_render_y]
    add r13d, 2
.coordinates_ready:
    mov r14d, edx
    mov r15d, ecx
    shl r15d, 4
    mov ebx, r8d
    xor r10d, r10d
.glyph_row:
    cmp r10d, 16
    jae .done
    movzx r9d, byte [FONT_PHYSICAL + r15]
    mov eax, r13d
    add eax, r10d
    imul eax, [framebuffer_pitch]
    add rax, [framebuffer_address]
    mov edx, r12d
    shl rdx, 1
    add rax, rdx
    mov rdi, rax
    mov r11d, 8
.glyph_pixel:
    test r9b, 0x80
    jz .background_pixel
    mov ax, r14w
    jmp .store_pixel
.background_pixel:
    mov ax, bx
.store_pixel:
    mov [rdi], ax
    add rdi, 2
    shl r9b, 1
    dec r11d
    jnz .glyph_pixel
    inc r15d
    inc r10d
    jmp .glyph_row
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

draw_string:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov ebp, edi
    mov r13d, esi
    mov r14d, edx
    mov r15d, r8d
    mov rbx, rcx
.next_character:
    movzx ecx, byte [rbx]
    test ecx, ecx
    jz .done
    inc rbx
    cmp ecx, 10
    je .newline
    mov edi, r12d
    mov esi, r13d
    mov edx, r14d
    mov r8d, r15d
    call draw_glyph
    add r12d, 8
    jmp .next_character
.newline:
    mov r12d, ebp
    add r13d, 16
    jmp .next_character
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

clear_framebuffer:
    mov edi, 0
    mov esi, 0
    mov edx, [framebuffer_width]
    mov ecx, [framebuffer_height]
    mov r8d, 0
    call fill_rect
    ret

draw_mouse_cursor:
    cmp byte [graphics_ready], 1
    jne .done
    call erase_mouse_cursor
    push rbx
    push r12
    push r13
    push r14
    pushfq
    cli
    mov eax, [mouse_x]
    mov [mouse_cursor_x], eax
    mov eax, [mouse_y]
    mov [mouse_cursor_y], eax
    xor ebx, ebx
.cursor_row:
    cmp ebx, 12
    jae .cursor_drawn
    mov eax, [mouse_cursor_y]
    add eax, ebx
    imul eax, [framebuffer_pitch]
    add rax, [framebuffer_address]
    mov edx, [mouse_cursor_x]
    shl edx, 1
    add rax, rdx
    mov rsi, rax
    mov eax, ebx
    shl eax, 4
    lea rdi, [mouse_cursor_saved + rax]
    movzx ecx, byte [mouse_cursor_widths + rbx]
    rep movsw

    mov edi, [mouse_cursor_x]
    mov esi, [mouse_cursor_y]
    add esi, ebx
    movzx edx, byte [mouse_cursor_widths + rbx]
    mov ecx, 1
    mov r8d, 0
    call fill_rect
    cmp ebx, 2
    jb .next_row
    movzx eax, byte [mouse_cursor_widths + rbx]
    cmp eax, 2
    jbe .next_row
    mov edi, [mouse_cursor_x]
    inc edi
    mov esi, [mouse_cursor_y]
    add esi, ebx
    sub eax, 2
    mov edx, eax
    mov ecx, 1
    mov r8d, 0xFFFF
    call fill_rect
.next_row:
    inc ebx
    jmp .cursor_row
.cursor_drawn:
    mov byte [mouse_cursor_drawn], 1
    popfq
    pop r14
    pop r13
    pop r12
    pop rbx
.done:
    ret

erase_mouse_cursor:
    cmp byte [graphics_ready], 1
    jne .done
    cmp byte [mouse_cursor_drawn], 0
    je .done
    push rbx
    pushfq
    cli
    xor ebx, ebx
.restore_row:
    cmp ebx, 12
    jae .restored
    mov eax, [mouse_cursor_y]
    add eax, ebx
    imul eax, [framebuffer_pitch]
    add rax, [framebuffer_address]
    mov edx, [mouse_cursor_x]
    shl edx, 1
    add rax, rdx
    mov rdi, rax
    mov eax, ebx
    shl eax, 4
    lea rsi, [mouse_cursor_saved + rax]
    movzx ecx, byte [mouse_cursor_widths + rbx]
    rep movsw
    inc ebx
    jmp .restore_row
.restored:
    mov byte [mouse_cursor_drawn], 0
    popfq
    pop rbx
.done:
    ret

draw_terminal_window:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov ebx, [terminal_window_x]
    mov r12d, [terminal_window_y]

    lea edi, [rbx - 2]
    lea esi, [r12 - 2]
    mov edx, TERMINAL_WINDOW_WIDTH + 4
    mov ecx, TERMINAL_WINDOW_HEIGHT + 4
    mov r8d, 0x7BEF
    call fill_rect

    mov edi, ebx
    mov esi, r12d
    mov edx, TERMINAL_WINDOW_WIDTH
    mov ecx, TERMINAL_WINDOW_HEIGHT
    mov r8d, 0x0000
    call fill_rect

    mov edi, ebx
    mov esi, r12d
    mov edx, TERMINAL_WINDOW_WIDTH
    mov ecx, 36
    mov r8d, 0x2104
    cmp byte [screen_mode], 1
    jne .title_bar_color
    mov r8d, 0x3186
.title_bar_color:
    mov r15d, r8d
    call fill_rect

    lea edi, [rbx + 12]
    lea esi, [r12 + 10]
    mov edx, 0xFFFF
    mov r8d, r15d
    mov rcx, terminal_title
    call draw_string

    lea edi, [rbx + TERMINAL_WINDOW_WIDTH - 30]
    lea esi, [r12 + 6]
    mov edx, 24
    mov ecx, 24
    mov r8d, 0x7800
    cmp byte [screen_mode], 1
    jne .close_button_color
    mov r8d, 0xF800
.close_button_color:
    call fill_rect
    lea edi, [rbx + TERMINAL_WINDOW_WIDTH - 23]
    lea esi, [r12 + 10]
    mov edx, 0xFFFF
    mov r8d, 0xF800
    mov rcx, terminal_close_label
    call draw_string

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

draw_about_window:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov ebx, [about_window_x]
    mov r12d, [about_window_y]

    lea edi, [rbx - 2]
    lea esi, [r12 - 2]
    mov edx, ABOUT_WINDOW_WIDTH + 4
    mov ecx, ABOUT_WINDOW_HEIGHT + 4
    mov r8d, 0x7BEF
    call fill_rect

    mov edi, ebx
    mov esi, r12d
    mov edx, ABOUT_WINDOW_WIDTH
    mov ecx, ABOUT_WINDOW_HEIGHT
    mov r8d, 0xEF7E
    call fill_rect

    mov edi, ebx
    mov esi, r12d
    mov edx, ABOUT_WINDOW_WIDTH
    mov ecx, 38
    mov r8d, 0x2104
    cmp byte [wm_focused_window], WM_WINDOW_ABOUT
    jne .title_ready
    mov r8d, 0x3186
.title_ready:
    mov r15d, r8d
    call fill_rect

    lea edi, [rbx + 12]
    lea esi, [r12 + 10]
    mov edx, 0xFFFF
    mov r8d, r15d
    mov rcx, welcome_title
    call draw_string

    lea edi, [rbx + ABOUT_WINDOW_WIDTH - 30]
    lea esi, [r12 + 6]
    mov edx, 24
    mov ecx, 24
    mov r8d, 0xF800
    call fill_rect
    lea edi, [rbx + ABOUT_WINDOW_WIDTH - 23]
    lea esi, [r12 + 10]
    mov edx, 0xFFFF
    mov r8d, 0xF800
    mov rcx, terminal_close_label
    call draw_string

    lea edi, [rbx + 24]
    lea esi, [r12 + 62]
    mov edx, 656
    mov ecx, 78
    mov r8d, 0xFFFF
    call fill_rect
    lea edi, [rbx + 24]
    lea esi, [r12 + 156]
    mov edx, 208
    mov ecx, 88
    mov r8d, 0xFFFF
    call fill_rect
    lea edi, [rbx + 248]
    lea esi, [r12 + 156]
    mov edx, 208
    mov ecx, 88
    mov r8d, 0xFFFF
    call fill_rect
    lea edi, [rbx + 472]
    lea esi, [r12 + 156]
    mov edx, 208
    mov ecx, 88
    mov r8d, 0xFFFF
    call fill_rect
    lea edi, [rbx + 24]
    lea esi, [r12 + 260]
    mov edx, 656
    mov ecx, 132
    mov r8d, 0xFFFF
    call fill_rect

    lea edi, [rbx + 42]
    lea esi, [r12 + 78]
    mov edx, 0x21A8
    mov r8d, 0xFFFF
    mov rcx, desktop_welcome_graphical
    call draw_string
    lea edi, [rbx + 42]
    lea esi, [r12 + 110]
    mov edx, 0x6BB0
    mov r8d, 0xFFFF
    mov rcx, desktop_hint_graphical
    call draw_string
    lea edi, [rbx + 40]
    lea esi, [r12 + 172]
    mov edx, 0x3B73
    mov r8d, 0xFFFF
    mov rcx, welcome_terminal
    call draw_string
    lea edi, [rbx + 264]
    lea esi, [r12 + 172]
    mov edx, 0x3B73
    mov r8d, 0xFFFF
    mov rcx, welcome_shell
    call draw_string
    lea edi, [rbx + 488]
    lea esi, [r12 + 172]
    mov edx, 0x3B73
    mov r8d, 0xFFFF
    mov rcx, welcome_storage
    call draw_string
    lea edi, [rbx + 40]
    lea esi, [r12 + 204]
    mov edx, 0x6BB0
    mov rcx, welcome_terminal_hint
    call draw_string
    lea edi, [rbx + 264]
    lea esi, [r12 + 204]
    mov edx, 0x6BB0
    mov r8d, 0xFFFF
    mov rcx, welcome_shell_hint
    call draw_string
    lea edi, [rbx + 488]
    lea esi, [r12 + 204]
    mov edx, 0x6BB0
    mov r8d, 0xFFFF
    mov rcx, welcome_storage_hint
    call draw_string
    lea edi, [rbx + 42]
    lea esi, [r12 + 278]
    mov edx, 0x21A8
    mov rcx, welcome_about
    call draw_string
    lea edi, [rbx + 42]
    lea esi, [r12 + 310]
    mov edx, 0x6BB0
    mov rcx, desktop_program_hint_graphical
    call draw_string
    lea edi, [rbx + 42]
    lea esi, [r12 + 342]
    mov edx, 0x6BB0
    mov r8d, 0xFFFF
    mov rcx, desktop_files_hint_graphical
    call draw_string

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

about_screen:
    mov byte [wm_active_window], WM_WINDOW_ABOUT
    mov eax, [about_window_x]
    mov [wm_render_x], eax
    mov eax, [about_window_y]
    mov [wm_render_y], eax
    mov rax, [framebuffer_address]
    mov [terminal_saved_framebuffer], rax
    mov eax, [framebuffer_pitch]
    mov [terminal_saved_pitch], eax
    mov qword [framebuffer_address], ABOUT_RENDER_BUFFER
    mov dword [framebuffer_pitch], TERMINAL_RENDER_PITCH
    mov byte [window_rendering], 1
    call draw_about_window
    mov byte [window_rendering], 0
    mov rax, [terminal_saved_framebuffer]
    mov [framebuffer_address], rax
    mov eax, [terminal_saved_pitch]
    mov [framebuffer_pitch], eax
    call blit_active_window
    ret

mouse_service:
    cmp byte [graphics_ready], 1
    jne .done
    cmp byte [mouse_event], 0
    je .done
    mov byte [mouse_event], 0
    call erase_mouse_cursor
    cmp byte [wm_drag_window], WM_WINDOW_NONE
    je .mouse_click
    test byte [mouse_buttons], 1
    jz .end_drag
    call wm_drag_window_update
    jmp .mouse_click
.end_drag:
    mov byte [wm_drag_window], WM_WINDOW_NONE
    mov byte [wm_drag_mode], 0
.mouse_click:
    cmp byte [mouse_click], 0
    je .draw_cursor
    mov byte [mouse_click], 0
    call dispatch_mouse_click
.draw_cursor:
    call draw_mouse_cursor
.done:
    ret

dispatch_mouse_click:
    call wm_hit_test
    test al, al
    jz .outside_windows
    mov [wm_active_window], al
    mov bl, [wm_focused_window]
    mov bh, [wm_top_window]
    call wm_raise_window
    cmp bl, al
    jne .redraw_windows
    cmp bh, al
    je .window_focused
.redraw_windows:
    call draw_desktop
.window_focused:
    mov byte [wm_drag_window], 0
    mov byte [wm_drag_mode], 0
    call wm_load_active_geometry
    mov eax, [mouse_y]
    mov edx, [wm_work_y]
    add edx, 6
    cmp eax, edx
    jb .check_resize_grip
    add edx, 24
    cmp eax, edx
    jae .check_resize_grip
    mov eax, [mouse_x]
    mov edx, [wm_work_x]
    add edx, [wm_work_width]
    sub edx, 30
    cmp eax, edx
    jb .check_resize_grip
    add edx, 24
    cmp eax, edx
    jae .check_resize_grip
    cmp byte [wm_active_window], WM_WINDOW_TERMINAL
    jne .close_nonterminal
    mov byte [terminal_visible], 0
    jmp .closed_window
.close_nonterminal:
    cmp byte [wm_active_window], WM_WINDOW_GUI_FIRST
    jb .close_about
    cmp byte [wm_active_window], WM_WINDOW_LAST
    ja .close_about
    movzx eax, byte [wm_active_window]
    sub eax, WM_WINDOW_GUI_FIRST
    mov byte [gui_window_visible + rax], 0
    mov byte [gui_close_pending + rax], 1
    jmp .closed_window
.close_about:
    mov byte [welcome_visible], 0
.closed_window:
    mov byte [wm_drag_window], 0
    mov byte [wm_drag_mode], 0
    call wm_focus_fallback_window
    call draw_desktop
    ret
.check_resize_grip:
    cmp byte [wm_active_window], WM_WINDOW_GUI_FIRST
    jb .check_title_bar
    cmp byte [wm_active_window], WM_WINDOW_LAST
    ja .check_title_bar
    mov eax, [mouse_x]
    mov edx, [wm_work_x]
    add edx, [wm_work_width]
    sub edx, 18
    cmp eax, edx
    jb .check_title_bar
    add edx, 16
    cmp eax, edx
    jae .check_title_bar
    mov eax, [mouse_y]
    mov edx, [wm_work_y]
    add edx, [wm_work_height]
    sub edx, 18
    cmp eax, edx
    jb .check_title_bar
    add edx, 16
    cmp eax, edx
    jae .check_title_bar
    mov al, [wm_active_window]
    mov [wm_drag_window], al
    mov byte [wm_drag_mode], 2
    mov eax, [mouse_x]
    mov [wm_drag_mouse_x], eax
    mov eax, [mouse_y]
    mov [wm_drag_mouse_y], eax
    ret
.check_title_bar:
    mov eax, [mouse_y]
    mov edx, [wm_work_y]
    add edx, 36
    cmp eax, edx
    jae .window_content
    mov al, [wm_active_window]
    mov [wm_drag_window], al
    mov byte [wm_drag_mode], 1
    mov eax, [mouse_x]
    mov [wm_drag_mouse_x], eax
    mov eax, [mouse_y]
    mov [wm_drag_mouse_y], eax
    ret
.window_content:
    cmp byte [wm_active_window], WM_WINDOW_GUI_FIRST
    jb .content_done
    cmp byte [wm_active_window], WM_WINDOW_LAST
    ja .content_done
    call wm_load_active_geometry
    mov eax, [mouse_y]
    mov edx, [wm_work_y]
    add edx, GUI_CONTENT_Y
    cmp eax, edx
    jb .content_done
    sub eax, edx
    mov ecx, eax
    mov eax, [gui_active_slot]
    mov eax, [gui_window_height + rax * 4]
    sub eax, GUI_CONTENT_Y + 12
    cmp ecx, eax
    jae .content_done
    mov eax, ecx
    mov [gui_event_y], eax
    mov eax, [mouse_x]
    mov edx, [wm_work_x]
    add edx, GUI_CONTENT_X
    cmp eax, edx
    jb .content_done
    sub eax, edx
    mov ecx, eax
    mov eax, [gui_active_slot]
    mov eax, [gui_window_width + rax * 4]
    sub eax, GUI_CONTENT_X * 2
    cmp ecx, eax
    jae .content_done
    mov eax, ecx
    mov [gui_event_x], eax
    mov eax, [gui_active_slot]
    mov dword [gui_event_pending_type + rax * 4], FOX_GUI_EVENT_MOUSE_BUTTON
    mov ecx, [gui_event_x]
    mov [gui_event_pending_x + rax * 4], ecx
    mov ecx, [gui_event_y]
    mov [gui_event_pending_y + rax * 4], ecx
.content_done:
    ret
.outside_windows:
    mov byte [wm_drag_window], 0
    mov byte [wm_drag_mode], 0
    cmp byte [wm_focused_window], WM_WINDOW_NONE
    je .desktop_click
    mov byte [screen_mode], 0
    mov byte [wm_focused_window], WM_WINDOW_NONE
    call draw_desktop
.desktop_click:
    cmp byte [applications_menu_open], 1
    jne .desktop_controls
    mov eax, [mouse_y]
    cmp eax, 36
    jb .close_applications_menu
    cmp eax, 236
    jae .close_applications_menu
    mov eax, [mouse_x]
    cmp eax, 8
    jb .close_applications_menu
    cmp eax, 212
    jae .close_applications_menu
    mov eax, [mouse_y]
    cmp eax, 78
    jb .menu_terminal
    cmp eax, 118
    jb .menu_shell
    cmp eax, 158
    jb .menu_files
    cmp eax, 198
    jb .menu_shutdown
    cmp eax, 236
    jb .menu_about
    jmp .menu_shutdown
.close_applications_menu:
    mov byte [applications_menu_open], 0
    call draw_desktop
    mov eax, [mouse_y]
    cmp eax, 36
    jb .closed_top_panel
    cmp eax, 728
    jae .closed_bottom_panel
    jmp .desktop_controls
.closed_top_panel:
    mov eax, [mouse_x]
    cmp eax, 8
    jb .desktop_controls
    cmp eax, 134
    jb .done
    jmp .desktop_controls
.closed_bottom_panel:
    mov eax, [mouse_x]
    cmp eax, 8
    jb .desktop_controls
    cmp eax, 126
    jb .done
.desktop_controls:
    mov eax, [mouse_y]
    cmp eax, 36
    jb .panel_click
    cmp eax, 728
    jae .panel_click
.done:
    ret
.panel_click:
    mov eax, [mouse_y]
    cmp eax, 36
    jae .bottom_panel
    mov eax, [mouse_x]
    cmp eax, 8
    jb .done
    cmp eax, 134
    jb .toggle_applications_menu
    cmp eax, 172
    jb .open_terminal
    cmp eax, 210
    jb .open_shell
    cmp eax, 248
    jb .open_desktop
    ret
.bottom_panel:
    cmp eax, 728
    jb .done
    mov eax, [mouse_x]
    cmp eax, 8
    jb .done
    cmp eax, 126
    jb .toggle_applications_menu
    cmp eax, 292
    jb .open_terminal
    cmp eax, 456
    jb .open_shell
    ret
.toggle_applications_menu:
    xor byte [applications_menu_open], 1
    call draw_desktop
    call draw_mouse_cursor
    ret
.menu_terminal:
    mov byte [applications_menu_open], 0
    jmp .open_terminal
.menu_shell:
    mov byte [applications_menu_open], 0
    jmp .open_shell
.menu_files:
    mov byte [applications_menu_open], 0
    call draw_desktop
    mov rsi, gui_program_name
    call launch_user_program
.menu_shutdown:
    mov byte [applications_menu_open], 0
    mov byte [terminal_visible], 1
    mov al, WM_WINDOW_TERMINAL
    call wm_raise_window
    call app_shutdown_run
.menu_about:
    mov byte [applications_menu_open], 0
    mov byte [welcome_visible], 1
    mov al, WM_WINDOW_ABOUT
    call wm_raise_window
    call draw_desktop
    call draw_mouse_cursor
    ret
.open_terminal:
    mov byte [applications_menu_open], 0
    mov byte [terminal_visible], 1
    mov byte [wm_drag_window], 0
    mov al, WM_WINDOW_TERMINAL
    call wm_raise_window
    call draw_desktop
    call draw_mouse_cursor
    ret
.open_desktop:
    mov byte [applications_menu_open], 0
    mov byte [terminal_visible], 0
    mov byte [wm_drag_window], 0
    cmp byte [welcome_visible], 0
    je .desktop_focus_none
    mov al, WM_WINDOW_ABOUT
    jmp .desktop_focus
.desktop_focus_none:
    mov al, WM_WINDOW_NONE
.desktop_focus:
    call wm_raise_window
    call draw_desktop
    call draw_mouse_cursor
    ret
.open_shell:
    mov byte [applications_menu_open], 0
    mov byte [terminal_visible], 0
    mov byte [wm_drag_window], 0
    cmp byte [welcome_visible], 0
    je .shell_focus_none
    mov al, WM_WINDOW_ABOUT
    jmp .shell_focus
.shell_focus_none:
    mov al, WM_WINDOW_NONE
.shell_focus:
    call wm_raise_window
    call launch_c_shell
    ret

wm_load_active_geometry:
    cmp byte [wm_active_window], WM_WINDOW_TERMINAL
    jne .about
    mov eax, [terminal_window_x]
    mov [wm_work_x], eax
    mov eax, [terminal_window_y]
    mov [wm_work_y], eax
    mov dword [wm_work_width], TERMINAL_WINDOW_WIDTH
    mov dword [wm_work_height], TERMINAL_WINDOW_HEIGHT
    mov qword [wm_work_buffer], TERMINAL_SAVE_BUFFER
    ret
.about:
    cmp byte [wm_active_window], WM_WINDOW_ABOUT
    jne .gui
    mov eax, [about_window_x]
    mov [wm_work_x], eax
    mov eax, [about_window_y]
    mov [wm_work_y], eax
    mov dword [wm_work_width], ABOUT_WINDOW_WIDTH
    mov dword [wm_work_height], ABOUT_WINDOW_HEIGHT
    mov qword [wm_work_buffer], ABOUT_SAVE_BUFFER
    ret
.gui:
    movzx eax, byte [wm_active_window]
    sub eax, WM_WINDOW_GUI_FIRST
    mov [gui_active_slot], eax
    mov edx, [gui_window_x + rax * 4]
    mov [wm_work_x], edx
    mov edx, [gui_window_y + rax * 4]
    mov [wm_work_y], edx
    mov edx, [gui_window_width + rax * 4]
    mov [wm_work_width], edx
    mov edx, [gui_window_height + rax * 4]
    mov [wm_work_height], edx
    imul rax, GUI_SLOT_STRIDE
    add rax, GUI_BUFFER_BASE
    mov [wm_work_buffer], rax
    ret

wm_save_window_background:
    push r12
    xor r12d, r12d
.row:
    mov eax, [wm_work_height]
    add eax, 4
    cmp r12d, eax
    jae .done
    mov eax, r12d
    add eax, [wm_work_y]
    sub eax, 2
    imul eax, [framebuffer_pitch]
    add rax, [framebuffer_address]
    mov edx, [wm_work_x]
    sub edx, 2
    shl edx, 1
    add rax, rdx
    mov rsi, rax
    mov eax, r12d
    imul eax, TERMINAL_SAVE_WIDTH * 2
    mov rdi, [wm_work_buffer]
    add rdi, rax
    mov ecx, [wm_work_width]
    add ecx, 4
    rep movsw
    inc r12d
    jmp .row
.done:
    pop r12
    ret

wm_restore_window_background:
    push r12
    xor r12d, r12d
.row:
    mov eax, [wm_work_height]
    add eax, 4
    cmp r12d, eax
    jae .done
    mov eax, r12d
    add eax, [wm_work_y]
    sub eax, 2
    imul eax, [framebuffer_pitch]
    add rax, [framebuffer_address]
    mov edx, [wm_work_x]
    sub edx, 2
    shl edx, 1
    add rax, rdx
    mov rdi, rax
    mov eax, r12d
    imul eax, TERMINAL_SAVE_WIDTH * 2
    mov rsi, [wm_work_buffer]
    add rsi, rax
    mov ecx, [wm_work_width]
    add ecx, 4
    rep movsw
    inc r12d
    jmp .row
.done:
    pop r12
    ret

wm_render_active_window:
    call wm_load_active_geometry
    call wm_save_window_background
    cmp byte [wm_active_window], WM_WINDOW_TERMINAL
    je .terminal
    cmp byte [wm_active_window], WM_WINDOW_ABOUT
    je .about
    call blit_active_window
    ret
.about:
    call about_screen
    ret
.terminal:
    call terminal_screen
    ret

wm_draw_visible_windows:
    push r12
    xor r12d, r12d
.next_window:
    cmp r12d, WM_STACK_COUNT
    jae .done
    movzx eax, byte [wm_z_order + r12]
    mov [wm_active_window], al
    call wm_window_is_visible
    test al, al
    jz .next
    call wm_render_active_window
.next:
    inc r12d
    jmp .next_window
.done:
    pop r12
    ret

wm_raise_window:
    mov [wm_raise_id], al
    mov [wm_top_window], al
    mov [wm_focused_window], al
    cmp al, WM_WINDOW_NONE
    jne .not_none
    mov byte [screen_mode], 0
    jmp .done
.not_none:
    cmp al, WM_WINDOW_TERMINAL
    jne .desktop_mode
    mov byte [screen_mode], 1
    jmp .raise_in_stack
.desktop_mode:
    mov byte [screen_mode], 0
.raise_in_stack:
    xor ecx, ecx
.find_window:
    cmp ecx, WM_STACK_COUNT
    jae .done
    mov al, [wm_z_order + rcx]
    cmp al, [wm_raise_id]
    je .shift_stack
    inc ecx
    jmp .find_window
.shift_stack:
    mov edx, ecx
.shift_next:
    cmp edx, WM_STACK_COUNT - 1
    jae .store_top
    mov al, [wm_z_order + rdx + 1]
    mov [wm_z_order + rdx], al
    inc edx
    jmp .shift_next
.store_top:
    mov al, [wm_raise_id]
    mov [wm_z_order + WM_STACK_COUNT - 1], al
.done:
    mov al, [wm_raise_id]
    ret

wm_focus_fallback_window:
    push r12
    mov r12d, WM_STACK_COUNT
.search:
    test r12d, r12d
    jz .none
    dec r12d
    mov al, [wm_z_order + r12]
    mov [wm_candidate_id], al
    mov [wm_active_window], al
    call wm_window_is_visible
    test al, al
    jz .search
    mov al, [wm_candidate_id]
    call wm_raise_window
    pop r12
    ret
.none:
    mov al, WM_WINDOW_NONE
    call wm_raise_window
    pop r12
    ret

wm_hit_test:
    push r12
    mov r12d, WM_STACK_COUNT
.search:
    test r12d, r12d
    jz .miss
    dec r12d
    mov al, [wm_z_order + r12]
    call wm_window_hit
    test al, al
    jz .search
    pop r12
    ret
.miss:
    xor eax, eax
    pop r12
    ret

wm_window_hit:
    mov [wm_candidate_id], al
    mov [wm_active_window], al
    call wm_window_is_visible
    test al, al
    jz .miss
    call wm_load_active_geometry
    mov eax, [mouse_x]
    cmp eax, [wm_work_x]
    jb .miss
    mov edx, [wm_work_x]
    add edx, [wm_work_width]
    cmp eax, edx
    jae .miss
    mov eax, [mouse_y]
    cmp eax, [wm_work_y]
    jb .miss
    mov edx, [wm_work_y]
    add edx, [wm_work_height]
    cmp eax, edx
    jae .miss
    mov al, [wm_candidate_id]
    ret
.miss:
    xor al, al
    ret

wm_window_is_visible:
    cmp byte [wm_active_window], WM_WINDOW_TERMINAL
    je .terminal
    cmp byte [wm_active_window], WM_WINDOW_ABOUT
    je .about
    movzx eax, byte [wm_active_window]
    sub eax, WM_WINDOW_GUI_FIRST
    cmp eax, GUI_MAX_WINDOWS
    jae .hidden
    mov al, [gui_window_visible + rax]
    ret
.terminal:
    mov al, [terminal_visible]
    ret
.about:
    mov al, [welcome_visible]
    ret
.hidden:
    xor eax, eax
    ret

wm_drag_window_update:
    push r12
    push r13
    mov eax, [mouse_x]
    cmp eax, [wm_drag_mouse_x]
    jne .moved
    mov eax, [mouse_y]
    cmp eax, [wm_drag_mouse_y]
    je .done
.moved:
    mov dx, 0x3DA
.wait_retrace_end:
    in al, dx
    test al, 8
    jnz .wait_retrace_end
.wait_retrace_start:
    in al, dx
    test al, 8
    jz .wait_retrace_start
    mov al, [wm_drag_window]
    mov [wm_active_window], al
    call wm_load_active_geometry
    cmp byte [wm_drag_mode], 2
    jne .move_window
    call wm_resize_active_window
    jmp .done
.move_window:
    call wm_restore_window_background
    cmp byte [wm_active_window], WM_WINDOW_TERMINAL
    je .terminal_position
    cmp byte [wm_active_window], WM_WINDOW_ABOUT
    je .about_position
    mov eax, [gui_active_slot]
    lea r12, [gui_window_x + rax * 4]
    lea r13, [gui_window_y + rax * 4]
    jmp .move_position
.terminal_position:
    lea r12, [terminal_window_x]
    lea r13, [terminal_window_y]
    jmp .move_position
.about_position:
    lea r12, [about_window_x]
    lea r13, [about_window_y]
.move_position:
    mov eax, [mouse_x]
    sub eax, [wm_drag_mouse_x]
    add [r12], eax
    mov eax, [mouse_y]
    sub eax, [wm_drag_mouse_y]
    add [r13], eax
    mov eax, [mouse_x]
    mov [wm_drag_mouse_x], eax
    mov eax, [mouse_y]
    mov [wm_drag_mouse_y], eax

    mov eax, 1024
    sub eax, [wm_work_width]
    sub eax, 2
    cmp [r12], eax
    jle .x_high_checked
    mov [r12], eax
.x_high_checked:
    cmp dword [r12], 2
    jge .x_clamped
    mov dword [r12], 2
.x_clamped:
    mov eax, 728
    sub eax, [wm_work_height]
    sub eax, 2
    cmp [r13], eax
    jle .y_high_checked
    mov [r13], eax
.y_high_checked:
    cmp dword [r13], 38
    jge .y_clamped
    mov dword [r13], 38
.y_clamped:
    call wm_load_active_geometry
    call wm_save_window_background
    call blit_active_window
.done:
    pop r13
    pop r12
    ret

wm_resize_active_window:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov ebx, [gui_active_slot]
    mov eax, [mouse_x]
    sub eax, [wm_drag_mouse_x]
    mov edx, [gui_window_width + rbx * 4]
    add edx, eax
    cmp edx, GUI_MIN_WIDTH
    jge .width_min_checked
    mov edx, GUI_MIN_WIDTH
.width_min_checked:
    cmp edx, GUI_WINDOW_WIDTH
    jle .width_max_checked
    mov edx, GUI_WINDOW_WIDTH
.width_max_checked:
    mov eax, 1024
    sub eax, [gui_window_x + rbx * 4]
    sub eax, 2
    cmp edx, eax
    jle .width_ready
    mov edx, eax
.width_ready:
    mov r14d, edx

    mov eax, [mouse_y]
    sub eax, [wm_drag_mouse_y]
    mov edx, [gui_window_height + rbx * 4]
    add edx, eax
    cmp edx, GUI_MIN_HEIGHT
    jge .height_min_checked
    mov edx, GUI_MIN_HEIGHT
.height_min_checked:
    cmp edx, GUI_WINDOW_HEIGHT
    jle .height_max_checked
    mov edx, GUI_WINDOW_HEIGHT
.height_max_checked:
    mov eax, 728
    sub eax, [gui_window_y + rbx * 4]
    sub eax, 2
    cmp edx, eax
    jle .height_ready
    mov edx, eax
.height_ready:
    mov r15d, edx

    mov eax, [mouse_x]
    mov [wm_drag_mouse_x], eax
    mov eax, [mouse_y]
    mov [wm_drag_mouse_y], eax
    mov eax, [gui_window_width + rbx * 4]
    mov [gui_old_width], eax
    cmp eax, r14d
    jne .resize
    mov eax, [gui_window_height + rbx * 4]
    mov [gui_old_height], eax
    cmp eax, r15d
    je .done
    jmp .resize
.resize:
    mov eax, [gui_window_height + rbx * 4]
    mov [gui_old_height], eax
    call wm_restore_window_background
    mov [gui_window_width + rbx * 4], r14d
    mov [gui_window_height + rbx * 4], r15d
    mov byte [gui_suppress_blit], 1
    call gui_clear_resize_client
    call wm_load_active_geometry
    call wm_save_window_background
    call gui_render_frame
    mov eax, [gui_active_slot]
    mov byte [gui_resize_pending + rax], 1
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

gui_clear_resize_client:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call gui_begin_render
    mov eax, [gui_active_slot]
    mov ebx, [gui_window_x + rax * 4]
    mov r12d, [gui_window_y + rax * 4]
    mov edi, ebx
    mov eax, [gui_old_width]
    sub eax, 16
    add edi, eax
    mov eax, [gui_old_height]
    sub eax, 16
    lea esi, [r12 + rax]
    mov edx, 12
    mov ecx, 12
    xor r8d, r8d
    call fill_rect

    mov eax, [gui_active_slot]
    mov r13d, [gui_window_width + rax * 4]
    sub r13d, GUI_CONTENT_X * 2
    mov r14d, [gui_window_height + rax * 4]
    sub r14d, GUI_CONTENT_Y + 12
    mov r15d, [gui_old_width]
    sub r15d, GUI_CONTENT_X * 2
    cmp r13d, r15d
    jbe .clear_bottom
    mov edi, ebx
    add edi, GUI_CONTENT_X
    add edi, r15d
    lea esi, [r12 + GUI_CONTENT_Y]
    mov edx, r13d
    sub edx, r15d
    mov ecx, r14d
    xor r8d, r8d
    call fill_rect
.clear_bottom:
    mov eax, [gui_old_height]
    sub eax, GUI_CONTENT_Y + 12
    cmp r14d, eax
    jbe .finish
    lea edi, [rbx + GUI_CONTENT_X]
    lea esi, [r12 + GUI_CONTENT_Y + rax]
    mov edx, r13d
    sub r14d, eax
    mov ecx, r14d
    xor r8d, r8d
    call fill_rect
.finish:
    call gui_end_render
    mov byte [gui_suppress_blit], 0
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

draw_graphical_desktop:
    FILL_RECT 0, 0, 1024, 768, 0x2B54
    FILL_RECT 0, 0, 1024, 36, 0x2125
    FILL_RECT 0, 728, 1024, 40, 0x2125

    ; XFCE-style panels and a compact welcome window on the wallpaper.
    FILL_RECT 8, 4, 126, 28, 0x3A09
    FILL_RECT 140, 4, 32, 28, 0x31A7
    FILL_RECT 178, 4, 32, 28, 0x31A7
    FILL_RECT 216, 4, 32, 28, 0x31A7
    FILL_RECT 8, 734, 118, 28, 0x3A09
    FILL_RECT 136, 734, 156, 28, 0x31A7
    FILL_RECT 300, 734, 156, 28, 0x31A7
    FILL_RECT 848, 734, 164, 28, 0x31A7

    DRAW_TEXT 20, 10, 0xFFFF, 0x3A09, desktop_apps
    cmp byte [fs_ready], 1
    jne .storage_offline
    DRAW_TEXT 862, 10, 0x9F4E, 0x2125, desktop_status
    jmp .status_drawn
.storage_offline:
    DRAW_TEXT 838, 10, 0xFC50, 0x2125, desktop_storage_offline
.status_drawn:
    DRAW_TEXT 152, 10, 0xDEFD, 0x31A7, panel_terminal
    DRAW_TEXT 190, 10, 0xDEFD, 0x31A7, panel_shell
    DRAW_TEXT 228, 10, 0xDEFD, 0x31A7, panel_files
    DRAW_TEXT 20, 740, 0xFFFF, 0x3A09, panel_menu
    DRAW_TEXT 148, 740, 0xDEFD, 0x31A7, panel_terminal
    DRAW_TEXT 312, 740, 0xDEFD, 0x31A7, panel_shell
    DRAW_TEXT 864, 740, 0xBE19, 0x31A7, taskbar_resolution

    cmp byte [applications_menu_open], 1
    jne .done
    FILL_RECT 8, 36, 204, 200, 0x2146
    FILL_RECT 10, 38, 200, 36, 0x31A7
    FILL_RECT 10, 78, 200, 36, 0x31A7
    FILL_RECT 10, 118, 200, 36, 0x31A7
    FILL_RECT 10, 158, 200, 36, 0x31A7
    FILL_RECT 10, 198, 200, 36, 0x31A7
    DRAW_TEXT 22, 48, 0xFFFF, 0x31A7, menu_terminal_label
    DRAW_TEXT 22, 88, 0xFFFF, 0x31A7, menu_shell_label
    DRAW_TEXT 22, 128, 0xFFFF, 0x31A7, menu_files_label
    DRAW_TEXT 22, 168, 0xFC50, 0x31A7, menu_shutdown_label
    DRAW_TEXT 22, 208, 0xFFFF, 0x31A7, menu_about_label
.done:
    ret

draw_desktop:
    cmp byte [graphics_ready], 1
    jne .text_desktop
    call erase_mouse_cursor
    call draw_graphical_desktop
    call wm_draw_visible_windows
.done:
    ret
.text_desktop:
    mov ax, 0x1F20
    mov edi, 0xB8000
    mov ecx, 2000
    rep stosw

    ; Top panel.
    mov ax, 0x7020
    mov edi, 0xB8000
    mov ecx, 80
    rep stosw
    WRITE_TEXT 0, 0x70, desktop_title
    cmp byte [fs_ready], 1
    jne .storage_offline
    WRITE_TEXT 56, 0x70, desktop_status
    jmp .storage_status_done
.storage_offline:
    WRITE_TEXT 56, 0x70, desktop_storage_offline
.storage_status_done:

    ; Quick-launch panel.
    WRITE_TEXT 242, 0x1E, launcher_border
    WRITE_TEXT 322, 0x1E, launcher_title
    WRITE_TEXT 402, 0x1F, launcher_terminal
    WRITE_TEXT 482, 0x1F, launcher_desktop
    WRITE_TEXT 562, 0x1A, launcher_shell
    WRITE_TEXT 642, 0x1F, launcher_blank
    WRITE_TEXT 722, 0x1E, launcher_files
    WRITE_TEXT 802, 0x1F, launcher_ls
    WRITE_TEXT 882, 0x1F, launcher_cat
    WRITE_TEXT 962, 0x1E, launcher_border

    ; Main welcome panel.
    WRITE_TEXT 348, 0x1F, window_border
    WRITE_TEXT 428, 0x1A, window_title
    WRITE_TEXT 508, 0x1F, window_blank
    WRITE_TEXT 588, 0x1F, desktop_welcome
    WRITE_TEXT 668, 0x1F, desktop_hint
    WRITE_TEXT 748, 0x1F, window_blank
    WRITE_TEXT 828, 0x1F, desktop_terminal_hint
    WRITE_TEXT 908, 0x1A, desktop_shell_hint
    WRITE_TEXT 988, 0x1F, desktop_desktop_hint
    WRITE_TEXT 1068, 0x1F, window_blank
    WRITE_TEXT 1148, 0x1F, desktop_program_hint
    WRITE_TEXT 1228, 0x1F, desktop_files_hint
    WRITE_TEXT 1308, 0x1F, window_border

    ; Bottom panel.
    mov ax, 0x7020
    mov edi, 0xB87A0
    mov ecx, 80
    rep stosw
    WRITE_TEXT 1920, 0x70, taskbar_label
    WRITE_TEXT 1991, 0x70, taskbar_vga
    ret

%include "shell/shell.asm"

draw_graphics_text_cell:
    cmp byte [graphics_ready], 1
    jne .done
    mov eax, [text_cell]
    xor edx, edx
    mov ecx, 80
    div ecx
    cmp byte [graphics_text_window], 1
    jne .desktop_cell
    shl eax, 4
    add eax, [terminal_window_y]
    add eax, 48
    mov esi, eax
    shl edx, 3
    add edx, [terminal_window_x]
    add edx, 24
    mov edi, edx
    jmp .draw_cell
.desktop_cell:
    mov esi, eax
    shl esi, 4
    mov edi, edx
    shl edi, 3
.draw_cell:
    movzx ecx, byte [text_character]
    movzx eax, byte [text_attr]
    mov ebx, eax
    and eax, 0x0F
    movzx edx, word [vga_palette + rax * 2]
    shr ebx, 4
    movzx r8d, word [vga_palette + rbx * 2]
    call draw_glyph
.done:
    ret

write_text:
    mov [text_ptr], rsi
.next_char:
    mov rsi, [text_ptr]
    lodsb
    mov [text_ptr], rsi
    test al, al
    jz .done
    cmp edi, 2000
    jae .done
    mov [text_character], al
    mov [text_cell], edi
    mov ah, [text_attr]
    mov [0xB8000 + rdi * 2], ax
    cmp byte [graphics_ready], 1
    jne .advance_cell
    call draw_graphics_text_cell
    mov edi, [text_cell]
.advance_cell:
    inc edi
    jmp .next_char
.done:
    ret

desktop_title db " FOXOS  |  DESKTOP", 0
desktop_status db "FOXFS READY", 0
desktop_storage_offline db "FOXFS OFFLINE", 0
desktop_apps db "Applications", 0
menu_terminal_label db "Terminal", 0
menu_shell_label db "C Shell", 0
menu_files_label db "Files", 0
menu_shutdown_label db "Shutdown", 0
menu_about_label db "About", 0
panel_terminal db "F1", 0
panel_shell db "F3", 0
panel_files db "F2", 0
panel_menu db "Applications", 0
welcome_title db "Welcome to FoxOS", 0
desktop_welcome_graphical db "Welcome to your FoxOS desktop", 0
desktop_hint_graphical db "A lightweight graphical workspace for FoxOS.", 0
welcome_terminal db "Terminal", 0
welcome_shell db "C Shell", 0
welcome_storage db "FoxFS", 0
welcome_terminal_hint db "F1 or panel button", 0
welcome_shell_hint db "F3 or panel button", 0
welcome_storage_hint db "Persistent disk storage", 0
welcome_about db "A small 64-bit operating system", 0
desktop_program_hint_graphical db "Run commands, browse FoxFS, and launch installed programs.", 0
desktop_files_hint_graphical db "Use ls, cat, cd, and pwd in the C shell to explore files.", 0
launcher_border db "+----------------------+", 0
launcher_title db "| FOXOS LAUNCHER       |", 0
launcher_terminal db "| F1  Terminal         |", 0
launcher_desktop db "| F2  Desktop          |", 0
launcher_shell db "| F3  C Shell          |", 0
launcher_blank db "|                      |", 0
launcher_files db "| FILES                |", 0
launcher_ls db "| ls /                 |", 0
launcher_cat db "| cat <file>           |", 0
window_border db "+--------------------------------------------------+", 0
window_blank db "|                                                  |", 0
window_title db "|                 WELCOME TO FOXOS                 |", 0
desktop_welcome db "|   A small 64-bit operating system built in       |", 0
desktop_hint db "|   assembly, with a C shell and persistent disk.  |", 0
desktop_terminal_hint db "|   Press F1 to open the terminal window.          |", 0
desktop_shell_hint db "|   Press F3 to open the interactive C shell.      |", 0
desktop_desktop_hint db "|   Press F2 to return to this desktop.            |", 0
desktop_program_hint db "|   Programs can run from initramfs or FoxFS.      |", 0
desktop_files_hint db "|   Use ls and cat in the C shell to explore.      |", 0
taskbar_label db " FOXOS  |  F1 TERMINAL  |  F2 DESKTOP  |  F3 C SHELL", 0
taskbar_resolution db "1024x768 VESA", 0
taskbar_vga db "80x25 VGA", 0
shell_window_title db " FOXOS C SHELL", 0
terminal_close_label db "X", 0

align 8
tss:
    times 104 db 0
idt_pointer:
    dw 4096 - 1
    dq idt
idt:
    times 256 * 16 db 0
user_cursor dq 1200
timer_ticks dq 0
framebuffer_address dq 0
framebuffer_pitch dd 0
framebuffer_width dd 0
framebuffer_height dd 0
graphics_ready db 0
mouse_event db 0
mouse_click db 0
mouse_packet_index db 0
mouse_buttons db 0
mouse_packet times 3 db 0
mouse_x dd 0
mouse_y dd 0
mouse_cursor_x dd 0
mouse_cursor_y dd 0
mouse_cursor_drawn db 0
mouse_cursor_widths db 1, 2, 3, 4, 5, 6, 7, 8, 7, 6, 5, 4
align 2
mouse_cursor_saved times 96 dw 0
terminal_window_x dd 280
terminal_window_y dd 100
about_window_x dd 244
about_window_y dd 112
gui_window_x times GUI_MAX_WINDOWS dd 0
gui_window_y times GUI_MAX_WINDOWS dd 0
gui_window_width times GUI_MAX_WINDOWS dd 0
gui_window_height times GUI_MAX_WINDOWS dd 0
terminal_visible db 0
wm_active_window db WM_WINDOW_TERMINAL
wm_top_window db WM_WINDOW_TERMINAL
wm_z_order db WM_WINDOW_ABOUT, WM_WINDOW_GUI_FIRST, WM_WINDOW_GUI_FIRST + 1
    db WM_WINDOW_GUI_FIRST + 2, WM_WINDOW_GUI_FIRST + 3, WM_WINDOW_TERMINAL
wm_raise_id db WM_WINDOW_NONE
wm_candidate_id db WM_WINDOW_NONE
wm_focused_window db WM_WINDOW_NONE
wm_drag_window db WM_WINDOW_NONE
wm_drag_mode db 0
wm_drag_mouse_x dd 0
wm_drag_mouse_y dd 0
wm_render_x dd 0
wm_render_y dd 0
wm_work_x dd 0
wm_work_y dd 0
wm_work_width dd 0
wm_work_height dd 0
wm_work_buffer dq 0
applications_menu_open db 0
welcome_visible db 0
gui_window_visible times GUI_MAX_WINDOWS db 0
gui_close_pending times GUI_MAX_WINDOWS db 0
gui_resize_pending times GUI_MAX_WINDOWS db 0
gui_focus_state times GUI_MAX_WINDOWS db 0
graphics_text_window db 0
window_rendering db 0
gui_clear_client db 0
gui_suppress_blit db 0
gui_window_handles times GUI_MAX_WINDOWS dd 0
align 8
gui_window_owner_pid times GUI_MAX_WINDOWS dq 0
gui_titles times GUI_MAX_WINDOWS * (GUI_TITLE_MAX + 1) db 0
gui_text_buffer times GUI_TEXT_MAX + 1 db 0
gui_event_pending_type times GUI_MAX_WINDOWS dd 0
gui_event_pending_x times GUI_MAX_WINDOWS dd 0
gui_event_pending_y times GUI_MAX_WINDOWS dd 0
gui_open_width dd 0
gui_open_height dd 0
gui_old_width dd 0
gui_old_height dd 0
gui_blit_source_width dd 0
gui_blit_copy_width dd 0
gui_blit_copy_height dd 0
gui_blit_row dd 0
gui_blit_available_width dd 0
gui_blit_dest_x dd 0
align 8
gui_blit_pixels dq 0
gui_active_slot dd 0
gui_poll_slot dd 0
gui_next_handle dd 1
gui_return_handle dd 0
gui_cleanup_changed db 0
gui_cleanup_top_changed db 0
align 8
gui_event_pointer dq 0
gui_cleanup_pid dq 0
gui_event_type dd 0
gui_event_key dd 0
gui_event_x dd 0
gui_event_y dd 0
gui_event_modifiers dd 0
text_cell dd 0
text_character db 0
keyboard_head dd 0
keyboard_tail dd 0
keyboard_buffer times 256 db 0
align 8
fd_table times PROCESS_COUNT * FD_COUNT * FD_ENTRY_SIZE db 0
pipe_table times PIPE_COUNT * PIPE_SIZE db 0
user_entry dq 0x400000
elf_file dq 0
elf_size dq 0
elf_load_count db 0
elf_entry_found db 0
process_kind db 0
shell_name db "shell", 0
gui_program_name db "gui", 0
align 8
current_process dd 0
next_process_id dq 1
process_table times PROCESS_COUNT * PROCESS_SIZE db 0
process_cwd times PROCESS_COUNT dq 0
shift_down db 0
exec_argc dq 0
exec_data_size dq 0
exec_arg_data times 1024 db 0
exec_envc dq 0
exec_env_size dq 0
exec_env_data times 1024 db 0

align 8
text_ptr dq 0
text_attr db 0
vga_palette dw 0x0000, 0x0015, 0x0540, 0x0555
    dw 0xA800, 0xA815, 0xAAA0, 0xAD55
    dw 0x52AA, 0x52BF, 0x57EA, 0x57FF
    dw 0xFAAA, 0xFABF, 0xFFEA, 0xFFFF
align 8
fs_ready db 0
cd_boot_mode db 0
fs_atapi_mode db 0
fs_missing_final db 0
fs_not_directory db 0
fs_open_flags dq 0
fs_open_create dq 0
fs_open_truncate dq 0
fs_open_kind dq 0
fs_open_size dq 0
fs_stat_buffer dq 0
fs_rename_source_id dq 0
fs_rename_target_id dq 0
fs_rename_parent_id dq 0
fs_reap_entry_id dq 0
fs_reap_changed db 0
fs_rename_name times 20 db 0
fs_parent_id dq 0
fs_path_cursor dq 0
fs_path_final db 0
fs_component_length db 0
fs_entry_pointer dq 0
fs_selected_index dd 0
fs_selected_type db 0
fs_alloc_start dd 0
fs_alloc_count dd 0
fs_scan_start dd 0
fs_scan_count dd 0
fs_old_start dd 0
fs_old_count dd 0
fs_new_start dd 0
fs_need_sectors dd 0
fs_io_entry dq 0
fs_io_fd dq 0
fs_io_user dq 0
fs_io_remaining dq 0
fs_io_total dq 0
fs_io_position dq 0
fs_io_size dq 0
fs_io_part dq 0
fs_io_sector_index dd 0
fs_io_sector_offset dd 0
fs_io_lba dd 0
fs_name_buffer times 21 db 0
fs_header_buffer times 512 db 0
fs_table times 4096 db 0
fs_bitmap times 512 db 0
fs_sector_buffer times 512 db 0
align 8
atapi_io_base dw 0
atapi_ctrl_base dw 0
atapi_device db 0
atapi_packet times 12 db 0
atapi_sector_buffer times 2048 db 0
align 8
fs_cwd_buffer times CWD_PATH_BUFFER_SIZE db 0
