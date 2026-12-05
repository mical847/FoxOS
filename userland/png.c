#include "libc.h"

#define PNG_MAX_FILE_SIZE 49152
#define PNG_MAX_WIDTH 680
#define PNG_MAX_HEIGHT 446
#define PNG_MAX_ROW_BYTES (PNG_MAX_WIDTH * 4)
#define PNG_ROW_SIZE (PNG_MAX_ROW_BYTES + 1)
#define PNG_WINDOW_SIZE 32768
#define PNG_MAX_HUFFMAN_SYMBOLS 288
#define PNG_MAX_CODE_LENGTH_SYMBOLS 19

struct PngHuffman {
    unsigned short count[16];
    unsigned short first_code[16];
    unsigned short first_symbol[16];
    unsigned short symbols[PNG_MAX_HUFFMAN_SYMBOLS];
    unsigned char max_bits;
};

static unsigned char png_file[PNG_MAX_FILE_SIZE];
static unsigned char png_window[PNG_WINDOW_SIZE];
static unsigned char png_row_a[PNG_ROW_SIZE];
static unsigned char png_row_b[PNG_ROW_SIZE];
static unsigned char png_palette[256][3];
static unsigned char png_palette_alpha[256];
static unsigned short png_rgb565[PNG_MAX_WIDTH];
static unsigned short png_lengths[286 + 32];
static unsigned char png_code_lengths[PNG_MAX_CODE_LENGTH_SYMBOLS];
static struct PngHuffman png_literal_tree;
static struct PngHuffman png_distance_tree;
static struct PngHuffman png_code_tree;

static unsigned int png_file_size;
static unsigned int png_idat_size;
static unsigned int png_input_offset;
static unsigned int png_bit_buffer;
static unsigned int png_bit_count;
static unsigned int png_window_position;
static unsigned int png_output_count;
static unsigned int png_expected_output;
static unsigned int png_width;
static unsigned int png_height;
static unsigned int png_channels;
static unsigned int png_bit_depth;
static unsigned int png_color_type;
static unsigned int png_interlaced;
static unsigned int png_pass_index;
static unsigned int png_pass_count;
static unsigned int png_pass_width;
static unsigned int png_pass_height;
static unsigned int png_pass_x;
static unsigned int png_pass_y;
static unsigned int png_pass_dx;
static unsigned int png_pass_dy;
static unsigned int png_pass_row;
static unsigned int png_palette_entries;
static unsigned int png_palette_seen;
static unsigned int png_transparency_seen;
static unsigned int png_row_bytes;
static unsigned int png_row_position;
static unsigned int png_filter;
static unsigned int png_adler_a;
static unsigned int png_adler_b;
static unsigned int png_blit_x;
static unsigned int png_blit_y;
static long png_blit_result;
static unsigned char *png_current_row;
static unsigned char *png_previous_row;
static unsigned int png_blit_handle;

static void png_fill_bytes(void *destination, unsigned char value,
                           unsigned int count);

static int png_setup_pass(unsigned int pass)
{
    static const unsigned char start_x[7] = {0, 4, 0, 2, 0, 1, 0};
    static const unsigned char start_y[7] = {0, 0, 4, 0, 2, 0, 1};
    static const unsigned char step_x[7] = {8, 8, 4, 4, 2, 2, 1};
    static const unsigned char step_y[7] = {8, 8, 8, 4, 4, 2, 2};

    if (png_interlaced) {
        png_pass_x = start_x[pass];
        png_pass_y = start_y[pass];
        png_pass_dx = step_x[pass];
        png_pass_dy = step_y[pass];
    } else {
        png_pass_x = 0;
        png_pass_y = 0;
        png_pass_dx = 1;
        png_pass_dy = 1;
    }

    png_pass_width = png_width > png_pass_x ?
        (png_width - png_pass_x + png_pass_dx - 1) / png_pass_dx : 0;
    png_pass_height = png_height > png_pass_y ?
        (png_height - png_pass_y + png_pass_dy - 1) / png_pass_dy : 0;
    png_row_bytes =
        (png_pass_width * png_channels * png_bit_depth + 7) / 8;
    png_pass_row = 0;
    return png_pass_width != 0 && png_pass_height != 0;
}

