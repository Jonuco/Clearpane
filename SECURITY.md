# Security Policy

## Supported Versions

Binoculars targets **macOS 15.0 and later** (`x86_64` and `arm64`). Security fixes are applied to the latest release on the `main` branch.

## Built-in Safety Boundaries

Because Binoculars decodes untrusted image files using C codecs (`stb_image`, `libwebp`, `libavif`, `libaom`), it enforces strict input and allocation limits:

- Maximum input file size: **128 MiB**
- Maximum decoded image area: **64 megapixels**
- Maximum single dimension: **32,768 px**
- All C decoder return values and integer arithmetic are checked before buffer allocation.

## Reporting a Vulnerability

If you discover a memory safety issue, crash on a malformed image, or other security vulnerability:

1. **Do not** open a public GitHub issue with exploit details or crasher files.
2. Use GitHub's **Private Vulnerability Reporting** ("Report a vulnerability" under the repository's **Security** tab), or contact the maintainers privately.
3. Please include:
   - Steps to reproduce or a minimal sample file (if applicable)
   - macOS version and CPU architecture (`x86_64` or `arm64`)
   - Relevant crash log or AddressSanitizer output (`./scripts/test.sh --sanitize=address`)

We will acknowledge reports promptly and work on a fix before public disclosure.
