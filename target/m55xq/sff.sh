# Copyright (c) 2026 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# SEC Floating Feature configuration file for Galaxy M55 5G / F55 5G (m55xq)

# Enable flagship AOD live clock/clock transition
SEC_FLOATING_FEATURE_FRAMEWORK_CONFIG_AOD_ITEM=activeclock=7,aodversion=7,clocktransition,coverboldfont

# Enable flagship AOD features
SEC_FLOATING_FEATURE_LCD_CONFIG_AOD_FULLSCREEN=1
SEC_FLOATING_FEATURE_LCD_CONFIG_AOD_BRIGHTNESS_ANIMATION=1
SEC_FLOATING_FEATURE_LCD_CONFIG_AOD_REFRESH_RATE=1

# Enable extra brightness feature (stock M55/F55 display)
SEC_FLOATING_FEATURE_LCD_SUPPORT_EXTRA_BRIGHTNESS=TRUE

# Required by S24's PhotoRemasterService (8.0.00.8); without it init() throws
# UnsupportedOperationException, leaks mInitPermit, and ANRs Gallery.
SEC_FLOATING_FEATURE_SAIV_SUPPORT_AI_REVITAL=TRUE

# Slightly less rounded corners for Edge Lighting / system UI overlays
SEC_FLOATING_FEATURE_SYSTEMUI_CONFIG_CORNER_ROUND=2.5
