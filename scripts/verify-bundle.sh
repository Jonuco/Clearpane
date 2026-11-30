#!/bin/bash
set -euo pipefail
APP=${1:-dist/Clearpane.app}
shift || true
plutil -lint "$APP/Contents/Info.plist"
test -s "$APP/Contents/Resources/AppIcon.icns"
codesign --verify --deep --strict "$APP"
for ARCH in "$@"; do lipo "$APP/Contents/MacOS/Clearpane" -verify_arch "$ARCH"; done
# Release must not depend on Homebrew, local build paths, or third-party dylibs.
while IFS= read -r dependency; do
  case "$dependency" in
    /System/Library/*|/usr/lib/*) ;;
    *) echo "Nonportable dynamic dependency: $dependency" >&2; exit 1 ;;
  esac
done < <(otool -arch all -L "$APP/Contents/MacOS/Clearpane" | awk '/^\t/ { print $1 }' | sort -u)
xcrun vtool -show-build "$APP/Contents/MacOS/Clearpane"
du -sh "$APP"
