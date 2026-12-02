#!/usr/bin/env bash
set -euo pipefail

export DISPLAY=":1"

# Wait for X11 server to become ready
for _ in $(seq 1 50); do
    if xset q >/dev/null 2>&1; then
        break
    fi
    sleep 0.2
done

# Allow Openbox a moment to register window rules (auto-maximize)
for _ in $(seq 1 30); do
    if pgrep -x openbox >/dev/null 2>&1; then
        sleep 0.5
        break
    fi
    sleep 0.2
done

cd /data
exec /opt/mtkclient/.venv/bin/mtk_gui
