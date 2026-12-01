# ArrowOS-HK 13.1 (Android 13) for Sony Xperia XZ3 (`akatsuki`)

Custom ROM build source & bringup for **Sony Xperia XZ3 (`akatsuki` / `tama` / SDM845)** based on **[ArrowOS-HK (`arrow-13.1`)](https://github.com/ArrowOS-HK/android_manifest)**.

## Build Info
- **ROM:** `Arrow-v13.1_reg-akatsuki-20261201-vanilla`
- **Android Version:** 13 (`android-13.0.0_r75`, Security Patch `2026-11-05`)
- **Device:** Sony Xperia XZ3 (`akatsuki`, `tama-common`, Kernel `4.9.227`)

## What is in this Repo
1. `local_manifests/akatsuki.xml` — `repo` local manifest for the 6 Sony `lineage-20` repositories (`device/sony/akatsuki`, `device/sony/tama-common`, `kernel/sony/sdm845`, `hardware/sony/SonyOpenTelephony`, `vendor/sony/akatsuki`, `vendor/sony/tama-common`).
2. `device/sony/akatsuki` & `device/sony/tama-common` — Adapted LineageOS 20 device trees for ArrowOS-HK:
   - `arrow_akatsuki.mk` & `AndroidProducts.mk` (`vendor/arrow/config/common.mk`)
   - Removed LineageOS-only packages (`vendor.lineage.*`) and `overlay-lineage`
   - Preserved `SonyOpenTelephony/ModemConfig` overlay in `tama-common/overlay/`
   - Cleaned `vendor.lineage.livedisplay` from `akatsuki/manifest.xml`
3. `scripts/01_vps_setup.sh` .. `04_build.sh` — Automated build scripts.

## Quick Build Flow
```bash
./scripts/01_vps_setup.sh
ROM_DIR=~/arrow13-hk ./scripts/02_sync_source.sh
ROM_DIR=~/arrow13-hk ./scripts/03_adapt_trees.sh
ROM_DIR=~/arrow13-hk ./scripts/04_build.sh
```