static int png_advance_pass(void)
{
    while (++png_pass_index < png_pass_count) {
        if (png_setup_pass(png_pass_index)) {
            png_current_row = png_row_a;
            png_previous_row = png_row_b;
            png_fill_bytes(png_row_a, 0, sizeof(png_row_a));
            png_fill_bytes(png_row_b, 0, sizeof(png_row_b));
            return 1;
        }
    }
    return 0;
}

static void png_fill_bytes(void *destination, unsigned char value,
                           unsigned int count)
{
    volatile unsigned char *bytes = destination;

    while (count != 0) {
        *bytes++ = value;
        count--;
    }
}

static unsigned int png_read_be32(const unsigned char *bytes)
{
    return ((unsigned int)bytes[0] << 24) |
           ((unsigned int)bytes[1] << 16) |
           ((unsigned int)bytes[2] << 8) |
           (unsigned int)bytes[3];
}

static unsigned int png_crc32(const unsigned char *bytes,
                              unsigned int length,
                              unsigned int crc)
{
    unsigned int index;
    unsigned int bit;

    for (index = 0; index < length; index++) {
        crc ^= bytes[index];
        for (bit = 0; bit < 8; bit++) {
            crc = (crc >> 1) ^ ((crc & 1) ? 0xEDB88320u : 0);
        }
    }
    return crc;
}

static int png_validate_chunk_crc(unsigned int offset, unsigned int length)
{
    unsigned int crc = 0xFFFFFFFFu;
    unsigned int expected;

    crc = png_crc32(&png_file[offset + 4], length + 4, crc);
    crc ^= 0xFFFFFFFFu;
    expected = png_read_be32(&png_file[offset + 8 + length]);
    return crc == expected;
}

