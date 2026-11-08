#ifndef C_IMAGE_DECODER_H
#define C_IMAGE_DECODER_H
#include <stdint.h>
#include <stddef.h>
typedef struct { uint8_t *pixels; uint32_t width, height; } BIImage;
// RGBA8, premultiplied alpha, rows top to bottom. Caller owns pixels.
int bi_decode(const uint8_t *bytes, size_t size, BIImage *out, char *error, size_t error_size);
void bi_free(void *pixels);
#endif
