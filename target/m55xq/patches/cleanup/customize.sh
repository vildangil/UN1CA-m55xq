
# The ported system image is 64-bit only: it has no /system/bin/linker, no
# app_process32 and no /system/lib. Stock M55's /vendor/etc/init/boringssl_self_test.rc
# starts /vendor/bin/boringssl_self_test32 on "early-init && property:ro.product.cpu.abilist32=*",
# and since that binary needs the 32-bit linker, exec fails and init reboots with
# "reboot,boringssl-self-check-failed". ro.product.cpu.abilist32 is derived by init
# from ro.<partition>.product.cpu.abilist32 (product > odm > vendor > system), so
# declaring the plain 64-bit-only list explicitly suppresses the 32-bit tests.
SET_PROP "vendor" "ro.zygote" "zygote64"
SET_PROP "vendor" "ro.product.cpu.abilist" "arm64-v8a"
SET_PROP "vendor" "ro.product.cpu.abilist64" "arm64-v8a"

# init sets ro.product.cpu.abilist32 to '' and "property:...=*" still matches an empty
# value, so the 32-bit vendor self test runs anyway and fails without a 32-bit linker
# (reboot,boringssl-self-check-failed). Drop the 32-bit trigger from the vendor rc.
LOG "- Removing 32-bit boringssl self test trigger from /vendor/etc/init/boringssl_self_test.rc"
EVAL "sed -i '/^on early-init && property:ro.product.cpu.abilist32=\\*\$/,+1d' \"$WORK_DIR/vendor/etc/init/boringssl_self_test.rc\""

# The stock M55 vendor ships an empty directory literally named '""' in /vendor/lib
# with no fs_config entry, which makes the vendor image build fail.
if [ -d "$WORK_DIR/vendor/lib/\"\"" ]; then
    LOG "- Deleting empty /vendor/lib/\"\" directory"
    EVAL "rmdir \"$WORK_DIR/vendor/lib/\\\"\\\"\""
fi

# platform/sm8450/patches/tee swaps in Galaxy S22 Android 15 TEE blobs. The M55 is a JDM
# device with its own KeyMint/Gatekeeper TAs: the S22 libskeymint_cli.so needs
# libhermes_cred.so and lacks nwd_jdm_key_init, so keymint-service fails to link and
# keystore2 (and vold/FBE) never comes up. Put the stock M55 blobs back.
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1,2 -s <<< "$TARGET_FIRMWARE" | tr "/" "_")"
for f in "lib/libsecfr_engine.so" "lib64/libhwvault.so" "lib64/libsecfr_engine.so" \
        "lib64/libskeymint_cli.so" "lib64/hw/gatekeeper.mdfpp.so"; do
    if [ -f "$FW_DIR/$TARGET_FIRMWARE_PATH/vendor/$f" ]; then
        ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "vendor" "$f" 0 0 644 "u:object_r:vendor_file:s0"
    else
        DELETE_FROM_WORK_DIR "vendor" "$f"
    fi
done

# Use stock M55/F55 libhwui instead of the S24 one: the ported S24 HWUI/Skia
# renderer is built for the source GPU stack and renders HWUI/Vulkan content
# (including Instagram video overlays) glitched on the Adreno 6xx vendor driver.
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libhwui.so" 0 0 644 "u:object_r:system_lib_file:s0"

# Guard all vkCmdPipelineBarrier() calls in SemGfxImageFilter / VkwImageView against NULL
# VkCommandBuffer (fixes repeated SIGSEGV crashes in InCallUI and Clock).
python3 - "$WORK_DIR/system/system/lib64/libhwui.so" << 'PYEOF'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
stub_off = 0x82e414
stub = bytes.fromhex("400000b410150014c0035fd6")  # cbz x0, +8; b 0x833858; ret
calls = [
    (0x756c50, "02730394", "f15d0394"),
    (0x756d04, "d5720394", "c45d0394"),
    (0x76a938, "c8230394", "b70e0394"),
    (0x772004, "15060394", "04f10294"),
    (0x773718, "50000394", "3feb0294"),
    (0x773a7c, "77ff0294", "66ea0294"),
    (0x773b80, "36ff0294", "25ea0294"),
]
if data[stub_off:stub_off+12] == bytes(12) and all(
    data[off:off+4] == bytes.fromhex(orig) for off, orig, _ in calls
):
    data[stub_off:stub_off+12] = stub
    for off, _, new in calls:
        data[off:off+4] = bytes.fromhex(new)
    open(p, "wb").write(data)
