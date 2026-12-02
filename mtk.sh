#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    echo "[mtk] ERROR: Docker with Compose v2 is required." >&2
    exit 1
fi

# Verify container is running
if ! docker compose ps --status running --services 2>/dev/null | grep -qx "mtkclient"; then
    echo "[mtk] ERROR: Container 'mtkclient' is not running." >&2
    echo "[mtk] Start it first with: ./start.sh" >&2
    exit 1
fi

# Pass interactive TTY flags when attached to a terminal, non-interactive otherwise
EXEC_FLAGS=()
if [ -t 0 ] && [ -t 1 ]; then
    EXEC_FLAGS+=(-it)
else
    EXEC_FLAGS+=(-T)
fi

exec docker compose exec "${EXEC_FLAGS[@]}" mtkclient /usr/local/bin/mtk-cli "$@"
