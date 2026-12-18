#!/bin/bash
# Build Kaya.app.   ./build.sh          -> build/Kaya.app
#                   ./build.sh install  -> also copies it to ~/Applications
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Kaya.app
rm -rf "$APP" build/Kaya.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Built-in TickTick app keys for the one-click "Sign in with TickTick" button.
# They live in a private file outside the repo (the repo is public) and never go into git:
#   ~/.config/kaya/ticktick.env   with lines   TICKTICK_CLIENT_ID=...   TICKTICK_CLIENT_SECRET=...
# Without that file Kaya still builds, and Settings offers the API-key / own-app options instead.
KEYS_FILE="${KAYA_TICKTICK_KEYS:-$HOME/.config/kaya/ticktick.env}"
keyval() {
  [[ -f "$KEYS_FILE" ]] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*=//p" "$KEYS_FILE" | tail -n 1 | tr -d "\"' \r\t"
}
swiftstr() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
TT_ID="$(keyval TICKTICK_CLIENT_ID)"
TT_SECRET="$(keyval TICKTICK_CLIENT_SECRET)"
KEYS_SWIFT=build/TickTickKeys.swift
trap 'rm -f "$KEYS_SWIFT"' EXIT
( umask 077
  printf 'enum BuiltInTickTick {\n    static let clientID = "%s"\n    static let secret = "%s"\n}\n' \
    "$(swiftstr "$TT_ID")" "$(swiftstr "$TT_SECRET")" > "$KEYS_SWIFT" )
if [[ -n "$TT_ID" && -n "$TT_SECRET" ]]; then
  echo "Using built-in TickTick keys from $KEYS_FILE"
else
  echo "No TickTick keys in $KEYS_FILE, so this build has no Sign in with TickTick button"
fi

# FoundationModels is weak-linked so Kaya still launches on macOS 14/15 (where she just uses Hermes).
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  -Xlinker -weak_framework -Xlinker FoundationModels \
  -o "$APP/Contents/MacOS/Kaya" Sources/*.swift "$KEYS_SWIFT"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/kokoro_server.py setup-kokoro.sh "$APP/Contents/Resources/"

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
