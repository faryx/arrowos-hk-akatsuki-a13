#!/usr/bin/env bash
# Copyright (C) 2026 faryx (https://github.com/faryx)
# SPDX-License-Identifier: Apache-2.0
# 01_vps_setup.sh — Prepare an Ubuntu/Debian VPS to build ArrowOS-HK (Android 13) for Sony Xperia XZ3 (akatsuki).
set -euo pipefail

SETUP_SWAP=false
SWAP_SIZE_GB=""
CCACHE_SIZE="${CCACHE_SIZE:-50G}"
MIN_DISK_GIB=300
MIN_MEM_TOTAL_GIB=32

usage() {
    cat <<'EOF'
Usage: 01_vps_setup.sh [OPTIONS]

Prepares an Ubuntu/Debian build host for AOSP 13 / ArrowOS-HK compilation:
  - Verifies OS, free disk space (warns if <300 GiB), and RAM/swap
  - Optionally creates a 16-32 GiB swapfile when total RAM+swap <32 GiB
  - Installs AOSP 13 build dependencies (with Ubuntu 24.04 libncurses5 fallback)
  - Installs Google's `repo` tool to ~/.local/bin/repo
  - Initializes git-lfs and configures ccache (default 50G)

Options:
  --setup-swap            Create and enable /swapfile if total RAM+swap < 32 GiB
  --swap-size <GB>        Explicit swapfile size in GiB (16-32 recommended; implies --setup-swap)
  --ccache-size <SIZE>    ccache max size (default: 50G, or CCACHE_SIZE env var)
  -h, --help              Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --setup-swap)
            SETUP_SWAP=true
            shift
            ;;
        --swap-size)
            [[ $# -ge 2 ]] || { echo "Error: --swap-size requires a value in GiB." >&2; exit 1; }
            SETUP_SWAP=true
            SWAP_SIZE_GB="$2"
            shift 2
            ;;
        --ccache-size)
            [[ $# -ge 2 ]] || { echo "Error: --ccache-size requires a value (e.g. 50G)." >&2; exit 1; }
            CCACHE_SIZE="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERR]  %s\n' "$*" >&2; exit 1; }

if [[ "${EUID}" -eq 0 ]]; then
    SUDO=""
else
    command -v sudo >/dev/null 2>&1 || die "sudo is required when running as a non-root user."
    SUDO="sudo"
fi

# 1. Verify Ubuntu / Debian host
if [[ ! -r /etc/os-release ]]; then
    die "Cannot read /etc/os-release; this script requires Ubuntu or Debian."
fi
# shellcheck disable=SC1091
source /etc/os-release
case "${ID:-}:${ID_LIKE:-}" in
    *ubuntu*|*debian*)
        log "Detected OS: ${PRETTY_NAME:-${ID:-unknown}}"
        ;;
    *)
        die "Unsupported OS '${PRETTY_NAME:-unknown}'. This script targets Ubuntu/Debian (apt-get)."
        ;;
esac
command -v apt-get >/dev/null 2>&1 || die "apt-get not found."

# 2. Check free disk space on $HOME
FREE_KIB=$(df -Pk "$HOME" | awk 'NR==2 {print $4}')
FREE_GIB=$(( FREE_KIB / 1024 / 1024 ))
log "Free disk space on ${HOME}: ${FREE_GIB} GiB"
if (( FREE_GIB < MIN_DISK_GIB )); then
    warn "Less than ${MIN_DISK_GIB} GiB free (${FREE_GIB} GiB available). Full ArrowOS-HK 13 source + build output + ccache typically requires 250-350 GiB."
fi

# 3. Check RAM + swap and optionally configure swapfile
RAM_KIB=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
SWAP_KIB=$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo)
RAM_GIB=$(( (RAM_KIB + 524288) / 1048576 ))
SWAP_GIB=$(( (SWAP_KIB + 524288) / 1048576 ))
TOTAL_MEM_GIB=$(( RAM_GIB + SWAP_GIB ))
log "Memory: ${RAM_GIB} GiB RAM + ${SWAP_GIB} GiB swap = ${TOTAL_MEM_GIB} GiB total"

