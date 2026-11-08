#!/bin/bash
set -euo pipefail
APP=${1:-dist/Binoculars.app}
shift || true
plutil -lint "$APP/Contents/Info.plist"
codesign --verify --deep --strict "$APP"
for ARCH in "$@"; do lipo "$APP/Contents/MacOS/Binoculars" -verify_arch "$ARCH"; done
# Release must not depend on Homebrew, local build paths, or third-party dylibs.
while IFS= read -r dependency; do
  case "$dependency" in
    /System/Library/*|/usr/lib/*) ;;
    *) echo "Nonportable dynamic dependency: $dependency" >&2; exit 1 ;;
  esac
done < <(otool -arch all -L "$APP/Contents/MacOS/Binoculars" | awk '/^\t/ { print $1 }' | sort -u)
xcrun vtool -show-build "$APP/Contents/MacOS/Binoculars"
du -sh "$APP"
