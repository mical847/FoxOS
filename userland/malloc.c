#include "libc.h"

#include <stdint.h>

#define HEAP_ALIGNMENT 16u
#define BLOCK_ALLOCATED ((size_t)1)
#define BLOCK_SIZE_MASK (~((size_t)HEAP_ALIGNMENT - 1))
#define MINIMUM_BLOCK_SIZE (sizeof(struct HeapBlock) + HEAP_ALIGNMENT)

struct HeapBlock {
    size_t size_flags;
    size_t previous_size;
    size_t requested_size;
    size_t reserved;
};

#ifdef FOXOS_MALLOC_TEST
#ifndef FOXOS_MALLOC_TEST_HEAP_SIZE
#error FOXOS_MALLOC_TEST_HEAP_SIZE must be defined for allocator tests
#endif
extern unsigned char foxos_test_heap[];
#define HEAP_START ((uintptr_t)foxos_test_heap)
#define HEAP_END (HEAP_START + FOXOS_MALLOC_TEST_HEAP_SIZE)
#else
extern unsigned char __heap_start[];
extern unsigned char __heap_end[];
#define HEAP_START ((uintptr_t)__heap_start)
#define HEAP_END ((uintptr_t)__heap_end)
#endif

static uintptr_t heap_start;
static uintptr_t heap_end;
static int heap_initialized;

static size_t block_size(const struct HeapBlock *block)
{
    return block->size_flags & BLOCK_SIZE_MASK;
}

static int valid_block_at(uintptr_t address, size_t previous_size)
{
    const struct HeapBlock *block = (const struct HeapBlock *)address;
    size_t size;

    if (address < heap_start || address > heap_end - sizeof(*block) ||
        (address & (HEAP_ALIGNMENT - 1)) != 0 ||
        block->previous_size != previous_size ||
        (block->size_flags & (HEAP_ALIGNMENT - 2)) != 0) {
        return 0;
    }
    size = block_size(block);
    return size >= MINIMUM_BLOCK_SIZE &&
           (size & (HEAP_ALIGNMENT - 1)) == 0 &&
           size <= heap_end - address;
}

static int initialize_heap(void)
{
    struct HeapBlock *first;
    uintptr_t start = HEAP_START;
    uintptr_t end = HEAP_END;
    size_t size;

    if (heap_initialized) {
        return heap_end > heap_start;
    }
    heap_initialized = 1;
    if (start > UINTPTR_MAX - (HEAP_ALIGNMENT - 1)) {
        return 0;
    }
    start = (start + HEAP_ALIGNMENT - 1) &
            ~((uintptr_t)HEAP_ALIGNMENT - 1);
    end &= ~((uintptr_t)HEAP_ALIGNMENT - 1);
    if (end <= start) {
        return 0;
    }
    size = end - start;
    if (size < MINIMUM_BLOCK_SIZE) {
        return 0;
    }

    heap_start = start;
    heap_end = end;
    first = (struct HeapBlock *)heap_start;
    first->size_flags = size;
    first->previous_size = 0;
    first->requested_size = 0;
    first->reserved = 0;
    return 1;
}

static struct HeapBlock *block_from_pointer(const void *pointer)
{
    uintptr_t address = (uintptr_t)pointer;
    uintptr_t block_address;
    struct HeapBlock *block;
    size_t previous_size;
    size_t current_size;

    if (!initialize_heap() || address < heap_start + sizeof(*block) ||
        address >= heap_end || (address & (HEAP_ALIGNMENT - 1)) != 0) {
        return 0;
    }
    block_address = address - sizeof(*block);
    if (block_address < heap_start) {
        return 0;
    }
    block = (struct HeapBlock *)block_address;
    current_size = block_size(block);
    if ((block->size_flags & BLOCK_ALLOCATED) == 0 ||
        !valid_block_at(block_address, block->previous_size) ||
        block->requested_size > current_size - sizeof(*block)) {
        return 0;
    }

    previous_size = block->previous_size;
    if (previous_size != 0) {
        uintptr_t previous_address;
        struct HeapBlock *previous;

        if (previous_size < MINIMUM_BLOCK_SIZE ||
            (previous_size & (HEAP_ALIGNMENT - 1)) != 0 ||
            previous_size > block_address - heap_start) {
            return 0;
        }
        previous_address = block_address - previous_size;
        previous = (struct HeapBlock *)previous_address;
        if (!valid_block_at(previous_address, previous->previous_size) ||
            block_size(previous) != previous_size) {
            return 0;
        }
    } else if (block_address != heap_start) {
        return 0;
    }
    return block;
}

