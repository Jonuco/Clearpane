#include "CImageDecoder.h"
#include <avif/avif.h>
#include <webp/decode.h>
#include <math.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>

#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_JPEG
#define STBI_ONLY_PNG
#define STBI_ONLY_BMP
#define STBI_ONLY_TGA
#define STBI_NO_STDIO
#define STBI_MAX_DIMENSIONS 32768
#include "stb_image.h"

#define MAX_PIXELS (64u * 1024u * 1024u)
#define MAX_ICC_SIZE (16u * 1024u * 1024u)

static int dimensions(uint32_t w, uint32_t h) {
    return w && h && w <= 32768 && h <= 32768 && (uint64_t)w * h <= MAX_PIXELS;
}

static uint16_t u16(const uint8_t *p, int le) {
    return le ? (uint16_t)(p[0] | (p[1] << 8)) : (uint16_t)((p[0] << 8) | p[1]);
}

static uint32_t u32(const uint8_t *p, int le) {
    return le ? ((uint32_t)u16(p, 1) | ((uint32_t)u16(p + 2, 1) << 16))
              : (((uint32_t)u16(p, 0) << 16) | (uint32_t)u16(p + 2, 0));
}

static int32_t s32_be(const uint8_t *p) {
    uint32_t v = u32(p, 0);
    int32_t out = 0;
    memcpy(&out, &v, sizeof(out));
    return out;
}

static int fail(char *e, size_t n, const char *s) {
    if (n) snprintf(e, n, "%s", s);
    return 0;
}

void bi_free(void *p) { free(p); }

// Portable IEEE 754 float32 -> float16 conversion (avoids requiring F16C on legacy x86_64 CPUs).
static uint16_t bi_float_to_half(float value) {
    if (isnan(value)) return 0;
    if (value > 65504.0f) value = 65504.0f;
    if (value < -65504.0f) value = -65504.0f;

    uint32_t f = 0;
    memcpy(&f, &value, sizeof(f));
    uint32_t sign = (f >> 16) & 0x8000u;
    uint32_t abs_f = f & 0x7FFFFFFFu;
    int32_t exp = (int32_t)((abs_f >> 23) & 0xFFu) - 127 + 15;
    uint32_t mant = abs_f & 0x007FFFFFu;

    if (exp <= 0) {
        if (exp < -10) return (uint16_t)sign;
        mant |= 0x00800000u;
        int shift = 14 - exp;
        uint32_t half_m = mant >> shift;
        uint32_t rem = mant & ((1u << shift) - 1u);
        uint32_t half_way = 1u << (shift - 1);
        if (rem > half_way || (rem == half_way && (half_m & 1u))) {
            half_m += 1u;
        }
        return (uint16_t)(sign | half_m);
    }
    if (exp >= 31) {
        return (uint16_t)(sign | 0x7BFFu);
    }
    uint32_t half_m = mant >> 13;
    uint32_t rem = mant & 0x1FFFu;
    if (rem > 0x1000u || (rem == 0x1000u && (half_m & 1u))) {
        half_m += 1u;
        if (half_m >= 0x0400u) {
            half_m = 0;
            exp += 1;
            if (exp >= 31) return (uint16_t)(sign | 0x7BFFu);
        }
    }
    return (uint16_t)(sign | ((uint32_t)exp << 10) | half_m);
}

// MARK: - Orientation Helpers

static int tiff_orientation(const uint8_t *p, size_t n) {
    if (n >= 6 && !memcmp(p, "Exif\0\0", 6)) { p += 6; n -= 6; }
    if (n < 8 || !((p[0] == 'I' && p[1] == 'I') || (p[0] == 'M' && p[1] == 'M'))) return 1;
    int le = p[0] == 'I';
    if (u16(p + 2, le) != 42) return 1;
    uint32_t off = u32(p + 4, le);
    if (off > n - 2) return 1;
    uint16_t count = u16(p + off, le);
    size_t pos = (size_t)off + 2;
    for (unsigned i = 0; i < count && pos <= n && n - pos >= 12; i++, pos += 12) {
        if (u16(p + pos, le) == 274 && u16(p + pos + 2, le) == 3 && u32(p + pos + 4, le) == 1) {
            int o = u16(p + pos + 8, le);
            return o >= 1 && o <= 8 ? o : 1;
        }
    }
    return 1;
}

// MARK: - Gain Map Math (ISO 21496-1 & Ultra HDR)

typedef struct {
    float min[3];
    float max[3];
    float gamma[3];
    float base_offset[3];
    float alt_offset[3];
    float base_hdr_headroom;
    float alt_hdr_headroom;
    uint8_t use_base_color_space;
} BIGainMapParams;

static float bi_eotf_srgb(float u) {
    if (u <= 0.0f) return 0.0f;
    if (u >= 1.0f) return 1.0f;
    return (u <= 0.04045f) ? (u / 12.92f) : powf((u + 0.055f) / 1.055f, 2.4f);
}

static float bi_eotf_bt709(float u) {
    if (u <= 0.0f) return 0.0f;
    if (u >= 1.0f) return 1.0f;
    return (u < 0.081f) ? (u / 4.5f) : powf((u + 0.099f) / 1.099f, 1.0f / 0.45f);
}

static float bi_eotf_sdr(float u, uint16_t tc) {
    switch (tc) {
        case 8:  return u < 0.0f ? 0.0f : (u > 1.0f ? 1.0f : u); // Linear
        case 1:
        case 6:
        case 14:
        case 15: return bi_eotf_bt709(u);
        case 4:  return powf(u < 0.0f ? 0.0f : (u > 1.0f ? 1.0f : u), 2.2f);
        case 5:  return powf(u < 0.0f ? 0.0f : (u > 1.0f ? 1.0f : u), 2.8f);
        default: return bi_eotf_srgb(u); // 13 (sRGB) and default
    }
}

