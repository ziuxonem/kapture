#!/bin/bash
# Builds Kapture, installs it to /Applications (quitting the running copy) and launches it.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release -Xswiftc -module-cache-path -Xswiftc "$HOME/may/app/swift-module-cache"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Kapture.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Kapture "$APP/Contents/MacOS/Kapture"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable identity keeps macOS's Screen Recording permission across rebuilds (ad hoc
# signatures change every build). Uses the first local signing certificate found in the
# login keychain ("Screen2Text Local" is the one made under the app's earlier name);
# falls back to ad hoc.
IDENTITY=""
for name in "Kapture Local Signing" "Screen2Text Local"; do
    if security find-certificate -c "$name" >/dev/null 2>&1; then IDENTITY="$name"; break; fi
done
if [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" "$APP"
else
    echo "warning: no local signing certificate; signing ad hoc (permissions reset each build)"
    codesign --force --sign - "$APP"
fi

pkill -x Kapture 2>/dev/null || true
sleep 0.5
rm -rf /Applications/Kapture.app
cp -R "$APP" /Applications/Kapture.app
echo "Installed /Applications/Kapture.app"
open /Applications/Kapture.app
