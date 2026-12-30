#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
FLAGS=()
NAME="FloatPeg"
IDENTIFIER="dev.floatpeg.app"
OUT="build"
if [[ "${1:-}" == "test" ]]; then
  FLAGS=(-D TESTING)
  OUT="build/test"
elif [[ "${1:-}" == "permission-test" ]]; then
  FLAGS=(-D PERMISSION_TEST)
  NAME="FloatPeg Test"
  IDENTIFIER="dev.floatpeg.permission-test"
  OUT="build/permission-test"
fi
APP="$OUT/$NAME.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
rm -rf "$APP/Contents/Resources"
mkdir -p "$APP/Contents/Resources"
cp -R Resources/ "$APP/Contents/Resources/"
if [[ "${1:-}" == "permission-test" ]]; then
  plist="$APP/Contents/Info.plist"
  plutil -replace CFBundleIdentifier -string "$IDENTIFIER" "$plist"
  plutil -replace CFBundleName -string "$NAME" "$plist"
  plutil -replace CFBundleDisplayName -string "$NAME" "$plist"
  plutil -replace CFBundleExecutable -string "$NAME" "$plist"
  sed -i '' "s/FloatPeg/$NAME/g" "$APP/Contents/Resources/"*.lproj/Localizable.strings
fi
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 "${FLAGS[@]}" Sources/*.swift -o "$APP/Contents/MacOS/$NAME"
codesign --force --sign "${SIGN_IDENTITY:--}" --identifier "$IDENTIFIER" -r="designated => identifier \"$IDENTIFIER\"" "$APP"
echo "OK: $PWD/$APP"