void *malloc(size_t size)
{
    uintptr_t address;
    size_t previous_size = 0;
    size_t payload_size;
    size_t required_size;

    if (size == 0 || !initialize_heap() ||
        size > SIZE_MAX - sizeof(struct HeapBlock) -
                   (HEAP_ALIGNMENT - 1)) {
        return 0;
    }
    payload_size = (size + HEAP_ALIGNMENT - 1) &
                   ~((size_t)HEAP_ALIGNMENT - 1);
    required_size = payload_size + sizeof(struct HeapBlock);

    for (address = heap_start; address < heap_end;) {
        struct HeapBlock *block = (struct HeapBlock *)address;
        size_t size_flags;
        size_t available;

        if (!valid_block_at(address, previous_size)) {
            return 0;
        }
        size_flags = block->size_flags;
        available = block_size(block);
        if ((size_flags & BLOCK_ALLOCATED) == 0 &&
            available >= required_size) {
            size_t remainder = available - required_size;

            if (remainder >= MINIMUM_BLOCK_SIZE) {
                struct HeapBlock *split =
                    (struct HeapBlock *)(address + required_size);
                uintptr_t following = address + available;

                block->size_flags = required_size | BLOCK_ALLOCATED;
                split->size_flags = remainder;
                split->previous_size = required_size;
                split->requested_size = 0;
                split->reserved = 0;
                if (following < heap_end) {
                    ((struct HeapBlock *)following)->previous_size = remainder;
                }
                available = required_size;
            } else {
                block->size_flags = available | BLOCK_ALLOCATED;
                uintptr_t following = address + available;

                if (following < heap_end) {
                    ((struct HeapBlock *)following)->previous_size = available;
                }
            }
            block->requested_size = size;
            block->reserved = 0;
            return (void *)(address + sizeof(*block));
        }
        previous_size = available;
        address += available;
    }
    return 0;
}

static void coalesce_forward(struct HeapBlock *block)
{
    uintptr_t address = (uintptr_t)block;
    size_t size = block_size(block);
    uintptr_t next_address = address + size;

    if (next_address < heap_end &&
        valid_block_at(next_address, size)) {
        struct HeapBlock *next = (struct HeapBlock *)next_address;

        if ((next->size_flags & BLOCK_ALLOCATED) == 0) {
            size += block_size(next);
            block->size_flags = size;
            next_address = address + size;
            if (next_address < heap_end) {
                ((struct HeapBlock *)next_address)->previous_size = size;
            }
        }
    }
}

void free(void *pointer)
{
    struct HeapBlock *block = block_from_pointer(pointer);
    size_t previous_size;

    if (block == 0) {
        return;
    }
    previous_size = block->previous_size;
    block->size_flags &= ~BLOCK_ALLOCATED;
    block->requested_size = 0;
    coalesce_forward(block);

    if (previous_size != 0) {
        uintptr_t previous_address = (uintptr_t)block - previous_size;
        struct HeapBlock *previous = (struct HeapBlock *)previous_address;

        if (valid_block_at(previous_address, previous->previous_size) &&
            (previous->size_flags & BLOCK_ALLOCATED) == 0) {
            size_t combined_size = block_size(previous) + block_size(block);
            uintptr_t following = previous_address + combined_size;

            previous->size_flags = combined_size;
            if (following < heap_end) {
                ((struct HeapBlock *)following)->previous_size = combined_size;
            }
        }
    }
}

void *calloc(size_t count, size_t size)
{
    unsigned char *memory;
    size_t total;
    size_t index;

    if (count != 0 && size > SIZE_MAX / count) {
        return 0;
    }
    total = count * size;
    memory = malloc(total);
    if (memory == 0) {
        return 0;
    }
    for (index = 0; index < total; index++) {
        memory[index] = 0;
    }
    return memory;
}

void *realloc(void *pointer, size_t size)
{
    struct HeapBlock *block;
    void *replacement;
    unsigned char *source;
    unsigned char *destination;
    size_t old_size;
    size_t copy_size;
    size_t index;

    if (pointer == 0) {
        return malloc(size);
    }
    if (size == 0) {
        free(pointer);
        return 0;
    }
    block = block_from_pointer(pointer);
    if (block == 0) {
        return 0;
    }
    if (size <= block_size(block) - sizeof(*block)) {
        block->requested_size = size;
        return pointer;
    }

    old_size = block->requested_size;
    replacement = malloc(size);
    if (replacement == 0) {
        return 0;
    }
    source = pointer;
    destination = replacement;
    copy_size = old_size;
    for (index = 0; index < copy_size; index++) {
        destination[index] = source[index];
    }
    free(pointer);
    return replacement;
}
