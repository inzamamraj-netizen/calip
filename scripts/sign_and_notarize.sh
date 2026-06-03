#!/usr/bin/env bash
# Sign and notarize Calip for distribution.
# Requires: Developer ID Application certificate, notarytool keychain profile.
# Usage: scripts/sign_and_notarize.sh <path-to-app> [keychain-profile]

set -euo pipefail

APP="${1:-build/Build/Products/Release/Calip.app}"
PROFILE="${2:-precision-measure-pro-notarize}"

if [ ! -d "$APP" ]; then
  echo "App not found at $APP" >&2
  exit 1
fi

IDENTITY="Developer ID Application"
ENTITLEMENTS="$(cd "$(dirname "$0")/.." && pwd)/Calip/App/Calip.entitlements"

echo "==> Stripping extended attributes"
/usr/bin/xattr -cr "$APP"

echo "==> Signing nested frameworks and dylibs"
/usr/bin/find "$APP" -type d -name '*.framework' -print0 | \
  /usr/bin/xargs -0 -I{} /usr/bin/codesign --force --options runtime --timestamp --sign "$IDENTITY" --deep {} || true
/usr/bin/find "$APP" -type f -name '*.dylib' -print0 | \
  /usr/bin/xargs -0 -I{} /usr/bin/codesign --force --options runtime --timestamp --sign "$IDENTITY" {} || true

echo "==> Signing main bundle"
/usr/bin/codesign --force --options runtime --timestamp \
  --entitlements "$ENTITLEMENTS" \
  --sign "$IDENTITY" \
  "$APP"

echo "==> Verifying"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP"
/usr/bin/spctl --assess --type execute --verbose "$APP"

echo "==> Creating zip for notarytool"
TMP="$(mktemp -d)"
ZIP="$TMP/Calip.zip"
/usr/bin/ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> Submitting to notarytool"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait

echo "==> Stapling notarization ticket"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

echo "==> Done. App at: $APP"
