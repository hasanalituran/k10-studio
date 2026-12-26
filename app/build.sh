#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SIGN_IDENTITY="${SIGN_IDENTITY:-Apple Development: hasanalituran9@icloud.com (2A3T9M378G)}"
APP_NAME="K10 Studio"
BUILD_DIR="$PWD/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"

INSTALL=0
APP_STORE=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --app-store) APP_STORE=1 ;;
    *)
      echo "usage: $0 [--install] [--app-store]" >&2
      exit 2
      ;;
  esac
done

SWIFT_FLAGS=()
if [[ $APP_STORE -eq 1 ]]; then
  # Compiles out the private IOKit power-source SPI (menu bar only).
  SWIFT_FLAGS+=(-Xswiftc -DAPP_STORE_BUILD)
fi

swift build -c release --package-path "$PWD" "${SWIFT_FLAGS[@]}"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
cp Resources/PrivacyInfo.xcprivacy "$APP_DIR/Contents/Resources/PrivacyInfo.xcprivacy"
cp Resources/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
cp ".build/release/K10Battery" "$APP_DIR/Contents/MacOS/K10Battery"

if [[ "$SIGN_IDENTITY" != "-" ]] && ! security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$SIGN_IDENTITY"; then
  echo "warning: signing identity not found; using ad-hoc signature"
  echo "warning: Input Monitoring must be re-enabled after each rebuild when ad-hoc signed"
  SIGN_IDENTITY="-"
fi

case "$SIGN_IDENTITY" in
  "Developer ID Application"*)
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
    ;;
  *)
    codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP_DIR"
    ;;
esac
codesign --verify --strict "$APP_DIR"
codesign -dv "$APP_DIR" 2>&1 | grep -E "Identifier|Authority|TeamIdentifier" || true
echo "built $APP_DIR"

if [[ $INSTALL -eq 1 ]]; then
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_DIR" "/Applications/$APP_NAME.app"
  codesign --verify --strict "/Applications/$APP_NAME.app"
  echo "installed /Applications/$APP_NAME.app"
fi
