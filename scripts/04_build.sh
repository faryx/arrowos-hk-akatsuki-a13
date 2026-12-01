#!/usr/bin/env bash
# Copyright (C) 2026 faryx (https://github.com/faryx)
# SPDX-License-Identifier: Apache-2.0
# 04_build.sh — Compile ArrowOS-HK (Android 13) for Sony Xperia XZ3 (akatsuki) and hash output images.
set -euo pipefail

ROM_DIR="${ROM_DIR:-$HOME/arrow-13.1}"
BUILD_VARIANT="${BUILD_VARIANT:-userdebug}"
TARGET="${TARGET:-bacon}"
ARROW_GAPPS="${ARROW_GAPPS:-false}"
JOBS="${JOBS:-}"

usage() {
    cat <<'EOF'
Usage: 04_build.sh [OPTIONS]

Runs envsetup.sh, lunch arrow_akatsuki-<variant>, and builds the target
with ccache enabled. Prints output artifact paths and SHA-256 checksums.

Options (or set matching environment variables):
  --rom-dir <PATH>      ROM source root (default: ~/arrow-13.1, env: ROM_DIR)
  --variant <VARIANT>   user | userdebug (default) | eng (env: BUILD_VARIANT)
  --target <TARGET>     Build target: bacon (default), bootimage, chips, etc. (env: TARGET)
  --gapps               Export ARROW_GAPPS=true for GApps build (env: ARROW_GAPPS=true)
  --jobs <N>            Override parallel compile jobs (-jN) (env: JOBS)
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
        --variant)
            [[ $# -ge 2 ]] || { echo "Error: --variant requires user|userdebug|eng." >&2; exit 1; }
            BUILD_VARIANT="$2"
            shift 2
            ;;
        --target)
            [[ $# -ge 2 ]] || { echo "Error: --target requires a target name." >&2; exit 1; }
            TARGET="$2"
            shift 2
            ;;
        --gapps)
            ARROW_GAPPS=true
            shift
            ;;
        --jobs)
            [[ $# -ge 2 ]] || { echo "Error: --jobs requires a positive integer." >&2; exit 1; }
            JOBS="$2"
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

case "$BUILD_VARIANT" in
    user|userdebug|eng) ;;
    *) die "Invalid BUILD_VARIANT '${BUILD_VARIANT}' (expected user, userdebug, or eng)." ;;
esac

if [[ -n "$JOBS" ]] && ! [[ "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
    die "Invalid JOBS value: ${JOBS}"
fi

[[ -f "${ROM_DIR}/build/envsetup.sh" ]] || die "Missing ${ROM_DIR}/build/envsetup.sh. Run scripts/02_sync_source.sh first."
[[ -f "${ROM_DIR}/device/sony/akatsuki/arrow_akatsuki.mk" ]] || die "Missing arrow_akatsuki.mk. Run scripts/03_adapt_trees.sh first."

export LC_ALL=C
if [[ -r /etc/sra_env.sh ]]; then
    # shellcheck disable=SC1091
    source /etc/sra_env.sh
    export BASH_ENV=/dev/null
    log "Loaded /etc/sra_env.sh (ServerHive RBE environment)"
elif [[ "${CCACHE_DISABLE:-0}" != "1" ]] && command -v ccache >/dev/null 2>&1; then
    export USE_CCACHE=1
    export CCACHE_EXEC="$(command -v ccache)"
    export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
    export CCACHE_COMPRESS=1
    log "ccache enabled: ${CCACHE_EXEC} (dir: ${CCACHE_DIR})"
else
    warn "ccache disabled or not found in PATH; building without ccache."
fi

if [[ "$ARROW_GAPPS" == "true" ]]; then
    export ARROW_GAPPS=true
    log "ARROW_GAPPS=true (building GApps zip)"
else
    log "ARROW_GAPPS=false (building Vanilla zip unless enabled in arrow_akatsuki.mk)"
fi

cd "$ROM_DIR"

log "Initializing AOSP build environment and running lunch arrow_akatsuki-${BUILD_VARIANT}..."
# AOSP's envsetup.sh, lunch, and m reference unbound variables; disable `set -u` around them.
set +u
# shellcheck disable=SC1091
source build/envsetup.sh
if [[ "${CCACHE_DISABLE:-0}" == "1" ]]; then
    unset CCACHE_EXEC
fi
lunch "arrow_akatsuki-${BUILD_VARIANT}"

BUILD_ARGS=()
if [[ -n "$JOBS" ]]; then
    BUILD_ARGS+=("-j${JOBS}")
fi
BUILD_ARGS+=("$TARGET")

log "Starting build: m ${BUILD_ARGS[*]}"
m "${BUILD_ARGS[@]}"
set -u

OUT_PRODUCT_DIR="${ROM_DIR}/out/target/product/akatsuki"
log "=== Build artifacts & SHA-256 checksums (${OUT_PRODUCT_DIR}) ==="

shopt -s nullglob
ARTIFACTS=(
    "${OUT_PRODUCT_DIR}"/Arrow-v13.1_*.zip
    "${OUT_PRODUCT_DIR}/boot.img"
    "${OUT_PRODUCT_DIR}/dtbo.img"
    "${OUT_PRODUCT_DIR}/vbmeta.img"
)
shopt -u nullglob

FOUND_ANY=false
for artifact in "${ARTIFACTS[@]}"; do
    if [[ -f "$artifact" ]]; then
        FOUND_ANY=true
        sha256sum "$artifact"
    else
        warn "Not present (may not be built by target '${TARGET}'): ${artifact}"
    fi
done

if [[ "$FOUND_ANY" != "true" ]]; then
    warn "No expected ArrowOS zip or partition images found in ${OUT_PRODUCT_DIR}."
fi

log "Build complete."
