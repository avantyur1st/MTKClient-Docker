#!/usr/bin/env bash
set -euo pipefail

RULE_FILE="/etc/udev/rules.d/99-mtkclient-docker.rules"

if [ "$(uname -s)" != "Linux" ]; then
    echo "[remove-udev] ERROR: This script is intended for Linux hosts only." >&2
    exit 1
fi

if [ "${EUID}" -ne 0 ]; then
    echo "[remove-udev] ERROR: Please run with sudo: sudo $0" >&2
    exit 1
fi

if [ -f "${RULE_FILE}" ]; then
    echo "[remove-udev] Removing ${RULE_FILE}..."
    rm -f "${RULE_FILE}"
    if command -v udevadm >/dev/null 2>&1; then
        echo "[remove-udev] Reloading udev rules..."
        udevadm control --reload-rules
        udevadm trigger
    fi
    echo "[remove-udev] Done! Removed MTKClient-Docker udev rules without touching any other system rules."
else
    echo "[remove-udev] Nothing to remove: ${RULE_FILE} does not exist."
fi
