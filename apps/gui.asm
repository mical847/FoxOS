; gui: return to the desktop.

app_gui_name db "gui", 0

app_gui_run:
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
    ret
