#ifndef FOXOS_LIBC_H
#define FOXOS_LIBC_H

#include <stddef.h>

#define FOX_O_RDONLY 0
#define FOX_O_WRONLY_CREATE_TRUNC 1
#define FOX_DT_DIRECTORY 1
#define FOX_DT_FILE 2
#define FOX_GUI_MAX_WINDOWS 4

struct FoxStat {
    unsigned long type;
    unsigned long size;
};

struct FoxDirent {
    unsigned int id;
    unsigned char type;
    char name[27];
};

enum {
    FOX_GUI_EVENT_NONE = 0,
    FOX_GUI_EVENT_KEY = 1,
    FOX_GUI_EVENT_MOUSE_BUTTON = 2,
    FOX_GUI_EVENT_CLOSE = 3,
    FOX_GUI_EVENT_FOCUS = 4,
    FOX_GUI_EVENT_BLUR = 5,
    FOX_GUI_EVENT_RESIZE = 6,
    FOX_GUI_MOD_SHIFT = 1
};

struct FoxGuiEvent {
    unsigned int type;
    unsigned int key;
    unsigned int x;
    unsigned int y;
    unsigned int modifiers;
};

long fox_read(int fd, void *buffer, unsigned long count);
long fox_write(int fd, const void *buffer, unsigned long count);
long fox_open(const char *name);
long fox_open_flags(const char *name, int flags);
long fox_close(int fd);
long fox_stat(const char *name, struct FoxStat *status);
long fox_mkdir(const char *name);
long fox_chdir(const char *path);
long fox_readdir(int fd, struct FoxDirent *entry);
long fox_pipe(int descriptors[2]);
long fox_dup2(int old_fd, int new_fd);
long fox_exec(const char *name, int argc, const char *const argv[],
              const char *const envp[]);
long fox_fork(void);
long fox_wait(void);
long fox_yield(void);
unsigned long long fox_ticks(void);
__attribute__((noreturn)) void fox_exit(int status);
long fox_getpid(void);
long fox_gui_open(const char *title, unsigned int width, unsigned int height);
long fox_gui_fill_rect(unsigned int handle, unsigned int x, unsigned int y,
                       unsigned int width, unsigned int height,
                       unsigned short color);
long fox_gui_draw_text(unsigned int handle, unsigned int x, unsigned int y,
                       unsigned short foreground, unsigned short background,
                       const char *text);
long fox_gui_blit_rgb565(unsigned int handle, unsigned int x, unsigned int y,
                         unsigned int width, unsigned int height,
                         const unsigned short *pixels);
long fox_gui_blit_rgb565_strided(unsigned int handle, unsigned int x,
                                 unsigned int y, unsigned int width,
                                 unsigned int x_step,
                                 const unsigned short *pixels);
long fox_gui_draw_bmp_file(unsigned int handle, unsigned int x, unsigned int y,
                           const char *path);
long fox_gui_draw_png_file(unsigned int handle, unsigned int x, unsigned int y,
                           const char *path);
long fox_gui_poll_event(unsigned int handle, struct FoxGuiEvent *event);
long fox_gui_close(unsigned int handle);
unsigned long fox_strlen(const char *text);
int fox_strcmp(const char *left, const char *right);
void fox_puts(const char *text);
void *malloc(size_t size);
void free(void *pointer);
void *calloc(size_t count, size_t size);
void *realloc(void *pointer, size_t size);

#endif
