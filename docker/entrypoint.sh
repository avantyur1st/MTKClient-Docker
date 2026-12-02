#!/usr/bin/env bash
set -euo pipefail

PUID="${PUID:-1000}"
PGID="${PGID:-1000}"
MODE="${MODE:-gui}"
VNC_RESOLUTION="${VNC_RESOLUTION:-1280x800}"
VNC_PASSWORD="${VNC_PASSWORD:-}"

# If TZ is empty, unset it so glibc/Python/Qt use the host-mounted /etc/localtime
if [ -z "${TZ:-}" ]; then
    unset TZ
fi

# Validate numeric UID/GID
if ! [[ "${PUID}" =~ ^[0-9]+$ ]] || ! [[ "${PGID}" =~ ^[0-9]+$ ]]; then
    echo "[entrypoint] ERROR: PUID (${PUID}) and PGID (${PGID}) must be numeric integers." >&2
    exit 1
fi

# Adjust runtime non-root user "mtk" to match host PUID/PGID
if [ "${PUID}" -ne 0 ] && [ "${PGID}" -ne 0 ]; then
    CURRENT_GID="$(id -g mtk)"
    CURRENT_UID="$(id -u mtk)"

    if [ "${CURRENT_GID}" -ne "${PGID}" ]; then
        groupmod -o -g "${PGID}" mtk
    fi
    if [ "${CURRENT_UID}" -ne "${PUID}" ]; then
        usermod -o -u "${PUID}" -g "${PGID}" mtk
    fi
    RUN_USER="mtk"
else
    echo "[entrypoint] WARNING: Running as root (PUID=${PUID}, PGID=${PGID}). Non-root PUID/PGID is recommended." >&2
    RUN_USER="root"
fi

# Prepare runtime directories and clean stale X11 locks from prior runs
mkdir -p /home/mtk/.vnc /home/mtk/.config/openbox /run/mtkclient /tmp/.X11-unix
chmod 1777 /tmp/.X11-unix
rm -f /tmp/.X1-lock /tmp/.X11-unix/X1 /run/mtkclient/supervisor.sock /run/mtkclient/supervisord.pid

# Configure optional VNC authentication without logging the password
rm -f /home/mtk/.vnc/passwd
if [ -n "${VNC_PASSWORD}" ]; then
    printf '%s\n' "${VNC_PASSWORD}" | vncpasswd -f > /home/mtk/.vnc/passwd
    chmod 0600 /home/mtk/.vnc/passwd
fi

if [ "${RUN_USER}" = "mtk" ]; then
    chown -R "${PUID}:${PGID}" /home/mtk /run/mtkclient
fi

# Ensure standard subdirectories exist inside /data with user ownership
if [ -d /data ]; then
    if ! gosu "${RUN_USER}" mkdir -p /data/backups /data/firmware /data/loaders /data/logs 2>/dev/null; then
        echo "[entrypoint] WARNING: /data is not writable by UID=${PUID} GID=${PGID}. Check host folder permissions." >&2
    fi
fi

# Print concise startup summary
MTK_VERSION="unknown"
MTK_SHORT_COMMIT="unknown"
MTK_REF="unknown"
if [ -f /etc/mtkclient-version ]; then
    # shellcheck disable=SC1091
    source /etc/mtkclient-version
    MTK_VERSION="${MTKCLIENT_VERSION:-unknown}"
    MTK_SHORT_COMMIT="${MTKCLIENT_SHORT_COMMIT:-unknown}"
    MTK_REF="${MTKCLIENT_REF:-unknown}"
fi

echo "============================================================"
echo " MTKClient Docker"
echo " Upstream : bkerler/mtkclient v${MTK_VERSION} (${MTK_SHORT_COMMIT}, ref=${MTK_REF})"
echo " Mode     : ${MODE}"
echo " User     : ${RUN_USER} (UID=${PUID}, GID=${PGID})"
echo " Data Dir : /data (backups, firmware, loaders, logs)"
if [ "${MODE}" = "gui" ]; then
    if [ -n "${VNC_PASSWORD}" ]; then
        echo " Web GUI  : enabled on container port 6080 (VNC password protected)"
    else
        echo " Web GUI  : enabled on container port 6080 (no VNC password)"
    fi
fi
echo "============================================================"

# If custom arguments were passed (e.g. `docker compose run --rm mtkclient mtk --help`), execute them
if [ "$#" -gt 0 ]; then
    exec gosu "${RUN_USER}" "$@"
fi

case "${MODE}" in
    gui)
        export HOME="/home/mtk"
        export USER="${RUN_USER}"
        exec gosu "${RUN_USER}" /usr/bin/supervisord -n -c /etc/mtkclient/supervisord.conf
        ;;
    cli)
        echo "[entrypoint] Running in headless CLI mode. Use './mtk.sh <command>' or 'docker compose exec mtkclient mtk <command>'."
        exec gosu "${RUN_USER}" bash -c 'trap "exit 0" TERM INT; while :; do sleep 3600 & wait $!; done'
        ;;
    *)
        echo "[entrypoint] ERROR: Unsupported MODE='${MODE}'. Expected 'gui' or 'cli'." >&2
        exit 1
        ;;
esac
