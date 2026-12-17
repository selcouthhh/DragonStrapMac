#!/bin/bash
# Build DragonStrapMac.app from a Mac with Xcode Command Line Tools:
#   xcode-select --install
#   ./build.sh            (ad-hoc signed)
#   CODESIGN_IDENTITY="Developer ID Application: ..." ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-1.19}"
APP="build/DragonStrap.app"

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/DragonStrapMac" "$APP/Contents/MacOS/DragonStrapMac"
cp -R "ui" "$APP/Contents/Resources/ui"
cp Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist" || true

# Optional app icon generated from ui/logo.png (whatever size it is).
if command -v iconutil >/dev/null && [ -f ui/logo.png ]; then
  ICONSET="$(mktemp -d)"
  for spec in "16 16" "32 32" "64 64" "128 128" "256 256" "512 512"; do
    set -- $spec
    sips -z "$2" "$1" ui/logo.png --out "$ICONSET/icon_${1}x${2}.png" >/dev/null 2>&1 || true
  done
  # iconutil wants the canonical names; rename the ones we managed to make.
  [ -f "$ICONSET/icon_16x16.png" ]   && mv "$ICONSET/icon_16x16.png"   "$ICONSET/icon_16x16.png"
  [ -f "$ICONSET/icon_32x32.png" ]   && mv "$ICONSET/icon_32x32.png"   "$ICONSET/icon_32x32@2x.png"
  [ -f "$ICONSET/icon_128x128.png" ] && mv "$ICONSET/icon_128x128.png" "$ICONSET/icon_128x128.png"
  [ -f "$ICONSET/icon_256x256.png" ] && mv "$ICONSET/icon_256x256.png" "$ICONSET/icon_256x256.png"
  [ -f "$ICONSET/icon_512x512.png" ] && mv "$ICONSET/icon_512x512.png" "$ICONSET/icon_512x512@2x.png"
  if iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null; then
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
    echo "icon: generated AppIcon.icns from ui/logo.png"
  fi
  rm -rf "$ICONSET"
fi

CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
codesign --force --deep --sign "$CODESIGN_IDENTITY" "$APP" || echo "warning: codesign failed (run ./build.sh on a Mac with CLT installed)"

echo "Built $APP"
echo "Run it:  open \"$APP\""
echo "Or app-less dev run:  swift run"
