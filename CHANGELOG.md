# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
