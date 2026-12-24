#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SIGN_IDENTITY="${SIGN_IDENTITY:-Apple Development: hasanalituran9@icloud.com (2A3T9M378G)}"
APP_NAME="K10 Battery"
BUILD_DIR="$PWD/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"

swift build -c release --package-path "$PWD"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
cp ".build/release/K10Battery" "$APP_DIR/Contents/MacOS/K10Battery"

codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP_DIR"
codesign --verify --strict "$APP_DIR"
codesign -dv "$APP_DIR" 2>&1 | grep -E "Identifier|Authority|TeamIdentifier"
echo "built $APP_DIR"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_DIR" "/Applications/$APP_NAME.app"
  codesign --verify --strict "/Applications/$APP_NAME.app"
  echo "installed /Applications/$APP_NAME.app"
fi
