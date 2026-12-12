#!/usr/bin/env bash
# Renders nocloud/user-data, nocloud/meta-data, boot/grub/grub.cfg, and
# le-gladys-bootstrap/ into a staging directory from config.env.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_FILE="${1:-$ROOT_DIR/config.env}"
STAGE_DIR="${2:-$ROOT_DIR/build/stage}"

if [ ! -f "$CONFIG_FILE" ]; then
  if [ -f "$ROOT_DIR/config.env.example" ]; then
    CONFIG_FILE="$ROOT_DIR/config.env.example"
  else
    echo "ERROR: Missing config file: $CONFIG_FILE" >&2
    exit 1
  fi
fi

# Strip optional CR if edited on Windows
# shellcheck disable=SC1090
eval "$(sed 's/\r$//' "$CONFIG_FILE" | grep -E '^[A-Za-z_][A-Za-z0-9_]*=')"

HOSTNAME="${HOSTNAME:-le-gladys}"
USERNAME="${USERNAME:-gladys}"
PASSWORD="${PASSWORD:-gladys}"
SSH_AUTHORIZED_KEY="${SSH_AUTHORIZED_KEY:-}"
ALLOW_SSH_PASSWORD="${ALLOW_SSH_PASSWORD:-true}"
LOCALE="${LOCALE:-en_US.UTF-8}"
KEYBOARD_LAYOUT="${KEYBOARD_LAYOUT:-us}"
TIMEZONE="${TIMEZONE:-Europe/Paris}"
GLADYS_REPO_URL="${GLADYS_REPO_URL:-https://github.com/BeatSkip/Le-Gladys.git}"
GLADYS_REPO_REF="${GLADYS_REPO_REF:-feat/mistral-replace-gladys-plus}"
GLADYS_IMAGE="${GLADYS_IMAGE:-}"
GLADYS_PORT="${GLADYS_PORT:-80}"
INSTALL_TAILSCALE="${INSTALL_TAILSCALE:-false}"

# Hash password with SHA-512 crypt unless already hashed ($6$ or $y$)
case "$PASSWORD" in
  '$6$'*|'$y$'*)
    PASSWORD_HASH="$PASSWORD"
    ;;
  *)
    if command -v openssl >/dev/null 2>&1; then
      PASSWORD_HASH="$(printf '%s' "$PASSWORD" | openssl passwd -6 -stdin)"
    elif command -v mkpasswd >/dev/null 2>&1; then
      PASSWORD_HASH="$(printf '%s' "$PASSWORD" | mkpasswd -m sha-512 -s)"
    else
      echo "ERROR: Need openssl or mkpasswd to hash PASSWORD." >&2
      exit 1
    fi
    ;;
esac

rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/nocloud" "$STAGE_DIR/le-gladys-bootstrap"

ALLOW_SSH_PW_LOWER="$(printf '%s' "$ALLOW_SSH_PASSWORD" | tr '[:upper:]' '[:lower:]')"
if [ -n "$SSH_AUTHORIZED_KEY" ]; then
  SSH_BLOCK="$(printf '    authorized-keys:\n      - "%s"' "$SSH_AUTHORIZED_KEY")"
else
  SSH_BLOCK="    authorized-keys: []"
fi

# Render template via ENVIRON in awk (literal replacement, safe for /, &, $, etc.)
export R_HOSTNAME="$HOSTNAME" \
  R_USERNAME="$USERNAME" \
  R_PASSWORD_HASH="$PASSWORD_HASH" \
  R_ALLOW_SSH_PASSWORD="$ALLOW_SSH_PW_LOWER" \
  R_SSH_BLOCK="$SSH_BLOCK" \
  R_LOCALE="$LOCALE" \
  R_KEYBOARD_LAYOUT="$KEYBOARD_LAYOUT" \
  R_TIMEZONE="$TIMEZONE"

awk '
function replace_all(str, needle, val,    pos, out, nlen) {
  out = ""
  nlen = length(needle)
  while ((pos = index(str, needle)) > 0) {
    out = out substr(str, 1, pos - 1) val
    str = substr(str, pos + nlen)
  }
  return out str
}
{
  sub(/\r$/, "")
  line = $0
  line = replace_all(line, "__HOSTNAME__", ENVIRON["R_HOSTNAME"])
  line = replace_all(line, "__USERNAME__", ENVIRON["R_USERNAME"])
  line = replace_all(line, "__PASSWORD_HASH__", ENVIRON["R_PASSWORD_HASH"])
  line = replace_all(line, "__ALLOW_SSH_PASSWORD__", ENVIRON["R_ALLOW_SSH_PASSWORD"])
  line = replace_all(line, "__SSH_AUTHORIZED_KEYS_BLOCK__", ENVIRON["R_SSH_BLOCK"])
  line = replace_all(line, "__LOCALE__", ENVIRON["R_LOCALE"])
  line = replace_all(line, "__KEYBOARD_LAYOUT__", ENVIRON["R_KEYBOARD_LAYOUT"])
  line = replace_all(line, "__TIMEZONE__", ENVIRON["R_TIMEZONE"])
  print line
}
' "$ROOT_DIR/templates/autoinstall.yaml.tmpl" > "$STAGE_DIR/nocloud/user-data"

cat > "$STAGE_DIR/nocloud/meta-data" <<EOF
instance-id: le-gladys-$(date +%Y%m%d%H%M%S)
local-hostname: ${HOSTNAME}
EOF

cp "$ROOT_DIR/templates/grub.cfg.tmpl" "$STAGE_DIR/grub.cfg"
cp -a "$ROOT_DIR/templates/bootstrap/." "$STAGE_DIR/le-gladys-bootstrap/"

# Strip any accidental CRLF from shell scripts / systemd units
sed -i 's/\r$//' "$STAGE_DIR/grub.cfg" "$STAGE_DIR/le-gladys-bootstrap/"*

cat > "$STAGE_DIR/le-gladys-bootstrap/config.env" <<EOF
GLADYS_REPO_URL=${GLADYS_REPO_URL}
GLADYS_REPO_REF=${GLADYS_REPO_REF}
GLADYS_IMAGE=${GLADYS_IMAGE}
GLADYS_PORT=${GLADYS_PORT}
TIMEZONE=${TIMEZONE}
INSTALL_TAILSCALE=${INSTALL_TAILSCALE}
EOF

echo "[render] Rendered autoinstall stage into $STAGE_DIR"
