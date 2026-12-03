#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
APP="$REPO_ROOT/dist/Jingyan.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$REPO_ROOT/installer/macos/Resources/Info.plist")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
    echo "error: app version must be a stable numeric release version" >&2
    exit 1
}
DMG="$REPO_ROOT/dist/Jingyan-$VERSION-macOS-universal.dmg"
STAGE_ROOT="$REPO_ROOT/.build/macos-installer"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "error: the macOS disk image can only be built on macOS" >&2
    exit 1
}

bash "$SCRIPT_DIR/build-app.sh"
architectures="$(lipo -archs "$APP/Contents/MacOS/JingyanInstallerApp")"
[[ " $architectures " == *" arm64 "* && " $architectures " == *" x86_64 "* ]] || {
    echo "error: the universal DMG requires both arm64 and x86_64" >&2
    exit 1
}
STAGE="$(mktemp -d "$STAGE_ROOT/dmg-stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
PAYLOAD="$STAGE/payload"
mkdir "$PAYLOAD"
/usr/bin/ditto "$APP" "$PAYLOAD/Jingyan.app"
ln -s /Applications "$PAYLOAD/Applications"

hdiutil create \
    -volname "Jingyan" \
    -srcfolder "$PAYLOAD" \
    -format UDZO \
    "$STAGE/Jingyan.dmg"
hdiutil verify "$STAGE/Jingyan.dmg"
mv -f "$STAGE/Jingyan.dmg" "$DMG"

echo "Built: $DMG"
