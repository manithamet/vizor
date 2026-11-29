#!/bin/zsh
# Build Vizor, package it as /Applications/Vizor.app and launch it.
#   ./build.sh            build + install + launch
#   ./build.sh --no-install   just build dist/Vizor.app
set -euo pipefail
cd "$(dirname "$0")"

VERSION="2.0"
APP="dist/Vizor.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Vizor"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Vizor"
cp Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png "$APP/Contents/Resources/"

# App icon (.icns) from the 1024px PNG
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.manithamet.vizor</string>
  <key>CFBundleName</key><string>Vizor</string>
  <key>CFBundleDisplayName</key><string>Vizor</string>
  <key>CFBundleExecutable</key><string>Vizor</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Vizor controls Spotify playback and reads what's playing.</string>
</dict>
</plist>
PLIST

xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
echo "Built $APP"

[[ "${1:-}" == "--no-install" ]] && exit 0

osascript -e 'tell application id "com.manithamet.vizor" to quit' 2>/dev/null || true
pkill -x Vizor 2>/dev/null || true
sleep 1
rm -rf /Applications/Vizor.app
ditto "$APP" /Applications/Vizor.app
open /Applications/Vizor.app
echo "Installed and launched /Applications/Vizor.app"
