#!/bin/bash
# Build, sign, notarize and package Gears into build/release/.
#
#   scripts/release.sh             # the version in project.yml
#   NOTARIZE=0 scripts/release.sh  # signed only: to try it here, not to publish
#
# Notarizing uses an App Store Connect API key: NOTARY_KEY (the .p8 file), NOTARY_KEY_ID and
# NOTARY_ISSUER, read from ~/.appstoreconnect/notary.env when they aren't set.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -nE 's/^ *MARKETING_VERSION: "?([^"]+)"?$/\1/p' project.yml)
IDENTITY="Developer ID Application: Xingyi Liao (HMDAVG9B8J)"
OUT=build/release
NOTARY=()
if [ "${NOTARIZE:-1}" != 0 ]; then
  if [ -z "${NOTARY_KEY:-}" ] && [ -r "$HOME/.appstoreconnect/notary.env" ]; then
    # shellcheck disable=SC1091
    . "$HOME/.appstoreconnect/notary.env"
  fi
  : "${NOTARY_KEY:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER:?}"
  NOTARY=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
  # Before the build, not after it: the credentials must work now.
  xcrun notarytool history "${NOTARY[@]}" >/dev/null || { echo "notarytool can't sign in with these credentials" >&2; exit 1; }
else
  echo "▸ not notarizing: don't publish this build"
fi

echo "▸ Gears $VERSION"
rm -rf "$OUT"; mkdir -p "$OUT/dmg"
scripts/test.sh
xcodegen generate --quiet
xcodebuild -project Gears.xcodeproj -scheme Gears -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="$IDENTITY" OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build -quiet
APP="$OUT/dmg/Gears.app"
ditto build/DerivedData/Build/Products/Release/Gears.app "$APP"
# Or Spotlight and Open With would offer this copy too.
rm -rf build/DerivedData

for arch in arm64 x86_64; do
  lipo "$APP/Contents/MacOS/Gears" -verify_arch "$arch" || { echo "no $arch slice" >&2; exit 1; }
done
codesign --verify --deep --strict "$APP"
# The switches for tests, one of which skips the signature check, must not be in a release.
if strings - "$APP/Contents/MacOS/Gears" | grep -q GEARS_SKIP_SIGNATURE; then
  echo "this is a debug build" >&2; exit 1
fi

if [ ${#NOTARY[@]} -gt 0 ]; then
  echo "▸ notarize the app"
  ditto -c -k --keepParent "$APP" "$OUT/notarize.zip"
  xcrun notarytool submit "$OUT/notarize.zip" "${NOTARY[@]}" --wait
  xcrun stapler staple "$APP"
  spctl --assess --type execute "$APP"
  rm "$OUT/notarize.zip"
fi

echo "▸ dmg"
DMG="$OUT/Gears-$VERSION.dmg"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -quiet -volname "Gears $VERSION" -srcfolder "$OUT/dmg" -fs APFS -format ULFO -ov "$DMG"
codesign --sign "$IDENTITY" --timestamp "$DMG"
if [ ${#NOTARY[@]} -gt 0 ]; then
  xcrun notarytool submit "$DMG" "${NOTARY[@]}" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature "$DMG"
  # Only the disk image stays: a loose copy would show up in Spotlight and Open With.
  rm -rf "$OUT/dmg"
fi
(cd "$OUT" && shasum -a 256 ./*.dmg | sed 's| \./| |' > SHA256SUMS)
ls -lh "$OUT"
