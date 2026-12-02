# MTKClient Docker

**English** | [Русский](README.ru.md)

Run the original [bkerler/mtkclient](https://github.com/bkerler/mtkclient) inside Docker on Linux — with an automatic **Web GUI (noVNC)**, full **CLI**, **USB hotplug** without `--privileged`, clean non-root file ownership (`PUID`/`PGID`), and zero Python or Qt dependencies installed on your host system.

⭐ *If this project saved you time or helped you recover a device, please consider giving the repository a **star** — it really helps others discover it!*

> [!WARNING]
> **Flashing Disclaimer:** Reading, writing, erasing, or unlocking partitions on MediaTek devices carries an inherent risk of bricking your device or permanently losing data (including IMEI / NVRAM / calibration data). Always back up critical partitions before modifying anything. You assume full responsibility for any actions performed with this tool.

---

## Features

- **Isolated Environment (`ubuntu:24.04` + `uv`)** — Uses upstream `pyproject.toml` and `uv.lock` with Python 3.12 and glibc 2.39 (natively supports `PySide6` on both `linux/amd64` and `linux/arm64`).
- **Web GUI via noVNC** — Powered by TigerVNC (`Xvnc`) + Openbox + noVNC + websockify with dynamic browser window resizing (RandR), automatic maximization of the `MTKClient` window, and a right-click desktop menu for restarting the GUI or opening a terminal.
- **Conflict-Free GUI & CLI Switching** — `mtk_gui` continuously polls USB devices in the background. Running `./mtk.sh <command>` automatically pauses the GUI, gives your CLI command exclusive USB access, and resumes the GUI when done. You can also run headless (`MODE=cli`).
- **USB Hotplug Without `--privileged`** — Mounts `/dev/bus/usb` dynamically and uses `device_cgroup_rules` (`c 189:* rwm` for USB, `c 166:* rwm` for `/dev/ttyACM*` serial ports), allowing BROM/Preloader/DA re-enumeration without restarting the container.
- **Non-Root Security & Clean Backups** — Runs inside the container as your host user's `PUID`/`PGID`, so every backup in `./data` belongs to you — never `root:root`.
- **Dedicated udev & ModemManager Protection** — `sudo ./setup-udev.sh` installs a single isolated rule file (`/etc/udev/rules.d/99-mtkclient-docker.rules`) that enables non-root USB/ADB/Fastboot access and tells host `ModemManager` (`ID_MM_DEVICE_IGNORE=1`) not to interrupt MediaTek handshakes. Existing system rules are never modified.
- **Built-in `adb`, `fastboot`, and `lsusb`** — Useful for `adb reboot edl` (V6 devices), flashing `boot.img`, and diagnosing USB connections.
- **Flexible Upstream Versioning** — Defaults to a pinned, verified `bkerler/mtkclient` commit SHA for reproducible builds, while letting you switch to any release tag, commit SHA, or `latest` (`main` HEAD) at any time.
- **Multi-Arch CI/CD (GHCR)** — Native GitHub Actions builds on `ubuntu-24.04` (`amd64`) and `ubuntu-24.04-arm` (`arm64`) merged into multi-arch manifests.

---

## Requirements

- **Host OS:** Native **Linux** (x86_64 / AMD64 or ARM64) — **tested on Linux; not tested on Windows**.
  - *Why not Windows/WSL2 or macOS?* Windows (Docker Desktop / WSL2) and macOS run containers inside a Linux VM without native `/dev/bus/usb` hotplug passthrough. MediaTek BROM/Preloader devices rapidly reconnect and re-enumerate USB addresses within 1–3 seconds, which requires native Linux USB passthrough.
- **Docker** and **Docker Compose v2** (`docker compose`).
- `sudo` access on the host (one-time step for `setup-udev.sh`).

---

## Quick Start

### 1. Clone the repository

```bash
git clone https://github.com/avantyur1st/MTKClient-Docker.git
cd MTKClient-Docker
```

### 2. Install host udev rules (one-time setup)

Run this **before** connecting your phone (or replug the phone afterward):

```bash
sudo ./setup-udev.sh
```

> This creates only `/etc/udev/rules.d/99-mtkclient-docker.rules` and reloads `udev`. No reboot or group changes are required. You can cleanly remove it anytime with `sudo ./remove-udev.sh`.

### 3. Start the container

```bash
./start.sh
```

On the first run, `./start.sh` automatically:
1. Creates `.env` from `.env.example` with your current host `PUID` and `PGID`.
2. Creates `./data/{backups,firmware,loaders,logs}` owned by your user.
3. Builds (or pulls) the Docker image and starts the container.

### 4. Open Web GUI

Open your browser at:

```text
http://127.0.0.1:6080/
```

The MTKClient window launches automatically, maximizes to fit your browser window, and resizes dynamically when you resize the browser tab.

Connect your powered-off MediaTek device in **BROM** or **Preloader** mode (typically holding Volume Up, Volume Down, or both while plugging in the USB cable).

---

## Using the Web GUI

- **Auto-connect & Auto-resize:** Opening `http://127.0.0.1:6080/` redirects straight into noVNC with remote resizing enabled.
- **Right-click Desktop Menu & Window Switching:** The minimize button is disabled to prevent losing windows without a taskbar. Right-click the desktop background to:
  - Start / Restart MTKClient GUI
  - Stop MTKClient GUI (to free USB manually)
  - Open a terminal directly in `/data`
  - Inspect USB devices with `lsusb`
  - Switch between open windows via the built-in window list (also available via middle-click on the desktop or right-click on any window titlebar)
- **Security:** By default, noVNC binds strictly to `127.0.0.1:6080` (accessible only from your local machine). If you need LAN access:
  1. Set `VNC_PASSWORD=yourpass` in `.env` *(note: standard VNC `VncAuth` uses up to 8 characters)*.
  2. Set `NOVNC_BIND=0.0.0.0` in `.env`.
  3. Restart with `./stop.sh && ./start.sh`.

---

## Using the CLI (`./mtk.sh`)

You can run any upstream `mtk` command from your host terminal using `./mtk.sh`:

```bash
# Show help
./mtk.sh --help

# Print device GPT partition table
./mtk.sh printgpt

# Read boot partition into ./data/backups/boot.img
./mtk.sh r boot /data/backups/boot.img

# Read multiple partitions into ./data/backups/
./mtk.sh r boot,vbmeta /data/backups/boot.img,/data/backups/vbmeta.img

# Unlock bootloader (erases user data!)
./mtk.sh da seccfg unlock

# Use a custom DA loader from ./data/loaders/
./mtk.sh --loader=/data/loaders/custom_da.bin printgpt
```

When the container is running in `MODE=gui`, `./mtk.sh` automatically pauses `mtk_gui` before running your command (preventing USB conflicts) and restarts `mtk_gui` when the command exits — even if you cancel with `Ctrl+C`.

### Headless CLI-Only Mode

If you don't need the Web GUI at all, set `MODE=cli` in `.env` and restart:

```bash
./stop.sh && ./start.sh
```

This skips Xvnc, Openbox, noVNC, and `mtk_gui`, keeping a minimal container ready for `./mtk.sh`.

### Using `adb`, `fastboot`, or an Interactive Shell

```bash
docker compose exec -u "$(id -u):$(id -g)" mtkclient adb devices
docker compose exec -u "$(id -u):$(id -g)" mtkclient adb reboot edl
docker compose exec -u "$(id -u):$(id -g)" mtkclient fastboot devices
docker compose exec -u "$(id -u):$(id -g)" mtkclient lsusb
docker compose exec -u "$(id -u):$(id -g)" mtkclient bash
```

---

## Data Directory Structure (`/data`)

By default, `./data` inside this project directory is bind-mounted to `/data` inside the container (which is also the container's working directory). You can move it anywhere by changing `DATA_DIR` in `.env` (for example, `DATA_DIR=/home/user/mtk-backups`).

```text
./data/
├── backups/    # Partition dumps and full flash backups
├── firmware/   # Stock/custom firmware images to flash
├── loaders/    # Custom DA loaders / preloaders (e.g. for V6 chipsets)
└── logs/       # Debug logs (mtk --debugmode writes to /data/logs/log.txt)
```

Files inside `./data/` are ignored by Git and are **never deleted** by `./stop.sh` or `./uninstall.sh`.

---

## Pinning or Updating MTKClient Version

You control which version of `bkerler/mtkclient` is built via `MTKCLIENT_REF` in `.env` or flags to `./update.sh`:

| Strategy | Configuration / Command | Behavior |
|---|---|---|
| **Pinned verified commit** *(default)* | Default `MTKCLIENT_REF` in `.env.example` | Reproducible builds with verified upstream fixes |
| **Specific release tag** | `./update.sh --ref v2.1.4.1` | Builds exact upstream Git tag |
| **Specific commit SHA** | `./update.sh --ref <commit-sha>` | Builds exact upstream commit |
| **Latest `main` HEAD** | `./update.sh --latest` (or `MTKCLIENT_REF=latest`) | Automatically busts clone cache and pulls the newest `main` commit |
| **Prebuilt GHCR image** | Set `MTKCLIENT_IMAGE=ghcr.io/avantyur1st/mtkclient-docker` and `IMAGE_TAG=latest` (or `edge`) in `.env`, then `./update.sh` | Pulls prebuilt multi-arch image without compiling locally |

Check the exact upstream commit installed in your running container at any time:

```bash
docker compose exec mtkclient cat /etc/mtkclient-version
```

---

## Configuration Reference (`.env`)

| Variable | Default | Description |
|---|---|---|
| `MTKCLIENT_IMAGE` | `mtkclient-docker` | Image name (set to `ghcr.io/avantyur1st/mtkclient-docker` to pull prebuilt images) |
| `IMAGE_TAG` | `latest` | Image tag (`latest`, `edge`, or `<version>-<short-sha>`) |
| `MTKCLIENT_REF` | *pinned SHA* | Upstream `bkerler/mtkclient` ref for local builds (commit SHA, tag, or `latest`) |
| `MODE` | `gui` | `gui` (Web GUI + CLI) or `cli` (headless CLI only) |
| `NOVNC_BIND` | `127.0.0.1` | Host interface for noVNC (`127.0.0.1` recommended) |
| `NOVNC_PORT` | `6080` | Host port for noVNC Web GUI |
| `VNC_RESOLUTION` | `1280x800` | Initial virtual display resolution (auto-resizes to browser) |
| `VNC_PASSWORD` | *(empty)* | Optional VNC password (up to 8 characters per VNC RFB spec) |
| `DATA_DIR` | `./data` | Host directory mounted to `/data` inside the container |
| `PUID` | `1000` | Host user ID (auto-detected by `./start.sh`) |
| `PGID` | `1000` | Host group ID (auto-detected by `./start.sh`) |
| `TZ` | *(host timezone)* | Optional timezone override (inherits host `/etc/localtime` when empty, e.g. `Europe/Berlin`, `Asia/Almaty`) |

---

## Helper Scripts

| Script | Description |
|---|---|
| `sudo ./setup-udev.sh` | Installs `/etc/udev/rules.d/99-mtkclient-docker.rules` (non-root USB/ADB/Fastboot + `ModemManager` ignore) |
| `sudo ./remove-udev.sh` | Removes only `/etc/udev/rules.d/99-mtkclient-docker.rules` and reloads udev |
| `./start.sh` | Creates `.env` & `./data/*`, builds/pulls image if needed, starts the container |
| `./stop.sh` | Stops and removes the container while keeping all files in `DATA_DIR` |
| `./update.sh` | Updates (pulls or rebuilds) the image and recreates the container (`--latest`, `--ref <ref>`, `--build`, `--pull`) |
| `./mtk.sh <args>` | Runs `mtk` CLI inside the container, automatically pausing/resuming `mtk_gui` |
| `./doctor.sh` | Diagnoses Docker, Compose, `.env`, udev rules, `ModemManager`, USB permissions, port availability, and `libusb` |
| `./uninstall.sh` | Cleanly removes the container and optionally the Docker image and udev rules — never deletes your backups |

---

## Troubleshooting

Run the built-in diagnostic script first:

```bash
./doctor.sh
```

Common issues:

1. **Permission denied on `/dev/bus/usb/...` or phone not detected:**
   - Run `sudo ./setup-udev.sh` on the host, then **unplug and reconnect** the phone.
   - Verify your cable supports data transfer and try a direct motherboard USB 2.0/3.0 port (avoid flaky USB hubs).
2. **Device disconnects immediately during BROM/Preloader handshake:**
   - Host `ModemManager` often probes MediaTek CDC-ACM ports. Running `sudo ./setup-udev.sh` adds `ENV{ID_MM_DEVICE_IGNORE}="1"` to stop `ModemManager` from touching MediaTek devices.
3. **Port `6080` is already in use:**
   - Change `NOVNC_PORT=6081` in `.env` and restart with `./stop.sh && ./start.sh`.
4. **CLI says USB device is busy:**
   - Always use `./mtk.sh <args>` instead of calling `mtk` directly while the Web GUI is active, so `mtk_gui` is automatically paused during CLI operations.

---

## License & Credits

- This repository is licensed under the **GNU General Public License v3.0** ([LICENSE](LICENSE)), matching the upstream license.
- All MTKClient core functionality is created and maintained by **Bjoern Kerler** and contributors at [bkerler/mtkclient](https://github.com/bkerler/mtkclient).