static void bi_sample_gain_map(
    const void *gm_pixels, uint32_t gm_w, uint32_t gm_h, int gm_is_16bit,
    float gx, float gy, float out_rgb[3]
) {
    if (gx < 0.0f) gx = 0.0f;
    if (gy < 0.0f) gy = 0.0f;
    if (gx > (float)(gm_w - 1)) gx = (float)(gm_w - 1);
    if (gy > (float)(gm_h - 1)) gy = (float)(gm_h - 1);

    uint32_t x0 = (uint32_t)floorf(gx);
    uint32_t y0 = (uint32_t)floorf(gy);
    uint32_t x1 = (x0 + 1 < gm_w) ? (x0 + 1) : x0;
    uint32_t y1 = (y0 + 1 < gm_h) ? (y0 + 1) : y0;
    float fx = gx - (float)x0;
    float fy = gy - (float)y0;
    float w00 = (1.0f - fx) * (1.0f - fy);
    float w10 = fx * (1.0f - fy);
    float w01 = (1.0f - fx) * fy;
    float w11 = fx * fy;

    size_t idx00 = ((size_t)y0 * gm_w + x0) * 4;
    size_t idx10 = ((size_t)y0 * gm_w + x1) * 4;
    size_t idx01 = ((size_t)y1 * gm_w + x0) * 4;
    size_t idx11 = ((size_t)y1 * gm_w + x1) * 4;

    if (gm_is_16bit) {
        const uint16_t *p = (const uint16_t *)gm_pixels;
        const float inv = 1.0f / 65535.0f;
        for (int c = 0; c < 3; c++) {
            out_rgb[c] = (p[idx00 + c] * w00 + p[idx10 + c] * w10 +
                          p[idx01 + c] * w01 + p[idx11 + c] * w11) * inv;
        }
    } else {
        const uint8_t *p = (const uint8_t *)gm_pixels;
        const float inv = 1.0f / 255.0f;
        for (int c = 0; c < 3; c++) {
            out_rgb[c] = (p[idx00 + c] * w00 + p[idx10 + c] * w10 +
                          p[idx01 + c] * w01 + p[idx11 + c] * w11) * inv;
        }
    }
}

// Applies a gain map to base RGBA pixels (8-bit or 16-bit unpremultiplied) and returns
// premultiplied RGBA16F pixels. Caller retains ownership of base_pixels and gm_pixels.
static uint16_t *bi_apply_gain_map(
    const void *base_pixels, uint32_t w, uint32_t h, int base_is_16bit, uint16_t base_tc,
    const void *gm_pixels, uint32_t gm_w, uint32_t gm_h, int gm_is_16bit,
    const BIGainMapParams *params
) {
    if (!base_pixels || !gm_pixels || !params || !dimensions(w, h) || !dimensions(gm_w, gm_h)) return NULL;
    if (params->alt_hdr_headroom <= params->base_hdr_headroom + 0.01f) return NULL;
    if ((uint64_t)w * h > SIZE_MAX / 8u) return NULL;

    uint16_t *out = malloc((size_t)w * h * 8u);
    if (!out) return NULL;

    float inv_gamma[3];
    for (int c = 0; c < 3; c++) {
        inv_gamma[c] = (params->gamma[c] > 0.0f && isfinite(params->gamma[c])) ? (1.0f / params->gamma[c]) : 1.0f;
    }

    const float scale_x = (float)gm_w / (float)w;
    const float scale_y = (float)gm_h / (float)h;
    const uint8_t *b8 = (const uint8_t *)base_pixels;
    const uint16_t *b16 = (const uint16_t *)base_pixels;

    for (uint32_t y = 0; y < h; y++) {
        float gy = ((float)y + 0.5f) * scale_y - 0.5f;
        for (uint32_t x = 0; x < w; x++) {
            float gx = ((float)x + 0.5f) * scale_x - 0.5f;
            float g[3];
            bi_sample_gain_map(gm_pixels, gm_w, gm_h, gm_is_16bit, gx, gy, g);

            size_t idx = ((size_t)y * w + x) * 4;
            float br, bg, bb, ba;
            if (base_is_16bit) {
                br = (float)b16[idx + 0] / 65535.0f;
                bg = (float)b16[idx + 1] / 65535.0f;
                bb = (float)b16[idx + 2] / 65535.0f;
                ba = (float)b16[idx + 3] / 65535.0f;
            } else {
                br = (float)b8[idx + 0] / 255.0f;
                bg = (float)b8[idx + 1] / 255.0f;
                bb = (float)b8[idx + 2] / 255.0f;
                ba = (float)b8[idx + 3] / 255.0f;
            }
            float base_lin[3] = {
                bi_eotf_sdr(br, base_tc),
                bi_eotf_sdr(bg, base_tc),
                bi_eotf_sdr(bb, base_tc)
            };

            for (int c = 0; c < 3; c++) {
                float gv = g[c] < 0.0f ? 0.0f : (g[c] > 1.0f ? 1.0f : g[c]);
                float t = (inv_gamma[c] == 1.0f) ? gv : powf(gv, inv_gamma[c]);
                float log_rec = params->min[c] + (params->max[c] - params->min[c]) * t;
                float hdr = (base_lin[c] + params->base_offset[c]) * exp2f(log_rec) - params->alt_offset[c];
                if (!isfinite(hdr) || hdr < 0.0f) hdr = 0.0f;
                out[idx + c] = bi_float_to_half(hdr * ba);
            }
            out[idx + 3] = bi_float_to_half(ba);
        }
    }
    return out;
}

// MARK: - ICC Helper (detect base primaries from embedded ICC for gain maps)

static uint16_t icc_detect_primaries(const uint8_t *icc, size_t icc_size) {
    if (!icc || icc_size < 132) return 1;
    uint32_t tag_count = u32(icc + 128, 0);
    if (tag_count > 128) tag_count = 128;
    float rx = 0.0f;
    int has_rx = 0;

    for (uint32_t i = 0; i < tag_count; i++) {
        size_t entry = 132 + (size_t)i * 12;
        if (entry + 12 > icc_size) break;
        const uint8_t *sig = icc + entry;
        uint32_t off = u32(icc + entry + 4, 0);
        uint32_t sz = u32(icc + entry + 8, 0);
        if (off > icc_size || sz > icc_size - off) continue;

        if (!memcmp(sig, "cicp", 4) && sz >= 12) {
            uint8_t cp = icc[off + 8];
            if (cp == 9 || cp == 12 || cp == 1) return cp;
        } else if (!memcmp(sig, "rXYZ", 4) && sz >= 20) {
            rx = (float)s32_be(icc + off + 8) / 65536.0f;
            has_rx = 1;
        }
    }
    if (has_rx) {
        // Display P3 D65-adapted rXYZ.X ~= 0.5151; BT.2020 rXYZ.X ~= 0.6735; sRGB rXYZ.X ~= 0.4361
        if (rx > 0.60f) return 9;
        if (rx > 0.47f) return 12;
    }
    return 1;
}

// MARK: - WebP Metadata Parser

static int webp_parse_metadata(
    const uint8_t *p, size_t n, int *orientation_out,
    uint8_t **icc_out, size_t *icc_size_out
) {
    *orientation_out = 1;
    *icc_out = NULL;
    *icc_size_out = 0;
    size_t i = 12;
    while (i <= n && n - i >= 8) {
        uint32_t len = u32(p + i + 4, 1);
        if (len > n - i - 8) break;
        if (!memcmp(p + i, "EXIF", 4)) {
            *orientation_out = tiff_orientation(p + i + 8, len);
        } else if (!memcmp(p + i, "ICCP", 4) && !*icc_out && len > 0 && len <= MAX_ICC_SIZE) {
            uint8_t *copy = malloc(len);
            if (!copy) return 0;
            memcpy(copy, p + i + 8, len);
            *icc_out = copy;
            *icc_size_out = len;
        }
        size_t padded = (size_t)len + (len & 1u);
        if (padded > n - i - 8) break;
        i += 8 + padded;
    }
    return 1;
}

