#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

usage() {
    cat <<EOF
Usage: ./update.sh [OPTIONS]

Updates the MTKClient Docker image (pulls from registry when using a GHCR image,
or rebuilds locally from Dockerfile) and restarts the container.

Options:
  --build          Force local rebuild from Dockerfile (even if MTKCLIENT_IMAGE is remote)
  --pull           Force pulling from registry (for GHCR images)
  --ref <ref>      Build locally from a specific bkerler/mtkclient tag, commit SHA, or "latest"
  --latest         Shortcut for --build --ref latest (fetches newest upstream main commit)
  --no-cache       Disable Docker build cache completely during local rebuild
  -h, --help       Show this help message
EOF
}

FORCE_BUILD=0
FORCE_PULL=0
NO_CACHE=0
REF_OVERRIDE=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --build) FORCE_BUILD=1; shift ;;
        --pull) FORCE_PULL=1; shift ;;
        --no-cache) NO_CACHE=1; FORCE_BUILD=1; shift ;;
        --latest) FORCE_BUILD=1; REF_OVERRIDE="latest"; shift ;;
        --ref)
            if [ "$#" -lt 2 ]; then
                echo "[update] ERROR: --ref requires an argument (tag, commit SHA, or 'latest')." >&2
                exit 1
            fi
            FORCE_BUILD=1
            REF_OVERRIDE="$2"
            shift 2
            ;;
        -h|--help) usage; exit 0 ;;
        *) echo "[update] Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    echo "[update] ERROR: Docker with Compose v2 is required." >&2
    exit 1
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

MTKCLIENT_IMAGE="$(read_config MTKCLIENT_IMAGE "mtkclient-docker")"
IMAGE_TAG="$(read_config IMAGE_TAG "latest")"
MTKCLIENT_REF="${REF_OVERRIDE:-$(read_config MTKCLIENT_REF "f591dcffa90684ea6e6973c373dd06a8a0a5c640")}"
DATA_DIR="$(read_config DATA_DIR "./data")"

# Ensure data directories exist with current user ownership
mkdir -p "${DATA_DIR}/backups" "${DATA_DIR}/firmware" "${DATA_DIR}/loaders" "${DATA_DIR}/logs"

if [ "${FORCE_PULL}" -eq 1 ] || { [ "${FORCE_BUILD}" -eq 0 ] && [[ "${MTKCLIENT_IMAGE}" == */* ]]; }; then
    echo "[update] Pulling ${MTKCLIENT_IMAGE}:${IMAGE_TAG}..."
    docker compose pull
else
    BUILD_ARGS=(build --pull)
    if [ "${NO_CACHE}" -eq 1 ]; then
        BUILD_ARGS+=(--no-cache)
    fi

    # Bust the git clone cache layer automatically when tracking upstream "latest"
    CACHE_BUST="0"
    if [ "${MTKCLIENT_REF}" = "latest" ]; then
        CACHE_BUST="$(date +%s)"
        echo "[update] Building locally from latest bkerler/mtkclient main (cache bust=${CACHE_BUST})..."
    else
        echo "[update] Building locally from bkerler/mtkclient ref=${MTKCLIENT_REF}..."
    fi

    MTKCLIENT_REF="${MTKCLIENT_REF}" MTKCLIENT_CACHE_BUST="${CACHE_BUST}" \
        docker compose "${BUILD_ARGS[@]}"
fi

echo "[update] Recreating container..."
MTKCLIENT_REF="${MTKCLIENT_REF}" docker compose up -d --force-recreate

echo "[update] Installed upstream version inside container:"
docker compose exec -T mtkclient cat /etc/mtkclient-version 2>/dev/null || true
echo "[update] Done!"
