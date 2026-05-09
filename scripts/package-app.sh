#!/usr/bin/env bash
set -euo pipefail

swift build -c release

APP_DIR=".build/PosturePal.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

cp ".build/release/PosturePal" "$MACOS/PosturePal"
cp "tools/posture_detector/posture_detector.py" "$RESOURCES/posture_detector.py"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PosturePal</string>
    <key>CFBundleIdentifier</key>
    <string>app.posturepal.desktop</string>
    <key>CFBundleName</key>
    <string>PosturePal</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSCameraUsageDescription</key>
    <string>PosturePal uses the camera briefly to estimate posture locally. Frames are not saved or uploaded.</string>
</dict>
</plist>
PLIST

echo "Packaged $APP_DIR"