elif data[stub_off:stub_off+12] != stub:
    print("WARNING: libhwui.so bytes mismatch; skipping vkCmdPipelineBarrier null guards", file=sys.stderr)
PYEOF

# Use stock M55/F55 libsensorservice.so (same SDK 36 & identical DT_NEEDED list as S24)
# so Screen Orientation Sensor matches the M55 sensor HAL instead of keeping the Wakeup
# accelerometer (handle 0x0c) active at 50 Hz while screen is on.
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsensorservice.so" 0 0 644 "u:object_r:system_lib_file:s0"

# m55xq kernel exposes no "socd" thermal zone, causing android.hardware.thermal@2.0-service.qti-v2
# to fail initialization ("No thermal zone for sensor: socd, ret:-1") and report empty temperatures /
# NaN thresholds to Android ThermalService. Return 0 instead of -1 when a thermal zone is missing.
if [ -f "$WORK_DIR/vendor/bin/hw/android.hardware.thermal@2.0-service.qti-v2" ]; then
    python3 - "$WORK_DIR/vendor/bin/hw/android.hardware.thermal@2.0-service.qti-v2" << 'PYEOF'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
off = 0x23f80
if data[off:off+4] == bytes.fromhex("16008012"):
    data[off:off+4] = bytes.fromhex("16008052")  # mov w22, #-1 -> mov w22, #0
    open(p, "wb").write(data)
elif data[off:off+4] != bytes.fromhex("16008052"):
    print(f"WARNING: thermal-hal bytes mismatch at {hex(off)}: {data[off:off+4].hex()}", file=sys.stderr)
PYEOF
fi

# The system is 64-bit only: drop the 32-bit ABIs from vendor/odm, otherwise
# system_server looks for a secondary (32-bit) zygote and crashes on boot completion.
SET_PROP "vendor" "ro.vendor.product.cpu.abilist" "arm64-v8a"
SET_PROP "vendor" "ro.vendor.product.cpu.abilist32" ""
SET_PROP "odm" "ro.odm.product.cpu.abilist" "arm64-v8a"
SET_PROP "odm" "ro.odm.product.cpu.abilist32" ""

# M55 is dual SIM (dsds) in one tray: UiccController sizes its slot arrays from
# ro.telephony.sim_slots.count (default 1; has no vendor property context, so set it on product) and com.android.phone crashes with index 1.
SET_PROP "product" "ro.telephony.sim_slots.count" "2"

# Disable LE Audio / BAP / ASHA / CSIP / HAP / MCP / CCP / VCP / BAS profiles unsupported by M55 BT HAL
# (otherwise com.android.bluetooth aborts in broadcaster.cc: HAL requirements not met).
for p in asha.central bap.broadcast.assist bap.broadcast.source bap.unicast.client \
        bas.client csip.set_coordinator hap.client mcp.server ccp.server vcp.controller; do
    SET_PROP "product" "bluetooth.profile.$p.enabled" "false"
done

# Force software A2DP encoding on both system and vendor (vendor's persist.bluetooth.a2dp_offload.disabled=false
# otherwise overrides system's persist.* prop, and QTI btif_a2dp_audio_interface aborts with btAudio == nullptr).
SET_PROP "system" "ro.bluetooth.a2dp_offload.supported" "false"
SET_PROP "system" "persist.bluetooth.a2dp_offload.disabled" "true"
SET_PROP "vendor" "ro.bluetooth.a2dp_offload.supported" "false"
SET_PROP "vendor" "persist.bluetooth.a2dp_offload.disabled" "true"
SET_PROP "vendor" "vendor.audio.feature.a2dp_offload.enable" "false"

