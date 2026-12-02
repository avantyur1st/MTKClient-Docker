#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    echo "[stop] ERROR: Docker with Compose v2 is required." >&2
    exit 1
fi

echo "[stop] Stopping MTKClient container..."
docker compose down
echo "[stop] Container stopped. Your files in DATA_DIR (default ./data) are preserved."
