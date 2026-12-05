#!/usr/bin/env python3
import argparse
import struct
import zlib
from pathlib import Path


def chunk(kind: bytes, data: bytes) -> bytes:
    payload = kind + data
    return struct.pack(">I", len(data)) + payload + struct.pack(
        ">I", zlib.crc32(payload)
    )


def encode_png(width: int, height: int, color_type: int, rows: list[bytes],
               filters: list[int] | None = None,
               split_idat: bool = False,
               strategy: int = zlib.Z_DEFAULT_STRATEGY,
               level: int = 9) -> bytes:
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[color_type]
    previous = bytes(width * channels)
    filtered = bytearray()
    filters = filters or [0] * height
    for y, row in enumerate(rows):
        filter_type = filters[y]
        encoded = bytearray(len(row))
        for index, value in enumerate(row):
            left = row[index - channels] if index >= channels else 0
            above = previous[index]
            upper_left = previous[index - channels] if index >= channels else 0
            if filter_type == 0:
                predictor = 0
            elif filter_type == 1:
                predictor = left
            elif filter_type == 2:
                predictor = above
            elif filter_type == 3:
                predictor = (left + above) // 2
            else:
                estimate = left + above - upper_left
                distances = (abs(estimate - left), abs(estimate - above),
                             abs(estimate - upper_left))
                predictor = (left, above, upper_left)[distances.index(min(distances))]
            encoded[index] = (value - predictor) & 0xFF
        filtered.append(filter_type)
        filtered.extend(encoded)
        previous = row

    ihdr = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    compressor = zlib.compressobj(level=level, wbits=zlib.MAX_WBITS,
                                  strategy=strategy)
    compressed = compressor.compress(bytes(filtered)) + compressor.flush()
    if split_idat:
        split = len(compressed) // 2
        idat = chunk(b"IDAT", compressed[:split]) + chunk(b"IDAT", compressed[split:])
    else:
        idat = chunk(b"IDAT", compressed)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + idat + chunk(b"IEND", b"")