// MARK: - PNG Chunk Parser (cICP, iCCP, cLLI)

static int png_parse_metadata(
    const uint8_t *p, size_t n,
    uint8_t **icc_out, size_t *icc_size_out,
    uint16_t *primaries_out, uint16_t *transfer_out, uint16_t *matrix_out,
    uint8_t *full_range_out, uint8_t *prefer_cicp_out,
    uint16_t *max_cll_out, uint16_t *max_pall_out
) {
    if (n < 8 || memcmp(p, "\x89PNG\r\n\x1a\n", 8) != 0) return 1;
    size_t i = 8;
    while (i <= n && n - i >= 12) {
        uint32_t len = u32(p + i, 0);
        if (len > n - i - 12) break;
        const uint8_t *type = p + i + 4;
        const uint8_t *payload = p + i + 8;

        if (!memcmp(type, "cICP", 4) && len >= 4) {
            *primaries_out = payload[0];
            *transfer_out = payload[1];
            *matrix_out = payload[2];
            *full_range_out = payload[3];
            *prefer_cicp_out = 1;
        } else if (!memcmp(type, "cLLI", 4) && len >= 8) {
            uint32_t cll = u32(payload, 0) / 10000u;
            uint32_t pall = u32(payload + 4, 0) / 10000u;
            *max_cll_out = (uint16_t)(cll > 65535u ? 65535u : cll);
            *max_pall_out = (uint16_t)(pall > 65535u ? 65535u : pall);
        } else if (!memcmp(type, "iCCP", 4) && !*icc_out && len > 2) {
            size_t name_end = 0;
            size_t max_name = len < 80 ? len : 80;
            while (name_end < max_name && payload[name_end] != 0) name_end++;
            if (name_end < len && payload[name_end] == 0 && name_end + 2 <= len && payload[name_end + 1] == 0) {
                const uint8_t *zdata = payload + name_end + 2;
                size_t zlen = len - (name_end + 2);
                if (zlen > 0 && zlen <= MAX_ICC_SIZE && zlen <= (size_t)INT_MAX) {
                    int out_len = 0;
                    char *decompressed = stbi_zlib_decode_malloc((const char *)zdata, (int)zlen, &out_len);
                    if (decompressed && out_len > 0 && (size_t)out_len <= MAX_ICC_SIZE) {
                        *icc_out = (uint8_t *)decompressed;
                        *icc_size_out = (size_t)out_len;
                    } else {
                        free(decompressed);
                    }
                }
            }
        } else if (!memcmp(type, "IEND", 4)) {
            break;
        }
        i += 12 + (size_t)len;
    }
    return 1;
}

// MARK: - JPEG Metadata & Gain Map Parser

static int parse_iso21496_payload(const uint8_t *p, size_t n, BIGainMapParams *params) {
    // APP2 ISO 21496-1 payload (after "urn:iso:std:iso:ts:21496:-1\0"):
    // min_version(u16) + writer_version(u16) + flags(u8) + baseHR(u32/u32) + altHR(u32/u32)
    // followed by 1 or 3 channels * 5 * 8 bytes (40 bytes/channel).
    if (n < 21) return 0;
    uint16_t min_version = u16(p, 0);
    if (min_version != 0) return 0;
    uint8_t flags = p[4];
    int is_multichannel = (flags >> 7) & 1;
    uint8_t use_base = (flags >> 6) & 1;
    uint32_t base_hr_n = u32(p + 5, 0), base_hr_d = u32(p + 9, 0);
    uint32_t alt_hr_n = u32(p + 13, 0), alt_hr_d = u32(p + 17, 0);
    if (base_hr_d == 0 || alt_hr_d == 0) return 0;

    int ch_count = is_multichannel ? 3 : 1;
    if (n < 21 + (size_t)ch_count * 40u) return 0;

    memset(params, 0, sizeof(*params));
    params->use_base_color_space = use_base;
    params->base_hdr_headroom = (float)base_hr_n / (float)base_hr_d;
    params->alt_hdr_headroom = (float)alt_hr_n / (float)alt_hr_d;

    for (int c = 0; c < ch_count; c++) {
        const uint8_t *cp = p + 21 + (size_t)c * 40u;
        int32_t min_n = s32_be(cp + 0);   uint32_t min_d = u32(cp + 4, 0);
        int32_t max_n = s32_be(cp + 8);   uint32_t max_d = u32(cp + 12, 0);
        uint32_t gam_n = u32(cp + 16, 0); uint32_t gam_d = u32(cp + 20, 0);
        int32_t bo_n = s32_be(cp + 24);   uint32_t bo_d = u32(cp + 28, 0);
        int32_t ao_n = s32_be(cp + 32);   uint32_t ao_d = u32(cp + 36, 0);
        if (!min_d || !max_d || !gam_d || !bo_d || !ao_d || !gam_n) return 0;

        params->min[c] = (float)min_n / (float)min_d;
        params->max[c] = (float)max_n / (float)max_d;
        params->gamma[c] = (float)gam_n / (float)gam_d;
        params->base_offset[c] = (float)bo_n / (float)bo_d;
        params->alt_offset[c] = (float)ao_n / (float)ao_d;
    }
    for (int c = ch_count; c < 3; c++) {
        params->min[c] = params->min[0];
        params->max[c] = params->max[0];
        params->gamma[c] = params->gamma[0];
        params->base_offset[c] = params->base_offset[0];
        params->alt_offset[c] = params->alt_offset[0];
    }
    return 1;
}

static const uint8_t *memmem_bounded(const uint8_t *hay, size_t hay_len, const char *needle) {
    size_t nlen = strlen(needle);
    if (!nlen || hay_len < nlen) return NULL;
    for (size_t i = 0; i <= hay_len - nlen; i++) {
        if (hay[i] == (uint8_t)needle[0] && memcmp(hay + i, needle, nlen) == 0) {
            return hay + i;
        }
    }
    return NULL;
}