static long png_parse_file(void)
{
    static const unsigned char signature[8] = {
        137, 80, 78, 71, 13, 10, 26, 10
    };
    unsigned int offset = 8;
    unsigned int idat_closed = 0;
    unsigned int seen_ihdr = 0;
    unsigned int seen_idat = 0;
    unsigned int seen_iend = 0;
    unsigned int index;

    png_palette_entries = 0;
    png_palette_seen = 0;
    png_transparency_seen = 0;
    for (index = 0; index < 256; index++) {
        png_palette_alpha[index] = 255;
    }

    if (png_file_size < sizeof(signature)) {
        return -22;
    }
    for (index = 0; index < sizeof(signature); index++) {
        if (png_file[index] != signature[index]) {
            return -22;
        }
    }

    while (offset < png_file_size) {
        unsigned int length;
        unsigned int type;
        unsigned int next;
        const unsigned char *data;

        if (png_file_size - offset < 12) {
            return -22;
        }
        length = png_read_be32(&png_file[offset]);
        if (length > png_file_size - offset - 12) {
            return -22;
        }
        type = png_read_be32(&png_file[offset + 4]);
        data = &png_file[offset + 8];
        next = offset + length + 12;
        if (!png_validate_chunk_crc(offset, length)) {
            return -22;
        }
        if (!seen_ihdr && type != 0x49484452u) {
            return -22;
        }

        if (type == 0x49484452u) {
            unsigned int bit_depth;
            unsigned int color_type;

            if (seen_ihdr || length != 13) {
                return -22;
            }
            seen_ihdr = 1;
            png_width = png_read_be32(data);
            png_height = png_read_be32(data + 4);
            bit_depth = data[8];
            color_type = data[9];
            png_bit_depth = bit_depth;
            png_color_type = color_type;
            if (png_width == 0 || png_width > PNG_MAX_WIDTH ||
                png_height == 0 || png_height > PNG_MAX_HEIGHT) {
                return -22;
            }
            if (data[10] != 0 || data[11] != 0 || data[12] > 1) {
                return -95;
            }
            png_interlaced = data[12];
            png_pass_count = png_interlaced ? 7 : 1;
            if (color_type == 3) {
                if (bit_depth != 1 && bit_depth != 2 &&
                    bit_depth != 4 && bit_depth != 8) {
                    return -95;
                }
                png_channels = 1;
            } else if (bit_depth != 8) {
                return -95;
            } else if (color_type == 0) {
                png_channels = 1;
            } else if (color_type == 2) {
                png_channels = 3;
            } else if (color_type == 4) {
                png_channels = 2;
            } else if (color_type == 6) {
                png_channels = 4;
            } else {
                return -95;
            }
            png_expected_output = 0;
            for (index = 0; index < png_pass_count; index++) {
                if (png_setup_pass(index)) {
                    png_expected_output +=
                        (png_row_bytes + 1) * png_pass_height;
                }
            }
        } else if (type == 0x504C5445u) {
            unsigned int entries;

            if (!seen_ihdr || seen_idat || png_palette_seen ||
                length == 0 || length > 768 || length % 3 != 0 ||
                png_color_type == 0 || png_color_type == 4) {
                return -22;
            }
            entries = length / 3;
            if (png_color_type == 3 && entries > (1u << png_bit_depth)) {
                return -22;
            }
            png_palette_seen = 1;
            png_palette_entries = entries;
            for (index = 0; index < entries; index++) {
                png_palette[index][0] = data[index * 3];
                png_palette[index][1] = data[index * 3 + 1];
                png_palette[index][2] = data[index * 3 + 2];
            }
        } else if (type == 0x74524E53u && png_color_type == 3) {
            if (!seen_ihdr || seen_idat || !png_palette_seen || length == 0 ||
                png_transparency_seen || length > png_palette_entries) {
                return -22;
            }
            png_transparency_seen = 1;
            for (index = 0; index < length; index++) {
                png_palette_alpha[index] = data[index];
            }
        } else if (type == 0x49444154u) {
            if (!seen_ihdr || idat_closed || seen_iend ||
                length > PNG_MAX_FILE_SIZE - png_idat_size ||
                (png_color_type == 3 && !png_palette_seen)) {
                return -22;
            }
            seen_idat = 1;
            {
                unsigned int index;
                for (index = 0; index < length; index++) {
                    png_file[png_idat_size + index] = data[index];
                }
            }
            png_idat_size += length;
        } else if (type == 0x49454E44u) {
            if (length != 0 || !seen_idat || seen_iend) {
                return -22;
            }
            seen_iend = 1;
            if (next != png_file_size) {
                return -22;
            }
        } else {
            if (seen_idat) {
                idat_closed = 1;
            }
            if ((png_file[offset + 4] & 0x20) == 0) {
                return -95;
            }
        }

        offset = next;
        if (seen_iend) {
            break;
        }
    }

    if (!seen_ihdr || !seen_idat || !seen_iend || png_idat_size < 6) {
        return -22;
    }
    return 0;
}

static int png_get_bits(unsigned int count, unsigned int *value)
{
    while (png_bit_count < count) {
        if (png_input_offset >= png_idat_size) {
            return 0;
        }
        png_bit_buffer |= (unsigned int)png_file[png_input_offset++]
                          << png_bit_count;
        png_bit_count += 8;
    }
    *value = png_bit_buffer & ((1u << count) - 1);
    png_bit_buffer >>= count;
    png_bit_count -= count;
    return 1;
}

static void png_align_bits(void)
{
    unsigned int discard = png_bit_count & 7;

    png_bit_buffer >>= discard;
    png_bit_count -= discard;
}

static int png_build_huffman(struct PngHuffman *tree,
                             const unsigned char *lengths,
                             unsigned int count)
{
    unsigned short offsets[16];
    unsigned int symbol;
    unsigned int bits;
    unsigned int code = 0;
    int remaining = 1;

    png_fill_bytes(tree, 0, sizeof(*tree));
    if (count > PNG_MAX_HUFFMAN_SYMBOLS) {
        return 0;
    }
    for (symbol = 0; symbol < count; symbol++) {
        if (lengths[symbol] > 15) {
            return 0;
        }
        if (lengths[symbol] != 0) {
            tree->count[lengths[symbol]]++;
            if (lengths[symbol] > tree->max_bits) {
                tree->max_bits = lengths[symbol];
            }
        }
    }
    for (bits = 1; bits <= 15; bits++) {
        remaining = remaining * 2 - tree->count[bits];
        if (remaining < 0) {
            return 0;
        }
        code = (code + tree->count[bits - 1]) << 1;
        tree->first_code[bits] = (unsigned short)code;
        tree->first_symbol[bits] =
            (unsigned short)(tree->first_symbol[bits - 1] +
                             tree->count[bits - 1]);
    }

    for (bits = 1; bits <= 15; bits++) {
        offsets[bits] = tree->first_symbol[bits];
    }
    for (symbol = 0; symbol < count; symbol++) {
        bits = lengths[symbol];
        if (bits != 0) {
            tree->symbols[offsets[bits]++] = (unsigned short)symbol;
        }
    }
    return 1;
}

