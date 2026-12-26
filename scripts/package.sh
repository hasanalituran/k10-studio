#!/bin/zsh
# Builds a signed release app and packages it as dist/K10-Studio-<version>.dmg
# with a SHA-256 checksum. Uses Developer ID signing + notarization when configured;
# otherwise produces an ad-hoc/development DMG with a clear warning.
set -euo pipefail
cd "$(dirname "$0")/.."

DEFAULT_SIGN_IDENTITY="Apple Development: hasanalituran9@icloud.com (2A3T9M378G)"
REQUIRE_NOTARIZATION="${REQUIRE_NOTARIZATION:-0}"
for arg in "$@"; do
  case "$arg" in
    --require-notarization) REQUIRE_NOTARIZATION=1 ;;
    *)
      echo "usage: $0 [--require-notarization]" >&2
      exit 2
      ;;
  esac
done

RESOLVED_IDENTITY="${SIGN_IDENTITY:-$DEFAULT_SIGN_IDENTITY}"
if [[ "$RESOLVED_IDENTITY" != "-" ]] && ! security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$RESOLVED_IDENTITY"; then
  echo "warning: signing identity not found; using ad-hoc signature" >&2
  RESOLVED_IDENTITY="-"
fi
export SIGN_IDENTITY="$RESOLVED_IDENTITY"

NOTARY_COMPLETE=0
if [[ "$RESOLVED_IDENTITY" == "Developer ID Application"* && -n "${NOTARY_APPLE_ID:-}" && -n "${NOTARY_TEAM_ID:-}" && -n "${NOTARY_PASSWORD:-}" ]]; then
  NOTARY_COMPLETE=1
fi
if [[ "$NOTARY_COMPLETE" -ne 1 && "$REQUIRE_NOTARIZATION" == "1" ]]; then
  echo "error: notarization required but prerequisites are missing (need Developer ID Application identity plus NOTARY_APPLE_ID, NOTARY_TEAM_ID, NOTARY_PASSWORD)." >&2
  exit 1
fi

./app/build.sh
APP="app/build/K10 Studio.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DIST="$PWD/dist"
DMG="$DIST/K10-Studio-$VERSION.dmg"
CHECKSUM="$DMG.sha256"
mkdir -p "$DIST"
rm -f "$DMG" "$CHECKSUM"

STAGE_DIR=$(mktemp -d "${TMPDIR:-/tmp}/k10-studio-dmg.XXXXXX")
cleanup() {
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

cp -R "$APP" "$STAGE_DIR/K10 Studio.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create -volname "K10 Studio" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG" >/dev/null

if [[ "$RESOLVED_IDENTITY" == "Developer ID Application"* ]]; then
  codesign --force --options runtime --timestamp --sign "$RESOLVED_IDENTITY" "$DMG"
else
  codesign --force --sign "$RESOLVED_IDENTITY" --timestamp=none "$DMG"
fi

if [[ "$NOTARY_COMPLETE" -eq 1 ]]; then
  xcrun notarytool submit "$DMG" --apple-id "$NOTARY_APPLE_ID" --team-id "$NOTARY_TEAM_ID" --password "$NOTARY_PASSWORD" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
  echo "notarized $DMG"
else
  echo "warning: DMG is not notarized (identity: $RESOLVED_IDENTITY); recipients may need Gatekeeper approval." >&2
fi

(cd "$DIST" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$CHECKSUM")")
echo "packaged $DMG"
echo "checksum $CHECKSUM"