static int xmp_read_floats(const uint8_t *xmp, size_t xmp_len, const char *key, float out[3], int *count_out) {
    // Matches either key="v" or <key> ... <rdf:li>v</rdf:li> ... </key>
    char attr_pat[128];
    snprintf(attr_pat, sizeof(attr_pat), "%s=\"", key);
    const uint8_t *hit = memmem_bounded(xmp, xmp_len, attr_pat);
    if (hit) {
        const uint8_t *val = hit + strlen(attr_pat);
        size_t rem = (size_t)((xmp + xmp_len) - val);
        char buf[64];
        size_t j = 0;
        while (j < rem && j < sizeof(buf) - 1 && val[j] != '"') {
            buf[j] = (char)val[j];
            j++;
        }
        buf[j] = '\0';
        char *end = NULL;
        float v = strtof(buf, &end);
        if (end != buf && isfinite(v)) {
            out[0] = out[1] = out[2] = v;
            *count_out = 1;
            return 1;
        }
    }

    char open_pat[128], close_pat[128];
    snprintf(open_pat, sizeof(open_pat), "<%s>", key);
    snprintf(close_pat, sizeof(close_pat), "</%s>", key);
    const uint8_t *start = memmem_bounded(xmp, xmp_len, open_pat);
    if (!start) return 0;
    start += strlen(open_pat);
    size_t rem = (size_t)((xmp + xmp_len) - start);
    const uint8_t *end_tag = memmem_bounded(start, rem, close_pat);
    size_t block_len = end_tag ? (size_t)(end_tag - start) : rem;

    int found = 0;
    const uint8_t *cur = start;
    size_t cur_rem = block_len;
    while (found < 3) {
        const uint8_t *li = memmem_bounded(cur, cur_rem, "<rdf:li>");
        if (!li) break;
        li += 8;
        size_t after = (size_t)((start + block_len) - li);
        const uint8_t *li_end = memmem_bounded(li, after, "</rdf:li>");
        if (!li_end) break;
        size_t vlen = (size_t)(li_end - li);
        if (vlen > 0 && vlen < 63) {
            char buf[64];
            memcpy(buf, li, vlen);
            buf[vlen] = '\0';
            char *ep = NULL;
            float v = strtof(buf, &ep);
            if (ep != buf && isfinite(v)) {
                out[found++] = v;
            }
        }
        cur = li_end + 9;
        cur_rem = (size_t)((start + block_len) - cur);
    }
    if (found > 0) {
        for (int c = found; c < 3; c++) out[c] = out[0];
        *count_out = found;
        return 1;
    }
    return 0;
}

static int xmp_has_true(const uint8_t *xmp, size_t xmp_len, const char *key) {
    char pat[128];
    snprintf(pat, sizeof(pat), "%s=\"True\"", key);
    if (memmem_bounded(xmp, xmp_len, pat)) return 1;
    snprintf(pat, sizeof(pat), "%s=\"true\"", key);
    if (memmem_bounded(xmp, xmp_len, pat)) return 1;
    return 0;
}

static int parse_hdrgm_xmp(const uint8_t *xmp, size_t xmp_len, BIGainMapParams *params) {
    if (!memmem_bounded(xmp, xmp_len, "hdrgm:")) return 0;
    if (xmp_has_true(xmp, xmp_len, "hdrgm:BaseRenditionIsHDR")) return 0;

    memset(params, 0, sizeof(*params));
    for (int c = 0; c < 3; c++) {
        params->gamma[c] = 1.0f;
        params->base_offset[c] = 1.0f / 64.0f;
        params->alt_offset[c] = 1.0f / 64.0f;
    }
    params->use_base_color_space = 1;

    int cnt = 0;
    int has_max = xmp_read_floats(xmp, xmp_len, "hdrgm:GainMapMax", params->max, &cnt);
    if (!has_max) return 0;
    xmp_read_floats(xmp, xmp_len, "hdrgm:GainMapMin", params->min, &cnt);
    xmp_read_floats(xmp, xmp_len, "hdrgm:Gamma", params->gamma, &cnt);
    xmp_read_floats(xmp, xmp_len, "hdrgm:OffsetSDR", params->base_offset, &cnt);
    xmp_read_floats(xmp, xmp_len, "hdrgm:OffsetHDR", params->alt_offset, &cnt);

    float cap_min[3] = {0.0f, 0.0f, 0.0f};
    float cap_max[3] = {params->max[0], params->max[0], params->max[0]};
    xmp_read_floats(xmp, xmp_len, "hdrgm:HDRCapacityMin", cap_min, &cnt);
    xmp_read_floats(xmp, xmp_len, "hdrgm:HDRCapacityMax", cap_max, &cnt);
    params->base_hdr_headroom = cap_min[0];
    params->alt_hdr_headroom = cap_max[0];
    return 1;
}

static size_t find_mpf_secondary_offset(const uint8_t *mpf, size_t mpf_len, size_t mpf_tiff_file_offset, size_t total_file_len, size_t *out_len) {
    // mpf points right after "MPF\0" (TIFF header II*\0 or MM\0*)
    if (mpf_len < 8) return 0;
    int le = (mpf[0] == 'I' && mpf[1] == 'I');
    int be = (mpf[0] == 'M' && mpf[1] == 'M');
    if (!le && !be) return 0;
    if (u16(mpf + 2, le) != 42) return 0;
    uint32_t ifd0 = u32(mpf + 4, le);
    if (ifd0 > mpf_len - 2) return 0;
    uint16_t count = u16(mpf + ifd0, le);
    size_t pos = (size_t)ifd0 + 2;
    uint32_t num_images = 0;
    uint32_t entries_off = 0;

    for (unsigned i = 0; i < count && pos <= mpf_len && mpf_len - pos >= 12; i++, pos += 12) {
        uint16_t tag = u16(mpf + pos, le);
        uint16_t type = u16(mpf + pos + 2, le);
        uint32_t cnt = u32(mpf + pos + 4, le);
        if (tag == 0xB001 && type == 4 && cnt == 1) {
            num_images = u32(mpf + pos + 8, le);
        } else if (tag == 0xB002 && type == 7 && cnt >= 32) {
            entries_off = u32(mpf + pos + 8, le);
        }
    }
    if (num_images < 2 || entries_off == 0 || entries_off > mpf_len) return 0;
    if ((size_t)num_images * 16u > mpf_len - entries_off) return 0;

    // Second MP entry (index 1)
    const uint8_t *e1 = mpf + entries_off + 16;
    uint32_t img_size = u32(e1 + 4, le);
    uint32_t img_rel_off = u32(e1 + 8, le);
    if (img_rel_off == 0 || img_size < 4) return 0;
    if ((size_t)img_rel_off > total_file_len - mpf_tiff_file_offset) return 0;
    size_t abs_off = mpf_tiff_file_offset + (size_t)img_rel_off;
    if (img_size > total_file_len - abs_off) return 0;
    *out_len = img_size;
    return abs_off;
}

static size_t parse_xmp_gainmap_length(const uint8_t *xmp, size_t xmp_len) {
    // Look for Item:Semantic="GainMap" and nearby Item:Length="12345"
    const uint8_t *sem = memmem_bounded(xmp, xmp_len, "Item:Semantic=\"GainMap\"");
    if (!sem) sem = memmem_bounded(xmp, xmp_len, "Item:Semantic='GainMap'");
    if (!sem) return 0;
    // Search +/- 300 bytes around sem for Item:Length="
    size_t sem_off = (size_t)(sem - xmp);
    size_t win_start = sem_off > 256 ? sem_off - 256 : 0;
    size_t win_end = sem_off + 300 < xmp_len ? sem_off + 300 : xmp_len;
    const uint8_t *len_attr = memmem_bounded(xmp + win_start, win_end - win_start, "Item:Length=\"");
    if (!len_attr) return 0;
    const uint8_t *val = len_attr + 13;
    size_t rem = (size_t)((xmp + win_end) - val);
    char buf[24];
    size_t j = 0;
    while (j < rem && j < sizeof(buf) - 1 && val[j] >= '0' && val[j] <= '9') {
        buf[j] = (char)val[j];
        j++;
    }
    buf[j] = '\0';
    if (j == 0) return 0;
    unsigned long parsed = strtoul(buf, NULL, 10);
    return (size_t)parsed;
}

