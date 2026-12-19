#!/usr/bin/env bash
# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# [
source "$SRC_DIR/scripts/utils/firmware_utils.sh" || exit 1
source "$TOOLS_DIR/venv/bin/activate" || exit 1

FORCE=false

FIRMWARES=()
MODEL=""
CSC=""
IMEI=""
SERIAL_NO=""
FIRMWARE_VERSION=""
LATEST_FIRMWARE=""
DESIRED_FIRMWARE=""
ZIP_FILE=""

PREPARE_SCRIPT()
{
    local EXTRA_FIRMWARES=()
    local IGNORE_SOURCE=false
    local IGNORE_TARGET=false

    while [ "$#" != 0 ]; do
        if [[ "$1" == "--force" ]] || [[ "$1" == "-f" ]]; then
            FORCE=true
        elif [[ "$1" == "--ignore-source" ]]; then
            IGNORE_SOURCE=true
        elif [[ "$1" == "--ignore-target" ]]; then
            IGNORE_TARGET=true
        elif [[ "$1" == "-"* ]]; then
            LOGE "Unknown option: $1"
            PRINT_USAGE
            exit 1
        else
            EXTRA_FIRMWARES+=("$1")
        fi

        shift
    done

    if ! $IGNORE_SOURCE; then
        _CHECK_NON_EMPTY_PARAM "SOURCE_FIRMWARE" "$SOURCE_FIRMWARE" || exit 1
        FIRMWARES+=("$SOURCE_FIRMWARE")
        IFS=':' read -r -a SOURCE_EXTRA_FIRMWARES <<< "$SOURCE_EXTRA_FIRMWARES"
        if [ "${#SOURCE_EXTRA_FIRMWARES[@]}" -ge 1 ]; then
            FIRMWARES+=("${SOURCE_EXTRA_FIRMWARES[@]}")
        fi
    fi

    if ! $IGNORE_TARGET; then
        _CHECK_NON_EMPTY_PARAM "TARGET_FIRMWARE" "$TARGET_FIRMWARE" || exit 1
        FIRMWARES+=("$TARGET_FIRMWARE")
        IFS=':' read -r -a TARGET_EXTRA_FIRMWARES <<< "$TARGET_EXTRA_FIRMWARES"
        if [ "${#TARGET_EXTRA_FIRMWARES[@]}" -ge 1 ]; then
            FIRMWARES+=("${TARGET_EXTRA_FIRMWARES[@]}")
        fi
    fi

    if [ "${#EXTRA_FIRMWARES[@]}" -ge 1 ]; then
        FIRMWARES+=("${EXTRA_FIRMWARES[@]}")
    fi
}

PRINT_USAGE()
{
    echo "Usage: download_fw [options] <firmware>" >&2
    echo " --ignore-source : Skip parsing source firmware flags" >&2
    echo " --ignore-target : Skip parsing target firmware flags" >&2
    echo " -f, --force : Force firmware download" >&2
}

VERIFY_ODIN_PACKAGES()
{
    local FILE_NAME
    local LENGTH
    local STORED_HASH
    local CALCULATED_HASH

    while IFS= read -r f; do
        FILE_NAME="$(basename "$f")"
        LOG_STEP_IN "- Verifying $FILE_NAME..."

        FILE_NAME="${FILE_NAME%.md5}"

        # Samsung stores the output of `md5sum` at the very end of the file
        LENGTH="32" # Length of MD5 hash
        LENGTH="$((LENGTH + 2))" # 2 whitespace chars
        LENGTH="$((LENGTH + ${#FILE_NAME}))" # File name without .md5 extension
        LENGTH="$((LENGTH + 1))" # 1 newline char

        STORED_HASH="$(tail -c "$LENGTH" "$f" | cut -d " " -f 1 -s)"
        if [ ! "$STORED_HASH" ] || [[ "${#STORED_HASH}" != "32" ]]; then
            LOG "\033[0;31m! Expected hash could not be parsed\033[0m"
            exit 1
        fi

        CALCULATED_HASH="$(head -c-$LENGTH "$f" | md5sum | cut -d " " -f 1 -s)"

        if [[ "$STORED_HASH" != "$CALCULATED_HASH" ]]; then
            LOG "\033[0;31m! File is damaged\033[0m"
            exit 1
        fi

        LOG_STEP_OUT
    done < <(find "$ODIN_DIR/${MODEL}_${CSC}" -type f -name "*.md5")
}
# ]

PREPARE_SCRIPT "$@"

