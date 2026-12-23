#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app="build/Mac Dynamic Island.app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/MacDynamicIsland "$app/Contents/MacOS/MacDynamicIsland"
cp Resources/Info.plist "$app/Contents/Info.plist"
identity="${CODE_SIGN_IDENTITY:--}"
codesign --force --deep --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
if [[ "$identity" == "-" ]]; then
    echo "Локальная ad-hoc подпись меняется при пересборке. Разрешение macOS может потребоваться выдать повторно."
fi
echo "Готово: $app"
