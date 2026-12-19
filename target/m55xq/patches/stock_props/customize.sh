# Stop the vendor Codec2 HAL before tearing down its output surface. The
# default Android 16 ordering leaves stale buffers and surfaces behind while
# Instagram switches reels, causing the video renderer to drop/glitch frames.
SET_PROP "system" "debug.codec2.stop_hal_before_surface" "1"
