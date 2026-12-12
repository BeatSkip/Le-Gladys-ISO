#!/usr/bin/env bash
# Builds a TINY (~63 MB) bootable UEFI + BIOS Debian 12 Netboot ISO that
# automatically installs Debian 12 + Docker + Le-Gladys (Mistral edition).
# ~60x smaller than the 3.9 GB offline Ubuntu Live Server ISO.
#
# Usage:
#   ./scripts/build-mini-iso.sh [path/to/config.env]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_FILE="${1:-$ROOT_DIR/config.env}"
[ -f "$CONFIG_FILE" ] || CONFIG_FILE="$ROOT_DIR/config.env.example"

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
GLADYS_REPO_REF="${GLADYS_REPO_REF:-master}"
GLADYS_IMAGE="${GLADYS_IMAGE:-}"
GLADYS_PORT="${GLADYS_PORT:-80}"
INSTALL_TAILSCALE="${INSTALL_TAILSCALE:-false}"

DEBIAN_BASE_URL="https://deb.debian.org/debian/dists/bookworm/main/installer-amd64/current/images"
MINI_ISO_URL="${DEBIAN_BASE_URL}/netboot/mini.iso"
OUTPUT_MINI_ISO_NAME="${OUTPUT_MINI_ISO_NAME:-le-gladys-mini-debian12-amd64.iso}"

CACHE_DIR="$ROOT_DIR/cache"
DIST_DIR="$ROOT_DIR/dist"
WORK_DIR="$ROOT_DIR/build/mini"

mkdir -p "$CACHE_DIR" "$DIST_DIR"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/overlay/le-gladys-bootstrap"

log() { printf '\033[1;34m[le-gladys-mini-iso]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[le-gladys-mini-iso]\033[0m %s\n' "$*" >&2; exit 1; }

for cmd in curl xorriso awk openssl sha256sum cpio gzip; do
  command -v "$cmd" >/dev/null 2>&1 || die "Missing required tool: $cmd"
done

# 1. Hash password
case "$PASSWORD" in
  '$6$'*|'$y$'*) PASSWORD_HASH="$PASSWORD" ;;
  *) PASSWORD_HASH="$(printf '%s' "$PASSWORD" | openssl passwd -6 -stdin)" ;;
esac

# 2. Download & verify official 62 MB Debian 12 netboot mini.iso
BASE_ISO="$CACHE_DIR/debian-12-netboot-mini-amd64.iso"
EXPECTED_SHA="$(curl -fsSL "${DEBIAN_BASE_URL}/SHA256SUMS" | awk '$2 == "./netboot/mini.iso" || $2 == "netboot/mini.iso" {print $1; exit}' || true)"

if [ ! -f "$BASE_ISO" ]; then
  log "Downloading ${MINI_ISO_URL} (~62 MB)..."
  curl -fL --retry 3 --progress-bar -o "${BASE_ISO}.part" "$MINI_ISO_URL"
  mv "${BASE_ISO}.part" "$BASE_ISO"
else
  log "Using cached Debian mini.iso: ${BASE_ISO}"
fi

if [ -n "$EXPECTED_SHA" ]; then
  ACTUAL_SHA="$(sha256sum "$BASE_ISO" | awk '{print $1}')"
  if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    log "Cached mini.iso hash changed (upstream updated); re-downloading..."
    curl -fL --retry 3 --progress-bar -o "${BASE_ISO}.part" "$MINI_ISO_URL"
    mv "${BASE_ISO}.part" "$BASE_ISO"
    ACTUAL_SHA="$(sha256sum "$BASE_ISO" | awk '{print $1}')"
    [ "$ACTUAL_SHA" = "$EXPECTED_SHA" ] || die "SHA-256 mismatch for mini.iso!"
  fi
  log "SHA-256 verified OK."
fi

# 3. Render preseed.cfg and bootstrap payload
SSH_LATE_CMD=""
if [ -n "$SSH_AUTHORIZED_KEY" ]; then
  SSH_LATE_CMD="mkdir -p /target/home/${USERNAME}/.ssh; printf '%s\n' '${SSH_AUTHORIZED_KEY}' > /target/home/${USERNAME}/.ssh/authorized_keys; chmod 700 /target/home/${USERNAME}/.ssh; chmod 600 /target/home/${USERNAME}/.ssh/authorized_keys; in-target chown -R ${USERNAME}:${USERNAME} /home/${USERNAME}/.ssh;"
  if [ "$(printf '%s' "$ALLOW_SSH_PASSWORD" | tr '[:upper:]' '[:lower:]')" = "false" ]; then
    SSH_LATE_CMD="${SSH_LATE_CMD} echo 'PasswordAuthentication no' > /target/etc/ssh/sshd_config.d/90-le-gladys.conf;"
  fi
