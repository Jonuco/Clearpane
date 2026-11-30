# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- Renamed application and bundle from `Binoculars` to **Clearpane** (`dist/Clearpane.app`, bundle ID `lt.jonas.clearpane`).

### Added
- Custom macOS Sequoia-style application icon (`Resources/AppIcon.icns`) following Apple Human Interface Guidelines.
- Open-source repository documentation (`LICENSE`, `CONTRIBUTING.md`, `SECURITY.md`, English `README.md`), issue/PR templates, and automated GitHub release workflow.

## [0.1.0] - 2026-11-08

### Added
- Native Swift/AppKit still-photo viewer for macOS 15.0+ (`x86_64` and `arm64` Universal binary).
- CPU-only image decoding via `CImageDecoder`: `stb_image` (JPEG, PNG, BMP, TGA), `libwebp` (WebP), and `libavif` + `libaom` (AVIF).
- EXIF orientation (JPEG/WebP) and AVIF transform (crop, rotation, mirror) support.
- Natural folder browsing (`←` / `→`, `Space`), drag-and-drop, and Finder "Open With" support.
- Pixel-accurate click-to-100% detail inspection with Retina scaling and bounded mouse panning.
- Optional 220 ms cross-dissolve transition (`⌘D`), respecting macOS Reduce Motion.
- Standalone test suite (`make test`), AddressSanitizer support, and bundle verification (`make verify`).
