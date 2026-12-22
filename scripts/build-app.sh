#!/bin/bash
# Builds build/LocalFlow.app. Uses xcodebuild because SwiftPM alone can't compile MLX's GPU code.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -quiet -scheme LocalFlow -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode build
products=.build/xcode/Build/Products/Release
app=build/LocalFlow.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/bin/cp "$products/LocalFlow" "$app/Contents/MacOS/"
/bin/cp -R "$products"/*.bundle "$app/Contents/Resources/"
/bin/cp scripts/Info.plist "$app/Contents/"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
