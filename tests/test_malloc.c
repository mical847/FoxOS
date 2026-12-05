#include "libc.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

void *fox_malloc(size_t size);
void fox_free(void *pointer);
void *fox_calloc(size_t count, size_t size);
void *fox_realloc(void *pointer, size_t size);

unsigned char foxos_test_heap[8192] __attribute__((aligned(16)));

static void check(int condition, const char *message)
{
    if (!condition) {
        fprintf(stderr, "malloc test failed: %s\n", message);
        exit(1);
    }
}

static void test_alignment_and_reuse(void)
{
    unsigned char *first = fox_malloc(17);
    unsigned char *second = fox_malloc(32);
    unsigned char *third = fox_malloc(64);
    unsigned char *reused;
    unsigned int index;

    check(first != 0 && second != 0 && third != 0,
          "small allocations should succeed");
    check(((uintptr_t)first & 15) == 0 &&
          ((uintptr_t)second & 15) == 0 &&
          ((uintptr_t)third & 15) == 0,
          "returned pointers should be 16-byte aligned");
    for (index = 0; index < 17; index++) {
        first[index] = (unsigned char)(index + 1);
    }
    fox_free(second);
    reused = fox_malloc(32);
    check(reused == second, "first-fit should reuse a freed block");
    for (index = 0; index < 17; index++) {
        check(first[index] == (unsigned char)(index + 1),
              "neighboring allocation should remain intact");
    }
    fox_free(first);
    fox_free(reused);
    fox_free(third);
}

static void test_coalescing_and_exhaustion(void)
{
    void *first = fox_malloc(128);
    void *second = fox_malloc(256);
    void *third = fox_malloc(128);
    void *large;
    void *remainder;

    check(first != 0 && second != 0 && third != 0,
          "coalescing setup allocations should succeed");
    fox_free(first);
    fox_free(second);
    fox_free(third);
    large = fox_malloc(7000);
    check(large != 0, "adjacent free blocks should coalesce");
    remainder = fox_malloc(1200);
    check(remainder == 0, "allocator should reject requests past heap end");
    fox_free(large);

    large = fox_malloc(8000);
    check(large != 0, "large allocation should use the released heap");
    remainder = fox_malloc(144);
    check(remainder == 0, "exhausted heap should return NULL");
    fox_free(large);
}

static void test_calloc(void)
{
    unsigned char *memory = fox_calloc(53, 3);
    unsigned int index;

    check(memory != 0, "calloc should allocate");
    for (index = 0; index < 53 * 3; index++) {
        check(memory[index] == 0, "calloc should clear allocated bytes");
    }
    fox_free(memory);
    check(fox_calloc(SIZE_MAX, 2) == 0,
          "calloc should reject multiplication overflow");
}

static void test_realloc(void)
{
    unsigned char *memory = fox_malloc(24);
    unsigned char *resized;
    unsigned int index;

    check(memory != 0, "realloc setup allocation should succeed");
    for (index = 0; index < 24; index++) {
        memory[index] = (unsigned char)(0xA0 + index);
    }
    check(fox_realloc(memory, 16) == memory,
          "shrinking within a block should keep the same pointer");
    resized = fox_realloc(memory, 200);
    check(resized != 0, "realloc should grow an allocation");
    for (index = 0; index < 16; index++) {
        check(resized[index] == (unsigned char)(0xA0 + index),
              "realloc should preserve the retained bytes");
    }
    check(fox_realloc(resized, SIZE_MAX) == 0,
          "realloc should reject overflowing allocation sizes");
    check(resized[0] == 0xA0,
          "failed realloc should leave the old allocation intact");
    fox_free(resized);
    check(fox_realloc(0, 0) == 0, "realloc(NULL, 0) should return NULL");
}

int main(void)
{
    check(fox_malloc(0) == 0, "malloc(0) should return NULL");
    test_alignment_and_reuse();
    test_coalescing_and_exhaustion();
    test_calloc();
    test_realloc();
    fox_free(0);
    puts("malloc tests passed.");
    return 0;
}
