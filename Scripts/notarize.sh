#!/bin/bash
# Explicit release operation only. Requires a Developer ID Application identity
# and an existing Keychain profile configured for xcrun notarytool.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${SIGN_IDENTITY:-}" != "Developer ID Application:"* || -z "${NOTARY_PROFILE:-}" ]]; then
    echo "Set SIGN_IDENTITY to a Developer ID Application identity and NOTARY_PROFILE to a saved Keychain profile." >&2
    exit 1
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
OUTPUT_DIR="$work" Scripts/build.sh
app="$work/OpenPocket.app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$work/submission.zip"
xcrun notarytool submit "$work/submission.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"
mkdir -p dist
ditto -c -k --sequesterRsrc --keepParent "$app" dist/OpenPocket-notarized.zip
