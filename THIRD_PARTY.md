# Third-party code

All image codecs execute on the CPU. No external image service is used.

| Component | Pinned version | License | Use |
| --- | --- | --- | --- |
| [stb_image](https://github.com/nothings/stb) | f0569113c93ad095470c54bf34a17b36646bbbb5 | MIT or public domain | JPEG, PNG, BMP, TGA |
| [libwebp](https://chromium.googlesource.com/webm/libwebp/) | 1.6.0 | BSD-3-Clause + patent grant | WebP decoder |
| [libavif](https://github.com/AOMediaCodec/libavif) | 1.4.2 | BSD-2-Clause | AVIF container and YUV conversion |
| [libaom](https://aomedia.googlesource.com/aom/) | 3.15.0 | BSD-2-Clause + patent grant | AV1 CPU decoder, encoder disabled |

stb_image is vendored with its complete license at the end of the header. SHA-256:
`594c2fe35d49488b4382dbfaec8f98366defca819d916ac95becf3e75f4200b3`.
The other source archives have pinned SHA-256 checksums in `scripts/deps.sh`.
Their license and patent files are copied into the application bundle.

CMake 3.31.6 is a build-only dependency (BSD-3-Clause), installed in `.tools` if not already available.
AppKit and CoreGraphics provide the native UI and bitmap presentation. They do not decode image files.

libavif 1.4.2 includes a small libyuv C subset even when external libyuv is disabled.
Its BSD-3-Clause notice is included in the copied libavif LICENSE file.
Additional AOM third-party notices (libyuv, x86inc, vector, fastfeat) are copied
separately into Resources/Licenses.

[NASM 2.16.03](https://www.nasm.us/) (BSD-2-Clause) is downloaded and built locally
as a build-only assembler for x86 CPU SIMD. It is not part of the app bundle.
