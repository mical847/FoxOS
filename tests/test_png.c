#include "libc.h"

#include <stdio.h>
#include <stdlib.h>

#define TEST_WIDTH 80
#define TEST_HEIGHT 40

static FILE *test_file;
static unsigned short drawn[TEST_HEIGHT][TEST_WIDTH];
static unsigned int test_width = TEST_WIDTH;
static unsigned int test_height = TEST_HEIGHT;
static unsigned int draw_calls;
static unsigned int closed;

static void check(int condition, const char *message)
{
    if (!condition) {
        fprintf(stderr, "PNG test failed: %s\n", message);
        exit(1);
    }
}

long fox_stat(const char *path, struct FoxStat *status)
{
    long size;

    test_file = fopen(path, "rb");
    if (test_file == NULL) {
        return -2;
    }
    if (fseek(test_file, 0, SEEK_END) != 0 ||
        (size = ftell(test_file)) < 0 ||
        fseek(test_file, 0, SEEK_SET) != 0) {
        fclose(test_file);
        test_file = NULL;
        return -5;
    }
    fclose(test_file);
    test_file = NULL;
    status->type = FOX_DT_FILE;
    status->size = (unsigned long)size;
    return 0;
}

long fox_open(const char *path)
{
    test_file = fopen(path, "rb");
    return test_file == NULL ? -2 : 3;
}

long fox_read(int fd, void *buffer, unsigned long count)
{
    size_t read_count;

    if (fd != 3 || test_file == NULL) {
        return -9;
    }
    read_count = fread(buffer, 1, count, test_file);
    if (read_count == 0 && ferror(test_file)) {
        return -5;
    }
    return (long)read_count;
}

long fox_close(int fd)
{
    if (fd != 3 || test_file == NULL) {
        return -9;
    }
    closed++;
    if (fclose(test_file) != 0) {
        test_file = NULL;
        return -5;
    }
    test_file = NULL;
    return 0;
}

long fox_gui_blit_rgb565(unsigned int handle, unsigned int x,
                         unsigned int y, unsigned int width,
                         unsigned int height,
                         const unsigned short *pixels)
{
    unsigned int column;
    unsigned int row = y - 4;

    if (handle != 9 || x < 2 || y < 4 || row >= test_height ||
        width == 0 || x - 2 + width > test_width || height != 1) {
        return -22;
    }
    for (column = 0; column < width; column++) {
        drawn[row][x - 2 + column] = pixels[column];
    }
    draw_calls++;
    return 0;
}

long fox_gui_blit_rgb565_strided(unsigned int handle, unsigned int x,
                                 unsigned int y, unsigned int width,
                                 unsigned int x_step,
                                 const unsigned short *pixels)
{
    unsigned int column;
    unsigned int row;

    if (handle != 9 || x < 2 || y < 4 || width == 0 || x_step == 0 ||
        y - 4 >= test_height) {
        return -22;
    }
    row = y - 4;
    for (column = 0; column < width; column++) {
        unsigned int destination_x = x - 2 + column * x_step;

        if (destination_x >= test_width) {
            return -22;
        }
        drawn[row][destination_x] = pixels[column];
    }
    draw_calls++;
    return 0;
}

static unsigned int expected_adam7_blits(unsigned int width,
                                         unsigned int height)
{
    static const unsigned char start_x[7] = {0, 4, 0, 2, 0, 1, 0};
    static const unsigned char start_y[7] = {0, 0, 4, 0, 2, 0, 1};
    static const unsigned char step_x[7] = {8, 8, 4, 4, 2, 2, 1};
    static const unsigned char step_y[7] = {8, 8, 8, 4, 4, 2, 2};
    unsigned int pass;
    unsigned int count = 0;

    for (pass = 0; pass < 7; pass++) {
        unsigned int pass_width = width > start_x[pass] ?
            (width - start_x[pass] + step_x[pass] - 1) /
                step_x[pass] : 0;

        if (pass_width != 0 && height > start_y[pass]) {
            count += (height - start_y[pass] + step_y[pass] - 1) /
                     step_y[pass];
        }
    }
    return count;
}

static unsigned short expected_pixel(unsigned int x, unsigned int y,
                                     unsigned int color_type)
{
    unsigned int red = (x * 3 + y * 5) & 0xFF;
    unsigned int green = (x * 7 + y * 11) & 0xFF;
    unsigned int blue = (x * 13 + y * 17) & 0xFF;
    unsigned int alpha = (x * 19 + y * 23) & 0xFF;

    if (color_type == 0 || color_type == 4) {
        green = red;
        blue = red;
        if (color_type == 0) {
            alpha = 255;
        }
    } else if (color_type == 2) {
        alpha = 255;
    }
    red = (red * alpha + 127) / 255;
    green = (green * alpha + 127) / 255;
    blue = (blue * alpha + 127) / 255;
    return (unsigned short)(((red >> 3) << 11) |
                            ((green >> 2) << 5) | (blue >> 3));
}

static unsigned short expected_palette_pixel(unsigned int x, unsigned int y,
                                             unsigned int bit_depth,
                                             int with_transparency)
{
    unsigned int index = (x * 3 + y * 5) & ((1u << bit_depth) - 1);
    unsigned int red = (index * 47 + 3) & 0xFF;
    unsigned int green = (index * 71 + 17) & 0xFF;
    unsigned int blue = (index * 29 + 91) & 0xFF;
    unsigned int alpha = with_transparency ?
                        (index * 53 + 7) & 0xFF : 255;

    red = (red * alpha + 127) / 255;
    green = (green * alpha + 127) / 255;
    blue = (blue * alpha + 127) / 255;
    return (unsigned short)(((red >> 3) << 11) |
                            ((green >> 2) << 5) | (blue >> 3));
}

