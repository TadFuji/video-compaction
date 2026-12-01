#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="VideoCompactor"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
CLI_DIST="$ROOT_DIR/dist/video-compactor"

echo "[1/5] Building release binaries (GUI + CLI)..."
swift build -c release --product VideoCompactorApp
swift build -c release --product video-compactor

BIN_DIR="$(swift build -c release --show-bin-path)"
APP_BIN="$BIN_DIR/VideoCompactorApp"
CLI_BIN="$BIN_DIR/video-compactor"

if [ ! -x "$APP_BIN" ]; then
    echo "Error: App binary not found at $APP_BIN" >&2
    exit 1
fi
if [ ! -x "$CLI_BIN" ]; then
    echo "Error: CLI binary not found at $CLI_BIN" >&2
    exit 1
fi

echo "[2/5] Assembling app bundle and CLI..."
rm -rf "$APP_BUNDLE" "$CLI_DIST"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$APP_BIN" "$MACOS_DIR/$APP_NAME"
cp "$CLI_BIN" "$MACOS_DIR/video-compactor"
cp "$CLI_BIN" "$CLI_DIST"
chmod +x "$MACOS_DIR/$APP_NAME" "$MACOS_DIR/video-compactor" "$CLI_DIST"

echo "[3/5] Generating AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_icon.swift" "$RESOURCES_DIR/AppIcon.icns"

echo "[4/5] Writing Info.plist..."
cat << 'EOF' > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ja</string>
    <key>CFBundleDisplayName</key>
    <string>動画極限圧縮</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Video Files</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.movie</string>
                <string>public.mpeg-4</string>
                <string>com.apple.quicktime-movie</string>
                <string>public.avi</string>
                <string>org.matroska.mkv</string>
                <string>org.webmproject.webm</string>
            </array>
        </dict>
    </array>
    <key>CFBundleExecutable</key>
    <string>VideoCompactor</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.tadfuji.VideoCompactor</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>VideoCompactor</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.video</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "[5/5] Ad-hoc signing app bundle and CLI..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --force --sign - "$CLI_DIST"
codesign --verify --verbose "$APP_BUNDLE"

echo "Built successfully:"
echo "  App: $APP_BUNDLE"
echo "  CLI: $CLI_DIST"
