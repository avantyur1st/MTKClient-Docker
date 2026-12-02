# syntax=docker/dockerfile:1.7

ARG UV_VERSION=0.13.10
FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv

# ------------------------------------------------------------------------------
# Stage 1a: Build libusb without libudev for reliable USB hotplug inside Docker
# ------------------------------------------------------------------------------
# Ubuntu's distro libusb is built with --enable-udev, which caches devices at
# libusb_init() and only receives hotplug updates from a local udevd over
# netlink group 2 (UDEV). Inside a non-privileged bridge-networked container
# without udevd, long-running processes like mtk_gui never see newly attached
# or re-enumerated (BROM -> Preloader -> DA) devices. Building libusb with
# --disable-udev switches to linux_netlink.c (kernel NETLINK_KOBJECT_UEVENT
# group 1), which the Linux kernel broadcasts into container net namespaces.
FROM ubuntu:24.04 AS libusb-builder

ARG LIBUSB_VERSION=1.0.30
ARG LIBUSB_SHA256=fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        bzip2 \
        ca-certificates \
        curl \
        gcc \
        libc6-dev \
        make \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /tmp/libusb-build

RUN set -eux; \
    curl -fsSL "https://github.com/libusb/libusb/releases/download/v${LIBUSB_VERSION}/libusb-${LIBUSB_VERSION}.tar.bz2" \
        -o libusb.tar.bz2; \
    echo "${LIBUSB_SHA256}  libusb.tar.bz2" | sha256sum -c -; \
    tar -xjf libusb.tar.bz2 --strip-components=1; \
    ./configure --prefix=/usr/local --disable-udev --disable-static; \
    make -j"$(nproc)"; \
    make install DESTDIR=/out; \
    ! ldd /out/usr/local/lib/libusb-1.0.so.0 | grep -q libudev; \
    rm -rf /tmp/libusb-build

# ------------------------------------------------------------------------------
# Stage 1b: Fetch upstream MTKClient and build isolated Python environment via uv
# ------------------------------------------------------------------------------
FROM ubuntu:24.04 AS builder

ARG MTKCLIENT_REPO=https://github.com/bkerler/mtkclient.git
# Verified commit on bkerler/mtkclient main (v2.1.4 + fixes).
# Override with a release tag (e.g. v2.1.4.1), commit SHA, or "latest" for main HEAD.
ARG MTKCLIENT_REF=f591dcffa90684ea6e6973c373dd06a8a0a5c640
# Used by update.sh / CI to invalidate layer cache when MTKCLIENT_REF=latest.
ARG MTKCLIENT_CACHE_BUST=0

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        git \
        python3 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=uv /uv /uvx /usr/local/bin/

WORKDIR /opt/mtkclient

RUN set -eux; \
    echo "Cache bust token: ${MTKCLIENT_CACHE_BUST}"; \
    if [ "${MTKCLIENT_REF}" = "latest" ]; then \
        git clone --depth 1 --branch main "${MTKCLIENT_REPO}" /opt/mtkclient; \
    else \
        git init /opt/mtkclient; \
        git remote add origin "${MTKCLIENT_REPO}"; \
        if git fetch --depth 1 origin "${MTKCLIENT_REF}" 2>/dev/null; then \
            git checkout FETCH_HEAD; \
        else \
            # Fallback for short commit SHAs that cannot be shallow-fetched directly
            git fetch origin; \
            git checkout "${MTKCLIENT_REF}"; \
        fi; \
    fi; \
    RESOLVED_SHA="$(git rev-parse HEAD)"; \
    SHORT_SHA="$(git rev-parse --short=7 HEAD)"; \
    MTK_VERSION="$(python3 -c 'import tomllib; print(tomllib.load(open("pyproject.toml", "rb"))["project"]["version"])' 2>/dev/null || echo "unknown")"; \
    BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; \
    printf 'MTKCLIENT_REPO=%s\nMTKCLIENT_REF=%s\nMTKCLIENT_COMMIT=%s\nMTKCLIENT_SHORT_COMMIT=%s\nMTKCLIENT_VERSION=%s\nBUILD_DATE=%s\n' \
        "${MTKCLIENT_REPO}" "${MTKCLIENT_REF}" "${RESOLVED_SHA}" "${SHORT_SHA}" "${MTK_VERSION}" "${BUILD_DATE}" \
        > /etc/mtkclient-version; \
    rm -rf /opt/mtkclient/.git

# Sync dependencies using upstream pyproject.toml + uv.lock against Ubuntu 24.04 Python 3.12.
# --no-editable is required so Hatchling's wheel.force-include installs mtk.py/mtk_gui.py
# inside the mtkclient package for the console/gui entrypoints.
RUN set -eux; \
    export UV_PYTHON_PREFERENCE=only-system; \
    export UV_COMPILE_BYTECODE=1; \
    if [ -f /opt/mtkclient/uv.lock ]; then \
        uv sync --frozen --no-dev --no-editable --no-cache; \
    else \
        uv sync --no-dev --no-editable --no-cache; \
    fi; \
    chmod -R a+rX /opt/mtkclient

# ------------------------------------------------------------------------------
# Stage 2: Runtime image (non-root PUID/PGID, TigerVNC + Openbox + noVNC + CLI)
# ------------------------------------------------------------------------------
FROM ubuntu:24.04 AS runtime

ARG MTKCLIENT_REF=f591dcffa90684ea6e6973c373dd06a8a0a5c640
ARG MTKCLIENT_COMMIT=unknown
ARG BUILD_DATE=unknown

