#!/bin/bash
# Builds a universal (Apple silicon + Intel) Kapture.app for a GitHub release and zips it to
# .build/dist/Kapture-<version>.zip. The version comes from Resources/Info.plist.
# The app is signed ad hoc: a local certificate means nothing on other Macs.
set -euo pipefail
cd "$(dirname "$0")/.."
CACHE="$HOME/may/app/swift-module-cache"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)

for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx15.0" -Xswiftc -module-cache-path -Xswiftc "$CACHE"
done

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Kapture.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create .build/arm64-apple-macosx/release/Kapture .build/x86_64-apple-macosx/release/Kapture \
     -output "$APP/Contents/MacOS/Kapture"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

mkdir -p .build/dist
ZIP=".build/dist/Kapture-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "$ZIP"
echo "Built $ZIP ($(lipo -archs "$APP/Contents/MacOS/Kapture"))"
