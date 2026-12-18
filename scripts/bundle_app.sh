#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
UNIVERSAL="${UNIVERSAL:-0}"

echo "==> 1. Generating self-made chime.caf & AppIcon.icns"
if [[ ! -f "WalAsri/Resources/chime.caf" ]]; then
    python3 scripts/generate_chime.py
fi
if [[ ! -f "WalAsri/Resources/AppIcon.icns" ]]; then
    swift scripts/generate_icon.swift
fi

APP_DIR="$ROOT_DIR/build/Wal-Asri.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

if [[ "$UNIVERSAL" == "1" ]]; then
    echo "==> 2. Building Wal-Asri (release universal: arm64 + x86_64)"
    swift build -c release --arch arm64 --product Wal-Asri \
        -Xswiftc -O -Xswiftc -whole-module-optimization -Xlinker -dead_strip
    swift build -c release --arch x86_64 --product Wal-Asri \
        -Xswiftc -O -Xswiftc -whole-module-optimization -Xlinker -dead_strip
    ARM_BIN="$(swift build -c release --arch arm64 --show-bin-path)/Wal-Asri"
    X86_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/Wal-Asri"
    echo "==> 3. Assembling Universal Wal-Asri.app bundle (lipo arm64 + x86_64)"
    lipo -create "$ARM_BIN" "$X86_BIN" -output "$APP_DIR/Contents/MacOS/Wal-Asri"
else
    echo "==> 2. Building Wal-Asri (release, whole-module optimized)"
    swift build -c release --product Wal-Asri \
        -Xswiftc -O -Xswiftc -whole-module-optimization -Xlinker -dead_strip
    BIN_PATH="$(swift build -c release --show-bin-path)/Wal-Asri"
    echo "==> 3. Assembling Wal-Asri.app bundle"
    cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/Wal-Asri"
fi

strip -x "$APP_DIR/Contents/MacOS/Wal-Asri"
cp WalAsri/Info.plist "$APP_DIR/Contents/Info.plist"
cp WalAsri/PrivacyInfo.xcprivacy "$APP_DIR/Contents/Resources/PrivacyInfo.xcprivacy"
cp WalAsri/Resources/chime.caf "$APP_DIR/Contents/Resources/chime.caf"
cp WalAsri/Resources/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
cp -R WalAsri/Resources/en.lproj "$APP_DIR/Contents/Resources/en.lproj"
cp -R WalAsri/Resources/id.lproj "$APP_DIR/Contents/Resources/id.lproj"

echo "==> 4. Signing with App Sandbox entitlements (identity: $SIGN_IDENTITY)"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --options runtime \
        --entitlements WalAsri/WalAsri.entitlements \
        -s - "$APP_DIR"
else
    codesign --force --deep --options runtime --timestamp \
        --entitlements WalAsri/WalAsri.entitlements \
        -s "$SIGN_IDENTITY" "$APP_DIR"
fi

codesign --verify --deep --strict "$APP_DIR"

echo "==> 5. Bundle size & architectures"
lipo -info "$APP_DIR/Contents/MacOS/Wal-Asri"
du -sh "$APP_DIR"
echo "Built: $APP_DIR"
