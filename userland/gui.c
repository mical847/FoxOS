#include "libc.h"

#define FILE_MANAGER_WIDTH 620
#define FILE_MANAGER_HEIGHT 460
#define FILE_MANAGER_MAX_ENTRIES 160
#define FILE_MANAGER_ROW_HEIGHT 20
#define FILE_MANAGER_FIRST_ROW_Y 48
#define FILE_MANAGER_MAX_ROWS 15
#define COLOR_TEXT 0xFFFF
#define COLOR_BACKGROUND 0x0000
#define COLOR_BUTTON 0x3186

static struct FoxDirent directory_entries[FILE_MANAGER_MAX_ENTRIES];
static char current_path[128] = "/";
static char selected_path[128];
static char status_message[64];
static unsigned int window_handle;
static unsigned int entry_count;
static unsigned int first_visible_entry;
static unsigned int visible_rows = FILE_MANAGER_MAX_ROWS;
static unsigned int content_width = 596;
static unsigned int content_height = 406;
static unsigned int viewing_image;

static void close_and_exit(int status)
{
    fox_gui_close(window_handle);
    fox_exit(status);
}

static void check_gui(long result)
{
    if (result < 0) {
        fox_puts("File manager GUI operation failed.\n");
        close_and_exit(1);
    }
}

static unsigned int string_length(const char *text)
{
    return (unsigned int)fox_strlen(text);
}

static void copy_text(char *destination, const char *source,
                      unsigned int capacity)
{
    unsigned int index = 0;

    while (index + 1 < capacity && source[index] != '\0') {
        destination[index] = source[index];
        index++;
    }
    destination[index] = '\0';
}

static void draw_text(unsigned int x, unsigned int y, const char *text)
{
    char clipped[80];
    unsigned int available;
    unsigned int index;

    if (x >= content_width || y + 16 > content_height) {
        return;
    }
    available = (content_width - x) / 8;
    if (available >= sizeof(clipped)) {
        available = sizeof(clipped) - 1;
    }
    for (index = 0; index < available && text[index] != '\0'; index++) {
        clipped[index] = text[index];
    }
    clipped[index] = '\0';
    check_gui(fox_gui_draw_text(window_handle, x, y, COLOR_TEXT,
                                COLOR_BACKGROUND, clipped));
}

static void draw_button(unsigned int x, unsigned int y, unsigned int width,
                        const char *label)
{
    check_gui(fox_gui_fill_rect(window_handle, x, y, width, 24, COLOR_BUTTON));
    check_gui(fox_gui_draw_text(window_handle, x + 6, y + 4, COLOR_TEXT,
                                COLOR_BUTTON, label));
}

static void load_directory(void)
{
    long fd = fox_open(current_path);

    entry_count = 0;
    first_visible_entry = 0;
    status_message[0] = '\0';
    if (fd < 0) {
        copy_text(status_message, "Could not open this directory.",
                  sizeof(status_message));
        return;
    }

    while (entry_count < FILE_MANAGER_MAX_ENTRIES) {
        long result = fox_readdir((int)fd, &directory_entries[entry_count]);

        if (result == 0) {
            break;
        }
        if (result < 0) {
            copy_text(status_message, "Directory read failed.",
                      sizeof(status_message));
            break;
        }
        entry_count++;
    }
    if (fox_close((int)fd) < 0) {
        copy_text(status_message, "Could not close the directory.",
                  sizeof(status_message));
    }
}

