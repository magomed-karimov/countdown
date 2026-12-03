#!/usr/bin/env bash
# Builds Countdown.app from the Swift package and optionally installs it.
#   scripts/build-app.sh            -> build/Countdown.app
#   scripts/build-app.sh --install  -> also copies to /Applications and launches it
# Requires Xcode (SwiftData macros are not in the Command Line Tools).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG=release
# Assemble outside ~/Documents: iCloud Drive (File Provider) keeps adding Finder
# attributes to bundles there, and codesign refuses to sign them.
OUT_DIR="${COUNTDOWN_BUILD_DIR:-$HOME/Library/Caches/countdown-build}"
mkdir -p "$OUT_DIR"
APP="$OUT_DIR/Countdown.app"
SIGN_ID="${SIGN_ID:--}"   # "-" = ad-hoc. Set SIGN_ID="Developer ID Application: …" to sign for distribution.

# iCloud Drive can leave "Name 2.swift" conflict copies next to sources; they
# break the build with duplicate declarations. Stop early with a clear message.
dupes=$(find Sources Tests -name '* [0-9].swift' 2>/dev/null || true)
if [[ -n "$dupes" ]]; then
  echo "Duplicate copies found (likely iCloud Drive); remove them first:" >&2
  echo "$dupes" >&2
  exit 1
fi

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
  # Quit a running copy and wait for it to exit before replacing it.
  if pid=$(pgrep -x Countdown); then
    kill $pid 2>/dev/null || true
    for _ in $(seq 1 20); do kill -0 $pid 2>/dev/null || break; sleep 0.25; done
  fi
  rm -rf /Applications/Countdown.app
  cp -R "$APP" /Applications/Countdown.app
  open /Applications/Countdown.app
  echo "Installed /Applications/Countdown.app"
fi
