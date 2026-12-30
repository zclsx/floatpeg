#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
app="$temp/OnboardingTests.app/Contents"
mkdir -p "$app/MacOS"
cp -R Resources "$app/"
cp Info.plist "$app/"
plutil -replace CFBundleIdentifier -string dev.floatpeg.onboarding-tests "$app/Info.plist"
plutil -replace CFBundleExecutable -string OnboardingTests "$app/Info.plist"
swiftc -swift-version 5 -parse-as-library Sources/{Glass,GlassWindow,L10n,Settings,Permissions,ScreenConfirmation,ScreenSpace,PermissionCard,OnboardingWindow}.swift \
  tests/OnboardingTests.swift -o "$app/MacOS/OnboardingTests"
"$app/MacOS/OnboardingTests" "$@"
