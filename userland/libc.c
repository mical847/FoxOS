#include "libc.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

int errno;

struct __dirstream {
    int fd;
    off_t position;
    struct FoxDirent fox_entry;
    struct dirent entry;
};

static long syscall3(long number, long arg1, long arg2, long arg3)
{
    long result;

    __asm__ volatile (
        "int $0x80"
        : "=a" (result)
        : "a" (number), "D" (arg1), "S" (arg2), "d" (arg3)
        : "rcx", "r11", "memory"
    );

    return result;
}

static long syscall4(long number, long arg1, long arg2, long arg3, long arg4)
{
    long result;
    register long fourth_argument __asm__("r10") = arg4;

    __asm__ volatile (
        "int $0x80"
        : "=a" (result)
        : "a" (number), "D" (arg1), "S" (arg2), "d" (arg3),
          "r" (fourth_argument)
        : "rcx", "r11", "memory"
    );

    return result;
}

static long posix_result(long result)
{
    if (result < 0) {
        errno = (int)-result;
        return -1;
    }
    return result;
}

ssize_t read(int fd, void *buffer, size_t count)
{
    return (ssize_t)posix_result(
        syscall3(0, fd, (long)buffer, (long)count));
}

ssize_t write(int fd, const void *buffer, size_t count)
{
    return (ssize_t)posix_result(
        syscall3(1, fd, (long)buffer, (long)count));
}

off_t lseek(int fd, off_t offset, int whence)
{
    return (off_t)posix_result(syscall3(8, fd, offset, whence));
}

int open(const char *path, int flags, ...)
{
    int access_mode = flags & O_ACCMODE;
    int kernel_mode;

    if ((flags & ~(O_ACCMODE | O_CREAT | O_TRUNC)) != 0 ||
        access_mode == O_RDWR ||
        (access_mode != O_RDONLY && access_mode != O_WRONLY) ||
        (access_mode == O_RDONLY && (flags & O_TRUNC) != 0)) {
        errno = EINVAL;
        return -1;
    }

    if (access_mode == O_RDONLY) {
        kernel_mode = (flags & O_CREAT) != 0 ? 6 : 0;
    } else if ((flags & (O_CREAT | O_TRUNC)) == (O_CREAT | O_TRUNC)) {
        kernel_mode = 5;
    } else if ((flags & O_CREAT) != 0) {
        kernel_mode = 3;
    } else if ((flags & O_TRUNC) != 0) {
        kernel_mode = 4;
    } else {
        kernel_mode = 2;
    }

    return (int)posix_result(syscall3(2, (long)path, kernel_mode, 0));
}

int close(int fd)
{
    return (int)posix_result(syscall3(3, fd, 0, 0));
}

int chdir(const char *path)
{
    return (int)posix_result(syscall3(80, (long)path, 0, 0));
}

char *getcwd(char *buffer, size_t size)
{
    return (char *)posix_result(
        syscall3(79, (long)buffer, (long)size, 0));
}

int unlink(const char *path)
{
    return (int)posix_result(syscall3(87, (long)path, 0, 0));
}

int mkdir(const char *path, mode_t mode)
{
    return (int)posix_result(syscall3(83, (long)path, mode, 0));
}

int rmdir(const char *path)
{
    return (int)posix_result(syscall3(84, (long)path, 0, 0));
}

int rename(const char *oldpath, const char *newpath)
{
    return (int)posix_result(
        syscall3(82, (long)oldpath, (long)newpath, 0));
}

static int copy_status(struct stat *status, const struct FoxStat *fox_status)
{
    if (fox_status->type == FOX_DT_DIRECTORY) {
        status->st_mode = S_IFDIR | 0555;
    } else if (fox_status->type == FOX_DT_FILE) {
        status->st_mode = S_IFREG | 0444;
    } else {
        errno = EIO;
        return -1;
    }
    status->st_reserved = 0;
    status->st_size = (off_t)fox_status->size;
    return 0;
}

