# Contributing to VideoCompactor

Thank you for your interest in contributing to **VideoCompactor**!

## Prerequisites

- macOS 14.0+ (Apple Silicon recommended)
- Xcode 15.4+ or Xcode Command Line Tools (`Swift 5.10+`)
- Homebrew `ffmpeg` with `libx264`, `libx265`, `libsvtav1`, `libopus`, `aac_at`, and `libvmaf`:

```bash
brew install ffmpeg
```

## Development Workflow

```bash
# Run unit and real-video integration tests
make test

# Build debug GUI app, CLI, and core library
make build

# Build release VideoCompactor.app and video-compactor CLI in dist/
make app

# Run reproducible 1080p benchmark across all 3 profiles
make bench
```

## Core Invariants (Must Not Be Broken)

Any pull request modifying `VideoCompactorCore` must preserve these guarantees:

1. **No Resolution / Aspect Ratio Changes**: Never inject `scale` or `crop` filters into `FFmpegCommandBuilder`. Verify display dimensions match (`displayWidth == orig.displayWidth && displayHeight == orig.displayHeight`).
2. **No Frame Rate Reduction**: Keep `-fps_mode passthrough` on final encodes and verify FPS / frame count parity.
3. **Non-Destructive Output**: Never overwrite or delete the user's original file. Always write to a temporary directory first, verify output invariants and size reduction, and discard output as `.alreadyOptimal` if `compressedSize >= originalSize`.
4. **Filter Graph Safety**: Any path interpolated into `-lavfi` must be escaped through `ToolLocator.escapeFilterValue(_:)`.

## Pull Request Checklist

- [ ] `swift test` passes with zero failures (including `IntegrationTests`).
- [ ] `./scripts/build_app.sh` succeeds and `codesign --verify --verbose dist/VideoCompactor.app` passes.
- [ ] New pure logic in `VideoCompactorCore` has corresponding `UnitTests`.
- [ ] `README.md` / `README.en.md` / `ARCHITECTURE.md` / `CHANGELOG.md` are updated when user-facing behavior changes.
