#
# Copyright (C) 2018-2020 The LineageOS Project
# Copyright (C) 2026 faryx (https://github.com/faryx)
# SPDX-License-Identifier: Apache-2.0
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from akatsuki device
$(call inherit-product, device/sony/akatsuki/device.mk)

# Inherit common ArrowOS-HK stuff (ArrowOS uses common.mk, not common_full_phone.mk)
TARGET_BOOT_ANIMATION_RES := 1080
DEVICE_MAINTAINER := faryx
DEVICE_MAINTAINER_LINK := https://github.com/faryx
# ARROW_GAPPS := true

$(call inherit-product, vendor/arrow/config/common.mk)

PRODUCT_NAME := arrow_akatsuki
PRODUCT_DEVICE := akatsuki
PRODUCT_BRAND := Sony
PRODUCT_MANUFACTURER := Sony
PRODUCT_MODEL := Xperia XZ3

PRODUCT_GMS_CLIENTID_BASE := android-sony-mobile

PRODUCT_BUILD_PROP_OVERRIDES += \
    PRODUCT_DEVICE="H9436" \
    PRODUCT_NAME="H9436" \
    PRIVATE_BUILD_DESC="H9436-user 10 52.1.A.3.92 052001A003009202694550183 release-keys"

BUILD_FINGERPRINT := Sony/H9493/H9493:10/52.1.A.3.92/052001A003009202694550183:user/release-keys
