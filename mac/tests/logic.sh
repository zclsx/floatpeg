#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
swiftc -O -swift-version 5 -parse-as-library Sources/{Hiding,FloatShape,CapturePace}.swift tests/{LogicTests,HidingWorld}.swift -o "$temp/logic"
"$temp/logic"
