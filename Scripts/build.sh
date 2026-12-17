#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
app="${OUTPUT_DIR:-$PWD/dist}/OpenPocket.app"
if [[ -d "$app/Contents/Library/SystemExtensions" || -f "$app/Contents/embedded.provisionprofile" ]]; then
    echo "This output includes a provisioned build. Set OUTPUT_DIR to an empty staging directory." >&2
    exit 1
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift Scripts/icon.swift .build/OpenPocket.iconset
iconutil -c icns .build/OpenPocket.iconset -o "$app/Contents/Resources/OpenPocket.icns"
plutil -lint Resources/Info.plist
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$bin/OpenPocket" "$app/Contents/MacOS/OpenPocket"
cp "$bin/OpenPocketMCP" "$app/Contents/MacOS/OpenPocketMCP"
sign=(--force --sign "${SIGN_IDENTITY:--}")
if [[ "${SIGN_IDENTITY:-}" == "Developer ID Application:"* ]]; then
    sign+=(--timestamp --options runtime)
else
    sign+=(--timestamp=none)
fi
codesign "${sign[@]}" "$app/Contents/MacOS/OpenPocketMCP"
if [[ -n "${CAMERA_HOST_PROFILE:-}" || -n "${CAMERA_EXTENSION_PROFILE:-}" ]]; then
    Scripts/camera-extension.sh "$app"
else
    codesign "${sign[@]}" "$app"
fi
codesign --verify --strict "$app"
echo "$app"
