#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

SPEED="${1:-balanced}"
QUALITY="${2:-lossless}"

CLI_BIN="$ROOT_DIR/dist/video-compactor"
if [ ! -x "$CLI_BIN" ]; then
    echo "Building release CLI binary..." >&2
    "$ROOT_DIR/scripts/build_app.sh" >&2
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/VideoCompactorBench.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

SAMPLE_VIDEO="$WORK_DIR/benchmark_1080p30_6s.mov"

echo "Generating reproducible 1080p 30fps 6s high-bitrate test source..." >&2
ffmpeg -y -nostdin -hide_banner -loglevel error \
    -f lavfi -i "testsrc2=size=1920x1080:rate=30:duration=6" \
    -f lavfi -i "sine=frequency=440:sample_rate=48000:duration=6" \
    -c:v libx264 -preset ultrafast -crf 6 -pix_fmt yuv420p \
    -c:a pcm_s16le \
    "$SAMPLE_VIDEO"

OUT_DIR="$WORK_DIR/out"
mkdir -p "$OUT_DIR"

RESULTS_JSON="$WORK_DIR/results.jsonl"
: > "$RESULTS_JSON"

for PROFILE in sns av1 hevc; do
    echo "Running benchmark: profile=$PROFILE speed=$SPEED quality=$QUALITY..." >&2
    PROF_OUT="$OUT_DIR/$PROFILE"
    mkdir -p "$PROF_OUT"
    "$CLI_BIN" --profile "$PROFILE" --speed "$SPEED" --quality "$QUALITY" --output-dir "$PROF_OUT" --json "$SAMPLE_VIDEO" > "$WORK_DIR/${PROFILE}.json"
    python3 - "$WORK_DIR/${PROFILE}.json" >> "$RESULTS_JSON" << 'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    arr = json.load(f)
for item in arr:
    print(json.dumps(item, ensure_ascii=False))
PY
done

echo ""
echo "### Benchmark Environment"
echo "- **Machine**: $(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -m) ($(sysctl -n hw.ncpu 2>/dev/null || nproc) cores)"
echo "- **OS**: macOS $(sw_vers -productVersion 2>/dev/null || echo unknown)"
echo "- **FFmpeg**: $(ffmpeg -version | head -n 1)"
echo "- **Source**: 1920x1080 @ 30 fps, 6s (\`testsrc2\` CRF 6 + 48kHz PCM audio)"
echo "- **Preset**: \`--speed $SPEED --quality $QUALITY\`"
echo ""
echo "| Profile | Original | Compressed | Savings | Chosen CRF | Mean VMAF | Min VMAF | Resolution & FPS | Time |"
echo "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: |"

python3 - "$RESULTS_JSON" << 'PY'
import json, sys

labels = {
    "snsUniversal": "SNS Universal (H.264 + AAC)",
    "youtubeAV1": "YouTube / Archive (AV1 + Opus)",
    "appleHEVC": "YouTube / Apple (HEVC + AAC)",
}

with open(sys.argv[1], "r", encoding="utf-8") as f:
    for line in f:
        r = json.loads(line)
        orig_mb = r["originalBytes"] / 1_000_000.0
        comp_mb = (r.get("compressedBytes") or 0) / 1_000_000.0
        savings = r.get("savingsPercent") or 0.0
        crf = r.get("chosenCRF") or 0.0
        mean_vmaf = r.get("meanVMAF") or 0.0
        min_vmaf = r.get("minVMAF") or 0.0
        elapsed = r.get("elapsedSeconds") or 0.0
        ok = r.get("resolutionMatches") and r.get("fpsMatches") and r.get("frameCountMatches")
        check = "Exact Match" if ok else "Mismatch"
        crf_str = f"{crf:.0f}" if abs(crf - round(crf)) < 0.01 else f"{crf:.1f}"
        print(
            f"| {labels.get(r['profile'], r['profile'])} "
            f"| {orig_mb:.2f} MB "
            f"| {comp_mb:.2f} MB "
            f"| -{savings:.1f}% "
            f"| {crf_str} "
            f"| {mean_vmaf:.2f} "
            f"| {min_vmaf:.2f} "
            f"| {r['displayWidth']}x{r['displayHeight']} @ {r['avgFPS']:.0f}fps ({check}) "
            f"| {elapsed:.1f}s |"
        )
PY
