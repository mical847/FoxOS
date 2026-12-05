#include "libc.h"

#define BMP_HEADER_SIZE 54
#define BMP_MAX_WIDTH 680
#define BMP_MAX_HEIGHT 446
#define BMP_ROW_BUFFER_SIZE (BMP_MAX_WIDTH * 4)

static unsigned short read_le16(const unsigned char *bytes)
{
    return (unsigned short)(bytes[0] | ((unsigned short)bytes[1] << 8));
}

static unsigned int read_le32(const unsigned char *bytes)
{
    return (unsigned int)bytes[0] |
           ((unsigned int)bytes[1] << 8) |
           ((unsigned int)bytes[2] << 16) |
           ((unsigned int)bytes[3] << 24);
}

static long read_exact(int fd, void *buffer, unsigned long count)
{
    unsigned char *bytes = buffer;

    while (count != 0) {
        long result = fox_read(fd, bytes, count);
        if (result <= 0) {
            return result < 0 ? result : -5;
        }
        bytes += (unsigned long)result;
        count -= (unsigned long)result;
    }
    return 0;
}

long fox_gui_draw_bmp_file(unsigned int handle, unsigned int x,
                           unsigned int y, const char *path)
{
    struct FoxStat status;
    unsigned char header[BMP_HEADER_SIZE];
    unsigned char encoded_row[BMP_ROW_BUFFER_SIZE];
    unsigned char skip_buffer[64];
    unsigned short decoded_row[BMP_MAX_WIDTH];
    unsigned long row_stride;
    unsigned long required_size;
    unsigned long skip;
    unsigned int declared_size;
    unsigned int pixel_offset;
    unsigned int dib_size;
    unsigned int width;
    unsigned int raw_height;
    unsigned int height;
    unsigned int top_down;
    unsigned int bits_per_pixel;
    unsigned int compression;
    unsigned int row;
    unsigned int column;
    unsigned int destination_y;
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
    if (status.type != FOX_DT_FILE || status.size < BMP_HEADER_SIZE) {
        return -22;
    }
    fd = (int)fox_open(path);
    if (fd < 0) {
        return fd;
    }

    result = read_exact(fd, header, sizeof(header));
    if (result < 0) {
        goto done;
    }
    if (header[0] != 'B' || header[1] != 'M') {
        result = -22;
        goto done;
    }

    declared_size = read_le32(&header[2]);
    pixel_offset = read_le32(&header[10]);
    dib_size = read_le32(&header[14]);
    width = read_le32(&header[18]);
    raw_height = read_le32(&header[22]);
    bits_per_pixel = read_le16(&header[28]);
    compression = read_le32(&header[30]);
    if (dib_size < 40 || (unsigned long)dib_size > status.size - 14 ||
        pixel_offset < 14 + dib_size || declared_size < BMP_HEADER_SIZE ||
        (unsigned long)declared_size > status.size ||
        width == 0 || (width & 0x80000000u) != 0 ||
        raw_height == 0) {
        result = -22;
        goto done;
    }
    if (bits_per_pixel != 24 && bits_per_pixel != 32) {
        result = -95;
        goto done;
    }
    if (read_le16(&header[26]) != 1 || compression != 0) {
        result = -95;
        goto done;
    }

    top_down = (raw_height & 0x80000000u) != 0;
    height = top_down ? (~raw_height + 1) : raw_height;
    if (width > BMP_MAX_WIDTH || height == 0 || height > BMP_MAX_HEIGHT ||
        x > 0xFFFFFFFFu - width || y > 0xFFFFFFFFu - height) {
        result = -22;
        goto done;
    }

    row_stride = (((unsigned long)width * bits_per_pixel + 31) / 32) * 4;
    required_size = (unsigned long)pixel_offset + row_stride * height;
    if (required_size > declared_size) {
        result = -22;
        goto done;
    }

    skip = pixel_offset - BMP_HEADER_SIZE;
    while (skip != 0) {
        unsigned long chunk = skip < sizeof(skip_buffer) ?
                              skip : sizeof(skip_buffer);
        result = read_exact(fd, skip_buffer, chunk);
        if (result < 0) {
            goto done;
        }
        skip -= chunk;
    }

    for (row = 0; row < height; row++) {
        result = read_exact(fd, encoded_row, row_stride);
        if (result < 0) {
            goto done;
        }
        for (column = 0; column < width; column++) {
            unsigned int source_offset = column * (bits_per_pixel / 8);
            unsigned int blue = encoded_row[source_offset];
            unsigned int green = encoded_row[source_offset + 1];
            unsigned int red = encoded_row[source_offset + 2];

            decoded_row[column] = (unsigned short)(
                ((red >> 3) << 11) | ((green >> 2) << 5) | (blue >> 3));
        }
        destination_y = y + (top_down ? row : height - row - 1);
        result = fox_gui_blit_rgb565(handle, x, destination_y, width, 1,
                                     decoded_row);
        if (result < 0) {
            goto done;
        }
    }
    result = 0;

done:
    close_result = fox_close(fd);
    if (result >= 0 && close_result < 0) {
        result = close_result;
    }
    return result;
}
