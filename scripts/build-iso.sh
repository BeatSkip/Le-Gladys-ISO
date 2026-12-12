#!/usr/bin/env bash
# Builds a bootable UEFI + BIOS Ubuntu 24.04 LTS Server ISO that automatically
# installs Ubuntu + Docker + Le-Gladys (Mistral edition).
#
# Usage:
#   ./scripts/build-iso.sh [path/to/config.env]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_FILE="${1:-$ROOT_DIR/config.env}"
[ -f "$CONFIG_FILE" ] || CONFIG_FILE="$ROOT_DIR/config.env.example"

# shellcheck disable=SC1090
eval "$(sed 's/\r$//' "$CONFIG_FILE" | grep -E '^[A-Za-z_][A-Za-z0-9_]*=')"

UBUNTU_BASE_URL="https://releases.ubuntu.com/24.04"
UBUNTU_ISO_URL="${UBUNTU_ISO_URL:-}"
OUTPUT_ISO_NAME="${OUTPUT_ISO_NAME:-le-gladys-ubuntu-24.04-amd64.iso}"

CACHE_DIR="$ROOT_DIR/cache"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$ROOT_DIR/build/stage"

mkdir -p "$CACHE_DIR" "$DIST_DIR"

log() { printf '\033[1;34m[le-gladys-iso]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[le-gladys-iso]\033[0m %s\n' "$*" >&2; exit 1; }

for cmd in curl xorriso awk openssl sha256sum; do
  command -v "$cmd" >/dev/null 2>&1 || die "Missing required tool: $cmd"
done

# 1. Resolve latest Ubuntu 24.04 LTS live-server ISO + official SHA-256
EXPECTED_SHA=""
if [ -z "$UBUNTU_ISO_URL" ]; then
  log "Checking latest Ubuntu 24.04 LTS live-server release at ${UBUNTU_BASE_URL}/SHA256SUMS"
  SHA_LINE="$(curl -fsSL "${UBUNTU_BASE_URL}/SHA256SUMS" | grep -E 'ubuntu-24\.04(\.[0-9]+)*-live-server-amd64\.iso$' | tail -n 1 || true)"
  [ -n "$SHA_LINE" ] || die "Could not resolve Ubuntu 24.04 live-server ISO from ${UBUNTU_BASE_URL}/SHA256SUMS"
  EXPECTED_SHA="$(printf '%s' "$SHA_LINE" | awk '{print $1}')"
  ISO_FILENAME="$(printf '%s' "$SHA_LINE" | awk '{print $2}' | sed 's/^\*//')"
  UBUNTU_ISO_URL="${UBUNTU_BASE_URL}/${ISO_FILENAME}"
else
  ISO_FILENAME="$(basename "$UBUNTU_ISO_URL")"
fi

BASE_ISO="$CACHE_DIR/$ISO_FILENAME"

# 2. Download & verify upstream ISO (cached for fast rebuilds)
if [ ! -f "$BASE_ISO" ]; then
  log "Downloading ${UBUNTU_ISO_URL} -> ${BASE_ISO}"
  curl -fL --retry 3 --progress-bar -o "${BASE_ISO}.part" "$UBUNTU_ISO_URL"
  mv "${BASE_ISO}.part" "$BASE_ISO"
else
  log "Using cached base ISO: ${BASE_ISO}"
fi

if [ -n "$EXPECTED_SHA" ]; then
  log "Verifying SHA-256 of ${ISO_FILENAME}..."
  ACTUAL_SHA="$(sha256sum "$BASE_ISO" | awk '{print $1}')"
  if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    rm -f "$BASE_ISO"
    die "SHA-256 mismatch for ${ISO_FILENAME}! Expected ${EXPECTED_SHA}, got ${ACTUAL_SHA}"
  fi
  log "SHA-256 verified OK."
fi

# 3. Render autoinstall.yaml, grub.cfg, and bootstrap files
bash "$ROOT_DIR/scripts/render-autoinstall.sh" "$CONFIG_FILE" "$STAGE_DIR"
bash "$ROOT_DIR/scripts/validate.sh" "$STAGE_DIR"

# 4. Remaster ISO using xorriso `-boot_image any replay`
#    This preserves the exact official Ubuntu UEFI + BIOS + GPT + hybrid-MBR boot layout
#    so the output ISO boots on bare-metal USB sticks (dd/Rufus/Etcher/Ventoy) and VMs.
OUT_ISO="$DIST_DIR/$OUTPUT_ISO_NAME"
rm -f "$OUT_ISO" "${OUT_ISO}.sha256"

log "Remastering bootable ISO -> ${OUT_ISO}"
xorriso \
  -indev "$BASE_ISO" \
  -outdev "$OUT_ISO" \
  -boot_image any replay \
  -volid "LE_GLADYS_2404" \
  -update "$STAGE_DIR/grub.cfg" "/boot/grub/grub.cfg" \
  -map "$STAGE_DIR/nocloud" "/nocloud" \
  -map "$STAGE_DIR/le-gladys-bootstrap" "/le-gladys-bootstrap"

(cd "$DIST_DIR" && sha256sum "$OUTPUT_ISO_NAME" > "${OUTPUT_ISO_NAME}.sha256")

SIZE="$(du -h "$OUT_ISO" | awk '{print $1}')"
log "============================================================"
log "Build complete!"
log "ISO      : ${OUT_ISO} (${SIZE})"
log "SHA-256  : ${OUT_ISO}.sha256"
log "Flash to USB with Rufus / BalenaEtcher / Ventoy / dd, or mount in a VM."
log "============================================================"
