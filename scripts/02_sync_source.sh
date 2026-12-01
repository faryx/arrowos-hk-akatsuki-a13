#!/usr/bin/env bash
# Copyright (C) 2026 faryx (https://github.com/faryx)
# SPDX-License-Identifier: Apache-2.0
# 02_sync_source.sh — Initialize ArrowOS-HK (Android 13), install akatsuki local manifest, and sync source.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
LOCAL_MANIFEST_SRC="${KIT_DIR}/local_manifests/akatsuki.xml"

ROM_DIR="${ROM_DIR:-$HOME/arrow-13.1}"
ARROW_BRANCH="${ARROW_BRANCH:-arrow-13.1}"
SYNC_JOBS="${SYNC_JOBS:-8}"

usage() {
    cat <<'EOF'
Usage: 02_sync_source.sh [OPTIONS]

Initializes ArrowOS-HK android_manifest, copies local_manifests/akatsuki.xml,
and syncs the full Android 13 + Sony Xperia XZ3 (akatsuki) source tree.

Options (or set matching environment variables):
  --rom-dir <PATH>      Target ROM source directory (default: ~/arrow-13.1, env: ROM_DIR)
  --branch <BRANCH>     ArrowOS-HK branch: arrow-13.1 (default) or arrow-13.1_ext (env: ARROW_BRANCH)
  --jobs <N>            Parallel repo sync jobs (default: 8 to avoid rate limits, env: SYNC_JOBS)
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --rom-dir)
            [[ $# -ge 2 ]] || { echo "Error: --rom-dir requires a path." >&2; exit 1; }
            ROM_DIR="$2"
            shift 2
            ;;
        --branch)
            [[ $# -ge 2 ]] || { echo "Error: --branch requires a branch name." >&2; exit 1; }
            ARROW_BRANCH="$2"
            shift 2
            ;;
        --jobs)
            [[ $# -ge 2 ]] || { echo "Error: --jobs requires a positive integer." >&2; exit 1; }
            SYNC_JOBS="$2"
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

export PATH="${HOME}/.local/bin:${PATH}"

command -v git  >/dev/null 2>&1 || die "git is not installed. Run scripts/01_vps_setup.sh first."
command -v repo >/dev/null 2>&1 || die "repo is not in PATH. Run scripts/01_vps_setup.sh or add ~/.local/bin to PATH."
git lfs version >/dev/null 2>&1 || die "git-lfs is not installed. Run scripts/01_vps_setup.sh first."

[[ "$SYNC_JOBS" =~ ^[1-9][0-9]*$ ]] || die "Invalid SYNC_JOBS: ${SYNC_JOBS}"
[[ -f "$LOCAL_MANIFEST_SRC" ]] || die "Local manifest not found at ${LOCAL_MANIFEST_SRC}"

case "$ARROW_BRANCH" in
    arrow-13.1|arrow-13.1_ext)
        ;;
    *)
        warn "Unusual ArrowOS-HK branch '${ARROW_BRANCH}' (expected 'arrow-13.1' or 'arrow-13.1_ext'). Continuing..."
        ;;
esac

# Verify git identity before repo init so repo does not prompt/fail on a fresh VPS
GIT_NAME="$(git config --get user.name || true)"
GIT_EMAIL="$(git config --get user.email || true)"
if [[ -z "$GIT_NAME" || -z "$GIT_EMAIL" ]]; then
    cat >&2 <<'EOF'
[ERR]  git user.name and/or user.email are not configured.
       Configure them first so `repo init` does not fail or hang:

         git config --global user.name "Your Name"
         git config --global user.email "you@example.com"
EOF
    exit 1
fi

log "Using git identity: ${GIT_NAME} <${GIT_EMAIL}>"
log "ROM directory:      ${ROM_DIR}"
log "ArrowOS-HK branch:  ${ARROW_BRANCH}"
log "Sync concurrency:   -j${SYNC_JOBS}"

mkdir -p "$ROM_DIR"
cd "$ROM_DIR"

log "Running repo init..."
repo init -u https://github.com/ArrowOS-HK/android_manifest.git -b "$ARROW_BRANCH" --git-lfs

mkdir -p "${ROM_DIR}/.repo/local_manifests"
cp -f "$LOCAL_MANIFEST_SRC" "${ROM_DIR}/.repo/local_manifests/akatsuki.xml"
log "Installed local manifest: ${ROM_DIR}/.repo/local_manifests/akatsuki.xml"

log "Syncing source tree (this can take 30-90+ minutes depending on VPS network/disk)..."
repo sync -c --no-clone-bundle --no-tags --force-sync -j"$SYNC_JOBS"

EXPECTED_PATHS=(
    "device/sony/akatsuki"
    "device/sony/tama-common"
    "kernel/sony/sdm845"
    "hardware/sony/SonyOpenTelephony"
    "vendor/sony/akatsuki"
    "vendor/sony/tama-common"
)

for rel_path in "${EXPECTED_PATHS[@]}"; do
    [[ -d "${ROM_DIR}/${rel_path}" ]] || die "Expected synced directory missing: ${ROM_DIR}/${rel_path}"
done

cat <<EOF

[DONE] Source sync complete in ${ROM_DIR} (branch: ${ARROW_BRANCH}).
Next step:
  ROM_DIR="${ROM_DIR}" ARROW_BRANCH="${ARROW_BRANCH}" ./scripts/03_adapt_trees.sh
EOF
