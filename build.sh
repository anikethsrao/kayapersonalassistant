#!/bin/bash
# Build Kaya.app.   ./build.sh          -> build/Kaya.app
#                   ./build.sh install  -> also copies it to ~/Applications
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Kaya.app
rm -rf "$APP" build/Kaya.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# FoundationModels is weak-linked so Kaya still launches on macOS 14/15 (where she just uses Hermes).
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  -Xlinker -weak_framework -Xlinker FoundationModels \
  -o "$APP/Contents/MacOS/Kaya" Sources/*.swift
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/kokoro_server.py "$APP/Contents/Resources/"

"$APP/Contents/MacOS/Kaya" --render-icons build/Kaya.iconset
iconutil -c icns build/Kaya.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Finder/iCloud extended attributes make codesign fail ("resource fork ... not allowed").
xattr -cr "$APP"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x Kaya 2>/dev/null || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/Kaya.app
  cp -R "$APP" ~/Applications/
  echo "Installed to ~/Applications/Kaya.app"
fi
