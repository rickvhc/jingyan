#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
APP="$REPO_ROOT/dist/Jingyan.app"
DMG="$REPO_ROOT/dist/Jingyan-macOS-universal.dmg"
STAGE="$REPO_ROOT/.build/macos-installer-dmg"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "error: the macOS disk image can only be built on macOS" >&2
    exit 1
}

bash "$SCRIPT_DIR/build-app.sh"
lipo "$APP/Contents/MacOS/JingyanInstallerApp" -verify_arch arm64 x86_64 || {
    echo "error: the universal DMG requires both arm64 and x86_64" >&2
    exit 1
}
rm -rf "$STAGE"
mkdir -p "$STAGE"
/usr/bin/ditto "$APP" "$STAGE/Jingyan.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"

hdiutil create \
    -volname "Jingyan" \
    -srcfolder "$STAGE" \
    -ov \
    -format UDZO \
    "$DMG"
hdiutil verify "$DMG"

echo "Built: $DMG"
