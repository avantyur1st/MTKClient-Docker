#!/usr/bin/env bash
set -euo pipefail

RESOLUTION="${VNC_RESOLUTION:-1280x800}"
PASSWD_FILE="/home/mtk/.vnc/passwd"

ARGS=(
    ":1"
    -geometry "${RESOLUTION}"
    -depth 24
    -rfbport 5900
    -localhost
    -AlwaysShared
    -AcceptSetDesktopSize=1
    -desktop "MTKClient"
)

if [ -f "${PASSWD_FILE}" ]; then
    ARGS+=(-SecurityTypes VncAuth -PasswordFile "${PASSWD_FILE}")
else
    ARGS+=(-SecurityTypes None)
fi

exec /usr/bin/Xvnc "${ARGS[@]}"
