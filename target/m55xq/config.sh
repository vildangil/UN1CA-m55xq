# Copyright (c) 2026 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# Device configuration file for Galaxy M55 5G / F55 5G (m55xq)
# SoC: Qualcomm SM7450 (Snapdragon 7 Gen 1, "taro" family), shares the sm8450 platform.
#
# M55 5G (SM-M556*) and F55 5G (SM-E556*) share the same m55xq codename, but they ship
# different vendor firmwares, so each one is built as its own variant:
#   TARGET_VARIANT=m55 (default) -> Galaxy M55 5G, M556EXXS4CYL1 (CAU)
#   TARGET_VARIANT=f55           -> Galaxy F55 5G, E556BXXS4CYL1 (INS)
# Select a variant with `TARGET_VARIANT=f55 source buildenv.sh m55xq`.
TARGET_VARIANT="${TARGET_VARIANT:-m55}"
TARGET_CODENAME="m55xq"
TARGET_PLATFORM="sm8450"
TARGET_PLATFORM_SDK_VERSION=36
TARGET_PRODUCT_SHIPPING_API_LEVEL=34

case "$TARGET_VARIANT" in
    m55)
        TARGET_NAME="Galaxy M55 5G"
        # One UI 8.0 vendor (M556EXXS4CYL1), pinned so samloader does not fetch the latest 8.5 build
        TARGET_FIRMWARE="SM-M556E/CAU/35403956/M556EXXS4CYL1/M556EOXM4CYL1/M556EXXS4CYL1"
        # Keep the M55 build installable on any m55xq device (codename check only)
        TARGET_ASSERT_MODEL=()
        # Keep the inherited source build fingerprint on M55
        TARGET_BUILD_FINGERPRINT=""
        ;;
    f55)
        TARGET_NAME="Galaxy F55 5G"
        # One UI 8.0 vendor (E556BXXS4CYL1), pinned so samloader does not fetch the latest 8.5 build
        TARGET_FIRMWARE="SM-E556B/INS/35334262/E556BXXS4CYL1/E556BODM4CYL1/E556BXXS4CYL1"
        # Keep the F55 build separate from M55: assert the F55 model number on install
        TARGET_ASSERT_MODEL=("SM-E556B")
        # Report F55's own build fingerprint instead of inheriting the source S24 fingerprint
        TARGET_BUILD_FINGERPRINT="samsung/m55xqins/m55xq:16/BP4A.251205.006/E556BXXS4CYL1:user/release-keys"
        ;;
    *)
        echo "Unknown TARGET_VARIANT \"$TARGET_VARIANT\" (expected: m55 or f55)" >&2
        return 1 2> /dev/null || exit 1
        ;;
esac

TARGET_EXTRA_FIRMWARES=()

# Dynamic partitions (read from the device with lpdump)
TARGET_SUPER_PARTITION_SIZE=13631488000
TARGET_QTI_DYNAMIC_PARTITIONS_SIZE=13627293696
# Cache size used when generating incremental OTA block diffs
TARGET_CACHE_PARTITION_SIZE=838860800

# SEC Product Feature
# Values below were read from the stock M556EXXS4CYL1 firmware (floating_feature.xml,
# framework.jar, services.jar, ssrm.jar). Ones marked "unverified" follow a73xq.
TARGET_AUDIO_CONFIG_RECORDALIVE_LIB_VERSION="07010" # unverified
TARGET_AUDIO_SUPPORT_ACH_RINGTONE=false
TARGET_AUDIO_SUPPORT_DUAL_SPEAKER=true
TARGET_AUDIO_SUPPORT_VIRTUAL_VIBRATION_SOUND=false
TARGET_BLUETOOTH_SUPPORT_XLNA_CONTROL=false # unverified
TARGET_CAMERA_SUPPORT_CAMERAX_EXTENSION=false
TARGET_CAMERA_SUPPORT_CUTOUT_PROTECTION=false
TARGET_COMMON_SUPPORT_DYN_RESOLUTION_CONTROL=false
TARGET_CAMERA_SUPPORT_MASS_APP_FLAVOR=true # unverified
TARGET_CAMERA_SUPPORT_SDK_SERVICE=false
TARGET_COMMON_CONFIG_MDNIE_MODE="0"
TARGET_COMMON_SUPPORT_EMBEDDED_SIM=false
TARGET_COMMON_SUPPORT_HDR_EFFECT=false
TARGET_DVFSAPP_CONFIG_DVFS_POLICY_FILENAME="dvfs_policy_default"
TARGET_DVFSAPP_CONFIG_SSRM_POLICY_FILENAME="ssrm_default"
TARGET_FINGERPRINT_CONFIG_SENSOR="google_touch_display_optical,settings=3" # unverified
TARGET_LCD_CONFIG_COLOR_WEAKNESS_SOLUTION="3" # unverified
TARGET_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS="3"
TARGET_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE="120"
TARGET_LCD_CONFIG_HFR_MODE="2"
TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE="60,120"
TARGET_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE_NS="60"
TARGET_LCD_CONFIG_SEAMLESS_BRT="149,84" # unverified
TARGET_LCD_CONFIG_SEAMLESS_LUX="300,3500" # unverified
TARGET_LCD_SUPPORT_MDNIE_HW=false
TARGET_RIL_FEATURES="onebinary"
TARGET_RIL_SIM_CONFIG_MULTISIM_TRAYCOUNT="1"
TARGET_RIL_SUPPORT_WATERPROOF_SIM_TRAY_MSG=false
TARGET_WLAN_CONFIG_CPU_CSTATE_DISABLE_THRESHOLD="100" # unverified
TARGET_WLAN_CONFIG_DATA_ACTIVITY_AFFINITY_BOOSTER_THRESHOLD="0" # unverified
TARGET_WLAN_CONFIG_L1SS_DISABLE_THRESHOLD="0" # unverified
TARGET_WLAN_SUPPORT_80211AX_6GHZ=false
TARGET_WLAN_SUPPORT_MOBILEAP_6G=false
