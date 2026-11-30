# Contributing to Binoculars

Thank you for your interest in contributing to Binoculars!

## Project Scope & Design Principles

Binoculars is intentionally focused: a small, native Swift/AppKit still-photo viewer for macOS 15.0+ (Intel `x86_64` and Apple Silicon `arm64`) that decodes images strictly on the CPU using vendored/pinned open-source C codecs (`stb_image`, `libwebp`, `libavif`, `libaom`).

Before proposing or implementing changes, please read [AGENTS.md](AGENTS.md) for the full architectural contract, rendering constraints, and verification requirements. Key rules include:

- **CPU-only decoding:** Never introduce `ImageIO`/`CGImageSource`, `NSImage(contentsOf:)`, Quick Look, VideoToolbox, Core Image, Metal, or WebKit for image decoding.
- **No Homebrew linking:** Dependencies must be built reproducibly via `scripts/deps.sh` with pinned versions and SHA-256 checksums.
- **Non-layer-backed canvas:** Keep `PhotoCanvas` non-layer-backed with CoreGraphics bitmap presentation.
- **Memory & input safety:** Respect size/dimension limits (128 MiB, 64 MP, 32768 px), check integer arithmetic and every codec return value, and avoid unbounded caches.

## Local Development Setup

### Prerequisites

- macOS 15.0+
- Xcode Command Line Tools with Swift 6+ (`xcode-select --install`)
- `python3` or CMake 3.22+ (the first dependency build downloads pinned C sources and build tools into `.cache` / `.tools` / `.deps`)

### Common Commands

```sh
make test                    # Run standalone Swift unit & decoder tests
make debug                   # Build debug app for host architecture
make build                   # Build release app for host architecture
make run                     # Launch dist/Binoculars.app
make run IMAGE="/path/to/photo.avif"
make universal               # Build and verify universal (x86_64 + arm64) .app
make verify                  # Inspect bundle, signature, deployment target, and links
make clean                   # Remove .build* and dist (keeps .deps/.cache)
```

## Verification Before Opening a Pull Request

1. Run `make test` and ensure all checks pass.
2. Run `make universal` and `make verify` to confirm both `x86_64` and `arm64` build cleanly and link only system frameworks (`/System/Library/*`, `/usr/lib/*`).
3. If you modified C code in `Sources/CImageDecoder/`, also run AddressSanitizer tests:
   ```sh
   ./scripts/test.sh --sanitize=address
   ```
4. If you changed UI behavior, follow the checklist in [docs/MANUAL_TESTS.md](docs/MANUAL_TESTS.md) and note which checks you ran in your PR description.
5. Keep [README.md](README.md) and [THIRD_PARTY.md](THIRD_PARTY.md) accurate if you change codecs, formats, or limits.

## Pull Request Process

- Keep PRs focused and small.
- Describe *what* changed, *why*, and *how* it was verified.
- Never commit `.cache/`, `.tools/`, `.deps/`, `.build*`, `dist/`, or any local secrets/certificates.