int stat(const char *path, struct stat *status)
{
    struct FoxStat fox_status;

    if (status == 0) {
        errno = EFAULT;
        return -1;
    }
    if (posix_result(syscall3(4, (long)path, (long)&fox_status, 0)) == -1) {
        return -1;
    }
    return copy_status(status, &fox_status);
}

int fstat(int fd, struct stat *status)
{
    struct FoxStat fox_status;

    if (status == 0) {
        errno = EFAULT;
        return -1;
    }
    if (posix_result(syscall3(5, fd, (long)&fox_status, 0)) == -1) {
        return -1;
    }
    return copy_status(status, &fox_status);
}

DIR *opendir(const char *path)
{
    struct stat status;
    DIR *directory;
    int fd = open(path, O_RDONLY);

    if (fd < 0) {
        return 0;
    }
    if (fstat(fd, &status) != 0) {
        int saved_errno = errno;
        close(fd);
        errno = saved_errno;
        return 0;
    }
    if (!S_ISDIR(status.st_mode)) {
        close(fd);
        errno = ENOTDIR;
        return 0;
    }
    directory = malloc(sizeof(*directory));
    if (directory == 0) {
        close(fd);
        errno = ENOMEM;
        return 0;
    }
    directory->fd = fd;
    directory->position = 0;
    return directory;
}

struct dirent *readdir(DIR *directory)
{
    long result;
    size_t index;

    if (directory == 0) {
        errno = EBADF;
        return 0;
    }
    errno = 0;
    result = fox_readdir(directory->fd, &directory->fox_entry);
    if (result < 0) {
        posix_result(result);
        return 0;
    }
    if (result == 0) {
        return 0;
    }
    if ((unsigned long)result != sizeof(directory->fox_entry)) {
        errno = EIO;
        return 0;
    }

    directory->entry.d_ino = directory->fox_entry.id;
    directory->entry.d_off = ++directory->position;
    directory->entry.d_reclen = sizeof(directory->entry);
    if (directory->fox_entry.type == FOX_DT_DIRECTORY) {
        directory->entry.d_type = DT_DIR;
    } else if (directory->fox_entry.type == FOX_DT_FILE) {
        directory->entry.d_type = DT_REG;
    } else {
        directory->entry.d_type = DT_UNKNOWN;
    }
    for (index = 0; index + 1 < sizeof(directory->entry.d_name) &&
         index < sizeof(directory->fox_entry.name) &&
         directory->fox_entry.name[index] != 0; index++) {
        directory->entry.d_name[index] = directory->fox_entry.name[index];
    }
    directory->entry.d_name[index] = 0;
    return &directory->entry;
}

int closedir(DIR *directory)
{
    int result;

    if (directory == 0) {
        errno = EBADF;
        return -1;
    }
    result = close(directory->fd);
    free(directory);
    return result;
}

pid_t getpid(void)
{
    return (pid_t)posix_result(syscall3(39, 0, 0, 0));
}

__attribute__((noreturn))
void _exit(int status)
{
    syscall3(60, status, 0, 0);
    for (;;) {
        __asm__ volatile ("pause");
    }
}

long fox_read(int fd, void *buffer, unsigned long count)
{
    long result;

    do {
        result = syscall3(0, fd, (long)buffer, (long)count);
        if (result == -11) {
            fox_yield();
        }
    } while (result == -11);

    return result;
}

long fox_write(int fd, const void *buffer, unsigned long count)
{
    const char *bytes = buffer;
    unsigned long written = 0;

    while (written < count) {
        long result = syscall3(1, fd, (long)(bytes + written), count - written);
        if (result == -11) {
            fox_yield();
            continue;
        }
        if (result <= 0) {
            return written != 0 ? (long)written : result;
        }
        written += (unsigned long)result;
    }

    return (long)written;
}

long fox_open(const char *name)
{
    return syscall3(2, (long)name, 0, 0);
}

long fox_open_flags(const char *name, int flags)
{
    return syscall3(2, (long)name, flags, 0);
}

long fox_close(int fd)
{
    return syscall3(3, fd, 0, 0);
}

long fox_stat(const char *name, struct FoxStat *status)
{
    return syscall3(4, (long)name, (long)status, 0);
}

