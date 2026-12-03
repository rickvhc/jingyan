#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../../.." && pwd)"
APP="${1:-$REPO_ROOT/dist/Jingyan.app}"
CONTENTS="$APP/Contents"
RUNTIME="$CONTENTS/Resources/jingyan"
SOURCE_RESOURCES="$REPO_ROOT/installer/macos/Resources"
SOURCE_ICON="$SOURCE_RESOURCES/AppIconSource.png"
SOURCE_ICNS="$SOURCE_RESOURCES/AppIcon.icns"
SOURCE_ICONSET="$SOURCE_RESOURCES/AppIcon.appiconset"
SOURCE_ICONSET_MANIFEST="$SOURCE_ICONSET/Contents.json"
BUNDLED_ICON="$CONTENTS/Resources/AppIcon.icns"
SOURCE_ENGLISH_INFO="$SOURCE_RESOURCES/en.lproj/InfoPlist.strings"
SOURCE_CHINESE_INFO="$SOURCE_RESOURCES/zh-Hans.lproj/InfoPlist.strings"
BUNDLED_ENGLISH_INFO="$CONTENTS/Resources/en.lproj/InfoPlist.strings"
BUNDLED_CHINESE_INFO="$CONTENTS/Resources/zh-Hans.lproj/InfoPlist.strings"

fail() {
    echo "FAIL: $1" >&2
    exit 1
}

[[ -d "$APP" ]] || fail "app bundle does not exist: $APP"
[[ -x "$CONTENTS/MacOS/JingyanInstallerApp" ]] || fail "app executable is missing"
if LC_ALL=C grep -aEq '/Users/|/home/' "$CONTENTS/MacOS/JingyanInstallerApp"; then
    fail "app executable contains private build-machine paths"
fi
[[ -f "$CONTENTS/Info.plist" ]] || fail "Info.plist is missing"
cmp "$REPO_ROOT/LICENSE" "$CONTENTS/Resources/LICENSE" >/dev/null || \
    fail "bundled app license is missing or differs from the repository license"
cmp "$REPO_ROOT/LICENSE" "$RUNTIME/LICENSE" >/dev/null || \
    fail "bundled Skill license is missing or differs from the repository license"
[[ -f "$CONTENTS/Resources/en.lproj/Localizable.strings" ]] || fail "English localization is missing"
[[ -f "$CONTENTS/Resources/zh-Hans.lproj/Localizable.strings" ]] || fail "Simplified Chinese localization is missing"
[[ -f "$SOURCE_ENGLISH_INFO" ]] || fail "English bundle-name localization is missing"
[[ -f "$SOURCE_CHINESE_INFO" ]] || fail "Simplified Chinese bundle-name localization is missing"
[[ -f "$BUNDLED_ENGLISH_INFO" ]] || fail "bundled English bundle-name localization is missing"
[[ -f "$BUNDLED_CHINESE_INFO" ]] || fail "bundled Simplified Chinese bundle-name localization is missing"
grep -F '"CFBundleDisplayName" = "Jingyan";' "$BUNDLED_ENGLISH_INFO" >/dev/null || \
    fail "English bundle display name is invalid"
grep -F '"CFBundleName" = "Jingyan";' "$BUNDLED_ENGLISH_INFO" >/dev/null || \
    fail "English bundle name is invalid"
grep -F '"CFBundleDisplayName" = "经验";' "$BUNDLED_CHINESE_INFO" >/dev/null || \
    fail "Simplified Chinese bundle display name is invalid"
grep -F '"CFBundleName" = "经验";' "$BUNDLED_CHINESE_INFO" >/dev/null || \
    fail "Simplified Chinese bundle name is invalid"
plutil -lint "$BUNDLED_ENGLISH_INFO" "$BUNDLED_CHINESE_INFO" >/dev/null || \
    fail "bundle-name localizations are invalid property lists"
[[ -f "$SOURCE_ICON" ]] || fail "AppIcon source is missing"
[[ -f "$SOURCE_ICNS" ]] || fail "AppIcon icns is missing"
[[ -d "$SOURCE_ICONSET" ]] || fail "AppIcon iconset is missing"
[[ -f "$SOURCE_ICONSET_MANIFEST" ]] || fail "AppIcon iconset manifest is missing"
[[ -f "$BUNDLED_ICON" ]] || fail "bundled AppIcon icns is missing"
cmp "$SOURCE_ICNS" "$BUNDLED_ICON" >/dev/null || fail "bundled AppIcon differs from source"

expected_icon_files=$'icon_128x128.png\nicon_128x128@2x.png\nicon_16x16.png\nicon_16x16@2x.png\nicon_256x256.png\nicon_256x256@2x.png\nicon_32x32.png\nicon_32x32@2x.png\nicon_512x512.png\nicon_512x512@2x.png'
actual_icon_files="$(cd "$SOURCE_ICONSET" && find . -type f -name '*.png' -print | sed 's#^./##' | LC_ALL=C sort)"
[[ "$actual_icon_files" == "$expected_icon_files" ]] || fail "AppIcon representations differ:\n$actual_icon_files"