fi

export R_HOSTNAME="$HOSTNAME" \
  R_USERNAME="$USERNAME" \
  R_PASSWORD_HASH="$PASSWORD_HASH" \
  R_LOCALE="$LOCALE" \
  R_KEYBOARD_LAYOUT="$KEYBOARD_LAYOUT" \
  R_TIMEZONE="$TIMEZONE" \
  R_SSH_LATE_CMD="$SSH_LATE_CMD"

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
  line = replace_all(line, "__LOCALE__", ENVIRON["R_LOCALE"])
  line = replace_all(line, "__KEYBOARD_LAYOUT__", ENVIRON["R_KEYBOARD_LAYOUT"])
  line = replace_all(line, "__TIMEZONE__", ENVIRON["R_TIMEZONE"])
  line = replace_all(line, "__SSH_LATE_CMD__", ENVIRON["R_SSH_LATE_CMD"])
  print line
}
' "$ROOT_DIR/templates/debian-preseed.cfg.tmpl" > "$WORK_DIR/overlay/preseed.cfg"

cp -a "$ROOT_DIR/templates/bootstrap/." "$WORK_DIR/overlay/le-gladys-bootstrap/"
sed -i 's/\r$//' "$WORK_DIR/overlay/le-gladys-bootstrap/"*
cat > "$WORK_DIR/overlay/le-gladys-bootstrap/config.env" <<EOF
GLADYS_REPO_URL=${GLADYS_REPO_URL}
GLADYS_REPO_REF=${GLADYS_REPO_REF}
GLADYS_IMAGE=${GLADYS_IMAGE}
GLADYS_PORT=${GLADYS_PORT}
TIMEZONE=${TIMEZONE}
INSTALL_TAILSCALE=${INSTALL_TAILSCALE}
EOF

# 4. Extract initrd.gz and append /preseed.cfg + /le-gladys-bootstrap/* as a second cpio.gz stream
log "Injecting preseed.cfg and Le-Gladys bootstrap into initrd.gz..."
xorriso -osirrox on -indev "$BASE_ISO" -extract /initrd.gz "$WORK_DIR/initrd.gz" >/dev/null 2>&1
chmod +w "$WORK_DIR/initrd.gz"
(
  cd "$WORK_DIR/overlay"
  find . -mindepth 1 | sed 's|^\./||' | cpio -H newc -o --quiet | gzip -9
) >> "$WORK_DIR/initrd.gz"

cp "$ROOT_DIR/templates/debian-grub.cfg.tmpl" "$WORK_DIR/grub.cfg"
cp "$ROOT_DIR/templates/debian-isolinux.cfg.tmpl" "$WORK_DIR/isolinux.cfg"
cp "$ROOT_DIR/templates/debian-txt.cfg.tmpl" "$WORK_DIR/txt.cfg"
sed -i 's/\r$//' "$WORK_DIR/grub.cfg" "$WORK_DIR/isolinux.cfg" "$WORK_DIR/txt.cfg"

# 5. Remaster bootable hybrid UEFI + BIOS ISO
OUT_ISO="$DIST_DIR/$OUTPUT_MINI_ISO_NAME"
rm -f "$OUT_ISO" "${OUT_ISO}.sha256"

log "Remastering mini ISO -> ${OUT_ISO}"
xorriso \
  -indev "$BASE_ISO" \
  -outdev "$OUT_ISO" \
  -boot_image any replay \
  -volid "LE_GLADYS_MINI" \
  -update "$WORK_DIR/initrd.gz" "/initrd.gz" \
  -update "$WORK_DIR/grub.cfg" "/boot/grub/grub.cfg" \
  -update "$WORK_DIR/isolinux.cfg" "/isolinux.cfg" \
  -update "$WORK_DIR/txt.cfg" "/txt.cfg"

(cd "$DIST_DIR" && sha256sum "$OUTPUT_MINI_ISO_NAME" > "${OUTPUT_MINI_ISO_NAME}.sha256")

SIZE="$(du -h "$OUT_ISO" | awk '{print $1}')"
log "============================================================"
log "Mini ISO ready! ${OUT_ISO} (${SIZE})"
log "SHA-256 : ${OUT_ISO}.sha256"
log "============================================================"