static int png_decode_symbol(const struct PngHuffman *tree,
                             unsigned int *symbol)
{
    unsigned int code = 0;
    unsigned int bits;

    for (bits = 1; bits <= tree->max_bits; bits++) {
        unsigned int bit;
        unsigned int first;
        unsigned int count;

        if (!png_get_bits(1, &bit)) {
            return 0;
        }
        code = (code << 1) | bit;
        first = tree->first_code[bits];
        count = tree->count[bits];
        if (code >= first && code - first < count) {
            *symbol = tree->symbols[tree->first_symbol[bits] +
                                    code - first];
            return 1;
        }
    }
    return 0;
}

static int png_build_fixed_trees(void)
{
    unsigned char literal_lengths[288];
    unsigned char distance_lengths[32];
    unsigned int index;

    for (index = 0; index <= 143; index++) {
        literal_lengths[index] = 8;
    }
    for (; index <= 255; index++) {
        literal_lengths[index] = 9;
    }
    for (; index <= 279; index++) {
        literal_lengths[index] = 7;
    }
    for (; index <= 287; index++) {
        literal_lengths[index] = 8;
    }
    png_fill_bytes(distance_lengths, 5, sizeof(distance_lengths));
    return png_build_huffman(&png_literal_tree, literal_lengths, 288) &&
           png_build_huffman(&png_distance_tree, distance_lengths, 32);
}

static int png_build_dynamic_trees(void)
{
    static const unsigned char order[PNG_MAX_CODE_LENGTH_SYMBOLS] = {
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5,
        11, 4, 12, 3, 13, 2, 14, 1, 15
    };
    unsigned int literal_count;
    unsigned int distance_count;
    unsigned int code_count;
    unsigned int value;
    unsigned int index;
    unsigned int total;

    if (!png_get_bits(5, &value)) {
        return 0;
    }
    literal_count = value + 257;
    if (!png_get_bits(5, &value)) {
        return 0;
    }
    distance_count = value + 1;
    if (!png_get_bits(4, &value)) {
        return 0;
    }
    code_count = value + 4;
    if (literal_count > 286 || distance_count > 32) {
        return 0;
    }

    png_fill_bytes(png_code_lengths, 0, sizeof(png_code_lengths));
    for (index = 0; index < code_count; index++) {
        if (!png_get_bits(3, &value)) {
            return 0;
        }
        png_code_lengths[order[index]] = (unsigned char)value;
    }
    if (!png_build_huffman(&png_code_tree, png_code_lengths,
                           PNG_MAX_CODE_LENGTH_SYMBOLS)) {
        return 0;
    }

    total = literal_count + distance_count;
    index = 0;
    while (index < total) {
        unsigned int symbol;

        if (!png_decode_symbol(&png_code_tree, &symbol)) {
            return 0;
        }
        if (symbol <= 15) {
            png_lengths[index++] = (unsigned short)symbol;
        } else if (symbol == 16) {
            unsigned int repeat;
            unsigned int previous;

            if (index == 0 || !png_get_bits(2, &value)) {
                return 0;
            }
            repeat = value + 3;
            previous = png_lengths[index - 1];
            if (repeat > total - index) {
                return 0;
            }
            while (repeat-- != 0) {
                png_lengths[index++] = (unsigned short)previous;
            }
        } else if (symbol == 17 || symbol == 18) {
            unsigned int repeat;

            if (!png_get_bits(symbol == 17 ? 3 : 7, &value)) {
                return 0;
            }
            repeat = value + (symbol == 17 ? 3 : 11);
            if (repeat > total - index) {
                return 0;
            }
            while (repeat-- != 0) {
                png_lengths[index++] = 0;
            }
        } else {
            return 0;
        }
    }

    {
        unsigned char literal_lengths[286];
        unsigned char distance_lengths[32];

        if (png_lengths[256] == 0) {
            return 0;
        }
        for (index = 0; index < literal_count; index++) {
            literal_lengths[index] = (unsigned char)png_lengths[index];
        }
        for (index = 0; index < distance_count; index++) {
            distance_lengths[index] =
                (unsigned char)png_lengths[literal_count + index];
        }
        return png_build_huffman(&png_literal_tree, literal_lengths,
                                 literal_count) &&
               png_build_huffman(&png_distance_tree, distance_lengths,
                                 distance_count);
    }
}

