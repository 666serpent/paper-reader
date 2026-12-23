#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
python3 Tools/setup-models.py --verify
if [[ ! -d StillReader.xcodeproj ]]; then xcodegen generate; fi
xcodebuild -workspace StillReader.xcworkspace -scheme StillReader -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build/iphone CODE_SIGNING_ALLOWED=NO build