# ssgqmigd and android.hardware.media.omx@1.0-service are 32-bit vendor binaries (/system/bin/linker),
# which cannot exec on the 64-bit-only S24 system and otherwise restart-loop every 5s.
if ! grep -q -A 5 "^service ssgqmigd " "$WORK_DIR/vendor/etc/init/hw/init.qcom.rc" | grep -q "disabled"; then
    LOG "- Disabling 32-bit ssgqmigd service in /vendor/etc/init/hw/init.qcom.rc"
    EVAL "sed -i '/^service ssgqmigd /a\\    disabled' \"$WORK_DIR/vendor/etc/init/hw/init.qcom.rc\""
fi
if [ -f "$WORK_DIR/vendor/etc/init/android.hardware.media.omx@1.0-service.rc" ]; then
    LOG "- Removing 32-bit vendor.media.omx init rc"
    DELETE_FROM_WORK_DIR "vendor" "etc/init/android.hardware.media.omx@1.0-service.rc"
fi
for m in "$WORK_DIR/vendor/etc/vintf"/manifest_*.xml; do
    if [ -f "$m" ] && grep -q "android.hardware.media.omx" "$m"; then
        EVAL "python3 -c '
import xml.etree.ElementTree as ET, sys
p = sys.argv[1]
tree = ET.parse(p)
root = tree.getroot()
for hal in list(root.findall(\"hal\")):
    name = hal.find(\"name\")
    if name is not None and name.text == \"android.hardware.media.omx\":
        root.remove(hal)
tree.write(p, encoding=\"utf-8\", xml_declaration=True)
' \"$m\""
    fi
done

# Replace S24/r9qxxx camera with stock M55 SamSungCamera (same SDK 36, no camera-feature.xml)
if [ -d "$WORK_DIR/system/system/priv-app/SamsungCamera" ]; then
    DELETE_FROM_WORK_DIR "system" "system/priv-app/SamsungCamera"
fi
if [ -f "$WORK_DIR/system/system/cameradata/camera-feature.xml" ]; then
    DELETE_FROM_WORK_DIR "system" "system/cameradata/camera-feature.xml"
fi
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/priv-app/SamSungCamera/SamSungCamera.apk" 0 0 644 "u:object_r:system_file:s0"
for cam_lib in \
    libArcFilter.so libArcFilterCapture.so libArcFilterPreview.so \
    libArcPortraitFilterCaptureJNI.so libArcPortraitFilterPreviewJNI.so \
    libArcSoftSpotlight.so libArcStickerEngine.so libHQFilter.so libHQShot.so \
    libamipengine.so libarcsoft_aiscenedetection.so libarcsoft_beautyshot.so \
    libarcsoft_dehaze.so libarcsoft_dualcam_refocus_image.so libarcsoft_funnyface.so \
    libarcsoft_hdr_detection.so libarcsoft_high_dynamic_range.so libarcsoft_low_light_shot.so \
    libarcsoft_panorama.so libarcsoft_portrait_distortion_correction.so \
    libarcsoft_portraitlight_image.so libarcsoft_qnnhtp.so libarcsoft_scbokeh_image.so \
    libarcsoft_singlecam_bokeh.so libcaf.so libc++_shared.so libectcore.so libgrdm.so \
    libjni_cpuutil_custom.so libjni_hperf_controller_custom.so libjni_imageutil_custom.so \
    libjni_mfnr_arcsoft.so libjni_mp_imageutil.so libjni_palmselfie.so \
    libjni_snapcammosaic_custom.so libjni_snapcamtinyplanet_custom.so libmmkv.so \
    libpalmMobileDetectorFull.camera.samsung.so libshotsuggestions.arcsoft.so; do
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/$cam_lib" 0 0 644 "u:object_r:system_lib_file:s0"
done

# Use stock M55 Bluetooth APEX (same SDK 36, built for vendor.samsung.hardware.bluetooth.audio@2.1)
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/apex/com.android.bt.apex" 0 0 644 "u:object_r:system_file:s0"

# Use stock M55 BiometricSetting (JDM optical FOD without /sys/class/lcd/panel)
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/priv-app/BiometricSetting/BiometricSetting.apk" 0 0 644 "u:object_r:system_file:s0"

# Use stock M55 BlueLightFilter (Eye Comfort toggle compatible with MDNIE_MODE=0 / ColorDisplayManager)
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/priv-app/BlueLightFilter/BlueLightFilter.apk" 0 0 644 "u:object_r:system_file:s0"

# Use stock M55 audio effects model, SoundAlive_B, SoundBooster, Dolby DAP, and server-side audio stack
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/audio_effects.xml" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/audio_effects_common.conf" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/audio_effects_model.xml" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/priv-app/SoundAlive_B/SoundAlive_B.apk" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/bin/audioserver" 0 2000 755 "u:object_r:audioserver_exec:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libaudiosaplus_sec.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsamsungSoundbooster_plus.so" 0 0 644 "u:object_r:system_lib_file:s0"
for aud_lib in \
    android.media.audiopolicy-aconfig-cc.so audioflinger-aidl-cpp.so \
    audiopolicy-aidl-cpp.so audiopolicy-types-aidl-cpp.so \
    effect-aidl-cpp.so lib_soundaliveresampler.so \
    libaudioflinger.so libaudioflinger_datapath.so libaudioflinger_fastpath.so \
    libaudioflinger_timing.so libaudioflinger_utils.so libaudiohal.so \
    libaudiohal@6.0.so libaudiohal@7.0.so libaudiohal@7.1.so libaudiohal@aidl.so \
    libaudiohal_deathhandler.so libaudiopolicy.so libaudiopolicycomponents.so \
    libaudiopolicyenginedefault.so libaudiopolicymanagerdefault.so \
    libcorefx.so liblegacyeffects.so libparam_A55_250328.so \
    libsecaudiohal.so libsecaudiohal@1.0.so libsecaudiohalproxy_system.so \
    libsecaudioinfo.so libswdap_legacy.so libvoicechanger.so libvolumemonitor_score.so; do
    ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/$aud_lib" 0 0 644 "u:object_r:system_lib_file:s0"
done
# Prevent EffectStageModule::doLazyInit() from retrying missing VoiceBooster every 10ms on A2DP
python3 - "$WORK_DIR/system/system/lib64/libcorefx.so" << 'PYEOF'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
for off in (0x1f4f8, 0x1fe78):
    assert data[off:off+8] == bytes.fromhex("1f05007161000054"), f"Unexpected bytes at {hex(off)}"
    data[off:off+8] = bytes.fromhex("880000347f060739")
open(p, "wb").write(data)
PYEOF

# Force KeyStorage::storeKey/retrieveKey to use TRUSTED_ENVIRONMENT (1) instead of STRONGBOX (2)
# for "secret" pass_storage keys; m55xq has no StrongBox so keystore2 returns HARDWARE_TYPE_UNAVAILABLE (-68)
# and com.samsung.android.smartsuggestions:moneta crash-loops in SecureStorageImpl.initAndGetRootDir().
python3 - "$WORK_DIR/system/system/bin/vold" << 'PYEOF'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
off = 0x58658
assert data[off:off+16] == bytes.fromhex("60000054400080520200001420008052"), f"Unexpected bytes at {hex(off)}"
data[off+4:off+8] = bytes.fromhex("20008052")
open(p, "wb").write(data)
PYEOF
SET_PROP "system" "media.extractor.sec.dolby-lib-version" "3.10"
if [ -f "$WORK_DIR/system/system/etc/public.libraries-audio.samsung.txt" ]; then
    DELETE_FROM_WORK_DIR "system" "system/etc/public.libraries-audio.samsung.txt"
fi

# Ensure M55 NFC service, overlay, native libraries, and chipname prop are present
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/priv-app/SecNfc/SecNfc.apk" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/app/NfcRROverlayDefault/NfcRROverlayDefault.apk" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libnfc-nci.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libnfc_nci_jni.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libnfc_vendor_extn.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/android.hardware.secure_element@1.0.so" 0 0 644 "u:object_r:system_lib_file:s0"
SET_PROP "vendor" "ro.vendor.nfc.feature.chipname" "SLSI"

# DeX touchpad & second display swipe fix (M55 inputflinger + inputreader)
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libinputflinger.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libinputreader.so" 0 0 644 "u:object_r:system_lib_file:s0"

# NFC tag system dispatch fix (M55 Tag.apk)
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/priv-app/Tag/Tag.apk" 0 0 644 "u:object_r:system_file:s0"

# M55 Camera document scan / noteengine libs + cameraserver + client/metadata libs
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/bin/cameraserver" 0 2000 755 "u:object_r:cameraserver_exec:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libcamera_metadata.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libcamera_client.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libcamera2ndk.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libnoteengine.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libnoteengine_jni.so" 0 0 644 "u:object_r:system_lib_file:s0"

# M55 has SD card slot (S24 has nosdcard)
SET_PROP "system" "ro.build.characteristics" "phone"
SET_PROP "product" "ro.build.characteristics" "phone"

# M55 camera props & floating_feature alignment
SET_PROP "system" "vendor.camera.expose.aux" "1"
SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_ACTION_CLASSIFIER" "--delete"
SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_MYFILTER" "0,0,0"
SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_CONFIG_STRIDE_OCR_VERSION" "None"
SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_DOCUMENTSCAN_SOLUTIONS" "--delete"
SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_CAMERA_SUPPORT_CONTROLLING_WATCH" "--delete"

# M55 OTG / usb_notify sysfs permissions (missing in S24 init.rc)
if ! grep -q "/sys/class/usb_notify/usb_control/usb_sl" "$WORK_DIR/system/system/etc/init/hw/init.rc"; then
    sed -i '/# Permissions for Charging/i \
    # usb disable\
    chown system usb /sys/class/usb_notify/usb_control/disable\
    chmod 0664 /sys/class/usb_notify/usb_control/disable\
\
    # usb usb_data_enabled\
    chown root system /sys/class/usb_notify/usb_control/usb_data_enabled\
    chmod 0664 /sys/class/usb_notify/usb_control/usb_data_enabled\
\
    # usb hw param\
    chown system usb /sys/class/usb_notify/usb_control/usb_hw_param\
    chmod 0664 /sys/class/usb_notify/usb_control/usb_hw_param\
    chown system usb /sys/class/usb_notify/usb_control/hw_param\
    chmod 0664 /sys/class/usb_notify/usb_control/hw_param\
\
    # usb whitelist\
    chown system usb /sys/class/usb_notify/usb_control/whitelist_for_mdm\
    chmod 0664 /sys/class/usb_notify/usb_control/whitelist_for_mdm\
\
    # usb screen lock\
    chown system usb /sys/class/usb_notify/usb_control/usb_sl\
    chmod 0664 /sys/class/usb_notify/usb_control/usb_sl\
' "$WORK_DIR/system/system/etc/init/hw/init.rc"
fi

# DeX TouchPad uinput daemon (M55 kernel lacks sec_touchpad driver)
cp -f "$SRC_DIR/target/m55xq/patches/cleanup/files/sec_touchpad" "$WORK_DIR/system/system/bin/sec_touchpad"
cat > "$WORK_DIR/system/system/etc/init/sec_touchpad.rc" << "EOF"
service sec_touchpad /system/bin/sec_touchpad
    class main
    user uhid
    group uhid
EOF
SET_METADATA "system" "system/bin/sec_touchpad" 0 2000 755 "u:object_r:virtual_touchpad_exec:s0"
SET_METADATA "system" "system/etc/init/sec_touchpad.rc" 0 0 644 "u:object_r:system_file:s0"

# Route SemMdnieManagerService.setNightMode() and StatusBarManagerService.setBlueLightFilter()
# to AOSP ColorDisplayService (M55 has no /sys/class/mdnie)
DECODE_APK "system" "system/framework/services.jar"
python3 - \
    "$APKTOOL_DIR/system/framework/services.jar/smali_classes2/com/samsung/android/hardware/display/SemMdnieManagerService.smali" \
    "$APKTOOL_DIR/system/framework/services.jar/smali_classes2/com/android/server/statusbar/StatusBarManagerService.smali" << 'PYEOF'
import re, sys

mdnie_path, sb_path = sys.argv[1], sys.argv[2]

txt = open(mdnie_path, "r").read()
new_night = """.method public final setNightMode(ZI)Z
    .locals 4

    iget-object v0, p0, Lcom/samsung/android/hardware/display/SemMdnieManagerService;->mContext:Landroid/content/Context;

    invoke-virtual {v0}, Landroid/content/Context;->getContentResolver()Landroid/content/ContentResolver;

    move-result-object v0

    const/4 v1, -0x2

    const-string/jumbo v2, "night_display_activated"

    invoke-static {v0, v2, p1, v1}, Landroid/provider/Settings$Secure;->putIntForUser(Landroid/content/ContentResolver;Ljava/lang/String;II)Z

    if-eqz p1, :cond_0

    const/16 v2, 0x1194

    mul-int/lit16 v3, p2, 0xfa

    sub-int/2addr v2, v3

    const/16 v3, 0x708

    invoke-static {v2, v3}, Ljava/lang/Math;->max(II)I

    move-result v2

    const-string/jumbo v3, "night_display_color_temperature"

    invoke-static {v0, v3, v2, v1}, Landroid/provider/Settings$Secure;->putIntForUser(Landroid/content/ContentResolver;Ljava/lang/String;II)Z

    :cond_0
    iput-boolean p1, p0, Lcom/samsung/android/hardware/display/SemMdnieManagerService;->mNightMode:Z

    iput p2, p0, Lcom/samsung/android/hardware/display/SemMdnieManagerService;->mNightModeIndex:I

    const/4 v0, 0x1

    return v0
.end method"""
out, n = re.subn(r'\.method public final setNightMode\(ZI\)Z.*?\.end method', new_night, txt, count=1, flags=re.S)
assert n == 1, f"Expected 1 setNightMode replacement, got {n}"
open(mdnie_path, "w").write(out)

sb_txt = open(sb_path, "r").read()
new_blf = """.method public final setBlueLightFilter(ZI)V
    .locals 6

    invoke-virtual {p0}, Lcom/android/server/statusbar/StatusBarManagerService;->enforceStatusBarService()V

    iget-object v0, p0, Lcom/android/server/statusbar/StatusBarManagerService;->mContext:Landroid/content/Context;

    invoke-virtual {v0}, Landroid/content/Context;->getContentResolver()Landroid/content/ContentResolver;

    move-result-object v0

    invoke-static {}, Landroid/os/Binder;->clearCallingIdentity()J

    move-result-wide v4

    :try_start_0
    const/4 v1, -0x2

    const-string/jumbo v2, "night_display_activated"

    invoke-static {v0, v2, p1, v1}, Landroid/provider/Settings$Secure;->putIntForUser(Landroid/content/ContentResolver;Ljava/lang/String;II)Z

    if-eqz p1, :cond_0

    const/16 v2, 0x1194

    mul-int/lit16 v3, p2, 0xfa

    sub-int/2addr v2, v3

    const/16 v3, 0x708

    invoke-static {v2, v3}, Ljava/lang/Math;->max(II)I

    move-result v2

    const-string/jumbo v3, "night_display_color_temperature"

    invoke-static {v0, v3, v2, v1}, Landroid/provider/Settings$Secure;->putIntForUser(Landroid/content/ContentResolver;Ljava/lang/String;II)Z
    :try_end_0
    .catchall {:try_start_0 .. :try_end_0} :catchall_0

    :cond_0
    invoke-static {v4, v5}, Landroid/os/Binder;->restoreCallingIdentity(J)V

    return-void

    :catchall_0
    move-exception v0

    invoke-static {v4, v5}, Landroid/os/Binder;->restoreCallingIdentity(J)V

    throw v0
.end method"""
sb_out, sb_n = re.subn(r'\.method public final setBlueLightFilter\(ZI\)V.*?\.end method', new_blf, sb_txt, count=1, flags=re.S)
assert sb_n == 1, f"Expected 1 setBlueLightFilter replacement, got {sb_n}"
open(sb_path, "w").write(sb_out)
PYEOF

# Fix SystemUI brightness crash: BrightnessObserver reads the unset
# "high_brightness_mode_pms_enter" setting (null string) and calls
# Integer.parseInt(null) when adaptive brightness is toggled.
DECODE_APK "system_ext" "priv-app/SystemUI/SystemUI.apk"
python3 - "$APKTOOL_DIR/system_ext/priv-app/SystemUI/SystemUI.apk" << 'PYEOF'
import glob, sys

root = sys.argv[1]
paths = glob.glob(root + "/smali*/com/android/systemui/settings/brightness/BrightnessObserver.smali")
assert len(paths) == 1, f"Expected one BrightnessObserver.smali, got {paths}"
p = paths[0]
txt = open(p).read()

old_call = "    invoke-static {v1}, Ljava/lang/Integer;->parseInt(Ljava/lang/String;)I"
new_call = "    invoke-static {v1}, Lcom/android/systemui/settings/brightness/BrightnessObserver;->safeParseInt(Ljava/lang/String;)I"
assert txt.count(old_call) == 1, f"Expected one parseInt call, got {txt.count(old_call)}"
txt = txt.replace(old_call, new_call, 1)

helper = """.method private static safeParseInt(Ljava/lang/String;)I
    .locals 1

    if-nez p0, :cond_hbm_nonnull

    const/4 v0, 0x0

    return v0

    :cond_hbm_nonnull
    :try_start_hbm
    invoke-static {p0}, Ljava/lang/Integer;->parseInt(Ljava/lang/String;)I

    move-result v0
    :try_end_hbm
    .catch Ljava/lang/NumberFormatException; {:try_start_hbm .. :try_end_hbm} :catch_hbm

    return v0

    :catch_hbm
    move-exception v0

    const/4 v0, 0x0

    return v0
.end method

"""
assert txt.count("# virtual methods\n") == 1, "Expected one virtual methods section"
txt = txt.replace("# virtual methods\n", helper + "# virtual methods\n", 1)
open(p, "w").write(txt)
PYEOF

# Reduce Edge Lighting corner radius in DrawEdgeLayout to match M55's less-rounded display corners.
python3 - "$APKTOOL_DIR/system_ext/priv-app/SystemUI/SystemUI.apk" << 'PYEOF'
import glob, sys

root = sys.argv[1]
paths = glob.glob(root + "/smali*/com/android/systemui/edgelighting/effect/view/DrawEdgeLayout.smali")
assert len(paths) == 1, f"Expected one DrawEdgeLayout.smali, got {paths}"
p = paths[0]
txt = open(p).read()

old = """    int-to-float v1, v2

    mul-float v11, v1, v3"""
new = """    int-to-float v1, v2

    mul-float v11, v1, v3

    const v1, 0x3f19999a    # 0.6f

    mul-float v11, v11, v1"""
assert txt.count(old) == 1, f"Expected one v11 corner radius calc, got {txt.count(old)}"
txt = txt.replace(old, new, 1)
open(p, "w").write(txt)
PYEOF

# Fix stock camera crash with live blur: CameraUtil.setViewBackgroundDrawableColor()
# unconditionally casts the view background to GradientDrawable, throwing a
# ClassCastException when One UI blur installed a BackgroundBlurDrawable.
DECODE_APK "system" "system/priv-app/SamSungCamera/SamSungCamera.apk"
python3 - "$APKTOOL_DIR/system/priv-app/SamSungCamera/SamSungCamera.apk" << 'PYEOF'
import glob, sys

root = sys.argv[1]
paths = glob.glob(root + "/smali*/com/android/camera/util/CameraUtil.smali")
assert len(paths) == 1, f"Expected one CameraUtil.smali, got {paths}"
p = paths[0]
txt = open(p).read()

old_block = """    invoke-virtual {p0}, Landroid/view/View;->getBackground()Landroid/graphics/drawable/Drawable;

    move-result-object v0

    check-cast v0, Landroid/graphics/drawable/GradientDrawable;"""
new_block = """    invoke-virtual {p0}, Landroid/view/View;->getBackground()Landroid/graphics/drawable/Drawable;

    move-result-object v0

    instance-of v1, v0, Landroid/graphics/drawable/GradientDrawable;

    if-eqz v1, :cond_not_gradient

    check-cast v0, Landroid/graphics/drawable/GradientDrawable;

    goto :cond_after_gradient

    :cond_not_gradient
    const/4 v0, 0x0

    :cond_after_gradient"""
assert txt.count(old_block) == 1, f"Expected one background cast block, got {txt.count(old_block)}"
txt = txt.replace(old_block, new_block, 1)
open(p, "w").write(txt)
PYEOF
