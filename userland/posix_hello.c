#include <errno.h>
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

#include "libc.h"

static int create_test_file(const char *path, const char *contents,
                            size_t length)
{
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0600);

    if (fd < 0) {
        return -1;
    }
    if (write(fd, contents, length) != (ssize_t)length) {
        int saved_errno = errno;
        close(fd);
        errno = saved_errno;
        return -1;
    }
    return close(fd);
}

static int strings_equal(const char *left, const char *right)
{
    while (*left != 0 && *left == *right) {
        left++;
        right++;
    }
    return *left == *right;
}

int main(int argc, char **argv)
{
    static const char message[] =
        "POSIX file I/O, cwd, directories, and mutation work.\n";
    static const char source_contents[] = "new";
    static const char target_contents[] = "old";
    struct stat path_status;
    struct stat fd_status;
    struct stat disk_status;
    char first_byte;
    char file_contents[sizeof(source_contents)];
    char cwd[64];
    DIR *directory;
    struct dirent *entry;
    int found_welcome = 0;
    int found_program = 0;
    int source_fd;
    int target_fd;
    int fd;
    long child;

    (void)argc;
    (void)argv;
    unlink("/pxtmp-a");
    unlink("/pxtmp-b");
    unlink("/pxtmp-dir/item");
    rmdir("/pxtmp-dir");
    if (getpid() <= 0 || read(-1, 0, 0) != -1 || errno != EBADF) {
        return 1;
    }

    if (stat("welcome.txt", &path_status) != 0 ||
        !S_ISREG(path_status.st_mode) || path_status.st_size <= 0) {
        return 2;
    }

    fd = open("welcome.txt", O_RDONLY);
    if (fd < 0 || fstat(fd, &fd_status) != 0 ||
        !S_ISREG(fd_status.st_mode) ||
        fd_status.st_size != path_status.st_size) {
        return 3;
    }
    if (lseek(fd, 0, SEEK_SET) != 0 ||
        read(fd, &first_byte, sizeof(first_byte)) != 1 ||
        lseek(fd, -1, SEEK_CUR) != 0 ||
        read(fd, &first_byte, sizeof(first_byte)) != 1 ||
        lseek(fd, 0, SEEK_END) != path_status.st_size ||
        read(fd, &first_byte, sizeof(first_byte)) != 0 ||
        lseek(fd, -1, SEEK_END) != path_status.st_size - 1 ||
        read(fd, &first_byte, sizeof(first_byte)) != 1 ||
        lseek(fd, 5, SEEK_END) != path_status.st_size + 5 ||
        read(fd, &first_byte, sizeof(first_byte)) != 0) {
        return 4;
    }
    if (lseek(fd, -1, SEEK_SET) != -1 || errno != EINVAL ||
        lseek(fd, 0, 99) != -1 || errno != EINVAL ||
        lseek(-1, 0, SEEK_SET) != -1 || errno != EBADF ||
        lseek(0, 0, SEEK_SET) != -1 || errno != ESPIPE) {
        return 5;
    }
    if (close(fd) != 0) {
        return 6;
    }
    if (fstat(fd, &fd_status) != -1 || errno != EBADF) {
        return 7;
    }

    if (open("welcome.txt", O_RDONLY | O_TRUNC) != -1 ||
        errno != EINVAL) {
        return 8;
    }
    if (open("welcome.txt", O_WRONLY) != -1 || errno != EROFS) {
        return 9;
    }
    if (open("missing.txt", O_WRONLY) != -1 || errno != ENOENT) {
        return 10;
    }

    if (stat("/posix-hello", &disk_status) != 0 ||
        !S_ISREG(disk_status.st_mode) || disk_status.st_size <= 0) {
        return 11;
    }
    fd = open("/posix-hello", O_WRONLY);
    if (fd < 0 || fstat(fd, &fd_status) != 0 ||
        !S_ISREG(fd_status.st_mode) ||
        fd_status.st_size != disk_status.st_size ||
        lseek(fd, 0, SEEK_END) != disk_status.st_size ||
        lseek(fd, -1, SEEK_CUR) != disk_status.st_size - 1 ||
        close(fd) != 0) {
        return 12;
    }

    if (unlink("/welcome.txt") != -1 || errno != EROFS ||
        rename("/welcome.txt", "/pxtmp-a") != -1 || errno != EROFS ||
        rename("/missing-posix", "/pxtmp-a") != -1 || errno != ENOENT ||
        unlink("/missing-posix") != -1 || errno != ENOENT) {
        return 13;
    }
    if (mkdir("/pxtmp-dir", 0700) != 0 ||
        mkdir("/pxtmp-dir", 0700) != -1 || errno != EEXIST ||
        mkdir("/welcome.txt", 0700) != -1 || errno != EEXIST ||
        mkdir("/posix-hello/child", 0700) != -1 || errno != ENOTDIR ||
        mkdir("/missing-parent/child", 0700) != -1 || errno != ENOENT ||
        rmdir("/") != -1 || errno != EBUSY ||
        rmdir("/posix-hello") != -1 || errno != ENOTDIR ||
        rmdir("/welcome.txt") != -1 || errno != ENOTDIR ||
        rmdir("/missing-posix") != -1 || errno != ENOENT ||
        create_test_file("/pxtmp-dir/item", source_contents,
                         sizeof(source_contents) - 1) != 0 ||
        rmdir("/pxtmp-dir") != -1 || errno != ENOTEMPTY ||
        unlink("/pxtmp-dir/item") != 0) {
        return 14;
    }
    directory = opendir("/pxtmp-dir");
    if (directory == 0 || rmdir("/pxtmp-dir") != 0 ||
        stat("/pxtmp-dir", &path_status) != -1 || errno != ENOENT ||
        readdir(directory) != 0 || errno != 0 ||
        closedir(directory) != 0 ||
        mkdir("/pxtmp-dir", 0700) != 0 ||
        rmdir("/pxtmp-dir") != 0) {
        return 15;
    }
    if (getcwd(cwd, sizeof(cwd)) != cwd || !strings_equal(cwd, "/") ||
        getcwd(cwd, 1) != 0 || errno != ERANGE ||
    chdir("") != -1 || errno != ENOENT ||
        chdir("/missing-posix") != -1 || errno != ENOENT ||
        mkdir("/pxtmp-dir", 0700) != 0 ||
        chdir("pxtmp-dir") != 0 ||
        getcwd(cwd, sizeof(cwd)) != cwd ||
        !strings_equal(cwd, "/pxtmp-dir") ||
        rmdir("/pxtmp-dir") != -1 || errno != EBUSY ||
        create_test_file("relative", source_contents,
                         sizeof(source_contents) - 1) != 0 ||
        stat("./relative", &path_status) != 0 ||
        !S_ISREG(path_status.st_mode) ||
        rename("/pxtmp-dir", "/pxtmp-renamed") != 0 ||
        getcwd(cwd, sizeof(cwd)) != cwd ||
        !strings_equal(cwd, "/pxtmp-renamed") ||
        stat("relative", &path_status) != 0 ||
        chdir("..") != 0 ||
        rename("/pxtmp-renamed", "/pxtmp-dir") != 0 ||
        getcwd(cwd, sizeof(cwd)) != cwd || !strings_equal(cwd, "/")) {
        return 22;
    }
    child = fox_fork();
    if (child < 0) {
        return 23;
    }
    if (child == 0) {
        if (chdir("pxtmp-dir") != 0 ||
            create_test_file("child-relative", source_contents,
                             sizeof(source_contents) - 1) != 0) {
            _exit(24);
        }
        _exit(0);
    }
    if (fox_wait() < 0 ||
        getcwd(cwd, sizeof(cwd)) != cwd || !strings_equal(cwd, "/") ||
        stat("/pxtmp-dir/child-relative", &path_status) != 0 ||
        unlink("/pxtmp-dir/child-relative") != 0 ||
        unlink("/pxtmp-dir/relative") != 0 ||
        rmdir("/pxtmp-dir") != 0) {
        return 25;
    }
    if (create_test_file("/pxtmp-a", source_contents,
                         sizeof(source_contents) - 1) != 0 ||
        create_test_file("/pxtmp-b", target_contents,
                         sizeof(target_contents) - 1) != 0) {
        return 16;
    }
    source_fd = open("/pxtmp-a", O_RDONLY);
    target_fd = open("/pxtmp-b", O_RDONLY);
    if (source_fd < 0 || target_fd < 0 ||
        rename("/pxtmp-a", "/pxtmp-b") != 0 ||
        read(target_fd, file_contents, sizeof(target_contents) - 1) !=
            (ssize_t)(sizeof(target_contents) - 1) ||
        file_contents[0] != 'o' || file_contents[1] != 'l' ||
        file_contents[2] != 'd' ||
        read(source_fd, file_contents, sizeof(source_contents) - 1) !=
            (ssize_t)(sizeof(source_contents) - 1) ||
        file_contents[0] != 'n' || file_contents[1] != 'e' ||
        file_contents[2] != 'w' ||
        close(target_fd) != 0 || close(source_fd) != 0) {
        return 17;
    }
    fd = open("/pxtmp-b", O_RDONLY);
    if (fd < 0 ||
        unlink("/pxtmp-b") != 0 ||
        stat("/pxtmp-b", &fd_status) != -1 || errno != ENOENT ||
        read(fd, file_contents, sizeof(source_contents) - 1) !=
            (ssize_t)(sizeof(source_contents) - 1) ||
        file_contents[0] != 'n' || file_contents[1] != 'e' ||
        file_contents[2] != 'w' ||
        close(fd) != 0 ||
        stat("/pxtmp-b", &fd_status) != -1 || errno != ENOENT) {
        return 18;
    }

    directory = opendir("/");
    if (directory == 0) {
        return 19;
    }
    while ((entry = readdir(directory)) != 0) {
        if (strings_equal(entry->d_name, "welcome.txt") &&
            entry->d_type == DT_REG) {
            found_welcome = 1;
        }
        if (strings_equal(entry->d_name, "posix-hello") &&
            entry->d_type == DT_REG) {
            found_program = 1;
        }
    }
    if (errno != 0 || !found_welcome || !found_program ||
        closedir(directory) != 0) {
        return 20;
    }
    directory = opendir("/welcome.txt");
    if (directory != 0 || errno != ENOTDIR) {
        return 21;
    }

    return write(1, message, sizeof(message) - 1) ==
           (ssize_t)(sizeof(message) - 1) ? 0 : 22;
}
