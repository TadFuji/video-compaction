# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-01

### Added
- **VideoCompactorCore**: Pure Swift engine wrapping Homebrew `ffmpeg`, `ffprobe`, and `libvmaf`.
  - Lossless reference segment extraction (`libx264 -crf 0`) to eliminate VFR and timestamp drift during VMAF evaluation.
  - Binary search across profile-specific CRF ranges targeting both overall mean VMAF and worst segment mean VMAF.
  - Strict invariant enforcement: zero scaling/cropping, `-fps_mode passthrough`, display rotation metadata awareness (`side_data_list` / `tags.rotate`), color primaries/transfer/space preservation, and odd-dimension preflight validation.
  - Three profiles: `snsUniversal` (H.264 High + AAC), `youtubeAV1` (AV1 10-bit + Opus), and `appleHEVC` (HEVC 10-bit + AAC).
  - Non-destructive output naming (`_compact.mp4`, `_compact_2.mp4`, ...) and size-regression guard (`.alreadyOptimal`).
  - `AsyncSemaphore` concurrency limiting for eager metadata probing.
- **VideoCompactorApp**: Native macOS 14+ SwiftUI application with drag-and-drop, Finder "Open With" (`CFBundleDocumentTypes`), keyboard shortcuts (`⌘O`, `⌘R`, `⌘.`, `⌘K`), live VMAF search trace, and 1x/2x/4x split-slider frame comparison sheet.
- **video-compactor CLI**: Scriptable command-line interface with `--profile`, `--speed`, `--quality`, `--audio`, `--output-dir`, and `--json` output.
- **Tooling & Automation**: `Makefile`, reproducible benchmark script (`scripts/benchmark.sh`), `.app` + CLI release packager (`scripts/build_app.sh`), and GitHub Actions CI/Release workflows.
