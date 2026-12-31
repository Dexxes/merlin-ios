#!/bin/sh
# Compiles the app icon (light, dark, tinted) into AppIcon/Assets.car.
# Needs macOS with Xcode. xtool has no actool, so the result is committed and
# copied into the app bundle via "resources" in xtool.yml. Run after changing
# any image in AppIcon.appiconset.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Icon.xcassets" "$tmp/out" AppIcon
cp -R Sources/Merlin/Assets.xcassets/AppIcon.appiconset "$tmp/Icon.xcassets/"
xcrun actool "$tmp/Icon.xcassets" --compile "$tmp/out" \
    --platform iphoneos --minimum-deployment-target 18.0 \
    --target-device iphone --target-device ipad \
    --app-icon AppIcon --output-partial-info-plist "$tmp/partial.plist" \
    --errors --warnings
cp "$tmp/out/Assets.car" AppIcon/Assets.car
xcrun assetutil --info AppIcon/Assets.car