swift - "$SOURCE_ICON" "$SOURCE_ICONSET" "$SOURCE_ICONSET_MANIFEST" <<'SWIFT'
import AppKit
import Darwin
import Foundation

struct IconCatalog: Decodable {
    let images: [IconEntry]
}

struct IconEntry: Decodable {
    let filename: String
    let idiom: String
    let scale: String
    let size: String
}

func fail(_ message: String) -> Never {
    fputs("FAIL: \(message)\n", stderr)
    exit(1)
}

func bitmap(at url: URL) -> NSBitmapImageRep? {
    guard let data = try? Data(contentsOf: url) else {
        return nil
    }
    return NSBitmapImageRep(data: data)
}

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    fail("expected AppIcon source, iconset, and manifest paths")
}

let sourceURL = URL(fileURLWithPath: arguments[1])
let iconsetURL = URL(fileURLWithPath: arguments[2], isDirectory: true)
let manifestURL = URL(fileURLWithPath: arguments[3])

guard let source = bitmap(at: sourceURL),
      source.pixelsWide == 1024,
      source.pixelsHigh == 1024,
      source.hasAlpha else {
    fail("AppIcon source must be a 1024x1024 image with alpha")
}

let cornerPixels = [(0, 0), (1023, 0), (0, 1023), (1023, 1023)]
for (x, y) in cornerPixels {
    guard source.colorAt(x: x, y: y)?.alphaComponent == 0 else {
        fail("AppIcon source corners must be transparent")
    }
}

let expectedEntries: [String: (size: String, scale: String, pixels: Int)] = [
    "icon_16x16.png": ("16x16", "1x", 16),
    "icon_16x16@2x.png": ("16x16", "2x", 32),
    "icon_32x32.png": ("32x32", "1x", 32),
    "icon_32x32@2x.png": ("32x32", "2x", 64),
    "icon_128x128.png": ("128x128", "1x", 128),
    "icon_128x128@2x.png": ("128x128", "2x", 256),
    "icon_256x256.png": ("256x256", "1x", 256),
    "icon_256x256@2x.png": ("256x256", "2x", 512),
    "icon_512x512.png": ("512x512", "1x", 512),
    "icon_512x512@2x.png": ("512x512", "2x", 1024),
]

let catalog = try JSONDecoder().decode(IconCatalog.self, from: Data(contentsOf: manifestURL))
guard catalog.images.count == expectedEntries.count else {
    fail("AppIcon manifest must contain exactly ten image entries")
}
guard Set(catalog.images.map(\.filename)) == Set(expectedEntries.keys) else {
    fail("AppIcon manifest must map every required representation exactly once")
}

for entry in catalog.images {
    guard let expected = expectedEntries[entry.filename],
          entry.idiom == "mac",
          entry.size == expected.size,
          entry.scale == expected.scale else {
        fail("AppIcon manifest contains an invalid entry for \(entry.filename)")
    }
    let imageURL = iconsetURL.appendingPathComponent(entry.filename)
    guard let image = bitmap(at: imageURL),
          image.pixelsWide == expected.pixels,
          image.pixelsHigh == expected.pixels else {
        fail("AppIcon representation has invalid dimensions: \(entry.filename)")
    }
}
SWIFT

icon_validation_root="$(mktemp -d "${TMPDIR:-/tmp}/jingyan-app-icon.XXXXXX")"
trap 'rm -rf "$icon_validation_root"' EXIT
extracted_iconset="$icon_validation_root/AppIcon.iconset"
iconutil -c iconset "$BUNDLED_ICON" -o "$extracted_iconset" || fail "bundled AppIcon icns is invalid"
actual_icns_files="$(cd "$extracted_iconset" && find . -type f -name '*.png' -print | sed 's#^./##' | LC_ALL=C sort)"
[[ "$actual_icns_files" == "$expected_icon_files" ]] || fail "bundled AppIcon icns representations differ:\n$actual_icns_files"

[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$CONTENTS/Info.plist")" == "dev.jingyan.app" ]] || fail "bundle identifier is invalid"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$CONTENTS/Info.plist")" == "13.0" ]] || fail "minimum macOS version is invalid"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$CONTENTS/Info.plist")" == "AppIcon" ]] || fail "bundle icon is invalid"

architectures="$(lipo -archs "$CONTENTS/MacOS/JingyanInstallerApp")"
[[ " $architectures " == *" arm64 "* ]] || fail "app executable is missing arm64"
[[ " $architectures " == *" x86_64 "* ]] || fail "app executable is missing x86_64"

