#include "libc.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char fixture[128];
static unsigned long fixture_size;
static unsigned long read_offset;
static unsigned short drawn_pixels[4];
static unsigned int draw_calls;
static unsigned int close_calls;
static unsigned int drawn_x;
static unsigned int drawn_y[2];

static void check(int condition, const char *message)
{
    if (!condition) {
        fprintf(stderr, "BMP test failed: %s\n", message);
        exit(1);
    }
}

static void write_le16(unsigned char *bytes, unsigned short value)
{
    bytes[0] = (unsigned char)value;
    bytes[1] = (unsigned char)(value >> 8);
}

static void write_le32(unsigned char *bytes, unsigned int value)
{
    bytes[0] = (unsigned char)value;
    bytes[1] = (unsigned char)(value >> 8);
    bytes[2] = (unsigned char)(value >> 16);
    bytes[3] = (unsigned char)(value >> 24);
}

static void prepare_bmp(unsigned int width, unsigned int height,
                        unsigned int bits_per_pixel, int top_down)
{
    unsigned int row_stride = ((width * bits_per_pixel + 31) / 32) * 4;
    unsigned int pixel_size = row_stride * height;

    memset(fixture, 0, sizeof(fixture));
    fixture_size = 54 + pixel_size;
    fixture[0] = 'B';
    fixture[1] = 'M';
    write_le32(&fixture[2], (unsigned int)fixture_size);
    write_le32(&fixture[10], 54);
    write_le32(&fixture[14], 40);
    write_le32(&fixture[18], width);
    write_le32(&fixture[22], top_down ? 0u - height : height);
    write_le16(&fixture[26], 1);
    write_le16(&fixture[28], (unsigned short)bits_per_pixel);
    write_le32(&fixture[34], pixel_size);
}

static void reset_test_state(void)
{
    read_offset = 0;
    memset(drawn_pixels, 0, sizeof(drawn_pixels));
    draw_calls = 0;
    close_calls = 0;
    drawn_x = 0;
    memset(drawn_y, 0, sizeof(drawn_y));
}

long fox_stat(const char *name, struct FoxStat *status)
{
    (void)name;
    status->type = FOX_DT_FILE;
    status->size = fixture_size;
    return 0;
}

long fox_open(const char *name)
{
    (void)name;
    read_offset = 0;
    return 3;
}

long fox_read(int fd, void *buffer, unsigned long count)
{
    unsigned long available;

    if (fd != 3) {
        return -9;
    }
    available = fixture_size - read_offset;
    if (count > available) {
        count = available;
    }
    if (count > 5) {
        count = 5;
    }
    memcpy(buffer, &fixture[read_offset], count);
    read_offset += count;
    return (long)count;
}

long fox_close(int fd)
{
    if (fd != 3) {
        return -9;
    }
    close_calls++;
    return 0;
}

long fox_gui_blit_rgb565(unsigned int handle, unsigned int x,
                         unsigned int y, unsigned int width,
                         unsigned int height,
                         const unsigned short *pixels)
{
    unsigned int row;

    if (handle != 7 || width != 2 || height != 1 || x != 3 ||
        y < 10 || y > 11 || draw_calls >= 2) {
        return -22;
    }
    drawn_x = x;
    drawn_y[draw_calls] = y;
    for (row = 0; row < width; row++) {
        drawn_pixels[(y - 10) * 2 + row] = pixels[row];
    }
    draw_calls++;
    return 0;
}

static void test_bottom_up_24_bit_with_padding(void)
{
    static const unsigned char rows[] = {
        0, 255, 0, 255, 255, 255, 0, 0,
        0, 0, 255, 255, 0, 0, 0, 0
    };
    long result;

    prepare_bmp(2, 2, 24, 0);
    memcpy(&fixture[54], rows, sizeof(rows));
    reset_test_state();
    result = fox_gui_draw_bmp_file(7, 3, 10, "sample.bmp");
    check(result == 0, "24-bit BMP should decode");
    check(close_calls == 1, "opened BMP should be closed");
    check(draw_calls == 2 && drawn_x == 3, "one blit per image row");
    check(drawn_y[0] == 11 && drawn_y[1] == 10,
          "bottom-up rows should be flipped");
    check(drawn_pixels[0] == 0xF800 && drawn_pixels[1] == 0x001F &&
          drawn_pixels[2] == 0x07E0 && drawn_pixels[3] == 0xFFFF,
          "BGR pixels should convert to RGB565");
}

static void test_top_down_32_bit(void)
{
    long result;

    prepare_bmp(2, 2, 32, 1);
    fixture[54] = 8;
    fixture[55] = 4;
    fixture[56] = 16;
    fixture[57] = 0;
    fixture[58] = 0;
    fixture[59] = 255;
    fixture[60] = 0;
    fixture[61] = 255;
    fixture[62] = 0;
    fixture[63] = 0;
    fixture[64] = 255;
    fixture[65] = 255;
    fixture[66] = 255;
    reset_test_state();
    result = fox_gui_draw_bmp_file(7, 3, 10, "sample.bmp");
    check(result == 0, "32-bit BMP should decode");
    check(drawn_y[0] == 10 && drawn_y[1] == 11,
          "top-down rows should retain their order");
    check(drawn_pixels[0] == 0x1021 && drawn_pixels[1] == 0x07E0 &&
          drawn_pixels[2] == 0xF800 && drawn_pixels[3] == 0x001F,
          "32-bit BGR pixels should ignore the reserved byte");
}

static void test_rejects_malformed_and_unsupported_files(void)
{
    long result;

    prepare_bmp(2, 2, 24, 0);
    fixture[0] = 'X';
    reset_test_state();
    result = fox_gui_draw_bmp_file(7, 3, 10, "bad.bmp");
    check(result == -22 && draw_calls == 0 && close_calls == 1,
          "invalid signature should fail without drawing");

    prepare_bmp(2, 2, 16, 0);
    reset_test_state();
    result = fox_gui_draw_bmp_file(7, 3, 10, "unsupported.bmp");
    check(result == -95 && draw_calls == 0 && close_calls == 1,
          "unsupported bit depth should fail without drawing");

    prepare_bmp(2, 2, 24, 0);
    fixture_size = 60;
    reset_test_state();
    result = fox_gui_draw_bmp_file(7, 3, 10, "truncated.bmp");
    check(result == -22 && draw_calls == 0 && close_calls == 1,
          "truncated pixel data should fail without drawing");

    prepare_bmp(2, 2, 24, 0);
    write_le32(&fixture[18], 681);
    reset_test_state();
    result = fox_gui_draw_bmp_file(7, 3, 10, "oversized.bmp");
    check(result == -22 && draw_calls == 0 && close_calls == 1,
          "oversized image dimensions should fail without drawing");
}

int main(void)
{
    test_bottom_up_24_bit_with_padding();
    test_top_down_32_bit();
    test_rejects_malformed_and_unsupported_files();
    puts("BMP decoder tests passed.");
    return 0;
}
