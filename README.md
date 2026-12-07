# Clearpane

A lightweight, native Swift/AppKit still-photo viewer for **macOS 15.0+** (including 15.8), built as a Universal binary for both **Intel (`x86_64`)** and **Apple Silicon (`arm64`)** Macs.

## Screenshots

### Viewer & Customizable Info Overlay
![Clearpane main viewer showing an AVIF photo with the top-left Info Overlay and bottom toolbar](docs/screenshots/viewer.png)

### Detail Zoom (200%) with Floating HUD & Interactive Minimap
![Clearpane zoomed in at 200% showing full-resolution detail, the floating zoom HUD, and the interactive minimap](docs/screenshots/zoom.png)

### Settings (General & Info Overlay)
| General | Info Overlay |
| :---: | :---: |
| ![Clearpane Settings General tab](docs/screenshots/settings-general.png) | ![Clearpane Settings Info Overlay tab](docs/screenshots/settings-overlay.png) |

## Project Idea & Philosophy

Most macOS image viewers rely on Apple's `ImageIO` / `CGImageSource` / Quick Look / GPU-accelerated decoding pipelines. On older Intel Macs (including systems running OpenCore Legacy Patcher or affected by legacy GPU driver quirks), or when you simply want a minimal, predictable, zero-bloat viewer for inspecting still photos, system decoders can introduce unexpected driver issues, heavy background services, or opaque caching.

**Clearpane** takes a focused, self-contained approach:

- **100% CPU-side image decoding** using pinned, checksum-verified open-source C codecs (`stb_image` for JPEG/PNG/BMP/TGA, `libwebp` for WebP, and `libavif` + `libaom` for AVIF).
- **No `ImageIO`, `CGImageSource`, `NSImage(contentsOf:)`, Quick Look, Core Image, Metal, or VideoToolbox** in the decoding path.
- **Non-layer-backed AppKit rendering** (`NSView` + CoreGraphics bitmap contexts) with no continuous animation loop and no unbounded image cache.
- **Pixel-accurate 100% inspection** where one source pixel maps to exactly one physical backing display pixel (including Retina and external monitors), decoded on demand and released immediately when zooming out or navigating.

> [!NOTE]
> While all image decoding and resizing happen on the CPU, macOS `WindowServer` still composites the application window on screen. Clearpane may help work around system decoder or GPU-decoding issues on legacy hardware, but it cannot guarantee a fix for every OpenCore Legacy Patcher or graphics driver issue.

## Features

- **Supported Formats:** Static **JPEG** (`.jpg`, `.jpeg`, `.jfif`), **PNG** (`.png`), **WebP** (`.webp`), **AVIF** (`.avif`), plus **BMP** (`.bmp`) and **TGA** (`.tga`), including 10/12/16-bit depth.
- **Color Management & HDR Support:** Honors embedded ICC profiles (JPEG, PNG `iCCP`, WebP `ICCP`, AVIF) and CICP tags (PNG `cICP`, AVIF `nclx`), plus ISO 21496-1 / Ultra HDR gain maps in JPEG and AVIF. Displays true Extended Dynamic Range (EDR) on HDR screens (configurable in Settings) and tone-maps cleanly to SDR displays.
- **Accurate Geometry:** Applies EXIF orientation (JPEG & WebP) and AVIF container transforms (crop, rotation, mirror) before display.
- **Natural Folder Browsing & Preloading:** Open one photo via `⌘O`, drag-and-drop, Finder **Open With → Clearpane**, or CLI; browse all supported images in the same folder in natural sort order (`photo2` before `photo10`) with configurable ahead-preloading (`0–10` photos).
- **Detail Inspection & Cursor Zoom:** Click anywhere on a photo to zoom to your configured target zoom (`100%–800%`) anchored at the clicked pixel, or hold `⌘` and scroll to zoom smoothly at the cursor. Includes a floating zoom HUD, an interactive minimap, and bounded mouse panning.
- **Lightroom-Style Info Overlay:** Toggle a translucent top-left HUD (`I` or `⌘I`) displaying up to 3 customizable fields (file name, dimensions, file size, date taken, camera, lens, exposure summary, shutter speed, aperture, ISO, focal length) parsed directly in Swift without `ImageIO`.
- **Configurable Transitions:** Choose **None**, **Fade** (220 ms cross-dissolve), **Slide Left / Right**, or **Slide Up / Down** in Settings. Automatically disabled when macOS **Reduce Motion** is enabled.
- **Clipboard & Finder Integration:** Copy the displayed image (`⌘C` / context menu) and reveal the active file in Finder (`⇧⌘R` / toolbar / context menu).
- **Full-Screen Toolbar Auto-Hide:** Optional full-screen mode that reveals the bottom toolbar on mouse movement and keeps it hidden during arrow-key browsing.
- **Multi-Language UI:** Localized across 8 languages (`EN`, `DE`, `FR`, `ES`, `PL`, `LT`, `NL`, `UA`), following macOS system language or overridden in Settings.
- **Zero External Runtime Dependencies:** Universal `.app` bundle links only macOS system frameworks (`/System/Library/*`, `/usr/lib/*`)—no Homebrew or Swift runtime installation required on user machines.

