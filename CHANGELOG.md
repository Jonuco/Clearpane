# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.0] - 2026-12-07

### Added
- Copy current photo to the clipboard via `⌘C`, Edit menu, or right-click context menu.
- Reveal current photo in Finder (`⇧⌘R`, toolbar button, or context menu).
- Customizable Lightroom-style info overlay (`I` key, `⌘I`, or toolbar button) showing up to 3 user-selected fields (camera, lens, shutter speed, aperture, ISO, focal length, date taken, dimensions, file size, file name) parsed directly in Swift without `ImageIO`.
- Tabbed Settings window (**General** and **Info Overlay** tabs) with live overlay preview.
- Photo switching transition options in Settings: **None**, **Fade**, **Slide Left / Right**, and **Slide Up / Down** (with Reduce Motion respected).
- Full-screen toolbar auto-hide option in Settings (reveals on mouse movement, stays hidden during arrow-key browsing).
- `⌘` + scroll wheel zoom anchored at the mouse cursor position.
- Minimalist centered loading indicator while decoding photos.
- Preload count can now be disabled (`0`) as well as configured from `1` to `10`.
- Full localization across all 8 supported languages (`EN`, `DE`, `FR`, `ES`, `PL`, `LT`, `NL`, `UA`).

### Changed
- Moved the transition toggle out of the main toolbar into Settings and moved the Settings button to the right side of the toolbar.

## [0.1.1] - 2026-11-30

### Changed
- Release builds are now Developer ID signed (hardened runtime) and notarized by Apple; app and DMG are stapled.

## [0.1.0] - 2026-11-30

### Added
- Native Swift/AppKit still-photo viewer (**Clearpane**) for macOS 15.0+ (`x86_64` and `arm64` Universal binary).
- CPU-only image decoding via `CImageDecoder`: `stb_image` (JPEG, PNG, BMP, TGA), `libwebp` (WebP), and `libavif` + `libaom` (AVIF).
- EXIF orientation (JPEG/WebP) and AVIF container transform (crop, rotation, mirror) support.
- Natural folder browsing (`←` / `→`, `Space`), drag-and-drop, and Finder "Open With" support.
- Pixel-accurate click-to-100% detail inspection with Retina scaling and bounded mouse panning.
- Optional 220 ms cross-dissolve transition (`⌘D`), respecting macOS Reduce Motion.
- Custom macOS Sequoia-style application icon (`AppIcon.icns`).
- Universal `.dmg` and `.zip` release packaging with `SHA256SUMS.txt` checksums.
- Standalone test suite (`make test`), AddressSanitizer support, and bundle verification (`make verify`).
