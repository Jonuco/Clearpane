# Source from repository root. Keep tool caches inside this workspace.
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/clang-v2"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.cache/swift-modules-v2"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$SWIFTPM_MODULECACHE_OVERRIDE" .cache/swiftpm .cache/swiftpm-config .cache/swiftpm-security
SPM_OPTIONS=(--disable-sandbox --cache-path "$PWD/.cache/swiftpm" --config-path "$PWD/.cache/swiftpm-config" --security-path "$PWD/.cache/swiftpm-security")
# Some upgraded CLT installations retain two declarations of SwiftBridging.
# Hide the obsolete declaration through a compiler-only VFS overlay; never edit CLT.
TOOLCHAIN_INCLUDE="$(xcode-select -p)/usr/include/swift"
# Prefer the macOS 15 SDK when it is installed for this macOS 15 application.
if [[ -z ${SDKROOT:-} && -d "$(xcode-select -p)/SDKs/MacOSX15.4.sdk" ]]; then
  export SDKROOT="$(xcode-select -p)/SDKs/MacOSX15.4.sdk"
fi
if [[ -n ${SDKROOT:-} ]]; then SPM_OPTIONS+=(--sdk "$SDKROOT"); fi
if [[ -f "$TOOLCHAIN_INCLUDE/module.modulemap" && -f "$TOOLCHAIN_INCLUDE/bridging.modulemap" ]] &&
   grep -q '^module SwiftBridging {' "$TOOLCHAIN_INCLUDE/module.modulemap" &&
   grep -q '^module SwiftBridging {' "$TOOLCHAIN_INCLUDE/bridging.modulemap"; then
  mkdir -p .cache/toolchain
  : > .cache/toolchain/empty.modulemap
  export BINOCULARS_SWIFTC="$(xcrun --find swiftc)"
  export BINOCULARS_OVERLAY="$PWD/.cache/toolchain/overlay.json"
  python3 - "$TOOLCHAIN_INCLUDE/module.modulemap" "$PWD/.cache/toolchain/empty.modulemap" "$BINOCULARS_OVERLAY" <<'PY'
import json,sys,pathlib
roots = [{'type':'file','name':sys.argv[1],'external-contents':sys.argv[2]}]
# An interrupted CLT upgrade may also leave Swift 5 private manifest interfaces
# beside Swift 6 public interfaces. Use the matching installed public interface.
manifest = pathlib.Path(sys.argv[1]).parents[2] / 'lib/swift/pm/ManifestAPI'
for private in manifest.glob('*/*.private.swiftinterface'):
    public = private.with_name(private.name.replace('.private.swiftinterface', '.swiftinterface'))
    if public.exists() and private.read_text().splitlines()[1] != public.read_text().splitlines()[1]:
        roots.append({'type':'file','name':str(private),'external-contents':str(public)})
with open(sys.argv[3], 'w') as f:
    json.dump({'version': 0, 'case-sensitive': False, 'use-external-names': False, 'roots': roots}, f)
PY
  cat > .cache/toolchain/swiftc <<'WRAPPER'
#!/bin/bash
EXTRA=()
if [[ -n ${SDKROOT:-} ]]; then EXTRA=(-sdk "$SDKROOT"); fi
exec "$BINOCULARS_SWIFTC" "$@" -vfsoverlay "$BINOCULARS_OVERLAY" -Xcc -ivfsoverlay -Xcc "$BINOCULARS_OVERLAY" "${EXTRA[@]}"
WRAPPER
  chmod +x .cache/toolchain/swiftc
  export SWIFT_EXEC="$PWD/.cache/toolchain/swiftc"
fi
