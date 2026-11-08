#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d dist/Binoculars.app ]] || ./scripts/build.sh
if [[ -n ${1:-${IMAGE:-}} ]]; then
  PHOTO=${1:-$IMAGE}
  [[ "$PHOTO" = /* ]] || PHOTO="$PWD/$PHOTO"
  open -a "$PWD/dist/Binoculars.app" "$PHOTO"
else
  open "$PWD/dist/Binoculars.app"
fi
