<div align="center">
  <img src="docs/assets/icon.png" width="96" height="96" alt="VideoCompactor Icon" />
  <h1>VideoCompactor</h1>
  <p><strong>A native macOS app &amp; CLI that shrinks video files to the limit without sacrificing visual quality, frame rate, or framing.</strong></p>

  <p>
    <a href="https://github.com/TadFuji/video-compaction/actions/workflows/ci.yml"><img src="https://github.com/TadFuji/video-compaction/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://github.com/TadFuji/video-compaction/releases"><img src="https://img.shields.io/github/v/release/TadFuji/video-compaction?display_name=tag" alt="Release" /></a>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.10+" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
  </p>

  <p>
    <a href="README.md">日本語</a> | <strong>English</strong>
  </p>
</div>

---

<p align="center">
  <img src="docs/assets/app-main.png" alt="VideoCompactor macOS App Screenshot" width="880" />
</p>

## Why VideoCompactor?

Re-encoding already-compressed video with mathematically lossless settings almost always **inflates** the file size several-fold.

**VideoCompactor** solves this by running a **VMAF-guided binary search** for each video—automatically probing multiple segments of your footage to find the highest CRF (smallest size) that stays above perceptual invisibility thresholds.

- **Perceptually Lossless**: Targets **Mean VMAF >= 97.0** and **Worst-Segment Mean VMAF >= 95.5** by default.
- **Zero Cropping or Scaling**: Never injects `scale` or `crop` filters. Correctly interprets `displaymatrix` rotation metadata and validates display dimensions after encoding.
- **Exact Frame Rate Preservation**: Enforces `-fps_mode passthrough` on final encodes for both CFR and VFR sources, then verifies FPS and frame-count parity.
- **Non-Destructive + Size-Regression Guard**: Originals are never overwritten or deleted. If an output file ends up equal to or larger than the source, it is discarded and reported as *Already Optimal*.

---

## How the Pipeline Works

```mermaid
flowchart LR
    A["Input Video<br/>(ffprobe analysis)"] --> B["Lossless Reference Clips<br/>(Prevents VFR drift)"]
    B --> C["VMAF Binary Search<br/>(Up to 6 iterations)"]
    C --> D["Final Encode<br/>(-fps_mode passthrough)"]
    D --> E["Strict Verification<br/>(Dims, FPS, Frames, VMAF)"]
    E --> F{"Smaller than source?"}
    F -- Yes --> G["Non-Destructive Move<br/>(name_compact.mp4)"]
    F -- No --> H["Discard Temp Output<br/>(Already Optimal)"]
```

1. **Frame-Accurate VMAF Evaluation**: Candidate segments are extracted into lossless `libx264 -crf 0` reference clips prior to `libvmaf` scoring, ensuring 100% reproducible frame alignment even on VFR or B-frame-heavy inputs.
2. **Strict Model Selection**: Uses `vmaf_v0.6.1neg.json` (negating psychovisual score inflation) for up to 1080p, and `vmaf_4k_v0.6.1.json` for `>=2560px` sources.

---

## Reproducible Benchmark (Apple M5)

Measured directly on local hardware using [`scripts/benchmark.sh`](scripts/benchmark.sh):

- **Hardware / OS**: Apple M5 (10 cores) / macOS 27.2.1 / FFmpeg 9.1
- **Test Source**: `1920x1080 @ 30 fps`, 6s (`testsrc2` CRF 6 + 48kHz mono PCM audio, **26.02 MB**)
- **Settings**: `--speed balanced --quality lossless` (Mean VMAF >= 97.0 target)

| Profile | Original | Compressed | Savings | Chosen CRF | Mean VMAF | Min VMAF | Resolution &amp; FPS | Time |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: |
| **SNS Universal (H.264 + AAC)** | 26.02 MB | **7.05 MB** | **-72.9%** | 22 | 97.38 | 94.85 | 1920x1080 @ 30fps (Exact Match) | 30.8s |
| **YouTube / Archive (AV1 + Opus)** | 26.02 MB | **6.00 MB** | **-76.9%** | 27 | 97.63 | 95.78 | 1920x1080 @ 30fps (Exact Match) | 50.1s |
| **YouTube / Apple (HEVC + AAC)** | 26.02 MB | **9.08 MB** | **-65.1%** | 18 | 98.68 | 96.44 | 1920x1080 @ 30fps (Exact Match) | 60.1s |

Reproduce on your own Mac:

```bash
make bench
```

---

## Requirements & Installation

### Prerequisites
- **OS**: macOS 14.0 (Sonoma) or later (Apple Silicon recommended)
- **Toolchain**: Xcode or Xcode Command Line Tools (`Swift 5.10+`, install via `xcode-select --install`)
- **FFmpeg**: Homebrew `ffmpeg` with `libx264`, `libx265`, `libsvtav1`, `libvmaf`, `libopus`, and `aac_at`