def encode_indexed_png(width: int, height: int, bit_depth: int,
                       filters: list[int],
                       with_transparency: bool = True,
                       empty_transparency: bool = False,
                       palette_entries: int | None = None,
                       forced_index: int | None = None,
                       include_palette: bool = True) -> bytes:
    entry_count = palette_entries or (1 << bit_depth)
    sample_mask = (1 << bit_depth) - 1
    previous = bytes((width * bit_depth + 7) // 8)
    filtered = bytearray()
    for y in range(height):
        row = bytearray(len(previous))
        for x in range(width):
            index = forced_index if forced_index is not None else \
                (x * 3 + y * 5) & sample_mask
            bit_offset = x * bit_depth
            row[bit_offset // 8] |= index << (8 - bit_depth - bit_offset % 8)

        encoded = bytearray(len(row))
        for position, value in enumerate(row):
            filter_type = filters[y]
            left = row[position - 1] if position else 0
            above = previous[position]
            upper_left = previous[position - 1] if position else 0
            if filter_type == 0:
                predictor = 0
            elif filter_type == 1:
                predictor = left
            elif filter_type == 2:
                predictor = above
            elif filter_type == 3:
                predictor = (left + above) // 2
            else:
                estimate = left + above - upper_left
                distances = (abs(estimate - left), abs(estimate - above),
                             abs(estimate - upper_left))
                predictor = (left, above, upper_left)[distances.index(min(distances))]
            encoded[position] = (value - predictor) & 0xFF
        filtered.append(filters[y])
        filtered.extend(encoded)
        previous = row

    ihdr = struct.pack(">IIBBBBB", width, height, bit_depth, 3, 0, 0, 0)
    palette = b"".join(
        bytes(((index * 47 + 3) & 0xFF,
               (index * 71 + 17) & 0xFF,
               (index * 29 + 91) & 0xFF))
        for index in range(entry_count)
    )
    chunks = [chunk(b"IHDR", ihdr)]
    if include_palette:
        chunks.append(chunk(b"PLTE", palette))
    if with_transparency:
        transparency = bytes((index * 53 + 7) & 0xFF
                             for index in range(entry_count))
        chunks.append(chunk(b"tRNS", transparency))
    elif empty_transparency:
        chunks.append(chunk(b"tRNS", b""))
    chunks.extend((chunk(b"IDAT", zlib.compress(filtered)),
                   chunk(b"IEND", b"")))
    return b"\x89PNG\r\n\x1a\n" + b"".join(chunks)


def encode_adam7_png(width: int, height: int, bit_depth: int,
                     color_type: int, rows: list[bytes],
                     palette: bytes = b"",
                     transparency: bytes = b"") -> bytes:
    starts = ((0, 0), (4, 0), (0, 4), (2, 0),
              (0, 2), (1, 0), (0, 1))
    steps = ((8, 8), (8, 8), (4, 8), (4, 4),
             (2, 4), (2, 2), (1, 2))
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color_type]
    filter_bpp = max(1, (channels * bit_depth + 7) // 8)
    filtered = bytearray()
    filter_index = 0

    for (start_x, start_y), (step_x, step_y) in zip(starts, steps):
        pass_width = max(0, (width - start_x + step_x - 1) // step_x)
        if start_y >= height or pass_width == 0:
            continue
        previous = bytes((pass_width * channels * bit_depth + 7) // 8)
        for y in range(start_y, height, step_y):
            samples = bytearray()
            for x in range(start_x, width, step_x):
                if color_type == 3:
                    samples.append(rows[y][x])
                else:
                    begin = x * channels
                    samples.extend(rows[y][begin:begin + channels])

            if color_type == 3 and bit_depth < 8:
                raw = bytearray((pass_width * bit_depth + 7) // 8)
                for column, sample in enumerate(samples):
                    bit_offset = column * bit_depth
                    raw[bit_offset // 8] |= sample << (
                        8 - bit_depth - bit_offset % 8
                    )
            else:
                raw = samples

            filter_type = filter_index % 5
            encoded = bytearray(len(raw))
            for position, value in enumerate(raw):
                left = raw[position - filter_bpp] if position >= filter_bpp else 0
                above = previous[position]
                upper_left = (
                    previous[position - filter_bpp]
                    if position >= filter_bpp else 0
                )
                if filter_type == 0:
                    predictor = 0
                elif filter_type == 1:
                    predictor = left
                elif filter_type == 2:
                    predictor = above
                elif filter_type == 3:
                    predictor = (left + above) // 2
                else:
                    estimate = left + above - upper_left
                    distances = (abs(estimate - left), abs(estimate - above),
                                 abs(estimate - upper_left))
                    predictor = (left, above, upper_left)[
                        distances.index(min(distances))
                    ]
                encoded[position] = (value - predictor) & 0xFF
            filtered.append(filter_type)
            filtered.extend(encoded)
            previous = raw
            filter_index += 1

    ihdr = struct.pack(">IIBBBBB", width, height, bit_depth, color_type,
                       0, 0, 1)
    chunks = [chunk(b"IHDR", ihdr)]
    if palette:
        chunks.append(chunk(b"PLTE", palette))
    if transparency:
        chunks.append(chunk(b"tRNS", transparency))
    chunks.extend((chunk(b"IDAT", zlib.compress(filtered)),
                   chunk(b"IEND", b"")))
    return b"\x89PNG\r\n\x1a\n" + b"".join(chunks)


def sample_png() -> bytes:
    width = 48
    height = 32
    rows = []
    for y in range(height):
        row = bytearray()
        for x in range(width):
            row.extend((
                (x // 8) * 50,
                (y // 8) * 70,
                220 if (x // 8 + y // 8) % 2 == 0 else 48,
                255 if (x // 8 + y // 8) % 3 else 160,
            ))
        rows.append(bytes(row))
    return encode_png(width, height, 6, rows)


def test_fixtures(output: Path) -> None:
    width = 80
    height = 40
    rgba_rows = []
    for y in range(height):
        row = bytearray()
        for x in range(width):
            row.extend((
                (x * 3 + y * 5) & 0xFF,
                (x * 7 + y * 11) & 0xFF,
                (x * 13 + y * 17) & 0xFF,
                (x * 19 + y * 23) & 0xFF,
            ))
        rgba_rows.append(bytes(row))

    valid = encode_png(width, height, 6, rgba_rows,
                       [row % 5 for row in range(height)], split_idat=True)
    compressed_offset = valid.index(b"IDAT") + 4
    compressed_type = (valid[compressed_offset + 2] >> 1) & 3
    if compressed_type != 2:
        raise ValueError("test fixture must exercise dynamic Huffman coding")
    (output / "valid.png").write_bytes(valid)
    (output / "fixed.png").write_bytes(
        encode_png(width, height, 6, rgba_rows,
                   [row % 5 for row in range(height)],
                   strategy=zlib.Z_FIXED)
    )
    (output / "stored.png").write_bytes(
        encode_png(width, height, 6, rgba_rows,
                   [row % 5 for row in range(height)],
                   level=0)
    )

    rgb_rows = [b"".join(row[index:index + 3]
                         for index in range(0, len(row), 4))
                for row in rgba_rows]
    gray_rows = [bytes(row[index] for index in range(0, len(row), 4))
                 for row in rgba_rows]
    gray_alpha_rows = [
        b"".join(row[index:index + 1] + row[index + 3:index + 4]
                 for index in range(0, len(row), 4))
        for row in rgba_rows
    ]
    filters = [row % 5 for row in range(height)]
    (output / "rgb.png").write_bytes(encode_png(width, height, 2, rgb_rows, filters))
    (output / "gray.png").write_bytes(encode_png(width, height, 0, gray_rows, filters))
    (output / "gray-alpha.png").write_bytes(
        encode_png(width, height, 4, gray_alpha_rows, filters)
    )

    for bit_depth in (1, 2, 4, 8):
        (output / f"palette-{bit_depth}.png").write_bytes(
            encode_indexed_png(width, height, bit_depth, filters)
        )
    (output / "palette-8-opaque.png").write_bytes(
        encode_indexed_png(width, height, 8, filters, with_transparency=False)
    )
    (output / "palette-missing-plte.png").write_bytes(
        encode_indexed_png(width, height, 2, filters, include_palette=False,
                           with_transparency=False)
    )
    (output / "palette-bad-index.png").write_bytes(
        encode_indexed_png(width, height, 2, filters, palette_entries=2,
                           forced_index=2, with_transparency=False)
    )
    (output / "palette-empty-trns.png").write_bytes(
        encode_indexed_png(width, height, 2, filters,
                           with_transparency=False, empty_transparency=True)
    )

    bad_crc = bytearray(valid)
    bad_crc[41] ^= 1
    (output / "bad-crc.png").write_bytes(bad_crc)

    bad_zlib = bytearray(valid)
    idat = bad_zlib.index(b"IDAT")
    length = struct.unpack(">I", bad_zlib[idat - 4:idat])[0]
    data_start = idat + 4
    bad_zlib[data_start] = 0
    crc_offset = data_start + length
    bad_zlib[crc_offset:crc_offset + 4] = struct.pack(
        ">I", zlib.crc32(bad_zlib[idat:crc_offset])
    )
    (output / "bad-zlib.png").write_bytes(bad_zlib)

    unsupported = bytearray(valid)
    ihdr = unsupported.index(b"IHDR")
    unsupported[ihdr + 12] = 16
    ihdr_data = unsupported[ihdr + 4:ihdr + 17]
    crc = zlib.crc32(unsupported[ihdr:ihdr + 17])
    unsupported[ihdr + 17:ihdr + 21] = struct.pack(">I", crc)
    (output / "unsupported.png").write_bytes(unsupported)

    (output / "truncated.png").write_bytes(valid[:-5])

    oversized = bytearray(valid)
    ihdr = oversized.index(b"IHDR")
    oversized[ihdr + 4:ihdr + 8] = struct.pack(">I", 681)
    oversized[ihdr + 17:ihdr + 21] = struct.pack(
        ">I", zlib.crc32(oversized[ihdr:ihdr + 17])
    )
    (output / "oversized.png").write_bytes(oversized)

    interlaced_images = {
        "interlaced.png": (8, 6, rgba_rows),
        "interlaced-rgb.png": (8, 2, rgb_rows),
        "interlaced-gray.png": (8, 0, gray_rows),
        "interlaced-gray-alpha.png": (8, 4, gray_alpha_rows),
    }
    for name, (depth, color_type, image_rows) in interlaced_images.items():
        (output / name).write_bytes(
            encode_adam7_png(width, height, depth, color_type, image_rows)
        )

    palette_width = 79
    palette_height = 37
    palette = b"".join(
        bytes(((index * 47 + 3) & 0xFF,
               (index * 71 + 17) & 0xFF,
               (index * 29 + 91) & 0xFF))
        for index in range(4)
    )
    transparency = bytes((index * 53 + 7) & 0xFF for index in range(4))
    palette_rows = [
        bytes((x * 3 + y * 5) & 3 for x in range(palette_width))
        for y in range(palette_height)
    ]
    interlaced_palette = encode_adam7_png(
        palette_width, palette_height, 2, 3, palette_rows,
        palette=palette, transparency=transparency
    )
    (output / "interlaced-palette.png").write_bytes(interlaced_palette)
    (output / "interlaced-tiny.png").write_bytes(
        encode_adam7_png(1, 1, 8, 6, [rgba_rows[0][:4]])
    )
    (output / "interlaced-small.png").write_bytes(
        encode_adam7_png(2, 3, 8, 2,
                         [row[:6] for row in rgb_rows[:3]])
    )

    bad_interlace = bytearray(
        encode_adam7_png(width, height, 8, 6, rgba_rows)
    )
    ihdr = bad_interlace.index(b"IHDR")
    bad_interlace[ihdr + 16] = 2
    bad_interlace[ihdr + 17:ihdr + 21] = struct.pack(
        ">I", zlib.crc32(bad_interlace[ihdr:ihdr + 17])
    )
    (output / "bad-interlace.png").write_bytes(bad_interlace)

    (output / "too-large.png").write_bytes(bytes(49153))


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate FoxOS PNG images")
    parser.add_argument("output", type=Path)
    parser.add_argument("--test-fixtures", action="store_true")
    args = parser.parse_args()
    if args.test_fixtures:
        args.output.mkdir(parents=True, exist_ok=True)
        test_fixtures(args.output)
    else:
        args.output.write_bytes(sample_png())


if __name__ == "__main__":
    main()
