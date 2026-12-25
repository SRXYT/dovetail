#!/usr/bin/env bash
# Builds the showcase in release mode and packages it as a macOS .app bundle.
#
# Usage: scripts/package-showcase.sh [output.app]
# Default output: <repo>/Showcase.app (gitignored).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-Showcase.app}"
if [[ "$APP" != /* ]]; then
    APP="$(pwd)/$APP"
fi

(cd examples/showcase && dub build -b release --compiler=ldc2)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp examples/showcase/showcase "$APP/Contents/MacOS/showcase"
cp tests/fonts/DejaVuSans.ttf "$APP/Contents/Resources/DejaVuSans.ttf"
cp tests/golden/shapes.png "$APP/Contents/Resources/shapes.png"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>dgui Showcase</string>
    <key>CFBundleExecutable</key>
    <string>showcase</string>
    <key>CFBundleIdentifier</key>
    <string>com.dgui.showcase</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Showcase</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS treats the bundle as a stable app identity for TCC.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "packaged: $APP"
