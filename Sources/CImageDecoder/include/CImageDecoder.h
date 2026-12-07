#ifndef C_IMAGE_DECODER_H
#define C_IMAGE_DECODER_H
#include <stdint.h>
#include <stddef.h>

typedef enum {
    BI_PIXEL_FORMAT_RGBA8 = 0,
    BI_PIXEL_FORMAT_RGBA16 = 1,
    BI_PIXEL_FORMAT_RGBA16F = 2
} BIPixelFormat;

typedef struct {
    void *pixels;
    uint32_t width, height;
    BIPixelFormat pixel_format;
    uint8_t *icc_profile;
    size_t icc_size;
    uint16_t color_primaries;
    uint16_t transfer_characteristics;
    uint16_t matrix_coefficients;
    uint8_t full_range;
    uint8_t prefer_cicp;
    uint16_t max_cll;
    uint16_t max_pall;
    float hdr_headroom;
    uint8_t is_hdr;
    uint8_t has_gain_map;
} BIImage;

// Decodes static JPEG, PNG, WebP, AVIF, BMP, or TGA into premultiplied RGBA pixels
// (rows top to bottom). Caller owns pixels and icc_profile and must free them with bi_free.
int bi_decode(const uint8_t *bytes, size_t size, BIImage *out, char *error, size_t error_size);
void bi_free(void *ptr);
#endif
