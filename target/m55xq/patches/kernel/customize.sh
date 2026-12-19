# Replace boot.img kernel with BakaSU Image and install patched vendor_boot.img and vendor_dlkm
MODPATH="$SRC_DIR/target/$TARGET_CODENAME/patches/kernel"
# shellcheck disable=SC2153 # TOOLS_DIR is exported by buildenv.sh
TOOLS_BIN="$TOOLS_DIR/bin"
TMP_K="$(mktemp -d)"

LOG "- Replacing kernel Image in /kernel/boot.img with BakaSU"
MKBOOT_ARGS="$("$TOOLS_BIN/unpack_bootimg" --boot_img "$WORK_DIR/kernel/boot.img" --out "$TMP_K/boot" --format=mkbootimg)"
EVAL "xz -dc \"$MODPATH/Image.xz\" > \"$TMP_K/boot/kernel\""
EVAL "\"$TOOLS_BIN/mkbootimg\" $MKBOOT_ARGS -o \"$WORK_DIR/kernel/boot.img\""

LOG "- Installing patched /kernel/vendor_boot.img"
EVAL "xz -dc \"$MODPATH/vendor_boot.img.xz\" > \"$WORK_DIR/kernel/vendor_boot.img\""

LOG "- Installing patched /vendor_dlkm"
EVAL "xz -dc \"$MODPATH/vendor_dlkm.img.xz\" > \"$TMP_K/vendor_dlkm.img\""
EVAL "\"$TOOLS_BIN/extract.erofs\" -x -o \"$TMP_K/vdlkm_out\" -i \"$TMP_K/vendor_dlkm.img\""
EVAL "rm -rf \"$WORK_DIR/vendor_dlkm\" && mkdir -p \"$WORK_DIR/vendor_dlkm\""
EVAL "cp -a \"$TMP_K/vdlkm_out/vendor_dlkm/.\" \"$WORK_DIR/vendor_dlkm/\""
EVAL "cp -f \"$TMP_K/vdlkm_out/config/vendor_dlkm_fs_config\" \"$WORK_DIR/configs/fs_config-vendor_dlkm\""
EVAL "cp -f \"$TMP_K/vdlkm_out/config/vendor_dlkm_file_contexts\" \"$WORK_DIR/configs/file_context-vendor_dlkm\""

rm -rf "$TMP_K"
unset MODPATH TOOLS_BIN TMP_K MKBOOT_ARGS
