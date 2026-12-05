#include "libc.h"

__attribute__((noreturn, section(".text.start")))
void _start(void)
{
    static const char greeting[] =
        "Hello from a separate ELF program in the initramfs!\n";
    char *message = malloc(sizeof(greeting));
    unsigned long index;

    if (message == 0) {
        fox_puts("User heap allocation failed.\n");
        fox_exit(1);
    }
    for (index = 0; index < sizeof(greeting); index++) {
        message[index] = greeting[index];
    }
    fox_puts(message);
    free(message);
    fox_exit(0);
}
