#!/bin/zsh
# Build Vizor (Release), sign it locally and install it to /Applications.
#
# Ad-hoc signing without the hardened runtime is needed because bundled
# frameworks (e.g. MediaRemoteAdapter) are signed by upstream's team and
# would otherwise be rejected by library validation.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -project boringNotch.xcodeproj -scheme boringNotch -configuration Release \
  -derivedDataPath build CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM="" \
  build > build.log 2>&1 || { grep -E "error:" build.log | head -20; echo "Build failed, see build.log"; exit 1; }

osascript -e 'tell application id "com.manithamet.vizor" to quit' 2>/dev/null || true
sleep 1
rm -rf /Applications/Vizor.app
ditto build/Build/Products/Release/Vizor.app /Applications/Vizor.app
xattr -cr /Applications/Vizor.app
codesign --force --deep --sign - --preserve-metadata=entitlements /Applications/Vizor.app
open /Applications/Vizor.app
echo "Vizor installed and launched."
