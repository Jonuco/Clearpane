# Clearpane contributor instructions

## Product contract

A small, native Swift/AppKit still-photo viewer for macOS 15.0 and later (including
macOS 15.8), built for both x86_64 and arm64. Keep scope focused on opening a photo,
browsing its folder, full screen, an optional short cross dissolve, and
click-to-100% detail inspection with bounded mouse panning.

## Rendering and performance

- Image file decoding MUST use the open-source CPU codecs in CImageDecoder.
  Never introduce ImageIO/CGImageSource, NSImage(contentsOf:), Quick Look,
  VideoToolbox, Core Image, Metal, WebKit, or GPU decoding as a fallback.
- NSImage(systemSymbolName:) is allowed only for toolbar icons.
- Keep PhotoCanvas non-layer-backed. CoreGraphics bitmap contexts handle resizing;
  AppKit presents the pixels. macOS WindowServer still composites the desktop, so
  do not promise complete independence from the GPU or a guaranteed OpenCore fix.
- Decode/scan on the serial background queue. Never move expensive work onto the
  main actor. Cancel pending work and reject stale results by request generation.
- Retain the current display bitmap and, while fading, the previous bitmap.
  Only while zoomed, allow one full-resolution detail bitmap, decoded on demand.
  Release detail on fit/navigation, reject stale detail results, and never retain
  both a fade image and a full-resolution detail image.
  Do not add an unbounded cache, continuous redraw, or speculative decoding.
- 100% means one source pixel per backing display pixel (including Retina).
  Keep the clicked location anchored, clamp panning, and preserve the inspected
  center when resizing or changing screens. Esc returns to fit before exiting full screen.
- Keep input, dimensions, and allocation limits. Check integer arithmetic and
  every codec return value. Native buffers have one documented owner.
- Respect Reduce Motion, and stop the timer after each transition.

## Architecture

- ViewerCore: folder ordering, errors, CPU image preparation; independently tested.
- CImageDecoder: C boundary; RGBA8 premultiplied pixels; free with bi_free.
- Clearpane: main-actor AppKit UI and serial loading coordinator.
- scripts/deps.sh: pinned, checksum-verified static dependencies per architecture.
- Package.swift reads CLEARPANE_ARCH (or BINOCULARS_ARCH) for cross compilation; do not link Homebrew.

Do not add third-party Swift/UI frameworks or package managers without a concrete
need. Do not broaden format, animation, HDR, or editing claims beyond tested code.
Keep README limitations and third-party notices accurate when updating codecs.
Never overwrite user files, change default file associations, or publish a remote
repository as part of a routine build.

## Localization

- Supported languages: `EN`, `DE`, `FR`, `ES`, `PL`, `LT`, `NL`, `UA` (`AppLanguage` in `Sources/ViewerCore/Localization.swift`).
- Default language follows OS `Locale.preferredLanguages` and falls back to `EN` if unsupported; users can override the language in Settings.
- Every user-facing string (UI labels, menus, tooltips, accessibility labels, status messages, and Swift `ViewerError` messages) MUST be defined in `L10n.Key` and translated into all 8 supported languages.
- When adding or modifying any user-facing phrase, agents MUST translate it into all 8 languages in `Sources/ViewerCore/Localization.swift` and verify completeness via `make test`.

## Required verification

1. `make test` (standalone Swift checks; no XCTest/Testing dependency): real JPEG, PNG, AVIF, WebP, orientation, alpha, corruption,
   resizing, size limits, natural folder order and navigation boundaries. Include
   source-resolution detail beyond the preview cap, Retina pixel mapping, clicked
   anchors, pan bounds, fit reset, resizing and screen-scale changes.
2. `make universal`: compile and ad-hoc sign Intel + Apple Silicon application.
3. `make verify`: inspect bundle, signature, deployment target, dynamic links.
4. For UI changes follow docs/MANUAL_TESTS.md, reporting what was actually run.
5. When codec code changes, also run `./scripts/test.sh --sanitize=address`
   when supported; do not conceal sanitizer or build failures.

A cross-build verifies compilation, not execution. Test the Intel slice on Intel
and the ARM slice on Apple Silicon before claiming both were runtime-tested.
OpenCore/legacy-GPU correctness needs testing on the affected hardware.
Never commit `.cache`, `.tools`, `.deps`, `.build*`, or `dist`.

## Commands

`make build`, `make run`, `make run IMAGE="/absolute/photo.avif"`, `make test`,
`make debug`, `make universal`, `make verify`, `make clean`.
Build prerequisites: Xcode Command Line Tools (Swift 6+) and python3 or CMake 3.22+.
Only the first dependency build needs internet. `make clean` keeps dependency
caches. To force dependency rebuild remove `.deps/<arch>/.complete-v3`.
