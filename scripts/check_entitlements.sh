#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="${1:-$ROOT_DIR/build/Wal-Asri.app}"

if [[ ! -d "$APP_DIR" ]]; then
    echo "FAIL: $APP_DIR not found. Run scripts/bundle_app.sh first." >&2
    exit 1
fi

ENTITLEMENTS_XML="$(codesign -d --entitlements :- "$APP_DIR" 2>/dev/null)"

python3 - "$ENTITLEMENTS_XML" <<'PY'
import plistlib, sys

raw = sys.argv[1].encode("utf-8")
data = plistlib.loads(raw)

expected = {
    "com.apple.security.app-sandbox": True,
    "com.apple.security.personal-information.location": True,
    "com.apple.security.network.client": True,
}

if data != expected:
    print("FAIL: Entitlements mismatch!", file=sys.stderr)
    print(f"Expected: {expected}", file=sys.stderr)
    print(f"Actual:   {data}", file=sys.stderr)
    sys.exit(1)

print("PASS: Exact least-privilege App Sandbox entitlements verified:")
for k, v in sorted(data.items()):
    print(f"  - {k} = {v}")
PY

# Verify PrivacyInfo.xcprivacy is bundled and declares UserDefaults CA92.1
PRIVACY_FILE="$APP_DIR/Contents/Resources/PrivacyInfo.xcprivacy"
python3 - "$PRIVACY_FILE" <<'PY'
import plistlib, sys

with open(sys.argv[1], "rb") as f:
    p = plistlib.load(f)

assert p.get("NSPrivacyTracking") is False, "NSPrivacyTracking must be false"
assert p.get("NSPrivacyCollectedDataTypes") == [], "NSPrivacyCollectedDataTypes must be empty"
apis = p.get("NSPrivacyAccessedAPITypes", [])
assert any(
    a.get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategoryUserDefaults"
    and "CA92.1" in a.get("NSPrivacyAccessedAPITypeReasons", [])
    for a in apis
), "UserDefaults CA92.1 declaration missing"

print("PASS: PrivacyInfo.xcprivacy verified (no tracking, Data Not Collected, UserDefaults CA92.1).")
PY
