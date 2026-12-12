#!/usr/bin/env bash
# Validates rendered autoinstall YAML, GRUB config, and bootstrap scripts.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGE_DIR="${1:-$ROOT_DIR/build/stage}"

echo "[validate] Checking bash syntax of scripts..."
bash -n "$ROOT_DIR/scripts/build-iso.sh"
bash -n "$ROOT_DIR/scripts/render-autoinstall.sh"
bash -n "$ROOT_DIR/scripts/validate.sh"
bash -n "$STAGE_DIR/le-gladys-bootstrap/firstboot.sh"
bash -n "$STAGE_DIR/le-gladys-bootstrap/update-issue.sh"

echo "[validate] Checking autoinstall user-data..."
USER_DATA="$STAGE_DIR/nocloud/user-data"
[ -f "$USER_DATA" ] || { echo "ERROR: Missing $USER_DATA" >&2; exit 1; }
head -n 1 "$USER_DATA" | grep -qx '#cloud-config' || { echo "ERROR: Missing #cloud-config header" >&2; exit 1; }
if grep -qE '__[A-Z0-9_]+__' "$USER_DATA"; then
  echo "ERROR: Unrendered placeholder found in $USER_DATA" >&2
  exit 1
fi
grep -qE 'password: "(\$6\$|\$y\$)' "$USER_DATA" || { echo "ERROR: Password hash missing or unhashed" >&2; exit 1; }

if command -v python3 >/dev/null 2>&1 && python3 -c "import yaml" >/dev/null 2>&1; then
  python3 - "$USER_DATA" <<'PY'
import sys, yaml
with open(sys.argv[1], "r", encoding="utf-8") as f:
    doc = yaml.safe_load(f)
assert isinstance(doc, dict) and "autoinstall" in doc, "Missing top-level 'autoinstall' key"
ai = doc["autoinstall"]
assert ai.get("version") == 1, "autoinstall.version must be 1"
assert ai["identity"]["hostname"], "Missing hostname"
assert ai["identity"]["username"], "Missing username"
assert ai["storage"]["layout"]["name"] == "lvm", "Expected lvm storage layout"
print("[validate] PyYAML schema & required autoinstall fields OK.")
PY
fi

echo "[validate] Checking grub.cfg..."
grep -q 'autoinstall ds=nocloud\\;s=/cdrom/nocloud/' "$STAGE_DIR/grub.cfg"
echo "[validate] All checks passed."