static int parse_secondary_jpeg_gainmap(const uint8_t *p, size_t n, BIGainMapParams *params) {
    if (n < 4 || p[0] != 0xFF || p[1] != 0xD8) return 0;
    size_t i = 2;
    int got_iso = 0, got_xmp = 0;
    BIGainMapParams iso_params, xmp_params;
    memset(&iso_params, 0, sizeof(iso_params));
    memset(&xmp_params, 0, sizeof(xmp_params));

    while (i < n) {
        if (p[i++] != 0xFF) break;
        while (i < n && p[i] == 0xFF) i++;
        if (i >= n) break;
        int marker = p[i++];
        if (marker == 0xDA || marker == 0xD9) break;
        if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
        if (n - i < 2) break;
        size_t len = u16(p + i, 0);
        if (len < 2 || len > n - i) break;
        const uint8_t *payload = p + i + 2;
        size_t plen = len - 2;

        if (marker == 0xE2 && plen > 29 && !memcmp(payload, "urn:iso:std:iso:ts:21496:-1\0", 28)) {
            if (parse_iso21496_payload(payload + 28, plen - 28, &iso_params)) {
                got_iso = 1;
            }
        } else if (marker == 0xE1 && plen > 29 && !memcmp(payload, "http://ns.adobe.com/xap/1.0/\0", 29)) {
            if (parse_hdrgm_xmp(payload + 29, plen - 29, &xmp_params)) {
                got_xmp = 1;
            }
        }
        i += len;
    }
    if (got_iso) { *params = iso_params; return 1; }
    if (got_xmp) { *params = xmp_params; return 1; }
    return 0;
}

static int jpeg_parse_metadata(
    const uint8_t *p, size_t n, int *orientation_out,
    uint8_t **icc_out, size_t *icc_size_out,
    size_t *gm_offset_out, size_t *gm_length_out
) {
    *orientation_out = 1;
    *icc_out = NULL;
    *icc_size_out = 0;
    *gm_offset_out = 0;
    *gm_length_out = 0;
    if (n < 2 || p[0] != 0xFF || p[1] != 0xD8) return 1;

    const uint8_t *icc_chunks[256];
    size_t icc_lens[256];
    memset((void *)icc_chunks, 0, sizeof(icc_chunks));
    memset(icc_lens, 0, sizeof(icc_lens));
    uint8_t icc_total = 0;
    int icc_invalid = 0;

    size_t mpf_offset = 0, mpf_length = 0;
    size_t xmp_gm_length = 0;
    int saw_gainmap_hint = 0;
    size_t sos_offset = 0;

    size_t i = 2;
    while (i < n) {
        if (p[i++] != 0xFF) break;
        while (i < n && p[i] == 0xFF) i++;
        if (i >= n) break;
        int marker = p[i++];
        if (marker == 0xDA) { sos_offset = i; break; }
        if (marker == 0xD9) break;
        if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
        if (n - i < 2) break;
        size_t len = u16(p + i, 0);
        if (len < 2 || len > n - i) break;
        const uint8_t *payload = p + i + 2;
        size_t plen = len - 2;

        if (marker == 0xE1 && plen >= 6 && !memcmp(payload, "Exif\0\0", 6)) {
            if (*orientation_out == 1) {
                *orientation_out = tiff_orientation(payload, plen);
            }
        } else if (marker == 0xE1 && plen > 29 && !memcmp(payload, "http://ns.adobe.com/xap/1.0/\0", 29)) {
            const uint8_t *xmp = payload + 29;
            size_t xlen = plen - 29;
            size_t gl = parse_xmp_gainmap_length(xmp, xlen);
            if (gl > 0) { xmp_gm_length = gl; saw_gainmap_hint = 1; }
            if (memmem_bounded(xmp, xlen, "GainMap") || memmem_bounded(xmp, xlen, "hdrgm:")) {
                saw_gainmap_hint = 1;
            }
        } else if (marker == 0xE2 && plen >= 14 && !memcmp(payload, "ICC_PROFILE\0", 12)) {
            uint8_t seq = payload[12];
            uint8_t tot = payload[13];
            if (seq >= 1 && tot >= 1 && seq <= tot) {
                if (icc_total == 0) icc_total = tot;
                if (icc_total != tot || icc_chunks[seq] != NULL) {
                    icc_invalid = 1;
                } else {
                    icc_chunks[seq] = payload + 14;
                    icc_lens[seq] = plen - 14;
                }
            }
        } else if (marker == 0xE2 && plen >= 12 && !memcmp(payload, "MPF\0", 4)) {
            size_t mpf_tiff_off = (size_t)((payload + 4) - p);
            mpf_offset = find_mpf_secondary_offset(payload + 4, plen - 4, mpf_tiff_off, n, &mpf_length);
            if (mpf_offset > 0) saw_gainmap_hint = 1;
        } else if (marker == 0xE2 && plen >= 28 && !memcmp(payload, "urn:iso:std:iso:ts:21496:-1\0", 28)) {
            saw_gainmap_hint = 1;
        }
        i += len;
    }

    if (icc_total > 0 && !icc_invalid) {
        size_t total_bytes = 0;
        int ok = 1;
        for (uint8_t s = 1; s <= icc_total; s++) {
            if (!icc_chunks[s] || icc_lens[s] > MAX_ICC_SIZE - total_bytes) { ok = 0; break; }
            total_bytes += icc_lens[s];
        }
        if (ok && total_bytes > 0) {
            uint8_t *buf = malloc(total_bytes);
            if (!buf) return 0;
            size_t off = 0;
            for (uint8_t s = 1; s <= icc_total; s++) {
                memcpy(buf + off, icc_chunks[s], icc_lens[s]);
                off += icc_lens[s];
            }
            *icc_out = buf;
            *icc_size_out = total_bytes;
        }
    }

    if (mpf_offset > 0 && mpf_length > 4 && mpf_offset + mpf_length <= n &&
        p[mpf_offset] == 0xFF && p[mpf_offset + 1] == 0xD8) {
        *gm_offset_out = mpf_offset;
        *gm_length_out = mpf_length;
    } else if (xmp_gm_length > 4 && xmp_gm_length < n) {
        size_t cand = n - xmp_gm_length;
        if (p[cand] == 0xFF && p[cand + 1] == 0xD8 && p[cand + 2] == 0xFF) {
            *gm_offset_out = cand;
            *gm_length_out = xmp_gm_length;
        }
    } else if (saw_gainmap_hint && sos_offset > 0 && sos_offset + 4 < n) {
        // Fallback scan for an appended secondary JPEG after primary SOS
        for (size_t pos = sos_offset; pos + 3 < n; pos++) {
            if (p[pos] == 0xFF && p[pos + 1] == 0xD8 && p[pos + 2] == 0xFF) {
                *gm_offset_out = pos;
                *gm_length_out = n - pos;
                break;
            }
        }
    }
    return 1;
}