static void draw_file_list(void)
{
    unsigned int index;
    unsigned int row;
    unsigned int up_x;
    unsigned int next_x;
    unsigned int previous_x;
    char line[36];
    char path_display[40];

    check_gui(fox_gui_fill_rect(window_handle, 0, 0, content_width,
                                content_height,
                                COLOR_BACKGROUND));
    draw_text(12, 10, "FOXOS FILES");
    copy_text(path_display, current_path, sizeof(path_display));
    if (string_length(current_path) >= sizeof(path_display)) {
        path_display[sizeof(path_display) - 4] = '.';
        path_display[sizeof(path_display) - 3] = '.';
        path_display[sizeof(path_display) - 2] = '.';
        path_display[sizeof(path_display) - 1] = '\0';
    }
    draw_text(112, 10, path_display);
    up_x = content_width > 60 ? content_width - 54 : 0;
    next_x = up_x >= 50 ? up_x - 50 : 0;
    previous_x = next_x >= 50 ? next_x - 50 : 0;
    if (content_width >= 200) {
        draw_button(previous_x, 8, 46, "Prev");
        draw_button(next_x, 8, 46, "Next");
    }
    if (content_width >= 60) {
        draw_button(up_x, 8, 46, "Up");
    }
    draw_text(12, 30, "Select a folder or open a PNG/BMP image.");

    if (entry_count == 0 && status_message[0] == '\0') {
        draw_text(16, FILE_MANAGER_FIRST_ROW_Y, "This directory is empty.");
    }
    for (row = 0; row < visible_rows; row++) {
        index = first_visible_entry + row;
        if (index >= entry_count) {
            break;
        }
        line[0] = directory_entries[index].type == FOX_DT_DIRECTORY ?
                  '[' : ' ';
        line[1] = ' ';
        copy_text(&line[2], directory_entries[index].name,
                  sizeof(line) - 2);
        if (directory_entries[index].type == FOX_DT_DIRECTORY) {
            unsigned int length = string_length(line);
            if (length + 1 < sizeof(line)) {
                line[length] = '/';
                line[length + 1] = '\0';
            }
        }
        draw_text(16, FILE_MANAGER_FIRST_ROW_Y + row * FILE_MANAGER_ROW_HEIGHT,
                  line);
    }

    if (status_message[0] != '\0') {
        draw_text(12, content_height - 22, status_message);
    } else {
        draw_text(12, content_height - 22,
                  "Click folders or open a PNG/BMP image.");
    }
}

static int build_item_path(const char *name)
{
    unsigned int path_length = string_length(current_path);
    unsigned int name_length = string_length(name);
    unsigned int needs_separator = path_length > 1;
    unsigned int required = path_length + needs_separator + name_length + 1;
    unsigned int position = 0;
    unsigned int index;

    if (required > sizeof(selected_path)) {
        return 0;
    }
    for (index = 0; index < path_length; index++) {
        selected_path[position++] = current_path[index];
    }
    if (needs_separator) {
        selected_path[position++] = '/';
    }
    for (index = 0; index < name_length; index++) {
        selected_path[position++] = name[index];
    }
    selected_path[position] = '\0';
    return 1;
}

static int has_extension(const char *path, char first, char second, char third)
{
    unsigned int length = string_length(path);
    char a;
    char b;
    char c;

    if (length < 4) {
        return 0;
    }
    a = path[length - 3];
    b = path[length - 2];
    c = path[length - 1];
    if (a >= 'A' && a <= 'Z') {
        a = (char)(a + ('a' - 'A'));
    }
    if (b >= 'A' && b <= 'Z') {
        b = (char)(b + ('a' - 'A'));
    }
    if (c >= 'A' && c <= 'Z') {
        c = (char)(c + ('a' - 'A'));
    }
    return path[length - 4] == '.' && a == first && b == second &&
           c == third;
}

static void draw_image_view(void)
{
    const char *name = selected_path;
    long result;

    name = selected_path + string_length(selected_path);
    while (name > selected_path && name[-1] != '/') {
        name--;
    }
    if (*name == '/') {
        name++;
    }

    check_gui(fox_gui_fill_rect(window_handle, 0, 0, content_width,
                                content_height,
                                COLOR_BACKGROUND));
    draw_button(8, 8, 56, "Back");
    draw_text(76, 12, name);
    if (has_extension(selected_path, 'p', 'n', 'g')) {
        result = fox_gui_draw_png_file(window_handle, 8, 40, selected_path);
    } else {
        result = fox_gui_draw_bmp_file(window_handle, 8, 40, selected_path);
    }
    if (result < 0) {
        draw_text(12, 40, "Could not decode this image.");
        copy_text(status_message, "Image load failed.", sizeof(status_message));
    }
}

static void move_to_parent(void)
{
    unsigned int length = string_length(current_path);

    if (length <= 1) {
        return;
    }
    while (length > 1 && current_path[length - 1] != '/') {
        length--;
    }
    if (length > 1) {
        length--;
    }
    current_path[length] = '\0';
    load_directory();
    draw_file_list();
}

