#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
[[ -x .tools/nasm/bin/nasm ]] && exit 0
mkdir -p .cache/downloads .cache/src .tools/nasm
ARCHIVE=.cache/downloads/nasm-2.16.03.tar.xz
if [[ ! -f "$ARCHIVE" ]]; then
  curl -fL --retry 3 --connect-timeout 15 https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/nasm-2.16.03.tar.xz -o "$ARCHIVE.tmp"
  mv "$ARCHIVE.tmp" "$ARCHIVE"
fi
echo "1412a1c760bbd05db026b6c0d1657affd6631cd0a63cddb6f73cc6d4aa616148  $ARCHIVE" | shasum -a 256 -c -
if [[ ! -f .cache/src/nasm-2.16.03/configure ]]; then tar -xJf "$ARCHIVE" -C .cache/src; fi
cd .cache/src/nasm-2.16.03
./configure --prefix="$ROOT/.tools/nasm"
make -j "${JOBS:-4}" nasm
mkdir -p "$ROOT/.tools/nasm/bin"
cp nasm "$ROOT/.tools/nasm/bin/"
