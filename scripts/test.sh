#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/environment.sh
ARCH=$(uname -m)
./scripts/deps.sh "$ARCH"
rm -f ".build-$ARCH/debug/BinocularsChecks"
BINOCULARS_ARCH="$ARCH" swift run "${SPM_OPTIONS[@]}" --scratch-path ".build-$ARCH" "$@" BinocularsChecks