// MARK: - Main Decode Entrypoint

int bi_decode(const uint8_t *data, size_t n, BIImage *out, char *err, size_t en) {
    memset(out, 0, sizeof(*out));
    if (!data || n < 4 || n > 128u * 1024u * 1024u) {
        return fail(err, en, "File is empty, invalid, or exceeds 128 MiB.");
    }

    void *pixels = NULL;
    uint8_t *icc = NULL;
    size_t icc_size = 0;
    uint32_t w = 0, h = 0, cx = 0, cy = 0, cw = 0, ch = 0;
    int orientation = 1, rotation = 0, mirror = -1;
    BIPixelFormat pixel_format = BI_PIXEL_FORMAT_RGBA8;
    uint16_t color_primaries = 0, transfer_characteristics = 0, matrix_coefficients = 0;
    uint8_t full_range = 1, prefer_cicp = 0, is_hdr = 0, has_gain_map = 0;
    uint16_t max_cll = 0, max_pall = 0;
    float hdr_headroom = 0.0f;

    avifROData ro = { data, n };
    if (avifPeekCompatibleFileType(&ro)) {
        avifDecoder *d = avifDecoderCreate();
        if (!d) return fail(err, en, "Cannot allocate AVIF decoder.");
        d->maxThreads = 2;
        d->imageSizeLimit = MAX_PIXELS;
        d->imageDimensionLimit = 32768;
        d->imageCountLimit = 1;
        d->ignoreExif = AVIF_TRUE;
        d->ignoreXMP = AVIF_TRUE;
        d->imageContentToDecode = AVIF_IMAGE_CONTENT_COLOR_AND_ALPHA | AVIF_IMAGE_CONTENT_GAIN_MAP;

        avifResult r = avifDecoderSetIOMemory(d, data, n);
        if (r == AVIF_RESULT_OK) r = avifDecoderParse(d);
        if (r == AVIF_RESULT_OK) r = avifDecoderNextImage(d);

        if (r == AVIF_RESULT_OK) {
            w = d->image->width;
            h = d->image->height;
            if (!dimensions(w, h)) {
                avifDecoderDestroy(d);
                return fail(err, en, "Image exceeds the 64 megapixel limit.");
            }
            int is_16bit = d->image->depth > 8;
            size_t bpp = is_16bit ? 8u : 4u;
            avifRGBImage rgb = { 0 };
            avifRGBImageSetDefaults(&rgb, d->image);
            rgb.depth = is_16bit ? 16 : 8;
            rgb.format = AVIF_RGB_FORMAT_RGBA;
            rgb.alphaPremultiplied = AVIF_FALSE;
            rgb.rowBytes = w * (uint32_t)bpp;
            pixels = malloc((size_t)rgb.rowBytes * h);
            rgb.pixels = (uint8_t *)pixels;
            if (!pixels) {
                avifDecoderDestroy(d);
                return fail(err, en, "Not enough memory.");
            }
            r = avifImageYUVToRGB(d->image, &rgb);
            pixel_format = is_16bit ? BI_PIXEL_FORMAT_RGBA16 : BI_PIXEL_FORMAT_RGBA8;

            color_primaries = d->image->colorPrimaries;
            transfer_characteristics = d->image->transferCharacteristics;
            matrix_coefficients = d->image->matrixCoefficients;
            full_range = (d->image->yuvRange == AVIF_RANGE_FULL) ? 1 : 0;
            max_cll = d->image->clli.maxCLL;
            max_pall = d->image->clli.maxPALL;

            if (d->image->icc.data && d->image->icc.size > 0 && d->image->icc.size <= MAX_ICC_SIZE) {
                icc = malloc(d->image->icc.size);
                if (!icc) {
                    free(pixels);
                    avifDecoderDestroy(d);
                    return fail(err, en, "Not enough memory.");
                }
                memcpy(icc, d->image->icc.data, d->image->icc.size);
                icc_size = d->image->icc.size;
            }

            if (r == AVIF_RESULT_OK && d->image->gainMap && d->image->gainMap->image) {
                const avifGainMap *gm = d->image->gainMap;
                const avifImage *gm_img = gm->image;
                float base_hr = gm->baseHdrHeadroom.d ? (float)gm->baseHdrHeadroom.n / (float)gm->baseHdrHeadroom.d : 0.0f;
                float alt_hr = gm->alternateHdrHeadroom.d ? (float)gm->alternateHdrHeadroom.n / (float)gm->alternateHdrHeadroom.d : 0.0f;
                if (dimensions(gm_img->width, gm_img->height) && alt_hr > base_hr + 0.01f) {
                    BIGainMapParams gp;
                    memset(&gp, 0, sizeof(gp));
                    int valid = 1;
                    for (int c = 0; c < 3; c++) {
                        if (!gm->gainMapMin[c].d || !gm->gainMapMax[c].d || !gm->gainMapGamma[c].d ||
                            !gm->gainMapGamma[c].n || !gm->baseOffset[c].d || !gm->alternateOffset[c].d) {
                            valid = 0;
                            break;
                        }
                        gp.min[c] = (float)gm->gainMapMin[c].n / (float)gm->gainMapMin[c].d;
                        gp.max[c] = (float)gm->gainMapMax[c].n / (float)gm->gainMapMax[c].d;
                        gp.gamma[c] = (float)gm->gainMapGamma[c].n / (float)gm->gainMapGamma[c].d;
                        gp.base_offset[c] = (float)gm->baseOffset[c].n / (float)gm->baseOffset[c].d;
                        gp.alt_offset[c] = (float)gm->alternateOffset[c].n / (float)gm->alternateOffset[c].d;
                    }
                    gp.base_hdr_headroom = base_hr;
                    gp.alt_hdr_headroom = alt_hr;
                    gp.use_base_color_space = gm->useBaseColorSpace ? 1 : 0;

                    if (valid) {
                        int gm_16bit = gm_img->depth > 8;
                        size_t gm_bpp = gm_16bit ? 8u : 4u;
                        avifRGBImage gm_rgb = { 0 };
                        avifRGBImageSetDefaults(&gm_rgb, gm_img);
                        gm_rgb.depth = gm_16bit ? 16 : 8;
                        gm_rgb.format = AVIF_RGB_FORMAT_RGBA;
                        gm_rgb.alphaPremultiplied = AVIF_FALSE;
                        gm_rgb.rowBytes = gm_img->width * (uint32_t)gm_bpp;
                        uint8_t *gm_pixels = malloc((size_t)gm_rgb.rowBytes * gm_img->height);
                        if (gm_pixels) {
                            gm_rgb.pixels = gm_pixels;
                            if (avifImageYUVToRGB(gm_img, &gm_rgb) == AVIF_RESULT_OK) {
                                uint16_t base_primaries = color_primaries;
                                if ((!base_primaries || base_primaries == 2) && icc) {
                                    base_primaries = icc_detect_primaries(icc, icc_size);
                                }
                                uint16_t *hdr_pixels = bi_apply_gain_map(
                                    pixels, w, h, is_16bit, transfer_characteristics,
                                    gm_pixels, gm_img->width, gm_img->height, gm_16bit, &gp
                                );
                                if (hdr_pixels) {
                                    free(pixels);
                                    pixels = hdr_pixels;
                                    pixel_format = BI_PIXEL_FORMAT_RGBA16F;
                                    is_hdr = 1;
                                    has_gain_map = 1;
                                    hdr_headroom = exp2f(fmaxf(base_hr, alt_hr));
                                    color_primaries = (base_primaries == 12 || base_primaries == 9) ? base_primaries : 1;
                                    transfer_characteristics = 8;
                                    free(icc);
                                    icc = NULL;
                                    icc_size = 0;
                                    if (gm->altCLLI.maxCLL > 0) {
                                        max_cll = gm->altCLLI.maxCLL;
                                        max_pall = gm->altCLLI.maxPALL;
                                    }
                                }
                            }
                            free(gm_pixels);
                        }
                    }
                }
            }

            if (d->image->transformFlags & AVIF_TRANSFORM_CLAP) {
                avifCropRect crop;
                avifDiagnostics diag;
                if (!avifCropRectFromCleanApertureBox(&crop, &d->image->clap, w, h, &diag)) {
                    r = AVIF_RESULT_INVALID_ARGUMENT;
                } else {
                    cx = crop.x; cy = crop.y; cw = crop.width; ch = crop.height;
                }
            }
            if (d->image->transformFlags & AVIF_TRANSFORM_IROT) rotation = d->image->irot.angle;
            if (d->image->transformFlags & AVIF_TRANSFORM_IMIR) mirror = d->image->imir.axis;
        }
        avifDecoderDestroy(d);
        if (r != AVIF_RESULT_OK) {
            free(pixels);
            free(icc);
            return fail(err, en, avifResultToString(r));
        }
        if (transfer_characteristics == 16 || transfer_characteristics == 18) {
            is_hdr = 1;
        }
    } else if (n >= 12 && !memcmp(data, "RIFF", 4) && !memcmp(data + 8, "WEBP", 4)) {
        WebPBitstreamFeatures f;
        if (WebPGetFeatures(data, n, &f) != VP8_STATUS_OK || !dimensions((uint32_t)f.width, (uint32_t)f.height)) {
            return fail(err, en, "Invalid WebP or image exceeds the 64 megapixel limit.");
        }
        w = (uint32_t)f.width;
        h = (uint32_t)f.height;
        pixels = malloc((size_t)w * h * 4u);
        if (!pixels) return fail(err, en, "Not enough memory.");
        // Still-image decoder only; animation demux is deliberately not linked.
        if (!WebPDecodeRGBAInto(data, n, (uint8_t *)pixels, (size_t)w * h * 4u, (int)(w * 4u))) {
            free(pixels);
            return fail(err, en, "Cannot decode WebP (animated WebP is unsupported).");
        }
        if (!webp_parse_metadata(data, n, &orientation, &icc, &icc_size)) {
            free(pixels);
            free(icc);
            return fail(err, en, "Not enough memory.");
        }
    } else if (n >= 8 && !memcmp(data, "\x89PNG\r\n\x1a\n", 8)) {
        int iw = 0, ih = 0, channels = 0;
        if (!stbi_info_from_memory(data, (int)n, &iw, &ih, &channels) || !dimensions((uint32_t)iw, (uint32_t)ih)) {
            return fail(err, en, "Unsupported image, damaged file, or image exceeds the 64 megapixel limit.");
        }
        int is_16bit = stbi_is_16_bit_from_memory(data, (int)n);
        if (is_16bit) {
            pixels = stbi_load_16_from_memory(data, (int)n, &iw, &ih, &channels, 4);
            pixel_format = BI_PIXEL_FORMAT_RGBA16;
        } else {
            pixels = stbi_load_from_memory(data, (int)n, &iw, &ih, &channels, 4);
            pixel_format = BI_PIXEL_FORMAT_RGBA8;
        }
        if (!pixels) return fail(err, en, "Cannot decode image.");
        w = (uint32_t)iw;
        h = (uint32_t)ih;
        png_parse_metadata(
            data, n, &icc, &icc_size,
            &color_primaries, &transfer_characteristics, &matrix_coefficients,
            &full_range, &prefer_cicp, &max_cll, &max_pall
        );
        if (transfer_characteristics == 16 || transfer_characteristics == 18) {
            is_hdr = 1;
        }
    } else {
        int iw = 0, ih = 0, channels = 0;
        if (!stbi_info_from_memory(data, (int)n, &iw, &ih, &channels) || !dimensions((uint32_t)iw, (uint32_t)ih)) {
            return fail(err, en, "Unsupported image, damaged file, or image exceeds the 64 megapixel limit.");
        }
        pixels = stbi_load_from_memory(data, (int)n, &iw, &ih, &channels, 4);
        if (!pixels) return fail(err, en, "Cannot decode image.");
        w = (uint32_t)iw;
        h = (uint32_t)ih;

        if (n >= 2 && data[0] == 0xFF && data[1] == 0xD8) {
            size_t gm_offset = 0, gm_length = 0;
            if (!jpeg_parse_metadata(data, n, &orientation, &icc, &icc_size, &gm_offset, &gm_length)) {
                free(pixels);
                free(icc);
                return fail(err, en, "Not enough memory.");
            }
            if (gm_offset > 0 && gm_length > 4 && gm_offset + gm_length <= n && gm_length <= (size_t)INT_MAX) {
                BIGainMapParams gp;
                if (parse_secondary_jpeg_gainmap(data + gm_offset, gm_length, &gp) &&
                    gp.alt_hdr_headroom > gp.base_hdr_headroom + 0.01f) {
                    int gmw = 0, gmh = 0, gmc = 0;
                    if (stbi_info_from_memory(data + gm_offset, (int)gm_length, &gmw, &gmh, &gmc) &&
                        dimensions((uint32_t)gmw, (uint32_t)gmh)) {
                        uint8_t *gm_pixels = stbi_load_from_memory(data + gm_offset, (int)gm_length, &gmw, &gmh, &gmc, 4);
                        if (gm_pixels) {
                            uint16_t base_primaries = icc ? icc_detect_primaries(icc, icc_size) : 1;
                            uint16_t *hdr_pixels = bi_apply_gain_map(
                                pixels, w, h, 0, 13,
                                gm_pixels, (uint32_t)gmw, (uint32_t)gmh, 0, &gp
                            );
                            stbi_image_free(gm_pixels);
                            if (hdr_pixels) {
                                stbi_image_free(pixels);
                                pixels = hdr_pixels;
                                pixel_format = BI_PIXEL_FORMAT_RGBA16F;
                                is_hdr = 1;
                                has_gain_map = 1;
                                hdr_headroom = exp2f(fmaxf(gp.base_hdr_headroom, gp.alt_hdr_headroom));
                                color_primaries = base_primaries;
                                transfer_characteristics = 8;
                                free(icc);
                                icc = NULL;
                                icc_size = 0;
                            }
                        }
                    }
                }
            }
        }
    }

    switch (orientation) {
        case 2: mirror = 1; break;
        case 3: rotation = 2; break;
        case 4: mirror = 0; break;
        case 5: rotation = 1; mirror = 0; break;
        case 6: rotation = 3; break;
        case 7: rotation = 1; mirror = 1; break;
        case 8: rotation = 1; break;
    }

    if (!cw) cw = w;
    if (!ch) ch = h;
    if (!dimensions(cw, ch) || cw > w || ch > h || cx > w - cw || cy > h - ch) {
        free(pixels);
        free(icc);
        return fail(err, en, "Invalid crop rectangle.");
    }

    uint32_t ow = (rotation & 1) ? ch : cw;
    uint32_t oh = (rotation & 1) ? cw : ch;
    size_t bpp = (pixel_format == BI_PIXEL_FORMAT_RGBA8) ? 4u : 8u;
    void *dest = pixels;
    int needs_alloc = (rotation || mirror >= 0 || cx || cy || cw != w || ch != h);
    if (needs_alloc) {
        if ((uint64_t)ow * oh > SIZE_MAX / bpp) {
            free(pixels);
            free(icc);
            return fail(err, en, "Not enough memory.");
        }
        dest = malloc((size_t)ow * oh * bpp);
        if (!dest) {
            free(pixels);
            free(icc);
            return fail(err, en, "Not enough memory.");
        }
    }

    if (pixel_format == BI_PIXEL_FORMAT_RGBA8) {
        const uint8_t *src = (const uint8_t *)pixels;
        uint8_t *dst = (uint8_t *)dest;
        for (uint32_t y = 0; y < ch; y++) {
            for (uint32_t x = 0; x < cw; x++) {
                uint32_t dx = x, dy = y;
                switch (rotation) {
                    case 1: dx = y; dy = cw - 1 - x; break;
                    case 2: dx = cw - 1 - x; dy = ch - 1 - y; break;
                    case 3: dx = ch - 1 - y; dy = x; break;
                }
                if (mirror == 0) dy = oh - 1 - dy;
                if (mirror == 1) dx = ow - 1 - dx;
                const uint8_t *s = src + ((size_t)(y + cy) * w + x + cx) * 4u;
                uint8_t a = s[3];
                uint8_t *t = dst + ((size_t)dy * ow + dx) * 4u;
                if (a == 255) {
                    t[0] = s[0]; t[1] = s[1]; t[2] = s[2]; t[3] = 255;
                } else {
                    t[0] = (uint8_t)((s[0] * a + 127) / 255);
                    t[1] = (uint8_t)((s[1] * a + 127) / 255);
                    t[2] = (uint8_t)((s[2] * a + 127) / 255);
                    t[3] = a;
                }
            }
        }
    } else if (pixel_format == BI_PIXEL_FORMAT_RGBA16) {
        const uint16_t *src = (const uint16_t *)pixels;
        uint16_t *dst = (uint16_t *)dest;
        for (uint32_t y = 0; y < ch; y++) {
            for (uint32_t x = 0; x < cw; x++) {
                uint32_t dx = x, dy = y;
                switch (rotation) {
                    case 1: dx = y; dy = cw - 1 - x; break;
                    case 2: dx = cw - 1 - x; dy = ch - 1 - y; break;
                    case 3: dx = ch - 1 - y; dy = x; break;
                }
                if (mirror == 0) dy = oh - 1 - dy;
                if (mirror == 1) dx = ow - 1 - dx;
                const uint16_t *s = src + ((size_t)(y + cy) * w + x + cx) * 4u;
                uint16_t a = s[3];
                uint16_t *t = dst + ((size_t)dy * ow + dx) * 4u;
                if (a == 65535u) {
                    t[0] = s[0]; t[1] = s[1]; t[2] = s[2]; t[3] = 65535u;
                } else {
                    t[0] = (uint16_t)(((uint32_t)s[0] * a + 32767u) / 65535u);
                    t[1] = (uint16_t)(((uint32_t)s[1] * a + 32767u) / 65535u);
                    t[2] = (uint16_t)(((uint32_t)s[2] * a + 32767u) / 65535u);
                    t[3] = a;
                }
            }
        }
    } else if (needs_alloc) {
        // BI_PIXEL_FORMAT_RGBA16F is already premultiplied; copy on geometric transform.
        const uint16_t *src = (const uint16_t *)pixels;
        uint16_t *dst = (uint16_t *)dest;
        for (uint32_t y = 0; y < ch; y++) {
            for (uint32_t x = 0; x < cw; x++) {
                uint32_t dx = x, dy = y;
                switch (rotation) {
                    case 1: dx = y; dy = cw - 1 - x; break;
                    case 2: dx = cw - 1 - x; dy = ch - 1 - y; break;
                    case 3: dx = ch - 1 - y; dy = x; break;
                }
                if (mirror == 0) dy = oh - 1 - dy;
                if (mirror == 1) dx = ow - 1 - dx;
                const uint16_t *s = src + ((size_t)(y + cy) * w + x + cx) * 4u;
                uint16_t *t = dst + ((size_t)dy * ow + dx) * 4u;
                t[0] = s[0]; t[1] = s[1]; t[2] = s[2]; t[3] = s[3];
            }
        }
    }

    if (dest != pixels) free(pixels);
    out->pixels = dest;
    out->width = ow;
    out->height = oh;
    out->pixel_format = pixel_format;
    out->icc_profile = icc;
    out->icc_size = icc_size;
    out->color_primaries = color_primaries;
    out->transfer_characteristics = transfer_characteristics;
    out->matrix_coefficients = matrix_coefficients;
    out->full_range = full_range;
    out->prefer_cicp = prefer_cicp;
    out->max_cll = max_cll;
    out->max_pall = max_pall;
    out->hdr_headroom = hdr_headroom;
    out->is_hdr = is_hdr;
    out->has_gain_map = has_gain_map;
    return 1;
}
