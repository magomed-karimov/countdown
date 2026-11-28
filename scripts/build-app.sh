#!/usr/bin/env bash
# Builds Countdown.app from the Swift package and optionally installs it.
#   scripts/build-app.sh            -> build/Countdown.app
#   scripts/build-app.sh --install  -> also copies to /Applications and launches it
# Requires Xcode (SwiftData macros are not in the Command Line Tools).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG=release
APP=build/Countdown.app
SIGN_ID="${SIGN_ID:--}"   # "-" = ad-hoc. Set SIGN_ID="Developer ID Application: …" to sign for distribution.

swift build -c "$CONFIG" --product Countdown
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Countdown"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Countdown"
cp Support/Info.plist "$APP/Contents/Info.plist"
[ -f Support/AppIcon.icns ] && cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Copy SwiftPM resource bundles if any target defines resources.
find "$(dirname "$BIN")" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;

# Extended attributes (Finder info, quarantine) make codesign refuse the bundle.
xattr -cr "$APP"
codesign --force --options runtime --timestamp=none \
  --entitlements Support/Countdown.entitlements --sign "$SIGN_ID" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Countdown 2>/dev/null || true
  rm -rf /Applications/Countdown.app
  cp -R "$APP" /Applications/Countdown.app
  open /Applications/Countdown.app
  echo "Installed /Applications/Countdown.app"
fi
