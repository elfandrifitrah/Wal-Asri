#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' WalAsri/Info.plist)"
APP_DIR="$ROOT_DIR/build/Wal-Asri.app"
DMG_PATH="$ROOT_DIR/build/Wal-Asri-${VERSION}.dmg"

echo "==> 1. Building Universal Wal-Asri.app (Apple Silicon + Intel)"
UNIVERSAL=1 SIGN_IDENTITY="$SIGN_IDENTITY" bash "$ROOT_DIR/scripts/bundle_app.sh"

echo "==> 2. Auditing entitlements & PrivacyInfo.xcprivacy"
bash "$ROOT_DIR/scripts/check_entitlements.sh" "$APP_DIR"

echo "==> 3. Staging drag-to-Applications DMG contents"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/wal-asri-dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$APP_DIR" "$STAGE_DIR/Wal-Asri.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> 4. Creating compressed read-only DMG ($DMG_PATH)"
rm -f "$DMG_PATH"
hdiutil create \
    -volname "Wal-Asri ${VERSION}" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"

if [[ "$SIGN_IDENTITY" != "-" ]]; then
    echo "==> 5. Signing DMG with $SIGN_IDENTITY"
    codesign --force --timestamp -s "$SIGN_IDENTITY" "$DMG_PATH"
fi

echo "==> 6. Verifying DMG integrity"
hdiutil verify "$DMG_PATH"

echo "==> Done!"
ls -lh "$DMG_PATH"
