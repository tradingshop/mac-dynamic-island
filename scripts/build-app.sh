#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app="build/Mac Dynamic Island.app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/MacDynamicIsland "$app/Contents/MacOS/MacDynamicIsland"
cp Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --deep --sign - "$app"
echo "Готово: $app"
