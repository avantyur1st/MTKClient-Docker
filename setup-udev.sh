#!/usr/bin/env bash
set -euo pipefail

RULE_FILE="/etc/udev/rules.d/99-mtkclient-docker.rules"

if [ "$(uname -s)" != "Linux" ]; then
    echo "[setup-udev] ERROR: This script is intended for Linux hosts only." >&2
    exit 1
fi

if [ "${EUID}" -ne 0 ]; then
    echo "[setup-udev] ERROR: Please run with sudo: sudo $0" >&2
    exit 1
fi

if ! command -v udevadm >/dev/null 2>&1; then
    echo "[setup-udev] ERROR: 'udevadm' not found on this host." >&2
    exit 1
fi

echo "[setup-udev] Installing dedicated udev rules to ${RULE_FILE}..."
echo "[setup-udev] Existing system rules (50-android.rules, 51-edl.rules, 52-mtk.rules, etc.) will not be modified."

cat <<'EOF' > "${RULE_FILE}"
# Managed by MTKClient-Docker (setup-udev.sh / remove-udev.sh)
# Grants non-root USB/serial access for Dockerized MTKClient and prevents
# host ModemManager from probing MediaTek BROM/Preloader ports during flashing.

# MediaTek (0e8d)
SUBSYSTEM=="usb", ATTR{idVendor}=="0e8d", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"
SUBSYSTEM=="tty", ATTRS{idVendor}=="0e8d", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"

# LG MediaTek devices (1004)
SUBSYSTEM=="usb", ATTR{idVendor}=="1004", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"
SUBSYSTEM=="tty", ATTRS{idVendor}=="1004", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"

# OPPO / OnePlus / Realme MediaTek devices (22d9)
SUBSYSTEM=="usb", ATTR{idVendor}=="22d9", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"
SUBSYSTEM=="tty", ATTRS{idVendor}=="22d9", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"

# Sony MediaTek devices (0fce)
SUBSYSTEM=="usb", ATTR{idVendor}=="0fce", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"
SUBSYSTEM=="tty", ATTRS{idVendor}=="0fce", MODE="0666", ENV{ID_MM_DEVICE_IGNORE}="1"

# Universal ADB / Fastboot interfaces (for adb reboot edl / fastboot inside container)
SUBSYSTEM=="usb", ENV{ID_USB_INTERFACES}=="*:ff420?:*", MODE="0666"
EOF

chmod 0644 "${RULE_FILE}"

echo "[setup-udev] Reloading udev rules..."
udevadm control --reload-rules
udevadm trigger

echo "[setup-udev] Done! Rules installed at ${RULE_FILE}."
echo "[setup-udev] Note: If a device is already connected, unplug and reconnect it so the new rules apply."
