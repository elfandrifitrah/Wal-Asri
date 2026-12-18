#!/usr/bin/env bash
set -euo pipefail

# Wal-Asri: Salah and Khusyuk — one-command macOS installer
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/elfandrifitrah/Wal-Asri/main/install.sh | bash
# Optional flags:
#   --from-source   Build locally from Swift source instead of downloading the prebuilt DMG

REPO="${WALASRI_REPO:-elfandrifitrah/Wal-Asri}"
BRANCH="${WALASRI_BRANCH:-main}"
VERSION="${WALASRI_VERSION:-1.0.0}"
INSTALL_DIR="/Applications"
APP_NAME="Wal-Asri.app"
FROM_SOURCE=0

for arg in "$@"; do
    case "$arg" in
        --from-source) FROM_SOURCE=1 ;;
    esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: Wal-Asri is a macOS application (requires macOS 14 Sonoma or newer)." >&2
    exit 1
fi

MACOS_MAJOR="$(sw_vers -productVersion | awk -F. '{print $1}')"
if (( MACOS_MAJOR < 14 )); then
    echo "Error: Wal-Asri requires macOS 14 Sonoma or newer (detected macOS $(sw_vers -productVersion))." >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/wal-asri-install.XXXXXX")"
MOUNT_DIR=""

cleanup() {
    if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
        hdiutil detach "$MOUNT_DIR" -quiet || true
    fi
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

install_from_dmg() {
    local dmg_file="$WORK_DIR/Wal-Asri.dmg"
    local release_url="https://github.com/${REPO}/releases/latest/download/Wal-Asri-${VERSION}.dmg"
    local raw_url="https://raw.githubusercontent.com/${REPO}/${BRANCH}/releases/Wal-Asri-${VERSION}.dmg"

    echo "==> Downloading Wal-Asri ${VERSION} (Universal: Apple Silicon + Intel)..."
    if ! curl -fSL --progress-bar "$release_url" -o "$dmg_file" 2>/dev/null; then
        curl -fSL --progress-bar "$raw_url" -o "$dmg_file"
    fi

    echo "==> Verifying disk image..."
    hdiutil verify "$dmg_file" >/dev/null

    MOUNT_DIR="$WORK_DIR/mnt"
    mkdir -p "$MOUNT_DIR"
    hdiutil attach "$dmg_file" -mountpoint "$MOUNT_DIR" -nobrowse -quiet

    if [[ ! -d "$MOUNT_DIR/$APP_NAME" ]]; then
        echo "Error: $APP_NAME not found inside downloaded DMG." >&2
        exit 1
    fi

    install_app_bundle "$MOUNT_DIR/$APP_NAME"
}

install_from_source() {
    if ! command -v swift >/dev/null 2>&1; then
        echo "Error: Swift Command Line Tools not found. Install them with: xcode-select --install" >&2
        exit 1
    fi

    echo "==> Cloning ${REPO}..."
    git clone --depth 1 --branch "$BRANCH" "https://github.com/${REPO}.git" "$WORK_DIR/src"
    echo "==> Building Wal-Asri from source..."
    bash "$WORK_DIR/src/scripts/bundle_app.sh"
    install_app_bundle "$WORK_DIR/src/build/$APP_NAME"
}

install_app_bundle() {
    local src_app="$1"
    local target_app="$INSTALL_DIR/$APP_NAME"

    # Stop any running instance (including previous Waqtu name) cleanly before replacing
    pkill -x Wal-Asri 2>/dev/null || true
    pkill -x Waqtu 2>/dev/null || true

    echo "==> Installing to $target_app..."
    if [[ -w "$INSTALL_DIR" ]]; then
        rm -rf "$target_app"
        cp -R "$src_app" "$target_app"
    else
        sudo rm -rf "$target_app"
        sudo cp -R "$src_app" "$target_app"
    fi

    # Clear quarantine attribute on personal ad-hoc builds so macOS Gatekeeper allows launch
    xattr -cr "$target_app" 2>/dev/null || true
}

if [[ "$FROM_SOURCE" == "1" ]]; then
    install_from_source
else
    install_from_dmg
fi

echo "==> Launching Wal-Asri..."
open "$INSTALL_DIR/$APP_NAME"

echo ""
echo "Wal-Asri: Salah and Khusyuk is installed at $INSTALL_DIR/$APP_NAME."
echo "Tip: Click the floating pill to expand, drag to move, or press Ctrl+Option+P to show/hide."
