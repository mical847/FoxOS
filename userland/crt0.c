#include <unistd.h>

extern int main(int argc, char **argv, char **envp);

__attribute__((noreturn, section(".text.start")))
void _start(int argc, char **argv, char **envp)
{
    _exit(main(argc, argv, envp));
}
