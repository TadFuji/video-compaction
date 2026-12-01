# VideoCompactor Architecture & Developer Guide

## Overview

`VideoCompactor` is a macOS 14+ native SwiftUI application and CLI tool backed by a pure Swift library (`VideoCompactorCore`) that wraps Homebrew `ffmpeg` / `ffprobe` and `libvmaf` to achieve minimum possible file size while preserving display dimensions, frame rate, and perceptual quality.

## Directory Structure

- `Package.swift`: SwiftPM manifest (`macOS(.v14)`). Defines `VideoCompactorCore` library, `VideoCompactorApp` GUI executable, `video-compactor` CLI executable, and `VideoCompactorCoreTests`.
- `Sources/VideoCompactorCore/`
  - `Models/`
    - `MediaInfo.swift`: Parsed `ffprobe` metadata including `codedWidth/Height`, `rotation`, `displayWidth/Height`, `avgFrameRate`, `isVFR`, `frameCount`, `colorInfo`, `audio`.
    - `CompressionSettings.swift`: `TargetProfile` (`snsUniversal`, `youtubeAV1`, `appleHEVC`), `SpeedPreset` (`ultraPrecise`, `balanced`, `fast`), `QualityTarget` (`visuallyLossless`, `archival`, `highCompression`), `AudioMode` (`transparentCompress`, `copyOriginal`), `OutputDestinationMode`.
    - `CompressionJob.swift`: Job state machine (`JobPhase`), `SearchStepRecord`, `VerificationResult`, `CompressionJob`.
  - `Services/`
    - `AsyncSemaphore.swift`: Swift actor-based concurrency limiter used by the UI queue to bound simultaneous `ffprobe` invocations when large directories are dropped.
    - `CLIConfigParser.swift`: Pure Swift command-line option parser (`--profile`, `--speed`, `--quality`, `--audio`, `--output-dir`, `--json`, `--version`, `--help`).
    - `ToolLocator.swift`: Resolves `ffmpeg`, `ffprobe`, and `/opt/homebrew/share/libvmaf/model` even when launched from Finder (without shell `PATH`). Selects `vmaf_4k_v0.6.1.json` for `>=2560px` and `vmaf_v0.6.1neg.json` otherwise, and escapes special characters for `-lavfi`.
    - `ProcessRunner.swift`: Async `Process` wrapper with line-buffered stdout streaming (`-progress pipe:1`) and `ProcessCancellationBox` for graceful `SIGTERM` → `SIGKILL` cancellation.
    - `MediaProbeService.swift`: Parses `ffprobe -print_format json -show_format -show_streams` output, including `side_data_list.rotation` / `tags.rotate`.
    - `OutputPathResolver.swift`: Non-destructive output naming (`<name>_compact.mp4`, `<name>_compact_2.mp4`, ...).
    - `FFmpegCommandBuilder.swift`: Pure command construction for lossless sample extraction, candidate test encodes, final pass encode, VMAF scoring, and audio codec selection (`aac_at`, `libopus`, or `-c:a copy`).
    - `VMAFParser.swift`: Parses `libvmaf` JSON logs (`pooled_metrics.vmaf` or frame fallback).
    - `VMAFSearchEngine.swift`: Extracts lossless reference sample segments (`libx264 -crf 0 -preset ultrafast`) to prevent VFR/timestamp drift, then performs binary search over the profile's CRF range to maximize CRF while meeting both `targetMeanVMAF` and `targetMinSegmentVMAF`.
    - `CompressionEngine.swift`: Orchestrates probe → VMAF search → final encode (`-fps_mode passthrough`) → output verification (display dimensions, FPS, frame count, final VMAF) → size-regression guard → non-destructive move to final destination.
    - `FrameComparisonService.swift`: Extracts matched-timestamp PNG pairs for the visual comparison sheet (cleaning up temporary directories on failure).
- `Sources/VideoCompactorApp/`
  - `VideoCompactorApp.swift`: `@main` SwiftUI app with `NSApplicationDelegateAdaptor` (`CFBundleDocumentTypes` / Finder "Open With" support), keyboard shortcuts (`⌘O`, `⌘R`, `⌘.`, `⌘K`), and `AppViewModel.swift` (`@MainActor @Observable` + `UserDefaults` persistence).
  - `Views/`: `ContentView`, `DropZoneView`, `JobRowView`, `SettingsPanelView`, `JobDetailView`, `CompareSheetView`, `Formatters`.
- `Sources/VideoCompactorCLI/`
  - `main.swift`: Async CLI entry point supporting batch inputs, stderr phase progress, and `--json` machine-readable output.
- `scripts/`
  - `generate_icon.swift`: Generates `AppIcon.icns` and optional 512x512 PNG (`--png`) using native `AppKit` + `iconutil`.
  - `build_app.sh`: Builds release GUI and CLI binaries, assembles `dist/VideoCompactor.app` (including `CFBundleDocumentTypes` in `Info.plist`) and `dist/video-compactor`, and applies ad-hoc `codesign`.
  - `benchmark.sh`: Generates a reproducible 1080p 30fps 6s test video and measures all three profiles (`sns`, `av1`, `hevc`) via `dist/video-compactor --json`.
- `.github/`
  - `workflows/ci.yml`: Runs `swift test`, `./scripts/build_app.sh`, `codesign --verify`, and CLI smoke tests on `macos-15`.
  - `workflows/release.yml`: Packages `VideoCompactor-<tag>-macos-arm64.zip` + `SHA256SUMS.txt` on `v*` tags.
- `Tests/VideoCompactorCoreTests/`
  - `UnitTests.swift` and `IntegrationTests.swift`.

## Key Design Decisions

1. **No Scaling / No Cropping / Passthrough Timing**: `FFmpegCommandBuilder` never injects `scale` or `crop` filters and enforces `-fps_mode passthrough`. Odd coded dimensions fail explicitly across all profiles (`yuv420p` / `yuv420p10le`) rather than silently cropping.
2. **Lossless Reference Clips for VMAF Search**: Extracting candidate segments into lossless `libx264 -crf 0` reference clips guarantees frame-accurate alignment during `libvmaf` evaluation, even for VFR or B-frame-heavy sources.
3. **Platform-Aware Defaults**: Because X and Facebook reject AV1/Opus and often reject HEVC uploads, `snsUniversal` (`libx264` High + `aac_at` + `+faststart`) is the default profile while `youtubeAV1` and `appleHEVC` remain one click away with explicit warnings.
4. **Non-Destructive Guarantee & Size Regression Guard**: Output is always written to a temporary working directory first and discarded as `.alreadyOptimal` if `compressedSize >= originalSize`.

## Build & Test Commands

```bash
# Run unit and real-video integration tests
make test

# Build release .app bundle and CLI (outputs to dist/)
make app

# Verify code signature and CLI
codesign --verify --verbose dist/VideoCompactor.app
./dist/video-compactor --version

# Run reproducible 1080p benchmark across all 3 profiles
make bench
```

## Known Constraints

- Requires Homebrew `ffmpeg` / `ffprobe` installed at `/opt/homebrew/bin` (or `/usr/local/bin` / `PATH`) with `libx264`, `libx265`, `libsvtav1`, `libopus`, `aac_at`, and `libvmaf` enabled.
- `dist/VideoCompactor.app` is ad-hoc signed for local execution (`codesign --sign -`), not notarized for third-party Gatekeeper distribution.
