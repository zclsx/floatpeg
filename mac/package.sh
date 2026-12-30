#!/bin/zsh
set -euo pipefail
root=${0:A:h}
source_app=${1:-"$root/build/FloatPeg.app"}
source_app=${source_app:a}
cd "$root"
mkdir -p build
work=$(mktemp -d "$root/build/.dmg.XXXXXXXX")
mounted=""

cleanup() {
  if [[ -n "$mounted" ]]; then
    hdiutil detach "$mounted" -quiet || { print -u2 "Eject $mounted before deleting $work"; return 1; }
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

fail() {
  print -u2 -- "$1"
  exit 1
}

if [[ "$source_app" == *.zip ]]; then
  [[ -f "$source_app" ]] || fail "Missing file: $source_app"
  if [[ -f "$source_app.sha256" ]]; then
    expected=$(awk 'NR == 1 {print $1}' "$source_app.sha256")
    [[ "$(shasum -a 256 < "$source_app" | awk '{print $1}')" == "$expected" ]] || fail "ZIP checksum mismatch"
  fi
  ditto -x -k "$source_app" "$work/release"
  source_app="$work/release/FloatPeg.app"
fi
[[ -d "$source_app" && ! -L "$source_app" && "${source_app:t}" == FloatPeg.app ]] || fail "Usage: mac/package.sh [release.zip | FloatPeg.app]"
codesign --verify --strict --deep "$source_app"
for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion CFBundleExecutable; do
  [[ "$(plutil -extract "$key" raw "$source_app/Contents/Info.plist")" == "$(plutil -extract "$key" raw Info.plist)" ]] || fail "Mismatched $key"
done
lipo "$source_app/Contents/MacOS/FloatPeg" -verify_arch arm64
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
[[ "$version" == <->.<->.<-> ]] || fail "Invalid release version"
name="FloatPeg-$version-macos-arm64.dmg"
volume="FloatPeg $version"
mount_point="/Volumes/$volume"
[[ ! -e "$mount_point" ]] || fail "Eject $volume first"

python=build/dmg-tools/bin/python3
if [[ ! -x "$python" ]]; then
  python3 -m venv build/dmg-tools
fi
"$python" -m pip --disable-pip-version-check install --quiet --only-binary=:all: --require-hashes -r /dev/stdin <<'REQ'
ds-store==1.3.1 --hash=sha256:fbacbb0bd5193ab3e66e5a47fff63619f15e374ffbec8ae29744251a6c8f05b5
mac-alias==2.2.2 --hash=sha256:504ab8ac546f35bbd75ad014d6ad977c426660aa721f2cd3acf3dc2f664141bd
REQ
swift Background.swift "$work"
tiffutil -cathidpicheck "$work/background.png" "$work/background@2x.png" -out "$work/background.tiff"

attach_image() {
  hdiutil attach "$1" -nobrowse -noautoopen -owners off -mountpoint "$mount_point" -quiet
  mounted="$mount_point"
}

detach_image() {
  hdiutil detach "$mounted" -quiet
  mounted=""
}

size_kb=$(du -sk "$source_app" | awk '{print $1}')
hdiutil create -size "$((size_kb + 24576))k" -fs HFS+ -volname "$volume" "$work/volume.dmg" -quiet
attach_image "$work/volume.dmg"
ditto "$source_app" "$mounted/FloatPeg.app"
ln -s /Applications "$mounted/Applications"
cp "$source_app/Contents/Resources/AppIcon.icns" "$mounted/.VolumeIcon.icns"
SetFile -a C "$mounted"
cp "$work/background.tiff" "$mounted/.background.tiff"
"$python" settings.py "$mounted"
detach_image

hdiutil convert "$work/volume.dmg" -format UDZO -imagekey zlib-level=9 -o "$work/$name" -quiet
hdiutil verify "$work/$name" -quiet
attach_image "$work/$name"
[[ "$(readlink "$mounted/Applications")" == /Applications ]] || fail "Missing Applications link"
[[ -s "$mounted/.DS_Store" && -s "$mounted/.background.tiff" ]] || fail "Missing Finder layout"
codesign --verify --strict --deep "$mounted/FloatPeg.app"
diff -qr "$source_app" "$mounted/FloatPeg.app"
ditto "$mounted/FloatPeg.app" "$work/check/FloatPeg.app"
codesign --verify --strict --deep "$work/check/FloatPeg.app"
diff -qr "$source_app" "$work/check/FloatPeg.app"
detach_image
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
mv "$work/$name" "$work/$name.sha256" build/
print -r -- "$root/build/$name"
cat "build/$name.sha256"
