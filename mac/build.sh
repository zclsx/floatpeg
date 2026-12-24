#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
FLAGS=()
APP="build/FloatPeg.app"
if [[ "${1:-}" == "test" ]]; then
  FLAGS=(-D TESTING)
  APP="build/test/FloatPeg.app"
fi
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
rm -rf "$APP/Contents/Resources"
mkdir -p "$APP/Contents/Resources"
cp -R Resources/ "$APP/Contents/Resources/"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 "${FLAGS[@]}" Sources/*.swift -o "$APP/Contents/MacOS/FloatPeg"
codesign --force --sign "${SIGN_IDENTITY:--}" --identifier dev.floatpeg.app -r='designated => identifier "dev.floatpeg.app"' "$APP"
echo "OK: $PWD/$APP"
