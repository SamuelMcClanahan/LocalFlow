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
# Liquid Glass on macOS 26 and later, and a flat AppIcon.icns for macOS 15.
xcrun actool scripts/AppIcon.icon --compile "$app/Contents/Resources" --app-icon AppIcon \
  --output-partial-info-plist .build/icon.plist --platform macosx --target-device mac \
  --minimum-deployment-target 15.0 --errors --output-format human-readable-text >/dev/null
/bin/cp scripts/Credits.html LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
# A certificate keeps the Accessibility permission across rebuilds. Without one ("-"), macOS
# treats every build as a new app and the permission must be granted again.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  # Lists only certificates that have their private key. Not -v: that hides self-signed ones, which
  # sign fine.
  SIGN_IDENTITY=$(security find-identity -p codesigning | awk '/"LocalFlow Signing"/ { id = $2 } END { print id }')
fi
if [ -z "$SIGN_IDENTITY" ]; then
  echo "No signing certificate found: macOS will ask for Accessibility again" >&2
  SIGN_IDENTITY=-
fi
codesign --force --sign "$SIGN_IDENTITY" "$app"
codesign --verify --strict "$app"
echo "Built $app"
