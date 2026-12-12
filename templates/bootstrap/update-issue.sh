#!/usr/bin/env bash
# Updates /etc/issue on console tty1 with the live LAN URL and Le-Gladys status.
set -euo pipefail

# shellcheck disable=SC1091
[ -f /opt/le-gladys-bootstrap/config.env ] && . /opt/le-gladys-bootstrap/config.env

GLADYS_PORT="${GLADYS_PORT:-80}"
PORT_SUFFIX=""
[ "$GLADYS_PORT" = "80" ] || PORT_SUFFIX=":${GLADYS_PORT}"

HOST="$(hostname 2>/dev/null || echo le-gladys)"
IPS="$(hostname -I 2>/dev/null | xargs || true)"
PRIMARY_IP="$(printf '%s' "$IPS" | awk '{print $1}')"

if [ -f /var/lib/le-gladys-installed ]; then
  STATUS="READY — open http://${PRIMARY_IP:-<no-ip>}${PORT_SUFFIX} or http://${HOST}.local${PORT_SUFFIX}"
else
  STATUS="INSTALLING — follow progress with: tail -f /var/log/le-gladys-install.log"
fi

cat > /etc/issue <<EOF

====================================================================
  Le-Gladys Home Assistant Appliance (Ubuntu 24.04 LTS)
--------------------------------------------------------------------
  Hostname : ${HOST}.local
  IP(s)    : ${IPS:-waiting for DHCP...}
  Status   : ${STATUS}
  Update   : sudo gladys-update
====================================================================

EOF
