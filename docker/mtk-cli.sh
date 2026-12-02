#!/usr/bin/env bash
set -euo pipefail

# If TZ is empty, unset it so glibc/Python use the host-mounted /etc/localtime
if [ -z "${TZ:-}" ]; then
    unset TZ
fi

# Drop privileges to the configured non-root user if invoked as root via `docker exec`
if [ "$(id -u)" -eq 0 ] && id -u mtk >/dev/null 2>&1 && [ "$(id -u mtk)" -ne 0 ]; then
    exec gosu mtk "$0" "$@"
fi

SUPERVISOR_CONF="/etc/mtkclient/supervisord.conf"
SUPERVISOR_SOCK="/run/mtkclient/supervisor.sock"
GUI_WAS_RUNNING=0

resume_gui() {
    if [ "${GUI_WAS_RUNNING}" -eq 1 ]; then
        GUI_WAS_RUNNING=0
        echo "[mtk-cli] Resuming MTKClient Web GUI..." >&2
        supervisorctl -c "${SUPERVISOR_CONF}" start mtk_gui >/dev/null 2>&1 || true
    fi
}

# Pause mtk_gui while running CLI commands to prevent USB device contention
if [ -S "${SUPERVISOR_SOCK}" ]; then
    GUI_STATE="$(supervisorctl -c "${SUPERVISOR_CONF}" status mtk_gui 2>/dev/null | awk '{print $2}' || true)"
    if [ "${GUI_STATE}" = "RUNNING" ] || [ "${GUI_STATE}" = "STARTING" ]; then
        echo "[mtk-cli] Pausing MTKClient Web GUI to release USB access for CLI..." >&2
        if supervisorctl -c "${SUPERVISOR_CONF}" stop mtk_gui >/dev/null 2>&1; then
            GUI_WAS_RUNNING=1
            trap resume_gui EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM
            sleep 0.5
        fi
    fi
fi

cd /data
EXIT_CODE=0
/opt/mtkclient/.venv/bin/mtk "$@" || EXIT_CODE=$?
exit "${EXIT_CODE}"
