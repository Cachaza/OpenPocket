#!/bin/bash
# Called by build.sh with an independent staging bundle. Never activate or
# install a system extension as part of a build.
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:?Pass the staged OpenPocket.app}
: "${SIGN_IDENTITY:?Choose a signing identity matching both camera profiles}"
: "${CAMERA_HOST_PROFILE:?Provide the OpenPocket host provisioning profile}"
: "${CAMERA_EXTENSION_PROFILE:?Provide the camera extension provisioning profile}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then echo "Ad hoc signing cannot activate a camera extension." >&2; exit 1; fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
security cms -D -i "$CAMERA_HOST_PROFILE" > "$work/host.plist"
security cms -D -i "$CAMERA_EXTENSION_PROFILE" > "$work/camera.plist"
host=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
id="$host.camera"
team=$(plutil -extract TeamIdentifier.0 raw "$work/host.plist")
for item in host camera; do
    bundle="$host"
    if [[ "$item" == camera ]]; then bundle="$id"; fi
    profile="$work/$item.plist"
    if [[ "$(plutil -extract TeamIdentifier.0 raw "$profile")" != "$team" ]] ||
       [[ "$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$profile")" != "$team.$bundle" ]]; then
        echo "Wrong $item profile. Supply an explicit profile for $team.$bundle." >&2
        exit 1
    fi
done
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.system-extension.install' "$work/host.plist")" != true ]]; then
    echo "Enable System Extension installation in the host profile." >&2; exit 1
fi
root="$app/Contents/Library/SystemExtensions/$id.systemextension"
mkdir -p "$root/Contents/MacOS"
cp "$CAMERA_HOST_PROFILE" "$app/Contents/embedded.provisionprofile"
cp "$CAMERA_EXTENSION_PROFILE" "$root/Contents/embedded.provisionprofile"
for item in host camera; do
    bundle="$host"
    if [[ "$item" == camera ]]; then bundle="$id"; fi
    sed -e 's/$(TeamIdentifierPrefix)/'"$team"'./g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/'"$id"'/g' \
        CameraExtension/OpenPocketCamera.entitlements.template > "$work/$item.entitlements"
    file="$work/$item.entitlements"
    /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $team.$bundle" "$file"
    /usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $team" "$file"
    if [[ "$item" == host ]]; then
        /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.app-sandbox' "$file"
        /usr/libexec/PlistBuddy -c 'Add :com.apple.developer.system-extension.install bool true' "$file"
        /usr/libexec/PlistBuddy -c 'Add :com.apple.security.device.camera bool true' "$file"
        /usr/libexec/PlistBuddy -c 'Add :com.apple.security.device.audio-input bool true' "$file"
    fi
done
plist="$root/Contents/Info.plist"
sed -e 's/$(TeamIdentifierPrefix)/'"$team"'./g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/'"$id"'/g' \
    -e 's/$(DEVELOPMENT_LANGUAGE)/en/g' -e 's/$(EXECUTABLE_NAME)/OpenPocketCamera/g' \
    -e 's/$(PRODUCT_NAME)/OpenPocket Camera/g' CameraExtension/Info.plist.template > "$plist"
for key in CFBundleVersion CFBundleShortVersionString; do
    plutil -insert "$key" -string "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" "$plist"
done
plutil -lint "$plist" "$work/"*.entitlements
xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" CameraExtension/main.swift -o "$root/Contents/MacOS/OpenPocketCamera"
sign=(--force --sign "$SIGN_IDENTITY" --options runtime)
if [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then sign+=(--timestamp); else sign+=(--timestamp=none); fi
codesign "${sign[@]}" --entitlements "$work/camera.entitlements" "$root"
codesign "${sign[@]}" --entitlements "$work/host.entitlements" "$app"
codesign --verify --strict --deep "$app"