```bash
brew install ffmpeg
```

### Build from Source

```bash
git clone https://github.com/TadFuji/video-compaction.git
cd video-compaction
make app
open dist/VideoCompactor.app
```

Prebuilt release archives are also published under [Releases](https://github.com/TadFuji/video-compaction/releases). Because they are ad-hoc signed, on macOS 15+ you may need to attempt opening once and then allow it in **System Settings → Privacy & Security → Open Anyway** (or run `xattr -dr com.apple.quarantine` on the extracted folder, or build locally with `make app`).

---

## Usage

### 1. macOS GUI (`VideoCompactor.app`)
- Drag and drop videos or folders into the drop zone (also supports Finder **Open With**, Dock drop, and `⌘O`).
- Pick a target profile, speed preset, VMAF quality target, audio mode, and output destination.
- Press **Start Compression (`⌘R`)** (`⌘.` to cancel safely, `⌘K` to clear finished items).
- Click **Compare Frames** after completion to inspect before/after frames with a split slider at `1x / 2x / 4x` zoom.

### 2. CLI (`video-compactor`)

```bash
# Default (SNS Universal H.264 / Ultra Precise / Visually Lossless)
./dist/video-compactor input.mov

# AV1 extreme compression to a custom directory with JSON output
./dist/video-compactor --profile av1 --speed balanced --quality lossless --output-dir ./out --json video1.mov video2.mp4
```

<details>
<summary>CLI Options &amp; JSON Output Example</summary>

| Flag | Values | Default | Description |
| :--- | :--- | :--- | :--- |
| `-p`, `--profile` | `sns`, `av1`, `hevc` | `sns` | Target output codec/container profile |
| `-s`, `--speed` | `ultra`, `balanced`, `fast` | `ultra` | Speed vs. compression efficiency preset |
| `-q`, `--quality` | `lossless`, `archival`, `high` | `lossless` | VMAF target (97.0+ / 98.5+ / 95.0+) |
| `-a`, `--audio` | `compress`, `copy` | `compress` | Transparent AAC/Opus compression or stream copy |
| `-o`, `--output-dir` | `<dir>` | Source folder | Custom destination directory |
| `--json` | - | `false` | Emit structured JSON results to stdout |
| `--version` | - | - | Print version |
| `-h`, `--help` | - | - | Print help |

```json
[
  {
    "avgFPS" : 30,
    "chosenCRF" : 22,
    "compressedBytes" : 7054994,
    "displayHeight" : 1080,
    "displayWidth" : 1920,
    "elapsedSeconds" : 30.8,
    "fpsMatches" : true,
    "frameCountMatches" : true,
    "meanVMAF" : 97.38,
    "minVMAF" : 94.85,
    "originalBytes" : 26015652,
    "outputPath" : "/path/to/sample_compact.mp4",
    "profile" : "snsUniversal",
    "qualityTarget" : "visuallyLossless",
    "resolutionMatches" : true,
    "savingsPercent" : 72.88,
    "sourcePath" : "/path/to/sample.mov",
    "speedPreset" : "balanced",
    "status" : "completed"
  }
]
```

</details>

---

## Profiles & Social Platform Compatibility

| Profile | Format | X (Twitter) | Facebook | YouTube | Notes |
| :--- | :--- | :---: | :---: | :---: | :--- |
| **SNS Universal (Default)** | MP4 (H.264 High + AAC) | Supported | Supported | Supported | Broadest platform compatibility |
| **YouTube / Archive (AV1)** | MP4 (AV1 10-bit + Opus) | Unsupported | Not Recommended | Supported | Smallest possible file size |
| **YouTube / Apple (HEVC)** | MP4 (HEVC 10-bit + AAC) | Partial / Rejected | Limited | Supported | Best for macOS/iOS &amp; HDR preservation |

> **Note**: Compatibility refers to **container and codec ingestion support**. Platform-specific resolution, duration, file-size, and HDR limits still apply.

---

## Testing, Architecture & Governance

- Run unit and real-video integration tests: `make test` (`swift test`)
- Architecture & Design: [ARCHITECTURE.md](ARCHITECTURE.md)
- Changelog: [CHANGELOG.md](CHANGELOG.md)
- Contributing: [CONTRIBUTING.md](CONTRIBUTING.md)
- Security Policy: [SECURITY.md](SECURITY.md)
- Code of Conduct: [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)

## License

[MIT License](LICENSE) — invokes external `ffmpeg` / `ffprobe` binaries via `Process` without linking GPL libraries.
