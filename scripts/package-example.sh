#!/usr/bin/env bash
# Builds an example in release mode and packages it as a macOS .app bundle.
#
# Usage: scripts/package-example.sh EXAMPLE NAME [output.app] [RESOURCE...]
#   EXAMPLE   folder below examples/, also the name of its executable
#   NAME      name of the application
#   RESOURCE  files to copy into Contents/Resources
# Default output: <repo>/NAME.app (gitignored).
set -euo pipefail
cd "$(dirname "$0")/.."

EXAMPLE="$1"
NAME="$2"
APP="${3:-$NAME.app}"
shift "$(( $# < 3 ? $# : 3 ))"
if [[ "$APP" != /* ]]; then
    APP="$(pwd)/$APP"
fi

(cd "examples/$EXAMPLE" && dub build -b release --compiler=ldc2)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "examples/$EXAMPLE/$EXAMPLE" "$APP/Contents/MacOS/$EXAMPLE"
for resource in "$@"; do
    cp "$resource" "$APP/Contents/Resources/"
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Dovetail $NAME</string>
    <key>CFBundleExecutable</key>
    <string>$EXAMPLE</string>
    <key>CFBundleIdentifier</key>
    <string>com.dovetail.$EXAMPLE</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$NAME</string>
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
