#!/usr/bin/env bash
# Copyright (C) 2026 faryx (https://github.com/faryx)
# SPDX-License-Identifier: Apache-2.0
# 03_adapt_trees.sh — Idempotently adapt LineageOS lineage-20 Sony akatsuki/tama-common trees for ArrowOS-HK (Android 13).
set -euo pipefail

ROM_DIR="${ROM_DIR:-$HOME/arrow-13.1}"
ARROW_BRANCH="${ARROW_BRANCH:-arrow-13.1}"
ARROW_GAPPS="${ARROW_GAPPS:-false}"
MAINTAINER_NAME="${MAINTAINER_NAME:-Unknown}"
MAINTAINER_LINK="${MAINTAINER_LINK:-https://github.com/ArrowOS-HK}"
DEVICE_MODEL="${DEVICE_MODEL:-Xperia XZ3}"
DISABLE_KERNEL_LLVM_BINUTILS="${DISABLE_KERNEL_LLVM_BINUTILS:-false}"

usage() {
    cat <<'EOF'
Usage: 03_adapt_trees.sh [OPTIONS]

Idempotently adapts synced LineageOS `lineage-20` trees (`device/sony/akatsuki`
and `device/sony/tama-common`) to build under ArrowOS-HK (`arrow-13.1` or
`arrow-13.1_ext`). Safe to re-run.

Options (or set matching environment variables):
  --rom-dir <PATH>                ROM source root (default: ~/arrow-13.1, env: ROM_DIR)
  --branch <BRANCH>               arrow-13.1 (default) or arrow-13.1_ext (env: ARROW_BRANCH)
  --gapps                         Include ARROW_GAPPS := true in arrow_akatsuki.mk (env: ARROW_GAPPS=true)
  --maintainer <NAME>             DEVICE_MAINTAINER / ro.ext.maintainer (env: MAINTAINER_NAME)
  --maintainer-link <URL>         DEVICE_MAINTAINER_LINK / ro.device.maintainer_link (env: MAINTAINER_LINK)
  --model <MODEL>                 PRODUCT_MODEL / ro.ext.model (default: "Xperia XZ3", env: DEVICE_MODEL)
  --disable-kernel-llvm-binutils  Set TARGET_KERNEL_LLVM_BINUTILS := false in BoardConfigCommon.mk
                                  (env: DISABLE_KERNEL_LLVM_BINUTILS=true; use if Linux 4.9 fails under LLVM_IAS)
  -h, --help                      Show this help message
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
        --gapps)
            ARROW_GAPPS=true
            shift
            ;;
        --maintainer)
            [[ $# -ge 2 ]] || { echo "Error: --maintainer requires a value." >&2; exit 1; }
            MAINTAINER_NAME="$2"
            shift 2
            ;;
        --maintainer-link)
            [[ $# -ge 2 ]] || { echo "Error: --maintainer-link requires a value." >&2; exit 1; }
            MAINTAINER_LINK="$2"
            shift 2
            ;;
        --model)
            [[ $# -ge 2 ]] || { echo "Error: --model requires a value." >&2; exit 1; }
            DEVICE_MODEL="$2"
            shift 2
            ;;
        --disable-kernel-llvm-binutils)
            DISABLE_KERNEL_LLVM_BINUTILS=true
            shift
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

log() { printf '[INFO] %s\n' "$*"; }
die() { printf '[ERR]  %s\n' "$*" >&2; exit 1; }

command -v python3 >/dev/null 2>&1 || die "python3 is required."

AKATSUKI_DIR="${ROM_DIR}/device/sony/akatsuki"
TAMA_DIR="${ROM_DIR}/device/sony/tama-common"

[[ -d "$AKATSUKI_DIR" ]] || die "Missing ${AKATSUKI_DIR}. Run scripts/02_sync_source.sh first."
[[ -d "$TAMA_DIR" ]]     || die "Missing ${TAMA_DIR}. Run scripts/02_sync_source.sh first."

# ---------------------------------------------------------------------------
# (a) Write device/sony/akatsuki/arrow_akatsuki.mk
# ---------------------------------------------------------------------------
GAPPS_BLOCK="# ARROW_GAPPS := true"
if [[ "${ARROW_GAPPS}" == "true" ]]; then
    GAPPS_BLOCK="ARROW_GAPPS := true"
fi

log "Writing ${AKATSUKI_DIR}/arrow_akatsuki.mk (branch=${ARROW_BRANCH}, gapps=${ARROW_GAPPS})..."
cat > "${AKATSUKI_DIR}/arrow_akatsuki.mk" <<EOF
#
# Copyright (C) 2018-2020 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from akatsuki device
\$(call inherit-product, device/sony/akatsuki/device.mk)

# Inherit common ArrowOS-HK stuff (ArrowOS uses common.mk, not common_full_phone.mk)
TARGET_BOOT_ANIMATION_RES := 1080
DEVICE_MAINTAINER := ${MAINTAINER_NAME}
DEVICE_MAINTAINER_LINK := ${MAINTAINER_LINK}
${GAPPS_BLOCK}

\$(call inherit-product, vendor/arrow/config/common.mk)

PRODUCT_NAME := arrow_akatsuki
PRODUCT_DEVICE := akatsuki
PRODUCT_BRAND := Sony
PRODUCT_MANUFACTURER := Sony
PRODUCT_MODEL := ${DEVICE_MODEL}

PRODUCT_GMS_CLIENTID_BASE := android-sony-mobile

PRODUCT_BUILD_PROP_OVERRIDES += \\
    PRODUCT_DEVICE="H9436" \\
    PRODUCT_NAME="H9436" \\
    PRIVATE_BUILD_DESC="H9436-user 10 52.1.A.3.92 052001A003009202694550183 release-keys"

BUILD_FINGERPRINT := Sony/H9493/H9493:10/52.1.A.3.92/052001A003009202694550183:user/release-keys
EOF

# ---------------------------------------------------------------------------
# (b) Update device/sony/akatsuki/AndroidProducts.mk
# ---------------------------------------------------------------------------
log "Updating ${AKATSUKI_DIR}/AndroidProducts.mk..."
cat > "${AKATSUKI_DIR}/AndroidProducts.mk" <<'EOF'
#
# Copyright (C) 2018-2019 The LineageOS Project
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/arrow_akatsuki.mk

COMMON_LUNCH_CHOICES := \
    arrow_akatsuki-user \
    arrow_akatsuki-userdebug \
    arrow_akatsuki-eng
EOF

# ---------------------------------------------------------------------------
# (c) Clean device/sony/akatsuki/device.mk (remove nonexistent overlay-lineage & RRO exclude)
# ---------------------------------------------------------------------------
log "Cleaning LineageOS-only overlays from ${AKATSUKI_DIR}/device.mk..."
python3 - "${AKATSUKI_DIR}/device.mk" <<'PYEOF'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

# Replace two-line overlay list with single $(LOCAL_PATH)/overlay entry
text = re.sub(
    r"(DEVICE_PACKAGE_OVERLAYS\s*\+=\s*\\\n\s*\$\(LOCAL_PATH\)/overlay)\s*\\\n\s*\$\(LOCAL_PATH\)/overlay-lineage\n",
    r"\1\n",
    text,
)

# Remove PRODUCT_ENFORCE_RRO_EXCLUDED_OVERLAYS block referencing overlay-lineage/lineage-sdk
text = re.sub(
    r"\n?PRODUCT_ENFORCE_RRO_EXCLUDED_OVERLAYS\s*\+=\s*\\\n\s*\$\(LOCAL_PATH\)/overlay-lineage/lineage-sdk\n",
    "\n",
    text,
)

# Collapse any accidental triple blank lines
text = re.sub(r"\n{3,}", "\n\n", text)
path.write_text(text, encoding="utf-8")
PYEOF

# Strip LineageOS-only vendor.lineage.livedisplay HAL from device/sony/akatsuki/manifest.xml
if [[ -f "${AKATSUKI_DIR}/manifest.xml" ]]; then
    log "Cleaning vendor.lineage.livedisplay HAL from ${AKATSUKI_DIR}/manifest.xml..."
    python3 - "${AKATSUKI_DIR}/manifest.xml" <<'PYEOF'
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
new_text = re.sub(
    r"\s*<hal\b[^>]*>\s*<name>vendor\.lineage\.livedisplay</name>.*?</hal>\n?",
    "\n",
    text,
    flags=re.DOTALL,
)
if new_text != text:
    path.write_text(new_text, encoding="utf-8")
ET.parse(path)
PYEOF
fi

# ---------------------------------------------------------------------------
# (d) Adapt device/sony/tama-common
# ---------------------------------------------------------------------------
MODEM_SRC="${TAMA_DIR}/overlay-lineage/hardware/sony/SonyOpenTelephony"
MODEM_DST="${TAMA_DIR}/overlay/hardware/sony/SonyOpenTelephony"
if [[ -d "$MODEM_SRC" ]]; then
    log "Preserving SonyOpenTelephony ModemConfig overlay in ${MODEM_DST}..."
    mkdir -p "$MODEM_DST"
    cp -a "$MODEM_SRC/." "$MODEM_DST/"
fi

log "Removing LineageOS-only packages and overlay-lineage from ${TAMA_DIR}/common.mk..."
python3 - "${TAMA_DIR}/common.mk" <<'PYEOF'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

# Remove $(LOCAL_PATH)/overlay-lineage from DEVICE_PACKAGE_OVERLAYS while fixing trailing backslash
text = re.sub(
    r"(DEVICE_PACKAGE_OVERLAYS\s*\+=\s*\\\n\s*\$\(LOCAL_PATH\)/overlay)\s*\\\n\s*\$\(LOCAL_PATH\)/overlay-lineage\n",
    r"\1\n",
    text,
)

# Remove standalone LineageOS-only PRODUCT_PACKAGES blocks cleanly
lineage_blocks = [
    r"(?:#\s*Lineage Health\n)?PRODUCT_PACKAGES\s*\+=\s*\\\n\s*vendor\.lineage\.health-service\.default\n+",
    r"(?:#\s*LiveDisplay\n)?PRODUCT_PACKAGES\s*\+=\s*\\\n\s*vendor\.lineage\.livedisplay@2\.0-service-sdm\n+",
    r"(?:#\s*Trust HAL\n)?PRODUCT_PACKAGES\s*\+=\s*\\\n\s*vendor\.lineage\.trust@1\.0-service\n+",
]
for pattern in lineage_blocks:
    text = re.sub(pattern, "", text)

# Safety net if any of the three packages appeared in a multi-item block
for pkg in (
    "vendor.lineage.health-service.default",
    "vendor.lineage.livedisplay@2.0-service-sdm",
    "vendor.lineage.trust@1.0-service",
):
    text = re.sub(rf"^[ \t]+{re.escape(pkg)}[ \t]*\\?\n", "", text, flags=re.MULTILINE)

text = re.sub(r"\n{3,}", "\n\n", text)
path.write_text(text, encoding="utf-8")
PYEOF

# Optional TARGET_KERNEL_LLVM_BINUTILS := false guard in BoardConfigCommon.mk
log "Updating kernel LLVM binutils guard in ${TAMA_DIR}/BoardConfigCommon.mk (DISABLE_KERNEL_LLVM_BINUTILS=${DISABLE_KERNEL_LLVM_BINUTILS})..."
python3 - "${TAMA_DIR}/BoardConfigCommon.mk" "${DISABLE_KERNEL_LLVM_BINUTILS}" <<'PYEOF'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
disable_llvm_binutils = sys.argv[2].lower() == "true"
text = path.read_text(encoding="utf-8")

begin_marker = "# BEGIN ArrowOS-HK kernel binutils guard"
end_marker = "# END ArrowOS-HK kernel binutils guard"
text = re.sub(
    rf"\n?{re.escape(begin_marker)}.*?{re.escape(end_marker)}\n?",
    "\n",
    text,
    flags=re.DOTALL,
)

setting_line = (
    "TARGET_KERNEL_LLVM_BINUTILS := false"
    if disable_llvm_binutils
    else "# TARGET_KERNEL_LLVM_BINUTILS := false"
)

guard_block = (
    f"\n{begin_marker}\n"
    "# ArrowOS-HK BoardConfigKernel.mk enables LLVM=1 LLVM_IAS=1 by default.\n"
    "# If Linux 4.9.227 fails to assemble under LLVM_IAS, re-run 03_adapt_trees.sh\n"
    "# with DISABLE_KERNEL_LLVM_BINUTILS=true (or uncomment below).\n"
    f"{setting_line}\n"
    f"{end_marker}\n"
)

text = text.rstrip("\n") + "\n" + guard_block
path.write_text(text, encoding="utf-8")
PYEOF

# ---------------------------------------------------------------------------
# (e) Extended branch (arrow-13.1_ext) ro.ext.* hardware description props
# ---------------------------------------------------------------------------
log "Configuring system.prop for branch '${ARROW_BRANCH}'..."
python3 - "${AKATSUKI_DIR}/system.prop" "${AKATSUKI_DIR}/BoardConfig.mk" "${ARROW_BRANCH}" "${MAINTAINER_NAME}" "${MAINTAINER_LINK}" "${DEVICE_MODEL}" <<'PYEOF'
import re
import sys
from pathlib import Path

sysprop_path = Path(sys.argv[1])
boardcfg_path = Path(sys.argv[2])
branch = sys.argv[3]
maintainer = sys.argv[4]
maintainer_link = sys.argv[5]
device_model = sys.argv[6]

begin_marker = "# BEGIN ArrowOS-HK Extended props"
end_marker = "# END ArrowOS-HK Extended props"

text = sysprop_path.read_text(encoding="utf-8") if sysprop_path.exists() else ""
text = re.sub(
    rf"\n?{re.escape(begin_marker)}.*?{re.escape(end_marker)}\n?",
    "\n",
    text,
    flags=re.DOTALL,
)

if branch == "arrow-13.1_ext":
    ext_block = (
        f"\n{begin_marker}\n"
        f"ro.ext.maintainer={maintainer}\n"
        f"ro.device.maintainer_link={maintainer_link}\n"
        f"ro.ext.model={device_model}\n"
        "ro.ext.processor=Snapdragon 845\n"
        "ro.ext.battery=3300\n"
        "ro.ext.camera.front=13\n"
        "ro.ext.camera.rear=19\n"
        f"{end_marker}\n"
    )
    text = text.rstrip("\n") + "\n" + ext_block
    sysprop_path.write_text(text, encoding="utf-8")

    # Ensure BoardConfig.mk references akatsuki/system.prop (already present in LineageOS tree)
    bcfg = boardcfg_path.read_text(encoding="utf-8")
    if not re.search(r"TARGET_SYSTEM_PROP\s*\+?=\s*(?:\$\(DEVICE_PATH\)|device/sony/akatsuki)/system\.prop", bcfg):
        bcfg = bcfg.rstrip("\n") + "\n\n# ArrowOS-HK Extended system.prop\nTARGET_SYSTEM_PROP += device/sony/akatsuki/system.prop\n"
        boardcfg_path.write_text(bcfg, encoding="utf-8")
else:
    if sysprop_path.exists():
        sysprop_path.write_text(text.rstrip("\n") + "\n", encoding="utf-8")
PYEOF

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
log "=== Git status & diff summary: device/sony/akatsuki ==="
git -C "$AKATSUKI_DIR" status -sb
git -C "$AKATSUKI_DIR" diff --stat

log "=== Git status & diff summary: device/sony/tama-common ==="
git -C "$TAMA_DIR" status -sb
git -C "$TAMA_DIR" diff --stat

cat <<EOF

[DONE] Tree adaptation complete.
Next step:
  ROM_DIR="${ROM_DIR}" ARROW_GAPPS="${ARROW_GAPPS}" ./scripts/04_build.sh
EOF
