# Validation record

Environment: Intel x86_64, macOS 15.8.2 (24H232), Swift 6.2.3, macOS 15.4 SDK.
Detected GPUs: Intel HD Graphics 530 and AMD Radeon Pro 455.

The local Command Line Tools installation contains duplicate SwiftBridging module
maps and stale Swift 5 private PackageDescription interfaces beside Swift 6 public
interfaces. scripts/environment.sh works around these using a local VFS overlay;
no system files were modified. Tests use a standalone Swift executable because
this installation also lacks complete XCTest/Swift Testing modules.

## Automated checks

- `make test`: all 10 checks passed, including actual JPEG, PNG, WebP and AVIF
  pixels, alpha, eight JPEG orientations, WebP EXIF, AVIF rotation/mirror/crop,
  display resizing, malformed input, file limits and natural folder navigation.
- `./scripts/test.sh --sanitize=address`: all 10 checks passed. The C bridge and
  Swift code are instrumented; the static third-party libraries are not.
- The synthetic fixtures were generated locally, not downloaded photographs.

## Runtime and outstanding acceptance

The Intel app process launched. `make run IMAGE=".../sample.avif"` returned
success outside the agent sandbox; sandboxed LaunchServices initially returned
kLSNoExecutableErr despite a valid executable. A sample showed the main thread processing the
AppKit run loop and a separate Binoculars.CPUDecoder queue doing software AVIF
decoding. GUI automation timed out during initial application discovery, so no
claim is made that the complete manual acceptance checklist was executed.

ARM is cross-compiled and checked with lipo; it has not been executed on an
Apple Silicon machine. OpenCore-specific image correctness, color appearance,
full-screen behavior and transition appearance still need direct visual review
using docs/MANUAL_TESTS.md. HDR/ICC accuracy is outside this initial SDR version.

## Final optimized build

- Both CPU codecs use Release optimization. AOM enables SSE/AVX on x86_64 and
  NEON on arm64, with runtime CPU feature dispatch. These are CPU instructions.
- After the optimization, all 10 checks passed again in normal and ASan modes.
- `make universal` passed: x86_64 + arm64, minimum OS 15.0, SDK 15.4, ad-hoc
  signature verified; every dynamic dependency is under /usr/lib or
  /System/Library. App bundle size is approximately 6.1 MiB.
- NASM-produced x86 object files generate linker notices about missing platform
  metadata. The linker assumes macOS; final executable deployment metadata is
  explicitly verified for each architecture.
- One synthetic 2048x1536 AVIF decode in the standalone C smoke tool took 0.44 s
  with the initial generic/MinSizeRel codecs and 0.29 s with the final
  SIMD/Release codecs. These are single wall-clock observations, not a general
  performance guarantee. No real-photo performance figures are published.

The app may already be running an earlier in-memory executable from acceptance
attempts. Quit and launch the final bundle again before evaluating its speed.

## 100% detail inspection update

- `make test` and `./scripts/test.sh --sanitize=address`: 14/14 checks passed.
  New checks verify a one-pixel detail in a 5000 px BMP survives full-resolution
  loading beyond the display-preview cap, Retina pixel mapping, anchoring,
  bounded panning, fit reset and resize/screen-scale center preservation.
- `make universal` passed after the final drawing-clip fix, including bundle,
  ad-hoc signature, both architectures, macOS 15.0 deployment and system-only
  dynamic dependencies. No codec libraries or CPU/GPU paths changed.
- Native UI checked on Intel/macOS 15.8.2 using a separate QA app and a synthetic
  4000x3000 grid. Clicking switched to 100%, full-detail loading completed, drag
  moved the image without toggling fit, and Esc returned to fit.
- Visual testing found oversized images could draw behind the toolbar. An
  explicit canvas clip fixed it; the final zoomed screenshot confirmed the
  toolbar and title bar remain separate from the image.
- Full-screen toolbar action, zoom inside full screen, Esc-to-fit while staying
  full screen, and a second Esc to exit full screen were verified in the UI.
- Cross-screen movement and pan-edge bounds have automated geometry coverage;
  they were not additionally exercised on multiple physical displays. ARM
  remains cross-compiled, not runtime-tested. Full manual-checklist completion
  and OpenCore compatibility across real photo collections are not implied.