long fox_mkdir(const char *name)
{
    return syscall3(83, (long)name, 0, 0);
}

long fox_chdir(const char *path)
{
    return syscall3(80, (long)path, 0, 0);
}

long fox_readdir(int fd, struct FoxDirent *entry)
{
    return syscall3(78, fd, (long)entry, sizeof(*entry));
}

long fox_pipe(int descriptors[2])
{
    return syscall3(22, (long)descriptors, 0, 0);
}

long fox_dup2(int old_fd, int new_fd)
{
    return syscall3(33, old_fd, new_fd, 0);
}

long fox_exec(const char *name, int argc, const char *const argv[],
              const char *const envp[])
{
    return syscall4(59, (long)name, (long)argv, argc, (long)envp);
}

long fox_fork(void)
{
    return syscall3(57, 0, 0, 0);
}

long fox_wait(void)
{
    return syscall3(61, 0, 0, 0);
}

long fox_yield(void)
{
    return syscall3(24, 0, 0, 0);
}

unsigned long long fox_ticks(void)
{
    return (unsigned long long)syscall3(96, 0, 0, 0);
}

long fox_getpid(void)
{
    return syscall3(39, 0, 0, 0);
}

long fox_gui_open(const char *title, unsigned int width, unsigned int height)
{
    return syscall3(100, (long)title, width, height);
}

long fox_gui_fill_rect(unsigned int handle, unsigned int x, unsigned int y,
                       unsigned int width, unsigned int height,
                       unsigned short color)
{
    struct {
        unsigned int handle;
        unsigned int x;
        unsigned int y;
        unsigned int width;
        unsigned int height;
        unsigned short color;
        unsigned short reserved;
    } rectangle = {handle, x, y, width, height, color, 0};

    return syscall3(101, (long)&rectangle, 0, 0);
}

long fox_gui_draw_text(unsigned int handle, unsigned int x, unsigned int y,
                       unsigned short foreground, unsigned short background,
                       const char *text)
{
    struct {
        unsigned int handle;
        unsigned int x;
        unsigned int y;
        unsigned short foreground;
        unsigned short background;
        const char *text;
    } drawing = {handle, x, y, foreground, background, text};

    return syscall3(102, (long)&drawing, 0, 0);
}

long fox_gui_poll_event(unsigned int handle, struct FoxGuiEvent *event)
{
    return syscall3(103, handle, (long)event, 0);
}

long fox_gui_blit_rgb565(unsigned int handle, unsigned int x, unsigned int y,
                         unsigned int width, unsigned int height,
                         const unsigned short *pixels)
{
    struct {
        unsigned int handle;
        unsigned int x;
        unsigned int y;
        unsigned int width;
        unsigned int height;
        const unsigned short *pixels;
    } image = {handle, x, y, width, height, pixels};

    return syscall3(105, (long)&image, 0, 0);
}

long fox_gui_blit_rgb565_strided(unsigned int handle, unsigned int x,
                                 unsigned int y, unsigned int width,
                                 unsigned int x_step,
                                 const unsigned short *pixels)
{
    struct {
        unsigned int handle;
        unsigned int x;
        unsigned int y;
        unsigned int width;
        unsigned int x_step;
        unsigned int reserved;
        const unsigned short *pixels;
    } image = {handle, x, y, width, x_step, 0, pixels};

    return syscall3(106, (long)&image, 0, 0);
}

long fox_gui_close(unsigned int handle)
{
    return syscall3(104, handle, 0, 0);
}

__attribute__((noreturn))
void fox_exit(int status)
{
    _exit(status);
}

unsigned long fox_strlen(const char *text)
{
    unsigned long length = 0;
    while (text[length] != '\0') {
        length++;
    }
    return length;
}

int fox_strcmp(const char *left, const char *right)
{
    while (*left != '\0' && *left == *right) {
        left++;
        right++;
    }
    return (unsigned char)*left - (unsigned char)*right;
}

void fox_puts(const char *text)
{
    fox_write(1, text, fox_strlen(text));
}