if (( TOTAL_MEM_GIB < MIN_MEM_TOTAL_GIB )); then
    if [[ "$SETUP_SWAP" == "true" ]]; then
        if [[ -z "$SWAP_SIZE_GB" ]]; then
            NEEDED_GB=$(( MIN_MEM_TOTAL_GIB - TOTAL_MEM_GIB ))
            if (( NEEDED_GB < 16 )); then
                SWAP_SIZE_GB=16
            elif (( NEEDED_GB > 32 )); then
                SWAP_SIZE_GB=32
            else
                SWAP_SIZE_GB="$NEEDED_GB"
            fi
        fi

        [[ "$SWAP_SIZE_GB" =~ ^[0-9]+$ ]] || die "Invalid swap size: ${SWAP_SIZE_GB}"
        if [[ -f /swapfile ]] || swapon --show=NAME --noheadings | grep -qx '/swapfile'; then
            warn "/swapfile already exists; skipping swapfile creation to avoid overwriting it."
        else
            ROOT_FREE_GIB=$(( $(df -Pk / | awk 'NR==2 {print $4}') / 1024 / 1024 ))
            if (( ROOT_FREE_GIB <= SWAP_SIZE_GB + 10 )); then
                die "Not enough free space on / (${ROOT_FREE_GIB} GiB) to create a ${SWAP_SIZE_GB} GiB swapfile."
            fi
            log "Creating ${SWAP_SIZE_GB} GiB swapfile at /swapfile..."
            if ! $SUDO fallocate -l "${SWAP_SIZE_GB}G" /swapfile 2>/dev/null; then
                $SUDO dd if=/dev/zero of=/swapfile bs=1M count="$(( SWAP_SIZE_GB * 1024 ))" status=progress
            fi
            $SUDO chmod 600 /swapfile
            $SUDO mkswap /swapfile
            $SUDO swapon /swapfile
            if ! grep -qE '^[[:space:]]*/swapfile[[:space:]]' /etc/fstab; then
                printf '/swapfile none swap sw 0 0\n' | $SUDO tee -a /etc/fstab >/dev/null
            fi
            log "Enabled /swapfile (${SWAP_SIZE_GB} GiB)."
        fi
    else
        warn "Total RAM+swap (${TOTAL_MEM_GIB} GiB) is below ${MIN_MEM_TOTAL_GIB} GiB. Soong/Metalava/linker may OOM."
        warn "Re-run with --setup-swap (e.g. ./scripts/01_vps_setup.sh --setup-swap) to create a 16-32 GiB swapfile."
    fi
fi

# 4. Install AOSP 13 build packages
log "Updating apt package lists..."
$SUDO apt-get update

BASE_PACKAGES=(
    bc
    bison
    build-essential
    ccache
    curl
    flex
    g++-multilib
    gcc-multilib
    git
    git-lfs
    gnupg
    gperf
    imagemagick
    lib32readline-dev
    lib32z1-dev
    libelf-dev
    liblz4-tool
    libsdl1.2-dev
    libssl-dev
    libxml2
    libxml2-utils
    lzop
    pngcrush
    rsync
    schedtool
    squashfs-tools
    xsltproc
    zip
    zlib1g-dev
    python3
    python-is-python3
    openjdk-11-jdk
    unzip
    wget
    tmux
)

pkg_available() {
    local candidate
    candidate=$(apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ {print $2}')
    [[ -n "$candidate" && "$candidate" != "(none)" ]]
}

NCURSES_PACKAGES=()
MISSING_NCURSES5=false

if pkg_available lib32ncurses-dev; then
    NCURSES_PACKAGES+=(lib32ncurses-dev)
elif pkg_available lib32ncurses5-dev; then
    NCURSES_PACKAGES+=(lib32ncurses5-dev)
else
    warn "Neither lib32ncurses-dev nor lib32ncurses5-dev is available in apt repositories."
fi

if pkg_available libncurses5 && pkg_available libncurses5-dev; then
    NCURSES_PACKAGES+=(libncurses5 libncurses5-dev)
else
    MISSING_NCURSES5=true
    warn "libncurses5/libncurses5-dev unavailable (expected on Ubuntu 24.04+). Falling back to libncurses6/libncurses-dev."
    for fallback_pkg in libncurses6 libncurses-dev libtinfo6; do
        if pkg_available "$fallback_pkg"; then
            NCURSES_PACKAGES+=("$fallback_pkg")
        fi
    done
fi

log "Installing AOSP 13 build dependencies..."
DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y "${BASE_PACKAGES[@]}" "${NCURSES_PACKAGES[@]}"

if [[ "$MISSING_NCURSES5" == "true" ]]; then
    warn "Ubuntu 24.04+ note: if an older prebuilt binary asks for libncurses.so.5 or libtinfo.so.5,"
    warn "you can symlink /usr/lib/x86_64-linux-gnu/libncurses.so.6 -> libncurses.so.5 (or use an Ubuntu 22.04 container)."
fi

# 5. Install Google repo launcher
REPO_DIR="${HOME}/.local/bin"
REPO_BIN="${REPO_DIR}/repo"
mkdir -p "$REPO_DIR"
log "Downloading Google repo launcher to ${REPO_BIN}..."
curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o "$REPO_BIN"
chmod a+rx "$REPO_BIN"

PATH_EXPORT='export PATH="$HOME/.local/bin:$PATH"'
for rc_file in "${HOME}/.bashrc" "${HOME}/.profile"; do
    if [[ -f "$rc_file" ]] && ! grep -Fq '.local/bin' "$rc_file"; then
        printf '\n# Added by ArrowOS-HK XZ3 starter kit\n%s\n' "$PATH_EXPORT" >> "$rc_file"
    fi
done
export PATH="${REPO_DIR}:${PATH}"

# 6. Configure git-lfs and ccache
log "Initializing git-lfs..."
git lfs install

log "Configuring ccache (max size: ${CCACHE_SIZE})..."
ccache -M "$CCACHE_SIZE"
ccache -o compression=true

cat <<EOF

[DONE] VPS setup complete.
Next steps:
  1. Ensure your shell PATH includes ~/.local/bin:
       export PATH="\$HOME/.local/bin:\$PATH"
  2. Set your git identity (required by repo init):
       git config --global user.name "Your Name"
       git config --global user.email "you@example.com"
  3. Sync ArrowOS-HK source and Sony akatsuki trees:
       ./scripts/02_sync_source.sh
EOF
