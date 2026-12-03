#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../../.." && pwd)"
rg -F 'DMG="$REPO_ROOT/dist/Jingyan-$VERSION-macOS-universal.dmg"' \
    "$REPO_ROOT/installer/macos/scripts/build-dmg.sh" >/dev/null
rg -F 'CFBundleShortVersionString' "$REPO_ROOT/installer/macos/scripts/build-dmg.sh" >/dev/null
rg -F '__pycache__' "$REPO_ROOT/installer/macos/scripts/build-app.sh" >/dev/null
rg -F '*.pyc' "$REPO_ROOT/installer/macos/scripts/build-app.sh" >/dev/null
rg -F 'scripts/jingyan_bridge.py' "$SCRIPT_DIR/test_app_bundle.sh" >/dev/null
rg -F 'Frameworks/Python' "$SCRIPT_DIR/test_app_bundle.sh" >/dev/null
rg -F 'prepare-python.py' "$REPO_ROOT/installer/macos/scripts/build-app.sh" >/dev/null
echo 'PASS: versioned release naming and runtime packaging source assertions'
