#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ARCH=${1:-$(uname -m)}
case "$ARCH" in x86_64|arm64) ;; *) echo "Unsupported architecture: $ARCH" >&2; exit 1;; esac
ROOT=$PWD
PREFIX="$ROOT/.deps/$ARCH"
[[ -f "$PREFIX/.complete-v3" ]] && exit 0
mkdir -p .cache/downloads .cache/src "$PREFIX"
if ! command -v cmake >/dev/null && [[ ! -x .tools/bin/cmake ]]; then
  python3 -m venv .tools
  .tools/bin/python -m pip install cmake==3.31.6
fi
CMAKE=$(command -v cmake || true)
CMAKE=${CMAKE:-"$ROOT/.tools/bin/cmake"}
fetch() {
  local name=$1 url=$2 sha=$3
  if [[ ! -f ".cache/downloads/$name.tar.gz" ]]; then
    curl -fL --retry 3 --connect-timeout 15 "$url" -o ".cache/downloads/$name.tar.gz.tmp"
    mv ".cache/downloads/$name.tar.gz.tmp" ".cache/downloads/$name.tar.gz"
  fi
  echo "$sha  .cache/downloads/$name.tar.gz" | shasum -a 256 -c -
  if [[ ! -d ".cache/src/$name" ]]; then
    mkdir -p ".cache/src/$name"
    tar -xzf ".cache/downloads/$name.tar.gz" -C ".cache/src/$name" "${@:4}"
  fi
}
fetch libaom-3.15.0 https://storage.googleapis.com/aom-releases/libaom-3.15.0.tar.gz ea08c38ecc078bc85bb1b691020e52b06250f1a81fe7ca5b624629225081af96 --strip-components=1
fetch libwebp-1.6.0 https://codeload.github.com/webmproject/libwebp/tar.gz/refs/tags/v1.6.0 93a852c2b3efafee3723efd4636de855b46f9fe1efddd607e1f42f60fc8f2136 --strip-components=1
fetch libavif-1.4.2 https://codeload.github.com/AOMediaCodec/libavif/tar.gz/refs/tags/v1.4.2 2b645287340ba5a631d268b551dc2d72bd73ac33335962dd36dcdb6d8366921d --strip-components=1
if [[ "$ARCH" == x86_64 ]]; then
  ./scripts/nasm.sh
  export PATH="$ROOT/.tools/nasm/bin:$PATH"
fi
COMMON=(-DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES="$ARCH" -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF)
JOBS=${JOBS:-4}
# CPU SIMD is independent of the GPU. Runtime dispatch keeps old Intel CPUs supported.
"$CMAKE" -S .cache/src/libaom-3.15.0 -B ".cache/build-$ARCH/aom-simd-3.15.0" "${COMMON[@]}" -DAOM_TARGET_CPU="$ARCH" -DCONFIG_AV1_ENCODER=0 -DCONFIG_PIC=1 -DCONFIG_RUNTIME_CPU_DETECT=1 -DENABLE_NASM=ON -DCMAKE_ASM_NASM_COMPILER="$ROOT/.tools/nasm/bin/nasm" -DENABLE_APPS=0 -DENABLE_DOCS=0 -DENABLE_EXAMPLES=0 -DENABLE_TESTS=0 -DENABLE_TOOLS=0 -DENABLE_TESTDATA=0
"$CMAKE" --build ".cache/build-$ARCH/aom-simd-3.15.0" -j "$JOBS"
"$CMAKE" --install ".cache/build-$ARCH/aom-simd-3.15.0"
"$CMAKE" -S .cache/src/libwebp-1.6.0 -B ".cache/build-$ARCH/webp-simd-1.6.0" "${COMMON[@]}" -DWEBP_BUILD_ANIM_UTILS=OFF -DWEBP_BUILD_CWEBP=OFF -DWEBP_BUILD_DWEBP=OFF -DWEBP_BUILD_GIF2WEBP=OFF -DWEBP_BUILD_IMG2WEBP=OFF -DWEBP_BUILD_VWEBP=OFF -DWEBP_BUILD_WEBPINFO=OFF -DWEBP_BUILD_WEBPMUX=OFF -DWEBP_BUILD_EXTRAS=OFF -DWEBP_BUILD_LIBWEBPMUX=OFF -DWEBP_BUILD_LIBWEBPDEMUX=OFF
"$CMAKE" --build ".cache/build-$ARCH/webp-simd-1.6.0" --target webpdecoder -j "$JOBS"
cp ".cache/build-$ARCH/webp-simd-1.6.0/libwebpdecoder.a" "$PREFIX/lib/"
mkdir -p "$PREFIX/include/webp"
cp .cache/src/libwebp-1.6.0/src/webp/*.h "$PREFIX/include/webp/"
"$CMAKE" -S .cache/src/libavif-1.4.2 -B ".cache/build-$ARCH/avif-simd-1.4.2" "${COMMON[@]}" -DAVIF_CODEC_AOM=SYSTEM -DAVIF_CODEC_AOM_ENCODE=OFF -DAOM_LIBRARY="$PREFIX/lib/libaom.a" -DAOM_INCLUDE_DIR="$PREFIX/include" -DAVIF_LIBYUV=OFF -DAVIF_LIBSHARPYUV=OFF -DAVIF_BUILD_APPS=OFF -DAVIF_BUILD_TESTS=OFF -DAVIF_CODEC_DAV1D=OFF
"$CMAKE" --build ".cache/build-$ARCH/avif-simd-1.4.2" -j "$JOBS"
"$CMAKE" --install ".cache/build-$ARCH/avif-simd-1.4.2"
mkdir -p "$PREFIX/licenses"
cp .cache/src/libaom-3.15.0/LICENSE "$PREFIX/licenses/aom-LICENSE"
cp .cache/src/libaom-3.15.0/PATENTS "$PREFIX/licenses/aom-PATENTS"
cp .cache/src/libwebp-1.6.0/COPYING "$PREFIX/licenses/webp-COPYING"
cp .cache/src/libwebp-1.6.0/PATENTS "$PREFIX/licenses/webp-PATENTS"
cp .cache/src/libavif-1.4.2/LICENSE "$PREFIX/licenses/avif-LICENSE"
for NOTICE in libyuv x86inc vector fastfeat; do
  cp ".cache/src/libaom-3.15.0/third_party/$NOTICE/LICENSE" "$PREFIX/licenses/aom-$NOTICE-LICENSE"
done
touch "$PREFIX/.complete-v3"
