#!/usr/bin/env bash
# Builds DhabHunt-unsigned.ipa on a Mac. Run from the project root.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "XcodeGen not found. Install it with: brew install xcodegen"
  exit 1
fi

xcodegen generate

xcodebuild \
  -project DhabHunt.xcodeproj \
  -scheme DhabHunt \
  -sdk iphoneos \
  -configuration Release \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build

rm -rf Payload DhabHunt-unsigned.ipa
mkdir Payload
cp -R build/Build/Products/Release-iphoneos/DhabHunt.app Payload/
zip -r DhabHunt-unsigned.ipa Payload
rm -rf Payload

echo "Done: $(pwd)/DhabHunt-unsigned.ipa"
echo "Now sign/install it with your own signing method."
