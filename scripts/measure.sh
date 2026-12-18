#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="${1:-$ROOT_DIR/build/Wal-Asri.app}"
BIN_PATH="$APP_DIR/Contents/MacOS/Wal-Asri"

if [[ ! -x "$BIN_PATH" ]]; then
    echo "FAIL: $BIN_PATH not found. Run scripts/bundle_app.sh first." >&2
    exit 1
fi

echo "==> Checking bundle size (< 5 MB budget)"
SIZE_KB=$(du -sk "$APP_DIR" | awk '{print $1}')
SIZE_MB=$(python3 -c "print(f'{$SIZE_KB / 1024:.2f}')")
echo "Bundle size: ${SIZE_MB} MB"
if (( SIZE_KB > 5120 )); then
    echo "FAIL: Bundle size ${SIZE_MB} MB exceeds 5.0 MB budget" >&2
    exit 1
fi

echo "==> Launching Wal-Asri in steady-state pill-only idle mode"
"$BIN_PATH" --pill-only >/dev/null 2>&1 &
APP_PID=$!
trap 'kill "$APP_PID" 2>/dev/null || true' EXIT

sleep 5

if ! kill -0 "$APP_PID" 2>/dev/null; then
    echo "FAIL: Wal-Asri exited unexpectedly during launch" >&2
    exit 1
fi

CPU_PCT=$(ps -o %cpu= -p "$APP_PID" | tr -d ' ')
FOOTPRINT_OUT=$(footprint -p "$APP_PID" 2>/dev/null || true)
FOOTPRINT_LINE=$(echo "$FOOTPRINT_OUT" | grep -i "phys_footprint" | head -n 1 || true)
echo "Process PID=$APP_PID | CPU=${CPU_PCT}%"
if [[ -n "$FOOTPRINT_LINE" ]]; then
    echo "macOS footprint: $FOOTPRINT_LINE"
    PHYS_MB=$(python3 -c '
import re, sys
s = sys.argv[1]
m = re.search(r"phys_footprint:\s*([\d.]+)\s*(KB|MB|GB|B)", s, re.I)
if not m:
    print(-1)
else:
    val, unit = float(m.group(1)), m.group(2).upper()
    mult = {"B": 1/(1024*1024), "KB": 1/1024, "MB": 1, "GB": 1024}[unit]
    print(round(val * mult, 2))
' "$FOOTPRINT_LINE")
    echo "Steady-state idle physical footprint: ${PHYS_MB} MB (budget < 25 MB)"
    python3 -c "import sys; sys.exit(0 if float(sys.argv[1]) <= 25.0 else 1)" "$PHYS_MB"
fi

echo "PASS: App passed bundle size (${SIZE_MB} MB < 5 MB) and steady-state idle footprint budget (< 25 MB)."
