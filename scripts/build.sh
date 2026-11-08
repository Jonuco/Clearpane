#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/environment.sh
CONFIG=${CONFIG:-release}
ARCHS=("$(uname -m)")
if [[ ${1:-} == --universal ]]; then ARCHS=(x86_64 arm64); fi
for ARCH in "${ARCHS[@]}"; do
  ./scripts/deps.sh "$ARCH"
  # SwiftPM does not track changes inside external static archives. Force a cheap relink.
  rm -f ".build-$ARCH/$CONFIG/Binoculars"
  BINOCULARS_ARCH="$ARCH" swift build "${SPM_OPTIONS[@]}" --product Binoculars --triple "$ARCH-apple-macosx15.0" --scratch-path ".build-$ARCH" -c "$CONFIG"
done
APP="$PWD/dist/Binoculars.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Licenses"
EXE="$APP/Contents/MacOS/Binoculars"
INPUTS=()
for ARCH in "${ARCHS[@]}"; do INPUTS+=(".build-$ARCH/$CONFIG/Binoculars"); done
if [[ ${#INPUTS[@]} -eq 2 ]]; then
  lipo -create "${INPUTS[@]}" -output "$EXE.next"
else
  cp "${INPUTS[0]}" "$EXE.next"
fi
mv -f "$EXE.next" "$EXE"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp ".deps/${ARCHS[0]}/licenses/"* "$APP/Contents/Resources/Licenses/"
cp Sources/CImageDecoder/stb_image.h "$APP/Contents/Resources/Licenses/stb_image.h"
cp THIRD_PARTY.md "$APP/Contents/Resources/Licenses/"
codesign --force --sign - "$APP"
./scripts/verify-bundle.sh "$APP" "${ARCHS[@]}"
echo "Built: $APP"
