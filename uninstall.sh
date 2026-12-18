#!/usr/bin/env bash
set -euo pipefail

echo "==> Quitting Wal-Asri..."
pkill -x Wal-Asri 2>/dev/null || true

if [[ -d "/Applications/Wal-Asri.app" ]]; then
    echo "==> Removing /Applications/Wal-Asri.app..."
    if [[ -w "/Applications" ]]; then
        rm -rf "/Applications/Wal-Asri.app"
    else
        sudo rm -rf "/Applications/Wal-Asri.app"
    fi
fi

echo "Wal-Asri has been uninstalled."
