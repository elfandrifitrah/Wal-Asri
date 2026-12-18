#!/usr/bin/env bash
set -euo pipefail

echo "==> Quitting Waqtu..."
pkill -x Waqtu 2>/dev/null || true

if [[ -d "/Applications/Waqtu.app" ]]; then
    echo "==> Removing /Applications/Waqtu.app..."
    if [[ -w "/Applications" ]]; then
        rm -rf "/Applications/Waqtu.app"
    else
        sudo rm -rf "/Applications/Waqtu.app"
    fi
fi

echo "Waqtu has been uninstalled."
