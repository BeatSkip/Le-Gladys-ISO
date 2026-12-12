#!/usr/bin/env bash
# Builds a tiny (~10 KB) Ventoy Auto-Install kit for ANY official Ubuntu 24.04 LTS
# Live Server ISO — ZERO 3.9 GB GitHub downloads and ZERO ISO remastering needed!
#
# Usage:
#   ./scripts/build-ventoy-kit.sh [path/to/config.env]
#
# Output:
#   dist/ventoy-kit/ventoy/ventoy.json
#   dist/ventoy-kit/ventoy/le-gladys-autoinstall.yaml
#
# Copy the `ventoy/` folder + an official `ubuntu-24.04.*-live-server-amd64.iso`
# (downloaded from your fastest Ubuntu mirror or torrent) onto a Ventoy USB stick.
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

case "$PASSWORD" in
  '$6$'*|'$y$'*) PASSWORD_HASH="$PASSWORD" ;;
  *) PASSWORD_HASH="$(printf '%s' "$PASSWORD" | openssl passwd -6 -stdin)" ;;
esac

OUT_DIR="$ROOT_DIR/dist/ventoy-kit/ventoy"
rm -rf "$ROOT_DIR/dist/ventoy-kit"
mkdir -p "$OUT_DIR"

ALLOW_SSH_PW_LOWER="$(printf '%s' "$ALLOW_SSH_PASSWORD" | tr '[:upper:]' '[:lower:]')"
if [ -n "$SSH_AUTHORIZED_KEY" ]; then
  SSH_BLOCK="$(printf '    authorized-keys:\n      - "%s"' "$SSH_AUTHORIZED_KEY")"
else
  SSH_BLOCK="    authorized-keys: []"
fi

# Base64-encode the bootstrap files so the single YAML is 100% self-contained
b64() { sed 's/\r$//' "$1" | base64 | tr -d '\r\n'; }
FIRSTBOOT_B64="$(b64 "$ROOT_DIR/templates/bootstrap/firstboot.sh")"
ISSUE_B64="$(b64 "$ROOT_DIR/templates/bootstrap/update-issue.sh")"
FB_SVC_B64="$(b64 "$ROOT_DIR/templates/bootstrap/le-gladys-firstboot.service")"
IS_SVC_B64="$(b64 "$ROOT_DIR/templates/bootstrap/le-gladys-issue.service")"

CONFIG_CONTENT="GLADYS_REPO_URL=${GLADYS_REPO_URL}
GLADYS_REPO_REF=${GLADYS_REPO_REF}
GLADYS_IMAGE=${GLADYS_IMAGE}
GLADYS_PORT=${GLADYS_PORT}
TIMEZONE=${TIMEZONE}
INSTALL_TAILSCALE=${INSTALL_TAILSCALE}
"
CONFIG_B64="$(printf '%s' "$CONFIG_CONTENT" | base64 | tr -d '\r\n')"

cat > "$OUT_DIR/le-gladys-autoinstall.yaml" <<EOF
#cloud-config
# Self-contained Ubuntu 24.04 LTS Autoinstall for Ventoy USB sticks.
autoinstall:
  version: 1
  locale: ${LOCALE}
  keyboard:
    layout: ${KEYBOARD_LAYOUT}
  timezone: ${TIMEZONE}
  network:
    version: 2
    ethernets:
      all-en:
        match:
          name: "en*"
        dhcp4: true
        dhcp6: true
        optional: true
      all-eth:
        match:
          name: "eth*"
        dhcp4: true
        dhcp6: true
        optional: true
  identity:
    hostname: ${HOSTNAME}
    username: ${USERNAME}
    password: "${PASSWORD_HASH}"
  ssh:
    install-server: true
    allow-pw: ${ALLOW_SSH_PW_LOWER}
${SSH_BLOCK}
  storage:
    layout:
      name: lvm
      match:
        size: largest
      sizing-policy: all
  packages:
    - ca-certificates
    - curl
    - git
    - avahi-daemon
    - dbus
    - bluez
    - jq
    - qemu-guest-agent
  updates: security
  user-data:
    disable_root: true
    package_update: false
    package_upgrade: false
  late-commands:
    - mkdir -p /target/opt/le-gladys-bootstrap
    - echo "${FIRSTBOOT_B64}" | base64 -d > /target/opt/le-gladys-bootstrap/firstboot.sh
    - echo "${ISSUE_B64}" | base64 -d > /target/opt/le-gladys-bootstrap/update-issue.sh
    - echo "${CONFIG_B64}" | base64 -d > /target/opt/le-gladys-bootstrap/config.env
    - echo "${FB_SVC_B64}" | base64 -d > /target/etc/systemd/system/le-gladys-firstboot.service
    - echo "${IS_SVC_B64}" | base64 -d > /target/etc/systemd/system/le-gladys-issue.service
    - chmod +x /target/opt/le-gladys-bootstrap/firstboot.sh /target/opt/le-gladys-bootstrap/update-issue.sh
    - curtin in-target --target=/target -- systemctl enable avahi-daemon.service
    - curtin in-target --target=/target -- systemctl enable le-gladys-firstboot.service
    - curtin in-target --target=/target -- systemctl enable le-gladys-issue.service
    - echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > /target/etc/sudoers.d/90-le-gladys
    - chmod 0440 /target/etc/sudoers.d/90-le-gladys
  shutdown: reboot
EOF

cat > "$OUT_DIR/ventoy.json" <<'EOF'
{
  "auto_install": [
    {
      "parent": "/",
      "template": [
        "/ventoy/le-gladys-autoinstall.yaml"
      ]
    }
  ]
}
EOF

echo "[ventoy-kit] Ready in $ROOT_DIR/dist/ventoy-kit/ (copy 'ventoy/' + official Ubuntu 24.04 ISO onto your Ventoy USB)"
