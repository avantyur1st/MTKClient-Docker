#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

RULE_FILE="/etc/udev/rules.d/99-mtkclient-docker.rules"

usage() {
    cat <<EOF
Usage: ./start.sh [--build] [--pull]

Options:
  --build   Force rebuilding the Docker image before starting
  --pull    Pull the configured image before starting (for GHCR images)
  -h,--help Show this help message
EOF
}

FORCE_BUILD=0
FORCE_PULL=0
for arg in "$@"; do
    case "${arg}" in
        --build) FORCE_BUILD=1 ;;
        --pull) FORCE_PULL=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "[start] Unknown option: ${arg}" >&2; usage; exit 1 ;;
    esac
done

if [ "$(uname -s)" != "Linux" ]; then
    echo "[start] WARNING: Non-Linux host detected ($(uname -s)). Native /dev/bus/usb hotplug requires a Linux host." >&2
fi

if ! command -v docker >/dev/null 2>&1; then
    echo "[start] ERROR: Docker is not installed or not in PATH." >&2
    exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
    echo "[start] ERROR: Docker Compose v2 plugin ('docker compose') is not available." >&2
    exit 1
fi

if ! docker info >/dev/null 2>&1; then
    echo "[start] ERROR: Cannot connect to Docker daemon. Ensure Docker is running and your user has access." >&2
    exit 1
fi

# Auto-create .env from .env.example on first run with the current host user's UID/GID
if [ ! -f ".env" ]; then
    if [ ! -f ".env.example" ]; then
        echo "[start] ERROR: Neither .env nor .env.example found in ${SCRIPT_DIR}." >&2
        exit 1
    fi
    cp .env.example .env
    HOST_UID="$(id -u)"
    HOST_GID="$(id -g)"
    sed -i "s/^PUID=.*/PUID=${HOST_UID}/" .env
    sed -i "s/^PGID=.*/PGID=${HOST_GID}/" .env
    echo "[start] Created .env from .env.example (PUID=${HOST_UID}, PGID=${HOST_GID})."
fi

read_config() {
    local key="$1"
    local default_val="${2:-}"
    local val="${!key:-}"
    if [ -z "${val}" ] && [ -f ".env" ]; then
        val="$(grep -E "^[[:space:]]*${key}=" .env | tail -n 1 | cut -d '=' -f 2- || true)"
        val="${val#\"}"
        val="${val%\"}"
        val="${val#\'}"
        val="${val%\'}"
    fi
    printf '%s' "${val:-${default_val}}"
}

DATA_DIR="$(read_config DATA_DIR "./data")"
MODE="$(read_config MODE "gui")"
NOVNC_BIND="$(read_config NOVNC_BIND "127.0.0.1")"
NOVNC_PORT="$(read_config NOVNC_PORT "6080")"
MTKCLIENT_IMAGE="$(read_config MTKCLIENT_IMAGE "mtkclient-docker")"
IMAGE_TAG="$(read_config IMAGE_TAG "latest")"
FULL_IMAGE="${MTKCLIENT_IMAGE}:${IMAGE_TAG}"

# Create host data directories as the normal user before Docker starts
# so Docker never creates them owned by root:root.
mkdir -p "${DATA_DIR}/backups" "${DATA_DIR}/firmware" "${DATA_DIR}/loaders" "${DATA_DIR}/logs"

# Warn if udev rules are not installed yet (required for non-root USB access on Linux)
if [ "$(uname -s)" = "Linux" ] && [ ! -f "${RULE_FILE}" ]; then
    echo ""
    echo "[start] WARNING: udev rules (${RULE_FILE}) are not installed yet."
    echo "[start]          Because this container runs as a non-root user, USB device access"
    echo "[start]          will likely fail until you run once on the host:"
    echo "[start]            sudo ./setup-udev.sh"
    echo ""
fi

COMPOSE_ARGS=(up -d)
if [ "${FORCE_PULL}" -eq 1 ]; then
    echo "[start] Pulling image ${FULL_IMAGE}..."
    docker compose pull
elif [ "${FORCE_BUILD}" -eq 1 ]; then
    COMPOSE_ARGS+=(--build)
elif ! docker image inspect "${FULL_IMAGE}" >/dev/null 2>&1; then
    if [[ "${MTKCLIENT_IMAGE}" == */* ]]; then
        echo "[start] Image ${FULL_IMAGE} not found locally; pulling from registry..."
        docker compose pull
    else
        echo "[start] Image ${FULL_IMAGE} not found locally; building from Dockerfile..."
        COMPOSE_ARGS+=(--build)
    fi
fi

docker compose "${COMPOSE_ARGS[@]}"

ABS_DATA_DIR="$(cd "${DATA_DIR}" && pwd)"
echo ""
echo "[start] MTKClient container is running."
echo "  Mode     : ${MODE}"
echo "  Data dir : ${ABS_DATA_DIR} -> /data"
if [ "${MODE}" = "gui" ]; then
    DISPLAY_HOST="${NOVNC_BIND}"
    if [ "${DISPLAY_HOST}" = "0.0.0.0" ]; then
        DISPLAY_HOST="127.0.0.1"
    fi
    echo "  Web GUI  : http://${DISPLAY_HOST}:${NOVNC_PORT}/"
fi
echo "  CLI      : ./mtk.sh --help"
echo "  Doctor   : ./doctor.sh"
