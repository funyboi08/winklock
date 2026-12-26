#!/bin/bash
# Builds build/Winklock.app. Needs only Apple's Command Line Tools, not Xcode.
#
#   scripts/build.sh            build the app
#   scripts/build.sh --dmg      also make dist/Winklock.dmg for a GitHub release
#
# Set SIGN_IDENTITY to a "Developer ID Application" certificate to sign for distribution.
set -euo pipefail
cd "$(dirname "$0")/.."

app=build/Winklock.app
swift build -c release --product Winklock -Xswiftc -Osize -Xlinker -dead_strip
if [ ! -f build/Winklock.icns ]; then
    swift build -c release --product winklock-dev
    mkdir -p build
    .build/release/winklock-dev icon build/Winklock.iconset
    iconutil -c icns build/Winklock.iconset -o build/Winklock.icns
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Winklock "$app/Contents/MacOS/Winklock"
strip -rSTx "$app/Contents/MacOS/Winklock"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp build/Winklock.icns "$app/Contents/Resources/Winklock.icns"

# The hardened runtime stops other programs from injecting code into Winklock.
codesign --force --options runtime --entitlements Resources/Winklock.entitlements --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app ($(du -sh "$app" | cut -f1 | tr -d ' '))"

if [ "${1:-}" = "--dmg" ]; then
    # A disk image with the app and a shortcut to the Applications folder, to drag one onto the other.
    disk=$(mktemp -d)
    trap 'rm -rf "$disk"' EXIT
    chmod 755 "$disk"
    ditto "$app" "$disk/Winklock.app"
    ln -s /Applications "$disk/Applications"
    cp LICENSE "$disk/LICENSE.txt"
    mkdir -p dist
    hdiutil create -quiet -ov -volname Winklock -fs HFS+ -format UDZO -imagekey zlib-level=9 -srcfolder "$disk" dist/Winklock.dmg
    (cd dist && shasum -a 256 Winklock.dmg | tee Winklock.dmg.sha256)
fi