static unsigned int png_paeth(unsigned int left, unsigned int above,
                              unsigned int upper_left)
{
    int estimate = (int)left + (int)above - (int)upper_left;
    int left_distance = estimate - (int)left;
    int above_distance = estimate - (int)above;
    int upper_left_distance = estimate - (int)upper_left;

    if (left_distance < 0) {
        left_distance = -left_distance;
    }
    if (above_distance < 0) {
        above_distance = -above_distance;
    }
    if (upper_left_distance < 0) {
        upper_left_distance = -upper_left_distance;
    }
    if (left_distance <= above_distance &&
        left_distance <= upper_left_distance) {
        return left;
    }
    if (above_distance <= upper_left_distance) {
        return above;
    }
    return upper_left;
}

static int png_draw_row(void)
{
    unsigned int column;
    unsigned char *row = png_current_row + 1;
    unsigned char *previous = png_previous_row + 1;

    if (png_filter > 4) {
        return 0;
    }
    for (column = 0; column < png_row_bytes; column++) {
        unsigned int left = column >= png_channels ?
                            row[column - png_channels] : 0;
        unsigned int above = png_pass_row != 0 ? previous[column] : 0;
        unsigned int upper_left =
            png_pass_row != 0 && column >= png_channels ?
            previous[column - png_channels] : 0;
        unsigned int predictor = 0;

        if (png_filter == 1) {
            predictor = left;
        } else if (png_filter == 2) {
            predictor = above;
        } else if (png_filter == 3) {
            predictor = (left + above) / 2;
        } else if (png_filter == 4) {
            predictor = png_paeth(left, above, upper_left);
        }
        row[column] = (unsigned char)(row[column] + predictor);
    }

    for (column = 0; column < png_pass_width; column++) {
        unsigned int red;
        unsigned int green;
        unsigned int blue;
        unsigned int alpha = 255;
        unsigned int source;

        if (png_color_type == 3) {
            unsigned int bit_offset = column * png_bit_depth;
            unsigned int shift = 8 - png_bit_depth - (bit_offset & 7);
            unsigned int palette_index =
                (row[bit_offset >> 3] >> shift) &
                ((1u << png_bit_depth) - 1);

            if (palette_index >= png_palette_entries) {
                return 0;
            }
            red = png_palette[palette_index][0];
            green = png_palette[palette_index][1];
            blue = png_palette[palette_index][2];
            alpha = png_palette_alpha[palette_index];
        } else if (png_channels <= 2) {
            source = column * png_channels;
            red = row[source];
            green = red;
            blue = red;
            if (png_channels == 2) {
                alpha = row[source + 1];
            }
        } else {
            source = column * png_channels;
            red = row[source];
            green = row[source + 1];
            blue = row[source + 2];
            if (png_channels == 4) {
                alpha = row[source + 3];
            }
        }
        red = (red * alpha + 127) / 255;
        green = (green * alpha + 127) / 255;
        blue = (blue * alpha + 127) / 255;
        png_rgb565[column] = (unsigned short)(
            ((red >> 3) << 11) | ((green >> 2) << 5) | (blue >> 3));
    }

    if (png_interlaced) {
        png_blit_result = fox_gui_blit_rgb565_strided(
            png_blit_handle, png_blit_x + png_pass_x,
            png_blit_y + png_pass_y + png_pass_row * png_pass_dy,
            png_pass_width, png_pass_dx, png_rgb565);
        if (png_blit_result < 0) {
            return 0;
        }
    } else {
        png_blit_result = fox_gui_blit_rgb565(
            png_blit_handle, png_blit_x, png_blit_y + png_pass_row,
            png_width, 1, png_rgb565);
        if (png_blit_result < 0) {
            return 0;
        }
    }
    png_pass_row++;
    {
        unsigned char *temporary = png_previous_row;
        png_previous_row = png_current_row;
        png_current_row = temporary;
    }
    if (png_pass_row == png_pass_height) {
        png_advance_pass();
    }
    return 1;
}

