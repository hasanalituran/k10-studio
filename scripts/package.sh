#!/bin/zsh
# Builds a signed release app and packages it as dist/K10Battery-<version>.zip
set -euo pipefail
cd "$(dirname "$0")/.."

./app/build.sh
APP="app/build/K10 Battery.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DIST="$PWD/dist"
ZIP="$DIST/K10Battery-$VERSION.zip"
mkdir -p "$DIST"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "packaged $ZIP"
