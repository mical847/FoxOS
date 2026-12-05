#define _start fox_shell_start
#include "../userland/init.c"

static int matches(const char *actual, const char *expected)
{
    while (*actual != '\0' && *actual == *expected) {
        actual++;
        expected++;
    }

    return *actual == '\0' && *expected == '\0';
}

static int resolves_to(const char *input, const char *expected)
{
    return resolve_path(input, resolved_path) &&
           matches(resolved_path, expected);
}

int main(void)
{
    if (!copy_string(current_directory, "/notes",
                     sizeof(current_directory)) ||
        !resolves_to(".", "/notes") ||
        !resolves_to("fox.txt", "/notes/fox.txt") ||
        !resolves_to("../welcome.txt", "/welcome.txt") ||
        !resolves_to("/notes", "/notes") ||
        !resolves_to("/", "/")) {
        return 1;
    }

    return 0;
}
