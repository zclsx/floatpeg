#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
swiftc -O -swift-version 5 -parse-as-library Sources/{Hiding,FloatShape,CapturePace,Tracking}.swift tests/{LogicTests,HidingWorld,BrowsingWorld}.swift -o "$temp/logic"
"$temp/logic"