static int png_emit_byte(unsigned int value)
{
    if (png_output_count >= png_expected_output) {
        return 0;
    }
    value &= 0xFF;
    png_window[png_window_position] = (unsigned char)value;
    png_window_position = (png_window_position + 1) & (PNG_WINDOW_SIZE - 1);
    png_output_count++;
    png_adler_a += value;
    if (png_adler_a >= 65521) {
        png_adler_a -= 65521;
    }
    png_adler_b += png_adler_a;
    if (png_adler_b >= 65521) {
        png_adler_b %= 65521;
    }

    png_current_row[png_row_position++] = (unsigned char)value;
    if (png_row_position == png_row_bytes + 1) {
        png_filter = png_current_row[0];
        png_row_position = 0;
        if (!png_draw_row()) {
            return 0;
        }
    }
    return 1;
}

static int png_inflate_stored_block(void)
{
    unsigned int length;
    unsigned int complement;
    unsigned int value;

    png_align_bits();
    if (!png_get_bits(16, &length) ||
        !png_get_bits(16, &complement) ||
        (length ^ complement) != 0xFFFFu) {
        return 0;
    }
    while (length-- != 0) {
        if (!png_get_bits(8, &value) || !png_emit_byte(value)) {
            return 0;
        }
    }
    return 1;
}

static int png_inflate_compressed_block(void)
{
    static const unsigned short length_base[29] = {
        3, 4, 5, 6, 7, 8, 9, 10, 11, 13,
        15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
        67, 83, 99, 115, 131, 163, 195, 227, 258
    };
    static const unsigned char length_extra[29] = {
        0, 0, 0, 0, 0, 0, 0, 0, 1, 1,
        1, 1, 2, 2, 2, 2, 3, 3, 3, 3,
        4, 4, 4, 4, 5, 5, 5, 5, 0
    };
    static const unsigned short distance_base[30] = {
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25,
        33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
        1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289,
        16385, 24577
    };
    static const unsigned char distance_extra[30] = {
        0, 0, 0, 0, 1, 1, 2, 2, 3, 3,
        4, 4, 5, 5, 6, 6, 7, 7, 8, 8,
        9, 9, 10, 10, 11, 11, 12, 12, 13, 13
    };

    for (;;) {
        unsigned int symbol;
        unsigned int value;

        if (!png_decode_symbol(&png_literal_tree, &symbol)) {
            return 0;
        }
        if (symbol < 256) {
            if (!png_emit_byte(symbol)) {
                return 0;
            }
        } else if (symbol == 256) {
            return 1;
        } else {
            unsigned int length_index;
            unsigned int distance_symbol;
            unsigned int distance;
            unsigned int length;

            if (symbol < 257 || symbol > 285) {
                return 0;
            }
            length_index = symbol - 257;
            length = length_base[length_index];
            if (length_extra[length_index] != 0) {
                if (!png_get_bits(length_extra[length_index], &value)) {
                    return 0;
                }
                length += value;
            }
            if (!png_decode_symbol(&png_distance_tree, &distance_symbol) ||
                distance_symbol >= 30) {
                return 0;
            }
            distance = distance_base[distance_symbol];
            if (distance_extra[distance_symbol] != 0) {
                if (!png_get_bits(distance_extra[distance_symbol], &value)) {
                    return 0;
                }
                distance += value;
            }
            if (distance > PNG_WINDOW_SIZE ||
                distance > png_output_count) {
                return 0;
            }
            while (length-- != 0) {
                unsigned int source =
                    (png_window_position + PNG_WINDOW_SIZE - distance) &
                    (PNG_WINDOW_SIZE - 1);
                if (!png_emit_byte(png_window[source])) {
                    return 0;
                }
            }
        }
    }
}

