#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
PACKAGE_ROOT="$REPO_ROOT/installer/macos"
SCRATCH_ROOT="$REPO_ROOT/.build/macos-installer"
ARM_SCRATCH="$SCRATCH_ROOT/arm64"
INTEL_SCRATCH="$SCRATCH_ROOT/x86_64"
DIST_ROOT="$REPO_ROOT/dist"
APP="$DIST_ROOT/Jingyan.app"
CONTENTS="$APP/Contents"
RESOURCES="$CONTENTS/Resources"
RUNTIME="$RESOURCES/jingyan"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "error: the macOS app can only be built on macOS" >&2
    exit 1
}

mkdir -p "$DIST_ROOT" "$ARM_SCRATCH" "$INTEL_SCRATCH"
rm -rf "$APP"

swift build \
    --package-path "$PACKAGE_ROOT" \
    --scratch-path "$ARM_SCRATCH" \
    --triple arm64-apple-macosx13.0 \
    -c release \
    --product JingyanInstallerApp
swift build \
    --package-path "$PACKAGE_ROOT" \
    --scratch-path "$INTEL_SCRATCH" \
    --triple x86_64-apple-macosx13.0 \
    -c release \
    --product JingyanInstallerApp

ARM_BIN_DIR="$(swift build \
    --package-path "$PACKAGE_ROOT" \
    --scratch-path "$ARM_SCRATCH" \
    --triple arm64-apple-macosx13.0 \
    -c release \
    --show-bin-path)"
INTEL_BIN_DIR="$(swift build \
    --package-path "$PACKAGE_ROOT" \
    --scratch-path "$INTEL_SCRATCH" \
    --triple x86_64-apple-macosx13.0 \
    -c release \
    --show-bin-path)"
ARM_EXECUTABLE="$ARM_BIN_DIR/JingyanInstallerApp"
INTEL_EXECUTABLE="$INTEL_BIN_DIR/JingyanInstallerApp"
[[ -x "$ARM_EXECUTABLE" && -x "$INTEL_EXECUTABLE" ]] || {
    echo "error: one or more release architecture executables are missing" >&2
    exit 1
}

mkdir -p "$CONTENTS/MacOS" "$RESOURCES" "$RUNTIME"
lipo -create \
    "$ARM_EXECUTABLE" \
    "$INTEL_EXECUTABLE" \
    -output "$CONTENTS/MacOS/JingyanInstallerApp"
chmod 0755 "$CONTENTS/MacOS/JingyanInstallerApp"
install -m 0644 "$PACKAGE_ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
install -m 0644 "$PACKAGE_ROOT/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
install -m 0644 "$REPO_ROOT/LICENSE" "$RESOURCES/LICENSE"
/usr/bin/ditto "$PACKAGE_ROOT/Resources/en.lproj" "$RESOURCES/en.lproj"
/usr/bin/ditto "$PACKAGE_ROOT/Resources/zh-Hans.lproj" "$RESOURCES/zh-Hans.lproj"

for file in CAPTURE.md INSTALL.md LICENSE SKILL.md; do
    install -m 0644 "$REPO_ROOT/$file" "$RUNTIME/$file"
done
for directory in agents assets references scripts; do
    if [[ -d "$REPO_ROOT/$directory" ]]; then
        /usr/bin/ditto "$REPO_ROOT/$directory" "$RUNTIME/$directory"
    fi
done

plutil -lint "$CONTENTS/Info.plist" >/dev/null

# Ad-hoc signing keeps developer certificates out of distributed builds.
codesign --deep --force --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"

runtime_hash="$(
    (
        cd "$RUNTIME"
        while IFS= read -r relative; do
            relative="${relative#./}"
            printf '%s\0' "$relative"
            /bin/cat "$relative"
            printf '\0'
        done < <(find . -type f -print | LC_ALL=C sort)
    ) | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
)"

echo "Built: $APP"
echo "Signing: ad-hoc (no developer certificate; not notarized)"
echo "Runtime hash: $runtime_hash"