expected_files=$'CAPTURE.md\nINSTALL.md\nLICENSE\nSKILL.md\nagents/openai.yaml\nreferences/repositories.md\nscripts/jingyan\nscripts/jingyan.py\nscripts/jingyan_bridge.py\nscripts/jingyan_cli_library.py\nscripts/jingyan_library.py\nscripts/jingyan_library_browse.py\nscripts/jingyan_library_sync.py\nscripts/jingyan_repository_git.py'
actual_files="$(cd "$RUNTIME" && find . -type f -print | sed 's#^./##' | LC_ALL=C sort)"
[[ "$actual_files" == "$expected_files" ]] || fail "embedded runtime allowlist differs:\n$actual_files"
[[ -z "$(find "$RUNTIME" \( -name __pycache__ -o -name '*.pyc' -o -name '*.pyo' \) -print)" ]] || \
    fail "embedded runtime contains Python cache or bytecode"

for forbidden in README.md docs tests tools .config.json .codex-plugin plugin.json; do
    [[ ! -e "$RUNTIME/$forbidden" ]] || fail "forbidden runtime content exists: $forbidden"
done

codesign --verify --deep --strict "$APP" || fail "code signature verification failed"
signature_details="$(codesign --display --verbose=4 "$APP" 2>&1)" || \
    fail "cannot inspect app signature"
grep -Fxq 'Signature=adhoc' <<< "$signature_details" || fail "app must use ad-hoc signing"
grep -Fxq 'TeamIdentifier=not set' <<< "$signature_details" || fail "app must not embed a Team ID"
if grep -q '^Authority=' <<< "$signature_details"; then
    fail "app must not embed a developer certificate chain"
fi

[[ -x "$RUNTIME/scripts/jingyan" ]] || fail "CLI launcher must be executable"
private_runtime="$CONTENTS/Frameworks/Python"
[[ -L "$private_runtime" && "$(readlink "$private_runtime")" == "../Resources/Python" ]] || \
    fail "private runtime alias must resolve inside the signed App"
cmp "$REPO_ROOT/installer/macos/scripts/python-runtime.json" "$private_runtime/Notices/python-runtime.json"
[[ -f "$private_runtime/Notices/LICENSE" && -f "$private_runtime/Notices/python-licenses.rst" ]] || \
    fail "upstream notice corpus is missing"
[[ -f "$private_runtime/THIRD_PARTY_NOTICES.md" ]] || fail "runtime provenance notice is missing"
mkdir -p "$icon_validation_root/empty-path" "$icon_validation_root/poison"
printf '%s\n' 'raise RuntimeError("untrusted import")' > "$icon_validation_root/poison/jingyan.py"
cp "$icon_validation_root/poison/jingyan.py" "$icon_validation_root/poison/sitecustomize.py"

for architecture in arm64 x86_64; do
    interpreter="$private_runtime/$architecture/bin/python3.12"
    [[ -x "$interpreter" && "$(lipo -archs "$interpreter")" == "$architecture" ]] || \
        fail "private interpreter has wrong architecture: $architecture"
    [[ -f "$private_runtime/$architecture/lib/python3.12/LICENSE.txt" ]] || \
        fail "CPython license missing: $architecture"
    minimum="$(xcrun vtool -show-build "$interpreter" | awk '$1 == "minos" {print $2; exit}')"
    if [[ -z "$minimum" ]]; then
        minimum="$(xcrun vtool -show-build "$interpreter" | awk '$1 == "version" {print $2; exit}')"
    fi
    awk -F. 'NF >= 2 && ($1 < 13 || ($1 == 13 && $2 == 0 && $3 + 0 == 0)) { success=1 }
        END {exit !success}' <<< "$minimum" || fail "unsupported minimum macOS: $architecture $minimum"
    codesign --verify --strict "$interpreter" || fail "private interpreter signing failed: $architecture"
    if ! /usr/bin/arch "-$architecture" /usr/bin/true 2>/dev/null; then
        echo "SKIP: cannot run $architecture on this host (verified architecture, minimum OS and signature)"
        continue
    fi
    mkdir -p "$icon_validation_root/$architecture"
    reply="$(
        cd "$icon_validation_root/poison"
        printf '{"version":1,"home":"%s","operation":"setup","arguments":{}}\n' "$icon_validation_root/$architecture" |
            /usr/bin/env -i HOME="$icon_validation_root/$architecture" PATH="$icon_validation_root/empty-path" \
                PYTHONPATH="$icon_validation_root/poison" /usr/bin/arch "-$architecture" \
                "$interpreter" -I -S -B "$RUNTIME/scripts/jingyan_bridge.py"
    )"
    printf '%s\n' "$reply" | /usr/bin/arch "-$architecture" "$interpreter" -I -S -B -c \
        'import json, ssl, sys; reply = json.load(sys.stdin); assert reply["ok"] and not reply["result"]["setup_needed"]'
    echo "PASS: private $architecture Python bridge with no system Python (minimum macOS $minimum)"
done

echo "PASS: $APP"
