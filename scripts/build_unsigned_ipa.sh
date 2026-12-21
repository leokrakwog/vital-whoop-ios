#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

command -v xcodegen >/dev/null 2>&1 || { echo "Install XcodeGen: brew install xcodegen" >&2; exit 1; }
xcodegen generate
xcodebuild \
  -project VITAL.xcodeproj \
  -scheme VITAL \
  -sdk iphoneos \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="build/Build/Products/Release-iphoneos/VITAL.app"
test -d "$APP_PATH"
rm -rf build/ipa
mkdir -p build/ipa/Payload
ditto "$APP_PATH" build/ipa/Payload/VITAL.app
(cd build/ipa && /usr/bin/zip -qr ../../VITAL-unsigned.ipa Payload)
echo "Created: $ROOT/VITAL-unsigned.ipa"
