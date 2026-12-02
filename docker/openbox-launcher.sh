#!/usr/bin/env bash
set -euo pipefail

export DISPLAY=":1"

# Wait for Xvnc to accept X11 connections
for _ in $(seq 1 50); do
    if xset q >/dev/null 2>&1; then
        break
    fi
    sleep 0.2
done

xsetroot -solid "#1e1e2e" || true
exec /usr/bin/openbox --config-file /etc/mtkclient/openbox/rc.xml
