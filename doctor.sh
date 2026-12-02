#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

RULE_FILE="/etc/udev/rules.d/99-mtkclient-docker.rules"
PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

ok()   { PASS_COUNT=$((PASS_COUNT + 1)); printf '  [OK]   %s\n' "$1"; }
warn() { WARN_COUNT=$((WARN_COUNT + 1)); printf '  [WARN] %s\n' "$1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); printf '  [FAIL] %s\n' "$1"; }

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

echo "============================================================"
echo " MTKClient Docker — Environment Doctor"
echo "============================================================"

# 1. Host OS
OS_NAME="$(uname -s)"
if [ "${OS_NAME}" = "Linux" ]; then
    if grep -qiE "(microsoft|wsl)" /proc/version 2>/dev/null; then
        warn "WSL2 detected: native /dev/bus/usb hotplug is not available without usbipd-win."
    else
        ok "Host OS is native Linux ($(uname -m))."
    fi
else
    fail "Host OS is ${OS_NAME}. Native Linux is required for /dev/bus/usb hotplug."
fi

# 2. Docker & Compose
if command -v docker >/dev/null 2>&1; then
    ok "Docker CLI found: $(docker --version)"
    if docker info >/dev/null 2>&1; then
        ok "Docker daemon is reachable."
    else
        fail "Cannot talk to Docker daemon (is it running, and is your user in the docker group?)."
    fi
    if docker compose version >/dev/null 2>&1; then
        ok "Docker Compose v2 found: $(docker compose version --short 2>/dev/null || docker compose version)"
    else
        fail "Docker Compose v2 ('docker compose') is missing."
    fi
else
    fail "Docker CLI is not installed."
fi

# 3. Configuration (.env) and PUID/PGID
if [ -f ".env" ]; then
    ok ".env file exists."
else
    warn ".env does not exist yet (will be generated automatically by ./start.sh)."
fi

PUID="$(read_config PUID "$(id -u)")"
PGID="$(read_config PGID "$(id -g)")"
DATA_DIR="$(read_config DATA_DIR "./data")"
MODE="$(read_config MODE "gui")"
NOVNC_BIND="$(read_config NOVNC_BIND "127.0.0.1")"
NOVNC_PORT="$(read_config NOVNC_PORT "6080")"
VNC_PASSWORD="$(read_config VNC_PASSWORD "")"

if [ "${PUID}" = "$(id -u)" ] && [ "${PGID}" = "$(id -g)" ]; then
    ok "PUID/PGID (${PUID}:${PGID}) match your current host user."
else
    warn "PUID/PGID (${PUID}:${PGID}) differ from your host user ($(id -u):$(id -g)). Files in ${DATA_DIR} will be owned by ${PUID}:${PGID}."
fi

if [ "${NOVNC_BIND}" != "127.0.0.1" ] && [ "${NOVNC_BIND}" != "localhost" ] && [ -z "${VNC_PASSWORD}" ]; then
    warn "NOVNC_BIND=${NOVNC_BIND} exposes Web GUI beyond localhost WITHOUT a VNC_PASSWORD!"
else
    ok "Web GUI binding is safe (${NOVNC_BIND}:${NOVNC_PORT}, password=$( [ -n "${VNC_PASSWORD}" ] && echo "set" || echo "none" ))."
fi

# 4. Data directory
if [ -d "${DATA_DIR}" ]; then
    if [ -w "${DATA_DIR}" ]; then
        ok "Data directory '${DATA_DIR}' exists and is writable."
    else
        fail "Data directory '${DATA_DIR}' is not writable by current user (check ownership/permissions)."
    fi
else
    warn "Data directory '${DATA_DIR}' does not exist yet (./start.sh will create it)."
fi

# 5. USB bus and udev rules
if [ -d /dev/bus/usb ]; then
    ok "/dev/bus/usb exists on host."
else
    fail "/dev/bus/usb is missing on host."
fi

if [ -f "${RULE_FILE}" ]; then
    ok "udev rules installed at ${RULE_FILE}."
else
    warn "udev rules not installed (${RULE_FILE} missing). Run 'sudo ./setup-udev.sh' for non-root USB access and ModemManager protection."
fi

# 6. ModemManager status
if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet ModemManager 2>/dev/null; then
        if [ -f "${RULE_FILE}" ] && grep -q 'ID_MM_DEVICE_IGNORE' "${RULE_FILE}"; then
            ok "ModemManager is active, but protected by ID_MM_DEVICE_IGNORE in ${RULE_FILE}."
        else
            warn "ModemManager is active and udev ignore rule is NOT installed — it may interrupt MediaTek BROM/Preloader handshakes! Run 'sudo ./setup-udev.sh'."
        fi
    else
        ok "ModemManager is inactive or not installed."
    fi
fi

# 7. Connected MediaTek USB devices on host
if command -v lsusb >/dev/null 2>&1; then
    MTK_DEVS="$(lsusb | grep -iE 'ID (0e8d|1004|22d9|0fce):' || true)"
    if [ -n "${MTK_DEVS}" ]; then
        ok "Detected MediaTek-family USB device(s) on host:"
        while IFS= read -r line; do
            printf '         %s\n' "${line}"
            BUS="$(printf '%s' "${line}" | awk '{print $2}')"
            DEV="$(printf '%s' "${line}" | awk '{print $4}' | tr -d ':')"
            NODE="/dev/bus/usb/${BUS}/${DEV}"
            if [ -e "${NODE}" ]; then
                PERMS="$(stat -c '%a %U:%G' "${NODE}")"
                if [ -r "${NODE}" ] && [ -w "${NODE}" ]; then
                    ok "Device node ${NODE} is accessible (${PERMS})."
                else
                    fail "Device node ${NODE} is NOT read/write accessible (${PERMS}). Run 'sudo ./setup-udev.sh' and replug device."
                fi
            fi
        done <<< "${MTK_DEVS}"
    else
        ok "No MediaTek device currently connected (connect in BROM/Preloader mode when ready)."
    fi
else
    warn "Host 'lsusb' (usbutils) not installed — skipping host USB device scan."
fi

# 8. Port check & container health
CONTAINER_RUNNING=0
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    if docker compose ps --status running --services 2>/dev/null | grep -qx "mtkclient"; then
        CONTAINER_RUNNING=1
        ok "Container 'mtkclient' is running (MODE=${MODE})."

        VER_INFO="$(docker compose exec -T mtkclient cat /etc/mtkclient-version 2>/dev/null | tr '\n' ' ' || true)"
        if [ -n "${VER_INFO}" ]; then
            ok "Container MTKClient build: ${VER_INFO}"
        fi

        # Verify libusb-1.0 backend inside container (critical check for usblib.py + Docker hotplug)
        if docker compose exec -T mtkclient /opt/mtkclient/.venv/bin/python -c 'import usb.backend.libusb1 as b; assert b.get_backend(find_library=lambda x: "libusb-1.0.so") is not None' >/dev/null 2>&1; then
            if docker compose exec -T mtkclient sh -c 'test -e /usr/local/lib/libusb-1.0.so && ! ldd /usr/local/lib/libusb-1.0.so | grep -q libudev' >/dev/null 2>&1; then
                ok "In-container libusb-1.0.so (netlink hotplug backend, no libudev) loaded successfully."
            else
                warn "In-container libusb-1.0.so is linked against libudev; USB hotplug may not work. Rebuild image with './update.sh --build'."
            fi
        else
            fail "In-container libusb-1.0.so backend failed to load!"
        fi

        if [ "${MODE}" = "gui" ]; then
            if docker compose exec -T mtkclient python3 -c 'import urllib.request; urllib.request.urlopen("http://127.0.0.1:6080/", timeout=3).read(1)' >/dev/null 2>&1; then
                ok "noVNC Web GUI is responding on port 6080 (host: http://${NOVNC_BIND}:${NOVNC_PORT}/)."
            else
                fail "noVNC Web GUI did not respond on container port 6080."
            fi
        fi
    else
        warn "Container 'mtkclient' is not currently running (start with ./start.sh)."
        # Check if NOVNC_PORT is already occupied by another process on host
        if [ "${MODE}" = "gui" ] && command -v ss >/dev/null 2>&1; then
            if ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE ":${NOVNC_PORT}$"; then
                warn "Host port ${NOVNC_PORT} appears to be in use by another process. Change NOVNC_PORT in .env if needed."
            else
                ok "Host port ${NOVNC_PORT} is free."
            fi
        fi
    fi
fi

echo "============================================================"
echo " Summary: ${PASS_COUNT} OK, ${WARN_COUNT} WARNING(S), ${FAIL_COUNT} FAILURE(S)"
echo "============================================================"

if [ "${FAIL_COUNT}" -gt 0 ]; then
    exit 1
fi
