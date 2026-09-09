#!/bin/bash
set -euo pipefail

task_script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
task_repository="$(cd "$task_script_directory/.." && pwd)"
cd "$task_repository"

python3 -c 'import sys; assert sys.version_info >= (3, 9), "Python 3.9 or later is required"'
env PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -v
python3 -B scripts/jingyan.py validate .

if [[ "$(uname -s)" == "Darwin" ]]; then
    swift test --package-path installer/macos --disable-automatic-resolution
    plutil -lint installer/macos/Resources/Info.plist \
        installer/macos/Resources/en.lproj/InfoPlist.strings \
        installer/macos/Resources/en.lproj/Localizable.strings \
        installer/macos/Resources/zh-Hans.lproj/InfoPlist.strings \
        installer/macos/Resources/zh-Hans.lproj/Localizable.strings
else
    echo "macOS app checks require a Mac; Python and Skill checks completed."
fi