## Controls

| Action | Shortcut / Gesture |
| --- | --- |
| Open photo | `⌘O` or toolbar folder button (or drag & drop) |
| Reveal in Finder | `⇧⌘R`, toolbar button, or context menu |
| Copy image to clipboard | `⌘C`, Edit menu, or context menu |
| Previous / Next photo | `←` / `→` or toolbar arrows (`Space` advances forward) |
| Zoom at cursor | Single click on photo, or `⌘` + scroll wheel |
| Zoom In / Out / Fit / 100% / Default | `⌘+` (`+`) / `⌘-` (`-`) / `⌘0` (`0`, `Esc`) / `⌘1` / `⌘2` |
| Pan while zoomed | Click and drag photo or drag inside minimap |
| Toggle Info Overlay | `I`, `⌘I`, toolbar info button, or context menu |
| Toggle Full Screen | `⌃⌘F`, double-click photo, or full-screen button (`Esc` exits after returning to fit) |
| Toggle Fade transition | `⌘D` (or configure transition in Settings) |
| Settings | `⌘,` or toolbar gear button |

## Building from Source

### Prerequisites

- **macOS 15.0+**
- **Xcode Command Line Tools** with Swift 6+ (`xcode-select --install`)
- **`python3`** or **CMake 3.22+**

Only the first build requires internet access to download pinned, SHA-256-verified C codec sources (and local CMake/NASM into `.tools/` if not already installed). Subsequent builds use the local cache.

### Commands

```sh
make build                   # Release .app for the host Mac architecture
make debug                   # Debug .app for the host Mac architecture
make run                     # Launch dist/Clearpane.app
make run IMAGE="/path/to/photo.avif"
make test                    # Run standalone decoder, transform, and viewport checks
make universal               # Build and verify Universal (x86_64 + arm64) dist/Clearpane.app
make verify                  # Inspect Info.plist, signature, deployment target, and links
make clean                   # Remove .build* and dist (preserves .deps and .cache)
```

Output bundle: **`dist/Clearpane.app`**.

> [!IMPORTANT]
> Local builds are ad-hoc signed (`codesign --force --sign -`). Official GitHub release builds are Developer ID signed and notarized by Apple.

## Architecture & Limits

```text
Sources/Clearpane/        Main-actor AppKit UI, window, toolbar, and serial loading coordinator
Sources/ViewerCore/       Folder indexing, error handling, CPU bitmap preparation, viewport math
Sources/CImageDecoder/    C boundary (RGBA8 premultiplied) and vendored stb_image.h
Tests/ViewerCoreTests/    Standalone Swift test runner + real format & transform fixtures
Resources/                macOS app bundle Info.plist and AppIcon.icns
scripts/                  Pinned dependency builder, universal build, test, and bundle verification
AGENTS.md                 Contributor & coding-agent architectural contract
```

### Current Scope & Limitations

- **Still images only:** HEIC, TIFF, RAW, GIF, and animated WebP/AVIF playback are out of scope (animated WebP/AVIF files may be rejected).
- **Color space & HDR:** Supports sRGB, Display P3, Rec. 2020, BT.2100 PQ/HLG, embedded ICC profiles, and ISO 21496-1 / Ultra HDR gain maps. Untagged images without an ICC profile or CICP tag default to sRGB.
- **Safety limits:** Maximum file size is **128 MiB**, maximum decoded area is **64 megapixels**, and maximum single dimension is **32,768 px**. Decoding very large images (especially AVIF) can still temporarily use several hundred MiB to over 1 GiB of RAM.
- **Folder snapshot:** The folder file list is captured when opening a file; reopen a file to pick up newly added files.

## Third-Party Code

See [THIRD_PARTY.md](THIRD_PARTY.md) for exact pinned versions, SHA-256 checksums, and licenses of `stb_image`, `libwebp`, `libavif`, `libaom`, CMake, and NASM. All required third-party license and patent notices are bundled inside `Clearpane.app/Contents/Resources/Licenses/`.

## Contributing, Changelog & Security

- See [CHANGELOG.md](CHANGELOG.md) and [GitHub Releases](https://github.com/Jonuco/Clearpane/releases) for release history and downloads.
- Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) before opening a pull request.
- To report a security issue or crash on a malformed image, please see [SECURITY.md](SECURITY.md).

## License

Clearpane is released under the [MIT License](LICENSE).
