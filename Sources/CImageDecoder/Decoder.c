#include "CImageDecoder.h"
#include <avif/avif.h>
#include <webp/decode.h>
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
static int dimensions(uint32_t w, uint32_t h) {
    return w && h && w <= 32768 && h <= 32768 && (uint64_t)w*h <= MAX_PIXELS;
}
static uint16_t u16(const uint8_t *p, int le) { return le ? p[0]|p[1]<<8 : p[0]<<8|p[1]; }
static uint32_t u32(const uint8_t *p, int le) { return le ? (uint32_t)u16(p,1)|((uint32_t)u16(p+2,1)<<16) : ((uint32_t)u16(p,0)<<16)|u16(p+2,0); }
static int tiff_orientation(const uint8_t *p, size_t n) {
    if (n>=6 && !memcmp(p,"Exif\0\0",6)) { p+=6; n-=6; }
    if (n<8 || !((p[0]=='I' && p[1]=='I') || (p[0]=='M' && p[1]=='M'))) return 1;
    int le=p[0]=='I';
    if (u16(p+2,le)!=42) return 1;
    uint32_t off=u32(p+4,le);
    if (off>n-2) return 1;
    uint16_t count=u16(p+off,le);
    size_t pos=(size_t)off+2;
    for (unsigned i=0;i<count && pos<=n && n-pos>=12;i++,pos+=12) {
        if (u16(p+pos,le)==274 && u16(p+pos+2,le)==3 && u32(p+pos+4,le)==1) {
            int o=u16(p+pos+8,le); return o>=1 && o<=8 ? o : 1;
        }
    }
    return 1;
}
static int jpeg_orientation(const uint8_t *p,size_t n) {
    if(n<2 || p[0]!=255 || p[1]!=216) return 1;
    size_t i=2;
    while(i<n) {
        if(p[i++]!=255) break;
        while(i<n && p[i]==255) i++;
        if(i>=n) break;
        int marker=p[i++];
        if(marker==0xda || marker==0xd9) break;
        if(marker==0x01 || (marker>=0xd0 && marker<=0xd7)) continue;
        if(n-i<2) break;
        size_t len=u16(p+i,0);
        if(len<2 || len>n-i) break;
        if(marker==0xe1 && len>=8 && !memcmp(p+i+2,"Exif\0\0",6)) return tiff_orientation(p+i+2,len-2);
        i+=len;
    }
    return 1;
}
static int webp_orientation(const uint8_t *p,size_t n) {
    size_t i=12;
    while(i<=n && n-i>=8) {
        uint32_t len=u32(p+i+4,1);
        if(len>n-i-8) break;
        if(!memcmp(p+i,"EXIF",4)) return tiff_orientation(p+i+8,len);
        i+=8+(size_t)len+(len&1);
    }
    return 1;
}
static int fail(char *e,size_t n,const char *s) { if(n) snprintf(e,n,"%s",s); return 0; }
void bi_free(void *p) { free(p); }
int bi_decode(const uint8_t *data,size_t n,BIImage *out,char *err,size_t en) {
    memset(out,0,sizeof(*out));
    if(!data || n<4 || n>128u*1024u*1024u) return fail(err,en,"File is empty, invalid, or exceeds 128 MiB.");
    uint8_t *pixels=NULL;
    uint32_t w=0,h=0,cx=0,cy=0,cw=0,ch=0;
    int orientation=1,rotation=0,mirror=-1;
    avifROData ro={data,n};
    if(avifPeekCompatibleFileType(&ro)) {
        avifDecoder *d=avifDecoderCreate();
        if(!d) return fail(err,en,"Cannot allocate AVIF decoder.");
        d->maxThreads=2;
        d->imageSizeLimit=MAX_PIXELS;
        d->imageDimensionLimit=32768;
        d->imageCountLimit=1;
        d->ignoreExif=AVIF_TRUE;
        d->ignoreXMP=AVIF_TRUE;
        avifResult r=avifDecoderSetIOMemory(d,data,n);
        if(r==AVIF_RESULT_OK) r=avifDecoderParse(d);
        if(r==AVIF_RESULT_OK) r=avifDecoderNextImage(d);
        avifRGBImage rgb={0};
        if(r==AVIF_RESULT_OK) {
            w=d->image->width; h=d->image->height;
            if(!dimensions(w,h)) { avifDecoderDestroy(d); return fail(err,en,"Image exceeds the 64 megapixel limit."); }
            avifRGBImageSetDefaults(&rgb,d->image);
            rgb.depth=8; rgb.format=AVIF_RGB_FORMAT_RGBA; rgb.alphaPremultiplied=AVIF_FALSE;
            rgb.rowBytes=w*4;
            pixels=malloc((size_t)rgb.rowBytes*h);
            rgb.pixels=pixels;
            if(!pixels) { avifDecoderDestroy(d); return fail(err,en,"Not enough memory."); }
            r=avifImageYUVToRGB(d->image,&rgb);
            if(d->image->transformFlags&AVIF_TRANSFORM_CLAP) {
                avifCropRect crop;
                avifDiagnostics diag;
                if(!avifCropRectFromCleanApertureBox(&crop,&d->image->clap,w,h,&diag)) r=AVIF_RESULT_INVALID_ARGUMENT;
                else { cx=crop.x; cy=crop.y; cw=crop.width; ch=crop.height; }
            }
            if(d->image->transformFlags&AVIF_TRANSFORM_IROT) rotation=d->image->irot.angle;
            if(d->image->transformFlags&AVIF_TRANSFORM_IMIR) mirror=d->image->imir.axis;
        }
        avifDecoderDestroy(d);
        if(r!=AVIF_RESULT_OK) { free(pixels); return fail(err,en,avifResultToString(r)); }
    } else if(n>=12 && !memcmp(data,"RIFF",4) && !memcmp(data+8,"WEBP",4)) {
        WebPBitstreamFeatures f;
        if(WebPGetFeatures(data,n,&f)!=VP8_STATUS_OK || !dimensions(f.width,f.height)) return fail(err,en,"Invalid WebP or image exceeds the 64 megapixel limit.");
        w=f.width; h=f.height;
        pixels=malloc((size_t)w*h*4);
        if(!pixels) return fail(err,en,"Not enough memory.");
        // Still-image decoder only; animation demux is deliberately not linked.
        if(!WebPDecodeRGBAInto(data,n,pixels,(size_t)w*h*4,w*4)) { free(pixels); return fail(err,en,"Cannot decode WebP (animated WebP is unsupported)."); }
        orientation=webp_orientation(data,n);
    } else {
        int iw,ih,channels;
        if(!stbi_info_from_memory(data,(int)n,&iw,&ih,&channels) || !dimensions(iw,ih)) return fail(err,en,"Unsupported image, damaged file, or image exceeds the 64 megapixel limit.");
        pixels=stbi_load_from_memory(data,(int)n,&iw,&ih,&channels,4);
        if(!pixels) return fail(err,en,"Cannot decode image.");
        w=iw; h=ih; orientation=jpeg_orientation(data,n);
    }
    switch(orientation) {
        case 2: mirror=1; break; case 3: rotation=2; break; case 4: mirror=0; break;
        case 5: rotation=1; mirror=0; break; case 6: rotation=3; break;
        case 7: rotation=1; mirror=1; break; case 8: rotation=1; break;
    }
    if(!cw) cw=w;
    if(!ch) ch=h;
    if(!dimensions(cw,ch) || cw>w || ch>h || cx>w-cw || cy>h-ch) { free(pixels); return fail(err,en,"Invalid crop rectangle."); }
    uint32_t ow=(rotation&1)?ch:cw, oh=(rotation&1)?cw:ch;
    uint8_t *dest=pixels;
    if(rotation || mirror>=0 || cx || cy || cw!=w || ch!=h) {
        dest=malloc((size_t)ow*oh*4);
        if(!dest) { free(pixels); return fail(err,en,"Not enough memory."); }
    }
    for(uint32_t y=0;y<ch;y++) for(uint32_t x=0;x<cw;x++) {
        uint32_t dx=x,dy=y;
        switch(rotation) {
            case 1: dx=y; dy=cw-1-x; break;
            case 2: dx=cw-1-x; dy=ch-1-y; break;
            case 3: dx=ch-1-y; dy=x; break;
        }
        if(mirror==0) dy=oh-1-dy;
        if(mirror==1) dx=ow-1-dx;
        const uint8_t *s=pixels+((size_t)(y+cy)*w+x+cx)*4;
        uint8_t a=s[3];
        uint8_t *t=dest+((size_t)dy*ow+dx)*4;
        t[0]=(s[0]*a+127)/255; t[1]=(s[1]*a+127)/255; t[2]=(s[2]*a+127)/255; t[3]=a;
    }
    if(dest!=pixels) free(pixels);
    out->pixels=dest; out->width=ow; out->height=oh;
    return 1;
}
