#!/usr/bin/env bash
# First-boot installer for Le-Gladys on Ubuntu 24.04 LTS.
# Runs once via le-gladys-firstboot.service after autoinstall reboots the machine.
set -euo pipefail

BOOTSTRAP_DIR="/opt/le-gladys-bootstrap"
MARKER_FILE="/var/lib/le-gladys-installed"
LOG_FILE="/var/log/le-gladys-install.log"
INSTALL_DIR="/opt/gladys"
DATA_DIR="/var/lib/gladysassistant"

if [ -f "$MARKER_FILE" ]; then
  exit 0
fi

mkdir -p "$(dirname "$LOG_FILE")"
exec > >(tee -a "$LOG_FILE" /dev/tty1 2>/dev/null || tee -a "$LOG_FILE") 2>&1

log() { printf '\n[le-gladys-firstboot] %s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }

# shellcheck disable=SC1091
[ -f "$BOOTSTRAP_DIR/config.env" ] && . "$BOOTSTRAP_DIR/config.env"

GLADYS_REPO_URL="${GLADYS_REPO_URL:-https://github.com/BeatSkip/Le-Gladys.git}"
GLADYS_REPO_REF="${GLADYS_REPO_REF:-feat/mistral-replace-gladys-plus}"
GLADYS_IMAGE="${GLADYS_IMAGE:-}"
GLADYS_PORT="${GLADYS_PORT:-80}"
TIMEZONE="${TIMEZONE:-Europe/Paris}"
INSTALL_TAILSCALE="${INSTALL_TAILSCALE:-false}"

log "Waiting for internet connectivity..."
ONLINE=0
for i in $(seq 1 60); do
  if curl -fsSI --max-time 5 https://github.com >/dev/null 2>&1; then
    ONLINE=1
    break
  fi
  sleep 5
done

if [ "$ONLINE" -ne 1 ]; then
  log "ERROR: No internet connectivity after 5 minutes. Re-run: sudo systemctl start le-gladys-firstboot.service"
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

install_docker() {
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    return
  fi
  log "Installing Docker Engine + Compose plugin..."
  . /etc/os-release
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/${ID}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${ID} ${VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  systemctl enable --now docker
}

write_compose_and_start() {
  local image="$1"
  mkdir -p "$INSTALL_DIR" "$DATA_DIR"
  cat > "$INSTALL_DIR/docker-compose.yml" <<COMPOSE
services:
  gladys:
    image: ${image}
    container_name: gladys
    restart: always
    privileged: true
    network_mode: host
    cgroup: host
    logging:
      driver: 'json-file'
      options:
        max-size: 10m
    environment:
      NODE_ENV: production
      SQLITE_FILE_PATH: ${DATA_DIR}/gladys-production.db
      SERVER_PORT: ${GLADYS_PORT}
      TZ: ${TIMEZONE}
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - ${DATA_DIR}:${DATA_DIR}
      - /dev:/dev
      - /run/udev:/run/udev:ro
      - /run/dbus:/run/dbus:ro
COMPOSE
  docker compose -f "$INSTALL_DIR/docker-compose.yml" up -d --remove-orphans
}

if [ -n "$GLADYS_IMAGE" ]; then
  log "Installing Le-Gladys from pre-built image: $GLADYS_IMAGE"
  install_docker
  docker pull "$GLADYS_IMAGE"
  write_compose_and_start "$GLADYS_IMAGE"
  cat > /usr/local/bin/gladys-update <<UPDATE
#!/usr/bin/env bash
set -euo pipefail
docker pull "${GLADYS_IMAGE}"
docker compose -f "${INSTALL_DIR}/docker-compose.yml" up -d --remove-orphans
docker image prune -f >/dev/null 2>&1 || true
UPDATE
  chmod +x /usr/local/bin/gladys-update
else
  log "Installing Le-Gladys from source: ${GLADYS_REPO_URL} (${GLADYS_REPO_REF})"
  mkdir -p "$INSTALL_DIR"
  if [ -d "$INSTALL_DIR/src/.git" ]; then
    git -C "$INSTALL_DIR/src" fetch --depth 1 origin "$GLADYS_REPO_REF"
    git -C "$INSTALL_DIR/src" checkout -q -B "$GLADYS_REPO_REF" FETCH_HEAD
  else
    git clone --depth 1 --branch "$GLADYS_REPO_REF" "$GLADYS_REPO_URL" "$INSTALL_DIR/src"
  fi
  bash "$INSTALL_DIR/src/deploy/vm/install.sh" \
    --repo "$GLADYS_REPO_URL" \
    --ref "$GLADYS_REPO_REF" \
    --tz "$TIMEZONE" \
    --port "$GLADYS_PORT" \
    --src "$INSTALL_DIR/src"
fi

# Add default user to docker group if present
if id -u gladys >/dev/null 2>&1; then
  usermod -aG docker gladys || true
fi

if [ "$INSTALL_TAILSCALE" = "true" ]; then
  log "Installing Tailscale..."
  curl -fsSL https://tailscale.com/install.sh | sh
fi

touch "$MARKER_FILE"
systemctl disable le-gladys-firstboot.service >/dev/null 2>&1 || true
/opt/le-gladys-bootstrap/update-issue.sh || true

IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
HOST="$(hostname 2>/dev/null || echo le-gladys)"
PORT_SUFFIX=""
[ "$GLADYS_PORT" = "80" ] || PORT_SUFFIX=":${GLADYS_PORT}"

log "============================================================"
log "Le-Gladys is installed and running!"
log "Open:   http://${IP:-<ip>}${PORT_SUFFIX}"
log "  or:   http://${HOST}.local${PORT_SUFFIX}"
log "Update: sudo gladys-update"
log "Logs:   ${LOG_FILE}"
log "============================================================"
