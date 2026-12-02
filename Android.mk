#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

LOCAL_PATH := $(call my-dir)

ifneq ($(filter a12s m12s,$(TARGET_DEVICE)),)
include $(LOCAL_PATH)/kernel.mk
endif
