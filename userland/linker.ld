ENTRY(_start)

SECTIONS
{
    . = 0x400000;
    .text : { *(.text.start) *(.text*) }
    .rodata : { *(.rodata*) }
    .data : { *(.data*) }
    .bss : { *(.bss*) *(COMMON) }
    . = ALIGN(16);
    __heap_start = .;
    __heap_end = 0x41D000;
    ASSERT(__heap_start <= __heap_end, "user ELF leaves no heap space")
    /DISCARD/ : { *(.comment*) *(.note*) *(.eh_frame*) }
}
