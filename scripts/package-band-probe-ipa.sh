#!/bin/bash
# BandProbe の署名なし IPA を作る。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
STAGING_DIR="$BUILD_DIR/BandProbe"
IPA="$BUILD_DIR/BandProbe.ipa"

cd "$ROOT_DIR/BandProbe"
rm -rf "$STAGING_DIR"
rm -f "$IPA"
xcodegen generate

xcodebuild \
  -project BandProbe.xcodeproj \
  -scheme BandProbe \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY='' \
  build

APP="$BUILD_DIR/Build/Products/Release-iphoneos/BandProbe.app"
test -d "$APP"
mkdir -p "$STAGING_DIR/Payload"
ditto "$APP" "$STAGING_DIR/Payload/BandProbe.app"
cd "$STAGING_DIR"
ditto -c -k --sequesterRsrc --keepParent Payload "$IPA"
unzip -tq "$IPA"
echo "Created $IPA"