static void activate_entry(unsigned int index)
{
    struct FoxDirent *entry;

    if (index >= entry_count) {
        return;
    }
    entry = &directory_entries[index];
    if (!build_item_path(entry->name)) {
        copy_text(status_message, "Path is too long.", sizeof(status_message));
        draw_file_list();
        return;
    }
    if (entry->type == FOX_DT_DIRECTORY) {
        copy_text(current_path, selected_path, sizeof(current_path));
        load_directory();
        draw_file_list();
        return;
    }
    if (!has_extension(selected_path, 'p', 'n', 'g') &&
        !has_extension(selected_path, 'b', 'm', 'p')) {
        copy_text(status_message, "Only PNG and BMP preview is supported.",
                  sizeof(status_message));
        draw_file_list();
        return;
    }
    viewing_image = 1;
    draw_image_view();
}

static void handle_click(unsigned int x, unsigned int y)
{
    unsigned int row;

    if (viewing_image) {
        if (x < 72 && y < 36) {
            viewing_image = 0;
            status_message[0] = '\0';
            draw_file_list();
        }
        return;
    }

    if (y < 36) {
        unsigned int up_x = content_width > 60 ? content_width - 54 : 0;
        unsigned int next_x = up_x >= 50 ? up_x - 50 : 0;
        unsigned int previous_x = next_x >= 50 ? next_x - 50 : 0;

        if (x >= up_x && content_width >= 60) {
            move_to_parent();
        } else if (content_width >= 200 &&
                   x >= next_x && x < next_x + 46) {
            unsigned int next = first_visible_entry + visible_rows;
            if (next < entry_count) {
                first_visible_entry = next;
                draw_file_list();
            }
        } else if (content_width >= 200 && x >= previous_x &&
                   x < previous_x + 46 &&
                   first_visible_entry >= visible_rows) {
            first_visible_entry -= visible_rows;
            draw_file_list();
        }
        return;
    }

    if (y < FILE_MANAGER_FIRST_ROW_Y ||
        y >= FILE_MANAGER_FIRST_ROW_Y + visible_rows * FILE_MANAGER_ROW_HEIGHT) {
        return;
    }
    row = (y - FILE_MANAGER_FIRST_ROW_Y) / FILE_MANAGER_ROW_HEIGHT;
    activate_entry(first_visible_entry + row);
}

__attribute__((noreturn, section(".text.start")))
void _start(void)
{
    struct FoxGuiEvent event;
    long result;

    result = fox_gui_open("Files", FILE_MANAGER_WIDTH, FILE_MANAGER_HEIGHT);
    if (result <= 0) {
        fox_puts("Could not open the file manager window.\n");
        fox_exit(1);
    }
    window_handle = (unsigned int)result;
    load_directory();
    draw_file_list();

    for (;;) {
        result = fox_gui_poll_event(window_handle, &event);
        if (result < 0) {
            fox_puts("File manager event polling failed.\n");
            close_and_exit(1);
        }
        if (result == 0) {
            fox_yield();
            continue;
        }
        if (event.type == FOX_GUI_EVENT_CLOSE) {
            close_and_exit(0);
        }
        if (event.type == FOX_GUI_EVENT_RESIZE) {
            content_width = event.x;
            content_height = event.y;
            visible_rows = content_height > 72 ?
                (content_height - 72) / FILE_MANAGER_ROW_HEIGHT : 1;
            if (visible_rows > FILE_MANAGER_MAX_ROWS) {
                visible_rows = FILE_MANAGER_MAX_ROWS;
            }
            if (visible_rows == 0) {
                visible_rows = 1;
            }
            if (viewing_image) {
                draw_image_view();
            } else {
                draw_file_list();
            }
            continue;
        }
        if (event.type == FOX_GUI_EVENT_KEY) {
            if (event.key == 'q') {
                close_and_exit(0);
            }
            if (event.key == 27 && viewing_image) {
                viewing_image = 0;
                status_message[0] = '\0';
                draw_file_list();
            } else if (event.key == 27) {
                move_to_parent();
            }
            continue;
        }
        if (event.type == FOX_GUI_EVENT_MOUSE_BUTTON) {
            handle_click(event.x, event.y);
        }
    }
}