static int png_inflate_zlib(void)
{
    unsigned int cmf;
    unsigned int flags;
    unsigned int final_block = 0;
    unsigned int expected_adler;

    cmf = png_file[0];
    flags = png_file[1];
    if ((cmf & 15) != 8 || (cmf >> 4) > 7 ||
        ((cmf << 8) | flags) % 31 != 0 || (flags & 0x20) != 0) {
        return 0;
    }
    png_input_offset = 2;
    png_bit_buffer = 0;
    png_bit_count = 0;
    png_window_position = 0;
    png_output_count = 0;
    png_row_position = 0;
    png_adler_a = 1;
    png_adler_b = 0;
    png_current_row = png_row_a;
    png_previous_row = png_row_b;
    png_fill_bytes(png_row_a, 0, sizeof(png_row_a));
    png_fill_bytes(png_row_b, 0, sizeof(png_row_b));
    png_pass_index = 0;
    png_setup_pass(0);
    while (png_pass_width == 0 && png_advance_pass()) {
    }

    while (!final_block) {
        unsigned int block_type;

        if (!png_get_bits(1, &final_block) ||
            !png_get_bits(2, &block_type)) {
            return 0;
        }
        if (block_type == 0) {
            if (!png_inflate_stored_block()) {
                return 0;
            }
        } else if (block_type == 1 || block_type == 2) {
            int trees_ok = block_type == 1 ?
                           png_build_fixed_trees() :
                           png_build_dynamic_trees();
            if (!trees_ok || !png_inflate_compressed_block()) {
                return 0;
            }
        } else {
            return 0;
        }
    }

    png_bit_buffer = 0;
    png_bit_count = 0;
    if (png_output_count != png_expected_output ||
        png_pass_index != png_pass_count || png_row_position != 0 ||
        png_input_offset + 4 != png_idat_size) {
        return 0;
    }
    expected_adler = ((unsigned int)png_file[png_input_offset] << 24) |
                     ((unsigned int)png_file[png_input_offset + 1] << 16) |
                     ((unsigned int)png_file[png_input_offset + 2] << 8) |
                     (unsigned int)png_file[png_input_offset + 3];
    return expected_adler == ((png_adler_b << 16) | png_adler_a);
}

static long png_read_file(int fd, unsigned int size)
{
    unsigned int offset = 0;

    while (offset < size) {
        long result = fox_read(fd, png_file + offset, size - offset);
        if (result <= 0) {
            return result < 0 ? result : -5;
        }
        if ((unsigned long)result > size - offset) {
            return -5;
        }
        offset += (unsigned int)result;
    }
    return 0;
}

long fox_gui_draw_png_file(unsigned int handle, unsigned int x,
                           unsigned int y, const char *path)
{
    struct FoxStat status;
    int fd;
    long result;
    long close_result;

    if (path == 0) {
        return -22;
    }
    result = fox_stat(path, &status);
    if (result < 0) {
        return result;
    }
    if (status.type != FOX_DT_FILE || status.size < 8 ||
        status.size > PNG_MAX_FILE_SIZE) {
        return -22;
    }
    fd = (int)fox_open(path);
    if (fd < 0) {
        return fd;
    }
    png_file_size = (unsigned int)status.size;
    png_idat_size = 0;
    result = png_read_file(fd, png_file_size);
    if (result < 0) {
        goto done;
    }
    result = png_parse_file();
    if (result < 0) {
        goto done;
    }

    png_blit_handle = handle;
    png_blit_x = x;
    png_blit_y = y;
    if (x > 0xFFFFFFFFu - png_width ||
        y > 0xFFFFFFFFu - png_height) {
        result = -22;
        goto done;
    }
    png_blit_result = 0;
    result = png_inflate_zlib() ? 0 :
             (png_blit_result < 0 ? png_blit_result : -22);

done:
    close_result = fox_close(fd);
    if (result >= 0 && close_result < 0) {
        result = close_result;
    }
    return result;
}
