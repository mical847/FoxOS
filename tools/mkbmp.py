#!/usr/bin/env python3
import struct
import sys
from pathlib import Path


def build_sample_bmp() -> bytes:
    width = 32
    height = 24
    row_stride = (width * 3 + 3) & ~3
    pixels = bytearray()

    for y in range(height - 1, -1, -1):
        row = bytearray()
        for x in range(width):
            red = x * 255 // (width - 1)
            green = y * 255 // (height - 1)
            blue = 220 if (x // 12 + y // 8) % 2 == 0 else 48
            row.extend((blue, green, red))
        row.extend(bytes(row_stride - len(row)))
        pixels.extend(row)

    pixel_offset = 14 + 40
    file_size = pixel_offset + len(pixels)
    file_header = struct.pack("<2sIHHI", b"BM", file_size, 0, 0, pixel_offset)
    dib_header = struct.pack(
        "<IiiHHIIiiII",
        40,
        width,
        height,
        1,
        24,
        0,
        len(pixels),
        2835,
        2835,
        0,
        0,
    )
    return file_header + dib_header + pixels


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: mkbmp.py OUTPUT")
    Path(sys.argv[1]).write_bytes(build_sample_bmp())


if __name__ == "__main__":
    main()
