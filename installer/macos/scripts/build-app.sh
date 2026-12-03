#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
PACKAGE_ROOT="$REPO_ROOT/installer/macos"
SCRATCH_ROOT="$REPO_ROOT/.build/macos-installer"
ARM_SCRATCH="$SCRATCH_ROOT/arm64"
INTEL_SCRATCH="$SCRATCH_ROOT/x86_64"
DIST_ROOT="$REPO_ROOT/dist"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "error: the macOS app can only be built on macOS" >&2
    exit 1
}

mkdir -p "$DIST_ROOT" "$ARM_SCRATCH" "$INTEL_SCRATCH"
STAGE="$(mktemp -d "$SCRATCH_ROOT/app-stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Jingyan.app"
CONTENTS="$APP/Contents"
RESOURCES="$CONTENTS/Resources"
RUNTIME="$RESOURCES/jingyan"
PYTHON_ROOT="$RESOURCES/Python"
offline=()
if [[ "${JINGYAN_PYTHON_OFFLINE:-0}" == 1 ]]; then
    offline=(--offline)
fi
python3 -I -S -B "$SCRIPT_DIR/prepare-python.py" \
    --cache "$SCRATCH_ROOT/python-archives" --output "$PYTHON_ROOT" ${offline[@]+"${offline[@]}"}
# Frameworks cannot contain unsigned standard-library data. Seal the private distribution as
# resources, with the bridge's fixed Frameworks/Python path resolving entirely inside the bundle.
mkdir -p "$CONTENTS/Frameworks"
ln -s ../Resources/Python "$CONTENTS/Frameworks/Python"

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
# Remove Swift's debug symbol paths before signing the distributable executable.
xcrun strip -S "$CONTENTS/MacOS/JingyanInstallerApp"
install -m 0644 "$PACKAGE_ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
install -m 0644 "$PACKAGE_ROOT/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
install -m 0644 "$REPO_ROOT/LICENSE" "$RESOURCES/LICENSE"
/usr/bin/ditto "$PACKAGE_ROOT/Resources/en.lproj" "$RESOURCES/en.lproj"
/usr/bin/ditto "$PACKAGE_ROOT/Resources/zh-Hans.lproj" "$RESOURCES/zh-Hans.lproj"
install -m 0644 "$PACKAGE_ROOT/THIRD_PARTY_NOTICES.md" "$PYTHON_ROOT/THIRD_PARTY_NOTICES.md"

for file in CAPTURE.md INSTALL.md LICENSE SKILL.md; do
    install -m 0644 "$REPO_ROOT/$file" "$RUNTIME/$file"
done
for directory in agents assets references scripts; do
    if [[ -d "$REPO_ROOT/$directory" ]]; then
        while IFS= read -r source_file; do
            relative="${source_file#"$REPO_ROOT/"}"
            mkdir -p "$(dirname "$RUNTIME/$relative")"
            mode=0644
            [[ "$relative" != "scripts/jingyan" ]] || mode=0755
            install -m "$mode" "$source_file" "$RUNTIME/$relative"
        done < <(find "$REPO_ROOT/$directory" -type d -name __pycache__ -prune -o \
            -type f ! -name '*.pyc' ! -name '*.pyo' -print)
    fi
done

plutil -lint "$CONTENTS/Info.plist" >/dev/null

# Sign Mach-O leaves before sealing the outer app. No certificate or Team ID is used.
while IFS= read -r -d '' candidate; do
    if [[ "$(/usr/bin/file -b "$candidate")" == Mach-O* ]]; then
        codesign --force --sign - --timestamp=none "$candidate"
    fi
done < <(find "$PYTHON_ROOT" -type f \( -name '*.so' -o -name '*.dylib' -o -path '*/bin/*' \) -print0)
codesign --force --sign - --timestamp=none "$APP"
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

FINAL_APP="$DIST_ROOT/Jingyan.app"
if [[ -e "$FINAL_APP" || -L "$FINAL_APP" ]]; then
    BACKUP="$(mktemp -d "$SCRATCH_ROOT/previous-app.XXXXXX")"
    mv "$FINAL_APP" "$BACKUP/Jingyan.app"
fi
if ! mv "$APP" "$FINAL_APP"; then
    if [[ -n "${BACKUP:-}" ]]; then
        mv "$BACKUP/Jingyan.app" "$FINAL_APP"
    fi
    exit 1
fi
echo "Built: $FINAL_APP"
echo "Signing: ad-hoc (no developer certificate; not notarized)"
echo "Runtime hash: $runtime_hash"