static void test_valid_image(const char *path, unsigned int color_type,
                             int interlaced, unsigned int width,
                             unsigned int height)
{
    unsigned int x;
    unsigned int y;
    long result;

    test_width = width;
    test_height = height;
    draw_calls = 0;
    closed = 0;
    result = fox_gui_draw_png_file(9, 2, 4, path);
    check(result == 0, "valid dynamic-Huffman PNG should decode");
    check(draw_calls == (interlaced ?
                         expected_adam7_blits(width, height) : height),
          "every PNG row or Adam7 pass row should be blitted");
    check(closed == 1, "opened PNG should be closed");
    for (y = 0; y < height; y++) {
        for (x = 0; x < width; x++) {
            check(drawn[y][x] == expected_pixel(x, y, color_type),
                  "PNG filters, channel conversion, and alpha should match");
        }
    }
}

static void test_valid_palette(const char *path, unsigned int bit_depth,
                               int with_transparency, int interlaced,
                               unsigned int width, unsigned int height)
{
    unsigned int x;
    unsigned int y;
    long result;

    test_width = width;
    test_height = height;
    draw_calls = 0;
    closed = 0;
    result = fox_gui_draw_png_file(9, 2, 4, path);
    check(result == 0, "valid indexed PNG should decode");
    check(draw_calls == (interlaced ?
                         expected_adam7_blits(width, height) : height),
          "every indexed row or Adam7 pass row should be blitted");
    check(closed == 1, "opened indexed PNG should be closed");
    for (y = 0; y < height; y++) {
        for (x = 0; x < width; x++) {
            check(drawn[y][x] == expected_palette_pixel(
                      x, y, bit_depth, with_transparency),
                  "palette lookup, packed samples, and transparency should match");
        }
    }
}

static void test_invalid_image(const char *path, long expected_error)
{
    long result;

    draw_calls = 0;
    closed = 0;
    result = fox_gui_draw_png_file(9, 2, 4, path);
    check(result == expected_error, "invalid PNG should return expected error");
    check(draw_calls == 0, "invalid PNG should not draw partial rows");
    check(closed == 1, "opened invalid PNG should be closed");
}

static void test_oversized_file(const char *path)
{
    long result;

    draw_calls = 0;
    closed = 0;
    result = fox_gui_draw_png_file(9, 2, 4, path);
    check(result == -22, "oversized PNG file should be rejected");
    check(draw_calls == 0 && closed == 0,
          "oversized PNG should be rejected before opening or drawing");
}

int main(int argc, char **argv)
{
    if (argc != 29) {
        fprintf(stderr, "usage: test-png DYNAMIC FIXED STORED RGB GRAY "
                        "GRAY-ALPHA BAD-CRC BAD-ZLIB UNSUPPORTED "
                        "TRUNCATED OVERSIZED INTERLACED TOO-LARGE "
                        "PALETTE-1 PALETTE-2 PALETTE-4 PALETTE-8 "
                        "PALETTE-OPAQUE PALETTE-MISSING-PLTE "
                        "PALETTE-BAD-INDEX PALETTE-EMPTY-TRNS "
                        "ADAM7-RGB ADAM7-GRAY ADAM7-GRAY-ALPHA "
                        "BAD-INTERLACE ADAM7-PALETTE ADAM7-TINY "
                        "ADAM7-SMALL\n");
        return 2;
    }
    test_valid_image(argv[1], 6, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_image(argv[2], 6, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_image(argv[3], 6, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_image(argv[4], 2, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_image(argv[5], 0, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_image(argv[6], 4, 0, TEST_WIDTH, TEST_HEIGHT);
    test_invalid_image(argv[7], -22);
    test_invalid_image(argv[8], -22);
    test_invalid_image(argv[9], -95);
    test_invalid_image(argv[10], -22);
    test_invalid_image(argv[11], -22);
    test_valid_image(argv[12], 6, 1, TEST_WIDTH, TEST_HEIGHT);
    test_oversized_file(argv[13]);
    test_valid_palette(argv[14], 1, 1, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_palette(argv[15], 2, 1, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_palette(argv[16], 4, 1, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_palette(argv[17], 8, 1, 0, TEST_WIDTH, TEST_HEIGHT);
    test_valid_palette(argv[18], 8, 0, 0, TEST_WIDTH, TEST_HEIGHT);
    test_invalid_image(argv[19], -22);
    test_invalid_image(argv[20], -22);
    test_invalid_image(argv[21], -22);
    test_valid_image(argv[22], 2, 1, TEST_WIDTH, TEST_HEIGHT);
    test_valid_image(argv[23], 0, 1, TEST_WIDTH, TEST_HEIGHT);
    test_valid_image(argv[24], 4, 1, TEST_WIDTH, TEST_HEIGHT);
    test_invalid_image(argv[25], -95);
    test_valid_palette(argv[26], 2, 1, 1, 79, 37);
    test_valid_image(argv[27], 6, 1, 1, 1);
    test_valid_image(argv[28], 2, 1, 2, 3);
    puts("PNG decoder tests passed.");
    return 0;
}