LABEL org.opencontainers.image.title="MTKClient Docker" \
      org.opencontainers.image.description="Dockerized bkerler/mtkclient with Web GUI (noVNC), CLI, and USB hotplug support" \
      org.opencontainers.image.licenses="GPL-3.0-only" \
      org.opencontainers.image.source="https://github.com/bkerler/mtkclient" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.mtkclient.ref="${MTKCLIENT_REF}" \
      org.mtkclient.commit="${MTKCLIENT_COMMIT}"

ENV DEBIAN_FRONTEND=noninteractive \
    PATH="/opt/mtkclient/.venv/bin:${PATH}" \
    HOME="/home/mtk" \
    DISPLAY=":1" \
    QT_X11_NO_MITSHM="1" \
    PYTHONUNBUFFERED="1" \
    PUID="1000" \
    PGID="1000" \
    MODE="gui" \
    VNC_RESOLUTION="1280x800" \
    VNC_PASSWORD=""

RUN apt-get update && apt-get install -y --no-install-recommends \
        # Python & USB runtime (libfuse3-3 is required at import time by upstream mfusepy)
        python3 \
        libusb-1.0-0 \
        libfuse3-3 \
        usbutils \
        adb \
        fastboot \
        # Qt6 / PySide6 X11 runtime dependencies
        libgl1 \
        libegl1 \
        libglib2.0-0 \
        libdbus-1-3 \
        libfontconfig1 \
        libfreetype6 \
        libx11-6 \
        libxext6 \
        libxrender1 \
        libxkbcommon0 \
        libxkbcommon-x11-0 \
        libxcb-cursor0 \
        libxcb-icccm4 \
        libxcb-image0 \
        libxcb-keysyms1 \
        libxcb-randr0 \
        libxcb-render-util0 \
        libxcb-shape0 \
        libxcb-xfixes0 \
        libxcb-xinerama0 \
        # Web GUI stack (TigerVNC + Openbox + noVNC + websockify + Supervisor)
        tigervnc-standalone-server \
        tigervnc-tools \
        openbox \
        novnc \
        websockify \
        supervisor \
        xterm \
        dbus-x11 \
        x11-xserver-utils \
        fonts-dejavu-core \
        # Process & privilege management
        gosu \
        procps \
        ca-certificates \
        tzdata \
    && rm -rf /var/lib/apt/lists/*

# Install netlink-based libusb into /usr/local/lib (searched before /usr/lib/*
# by ld.so via /etc/ld.so.conf.d/libc.conf). Also symlink unversioned
# libusb-1.0.so in the system multiarch libdir so dlopen("libusb-1.0.so")
# (required by upstream mtkclient usblib.py) resolves directly to our netlink
# build without needing LD_LIBRARY_PATH.
COPY --from=libusb-builder /out/usr/local/lib/libusb-1.0.so.0.* /usr/local/lib/
RUN set -eux; \
    LIBUSB_REAL="$(find /usr/local/lib -maxdepth 1 -name 'libusb-1.0.so.0.*' -print -quit)"; \
    test -n "${LIBUSB_REAL}"; \
    LIBUSB_BASE="$(basename "${LIBUSB_REAL}")"; \
    ln -sf "${LIBUSB_BASE}" /usr/local/lib/libusb-1.0.so.0; \
    ln -sf libusb-1.0.so.0 /usr/local/lib/libusb-1.0.so; \
    MULTIARCH_DIR="$(dirname "$(find /usr/lib -name 'libusb-1.0.so.0' -print -quit)")"; \
    ln -sf /usr/local/lib/libusb-1.0.so.0 "${MULTIARCH_DIR}/libusb-1.0.so"; \
    ldconfig; \
    ldconfig -p | grep -q '/usr/local/lib/libusb-1.0.so.0'; \
    ! ldd /usr/local/lib/libusb-1.0.so.0 | grep -q libudev; \
    python3 -c 'import ctypes; ctypes.CDLL("libusb-1.0.so")'

# Replace Ubuntu 24.04's default UID 1000 "ubuntu" user with our dedicated "mtk" user
RUN set -eux; \
    userdel -r ubuntu 2>/dev/null || true; \
    groupdel ubuntu 2>/dev/null || true; \
    groupadd -g 1000 mtk; \
    useradd -m -u 1000 -g 1000 -s /bin/bash mtk; \
    mkdir -p /home/mtk/.vnc /home/mtk/.config/openbox /run/mtkclient /data /etc/mtkclient/openbox; \
    chown -R mtk:mtk /home/mtk /run/mtkclient /data

COPY --from=builder /opt/mtkclient /opt/mtkclient
COPY --from=builder /etc/mtkclient-version /etc/mtkclient-version

# Container configuration and helper scripts
COPY docker/supervisord.conf /etc/mtkclient/supervisord.conf
COPY docker/openbox/rc.xml /etc/mtkclient/openbox/rc.xml
COPY docker/openbox/menu.xml /etc/mtkclient/openbox/menu.xml
COPY docker/novnc-index.html /usr/share/novnc/index.html
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
COPY docker/mtk-cli.sh /usr/local/bin/mtk-cli
COPY docker/mtk-gui-launcher.sh /usr/local/bin/mtk-gui-launcher
COPY docker/xvnc-launcher.sh /usr/local/bin/xvnc-launcher
COPY docker/openbox-launcher.sh /usr/local/bin/openbox-launcher

RUN chmod +x \
    /usr/local/bin/entrypoint.sh \
    /usr/local/bin/mtk-cli \
    /usr/local/bin/mtk-gui-launcher \
    /usr/local/bin/xvnc-launcher \
    /usr/local/bin/openbox-launcher

WORKDIR /data
EXPOSE 6080

HEALTHCHECK --interval=15s --timeout=5s --start-period=15s --retries=3 \
    CMD python3 -c 'import os, urllib.request; os.environ.get("MODE", "gui") != "gui" or urllib.request.urlopen("http://127.0.0.1:6080/", timeout=3).read(1)'

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
