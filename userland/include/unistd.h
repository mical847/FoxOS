#ifndef FOXOS_UNISTD_H
#define FOXOS_UNISTD_H

#include <stddef.h>
#include <sys/types.h>

ssize_t read(int fd, void *buffer, size_t count);
ssize_t write(int fd, const void *buffer, size_t count);
off_t lseek(int fd, off_t offset, int whence);
int close(int fd);
int chdir(const char *path);
char *getcwd(char *buffer, size_t size);
int unlink(const char *path);
int rmdir(const char *path);
pid_t getpid(void);
__attribute__((noreturn)) void _exit(int status);

#endif
