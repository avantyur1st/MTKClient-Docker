#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

RULE_FILE="/etc/udev/rules.d/99-mtkclient-docker.rules"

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
DATA_DIR="$(read_config DATA_DIR "./data")"
FULL_IMAGE="${MTKCLIENT_IMAGE}:${IMAGE_TAG}"

confirm() {
    local prompt="$1"
    local reply=""
    read -r -p "${prompt} [y/N]: " reply
    [[ "${reply}" =~ ^[Yy]$ ]]
}

echo "============================================================"
echo " MTKClient Docker — Clean Uninstall"
echo " Note: Your backups and files in '${DATA_DIR}' will NOT be deleted."
echo "============================================================"

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    echo "[uninstall] Stopping and removing MTKClient container..."
    docker compose down --remove-orphans || true

    if docker image inspect "${FULL_IMAGE}" >/dev/null 2>&1; then
        if confirm "Remove Docker image '${FULL_IMAGE}'?"; then
            docker rmi "${FULL_IMAGE}" || true
        else
            echo "[uninstall] Kept Docker image '${FULL_IMAGE}'."
        fi
    else
        echo "[uninstall] Docker image '${FULL_IMAGE}' is not present locally."
    fi
else
    echo "[uninstall] Docker/Compose not available; skipping container/image cleanup."
fi

if [ -f "${RULE_FILE}" ]; then
    if confirm "Remove udev rules (${RULE_FILE})? (requires sudo)"; then
        sudo "${SCRIPT_DIR}/remove-udev.sh"
    else
        echo "[uninstall] Kept ${RULE_FILE}."
    fi
else
    echo "[uninstall] udev rules (${RULE_FILE}) are not installed."
fi

echo ""
echo "[uninstall] Uninstall finished."
echo "[uninstall] Your data directory '${DATA_DIR}' was NOT touched."