for i in "${FIRMWARES[@]}"; do
    PARSE_FIRMWARE_STRING "$i" || exit 1

    if [ "$FIRMWARE_VERSION" ]; then
        DESIRED_FIRMWARE="$FIRMWARE_VERSION"
        LATEST_FIRMWARE="$(GET_LATEST_FIRMWARE "$MODEL" "$CSC" 2> /dev/null || true)"
    else
        LATEST_FIRMWARE="$(GET_LATEST_FIRMWARE "$MODEL" "$CSC")"
        if [ ! "$LATEST_FIRMWARE" ]; then
            LOGE "Latest available firmware could not be fetched"
            exit 1
        fi
        DESIRED_FIRMWARE="$LATEST_FIRMWARE"
    fi

    LOG_STEP_IN "- Processing $MODEL firmware with $CSC CSC"
    LOG "- Downloaded firmware: $(cat "$ODIN_DIR/${MODEL}_${CSC}/.downloaded" 2> /dev/null)"
    LOG "- Extracted firmware: $(cat "$FW_DIR/${MODEL}_${CSC}/.extracted" 2> /dev/null)"
    LOG "- Required firmware: $DESIRED_FIRMWARE"
    [ "$LATEST_FIRMWARE" ] && LOG "- Latest available firmware: $LATEST_FIRMWARE"

    LOG_STEP_IN

    if ! $FORCE; then
        # Skip if firmware has been extracted and matches the required build
        if [ -f "$FW_DIR/${MODEL}_${CSC}/.extracted" ]; then
            if FIRMWARE_VERSION_MATCH "$(cat "$FW_DIR/${MODEL}_${CSC}/.extracted")" "$DESIRED_FIRMWARE"; then
                LOG "\033[0;33m! This firmware has already been extracted, skipping\033[0m"
                LOG_STEP_OUT; LOG_STEP_OUT
                continue
            fi
        fi

        # Skip if firmware has already been downloaded
        if [ -f "$ODIN_DIR/${MODEL}_${CSC}/.downloaded" ]; then
            if FIRMWARE_VERSION_MATCH "$(cat "$ODIN_DIR/${MODEL}_${CSC}/.downloaded")" "$DESIRED_FIRMWARE"; then
                LOG "\033[0;33m! This firmware has already been downloaded\033[0m"
                LOG_STEP_OUT; LOG_STEP_OUT
                continue
            else
                LOG "\033[0;33m! A different firmware is already downloaded, replacing it\033[0m"
            fi
        fi
    fi

    SAMLOADER_FIRMWARE="$(NORMALIZE_FIRMWARE_VERSION "$DESIRED_FIRMWARE")" || exit 1

    LOG "- Downloading firmware..."
    [ -f "$ODIN_DIR/${MODEL}_${CSC}/.downloaded" ] && rm -rf "$ODIN_DIR/${MODEL}_${CSC}"
    mkdir -p "$ODIN_DIR/${MODEL}_${CSC}"

    # The 2026 FUS Smart endpoint intermittently rejects requests (e.g. HTTP 408);
    # retry a few times and verify that samloader actually fetched the pinned build.
    DOWNLOAD_OK=false
    DOWNLOADED_FIRMWARE=""
    SAMLOADER_OUTPUT="$ODIN_DIR/${MODEL}_${CSC}/samloader-download.log"
    for ATTEMPT in 1 2 3 4 5; do
        # Anan's samloader stores its logs in the current working directory, let's move into OUT_DIR just for this time
        (
        cd "$OUT_DIR" || exit 1
        samloader -m "$MODEL" -r "$CSC" -i "$IMEI" -s "$SERIAL_NO" download -v "$SAMLOADER_FIRMWARE" -O "$ODIN_DIR/${MODEL}_${CSC}" > "$SAMLOADER_OUTPUT" 2>&1
        )
        DOWNLOAD_RC=$?

        if [ "$DOWNLOAD_RC" -ne 0 ]; then
            cat "$SAMLOADER_OUTPUT" >&2
            LOG "\033[0;33m! Download attempt $ATTEMPT/5 failed (samloader exit $DOWNLOAD_RC), retrying\033[0m"
            continue
        fi

        ZIP_FILE="$(find "$ODIN_DIR/${MODEL}_${CSC}" -maxdepth 1 -name "*.zip" | sort -r | head -n 1)"
        DOWNLOADED_FIRMWARE="$(sed -n "s/^FW Version : //p" "$SAMLOADER_OUTPUT" | tail -n 1 | tr -d '\r')"
        if [ ! "$ZIP_FILE" ] || [ ! -f "$ZIP_FILE" ]; then
            cat "$SAMLOADER_OUTPUT" >&2
            LOG "\033[0;33m! Download attempt $ATTEMPT/5 produced no firmware archive, retrying\033[0m"
            continue
        fi
        NORMALIZED_DOWNLOADED_FIRMWARE="$(NORMALIZE_FIRMWARE_VERSION "$DOWNLOADED_FIRMWARE")" || NORMALIZED_DOWNLOADED_FIRMWARE=""
        if [ ! "$DOWNLOADED_FIRMWARE" ] || [ "$NORMALIZED_DOWNLOADED_FIRMWARE" != "$SAMLOADER_FIRMWARE" ]; then
            cat "$SAMLOADER_OUTPUT" >&2
            LOG "\033[0;31m! Downloaded firmware \"$DOWNLOADED_FIRMWARE\" does not match required \"$SAMLOADER_FIRMWARE\"\033[0m"
            rm -f "$ZIP_FILE"
            exit 1
        fi
        DOWNLOAD_OK=true
        break
    done

    if ! $DOWNLOAD_OK; then
        LOG "\033[0;31m! Download failed\033[0m"
        exit 1
    fi

    LOG "- Extracting $(basename "$ZIP_FILE")..."
    EVAL "unzip -o \"$ZIP_FILE\" -d \"$ODIN_DIR/${MODEL}_${CSC}\" && rm -rf \"$ZIP_FILE\"" || exit 1

    VERIFY_ODIN_PACKAGES

    echo -n "$DOWNLOADED_FIRMWARE" > "$ODIN_DIR/${MODEL}_${CSC}/.downloaded"

    LOG_STEP_OUT; LOG_STEP_OUT
done

deactivate

exit 0
