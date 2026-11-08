Original synthetic fixtures generated for this repository; no third-party photos.
16x12 quadrant pattern: red/green above blue/white. alpha.png is one RGBA pixel.
PNG files generated with Python struct/zlib. JPEG generated using FFmpeg's MJPEG
encoder, WebP using cwebp 1.5.0 lossless, AVIF using FFmpeg 7.1.1 + libaom 3.12.1:

ffmpeg -i sample.png -frames:v 1 sample.jpg
cwebp -lossless sample.png -o sample.webp
ffmpeg -i sample.png -frames:v 1 -c:v libaom-av1 -still-picture 1 -cpu-used 8 -crf 0 sample.avif

These encoders are fixture authoring tools, not application dependencies.

rotate/mirror/transpose/crop.avif derive from sample.avif by adding standard
container properties. Reproduce with scripts/generate-transform-fixtures.py.

wide.bmp is a synthetic 5000x2 red bitmap with a one-pixel green vertical detail.
It verifies full-resolution inspection independently of the preview size cap.
