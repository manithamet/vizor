#!/bin/zsh
# Build Vizor, package it as /Applications/Vizor.app and launch it.
#   ./build.sh                build + sign + install + launch
#   ./build.sh --no-install   just build and sign (prints where the app is)
#
# Signing: uses your "Apple Development" certificate if one is in the Keychain
# (Xcode → Settings → Accounts → Manage Certificates), otherwise a temporary
# ad-hoc signature. Either way the app runs sandboxed with the hardened runtime.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="2.2"
# Assemble outside iCloud-synced folders: iCloud adds Finder attributes that
# code signing rejects.
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/vizor-build.XXXXXX")"
APP="$STAGE/Vizor.app"
ENTITLEMENTS="Vizor.entitlements"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Vizor"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Vizor"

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

# Pick a signing identity
IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="-"
  echo "⚠️  No Apple Development certificate found; using an ad-hoc signature."
  echo "    The Keychain will ask to allow Vizor again after each rebuild."
fi

xattr -cr "$APP"
codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=1 "$APP"
echo "Signed with: $([[ "$IDENTITY" == "-" ]] && echo ad-hoc || echo "$IDENTITY")"
echo "Built $APP"

[[ "${1:-}" == "--no-install" ]] && exit 0

osascript -e 'tell application id "com.manithamet.vizor" to quit' 2>/dev/null || true
sleep 1
pkill -x Vizor 2>/dev/null || true
rm -rf /Applications/Vizor.app
ditto "$APP" /Applications/Vizor.app
open /Applications/Vizor.app
echo "Installed and launched /Applications/Vizor.app"
