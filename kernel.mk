#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#
# Inline Linux 4.19 Clang + mkdtboimg rules for Exynos 850 (a12s / m12s)
# on AOSPA / Project-PenguinOS (which lacks vendor/lineage/build/tasks/kernel.mk).
#

ifneq ($(TARGET_NO_KERNEL),true)
ifneq ($(TARGET_NO_KERNEL_OVERRIDE),true)

BUILD_TOP := $(abspath .)

KERNEL_SRC := $(TARGET_KERNEL_SOURCE)
KERNEL_ARCH := $(TARGET_ARCH)
KERNEL_OUT := $(TARGET_OUT_INTERMEDIATES)/KERNEL_OBJ
DTB_OUT := $(TARGET_OUT_INTERMEDIATES)/DTB_OBJ
DTBO_OUT := $(TARGET_OUT_INTERMEDIATES)/DTBO_OBJ
KERNEL_CONFIG := $(KERNEL_OUT)/.config

KERNEL_DEFCONFIG := $(TARGET_KERNEL_CONFIG)
KERNEL_DEFCONFIG_DIR := $(KERNEL_SRC)/arch/$(KERNEL_ARCH)/configs
ALL_KERNEL_DEFCONFIG_SRCS := $(foreach config,$(KERNEL_DEFCONFIG),$(KERNEL_DEFCONFIG_DIR)/$(config))

TARGET_KERNEL_CLANG_PATH ?= $(BUILD_TOP)/prebuilts/clang/kernel/linux-x86/clang-r416183b

CCACHE_BIN :=
ifneq ($(USE_CCACHE),)
    ifneq ($(CCACHE_EXEC),)
        CCACHE_BIN := $(CCACHE_EXEC)
    endif
endif

DTC := $(HOST_OUT_EXECUTABLES)/dtc
MKDTBOIMG := $(HOST_OUT_EXECUTABLES)/mkdtboimg$(HOST_EXECUTABLE_SUFFIX)

KERNEL_HOST_C_LD_FLAGS_SYSROOT := --sysroot=$(BUILD_TOP)/prebuilts/gcc/linux-x86/host/x86_64-linux-glibc2.17-4.8/sysroot

KERNEL_MAKE_CMD := $(BUILD_TOP)/prebuilts/build-tools/$(HOST_PREBUILT_TAG)/bin/make
KERNEL_MAKE_FLAGS := \
    KBUILD_BUILD_USER="$(or $(KBUILD_BUILD_USER),build-user)" \
    KBUILD_BUILD_HOST="$(or $(KBUILD_BUILD_HOST),build-host)" \
    -j$(shell getconf _NPROCESSORS_ONLN) \
    HOSTCFLAGS="$(KERNEL_HOST_C_LD_FLAGS_SYSROOT) -I$(BUILD_TOP)/prebuilts/kernel-build-tools/linux-x86/include" \
    HOSTLDFLAGS="$(KERNEL_HOST_C_LD_FLAGS_SYSROOT) -Wl,-rpath,$(BUILD_TOP)/prebuilts/kernel-build-tools/linux-x86/lib64 -L $(BUILD_TOP)/prebuilts/kernel-build-tools/linux-x86/lib64 -fuse-ld=lld --rtlib=compiler-rt" \
    LLVM=1 \
    LLVM_IAS=1 \
    LZ4=$(BUILD_TOP)/prebuilts/kernel-build-tools/linux-x86/bin/lz4 \
    LEX=$(BUILD_TOP)/prebuilts/build-tools/$(HOST_PREBUILT_TAG)/bin/flex \
    YACC=$(BUILD_TOP)/prebuilts/build-tools/$(HOST_PREBUILT_TAG)/bin/bison \
    M4=$(BUILD_TOP)/prebuilts/build-tools/$(HOST_PREBUILT_TAG)/bin/m4 \
    PAHOLE=$(BUILD_TOP)/prebuilts/kernel-build-tools/linux-x86/bin/pahole \
    DTC_EXT=$(abspath $(DTC)) \
    TARGET_BOARD_PLATFORM=$(TARGET_BOARD_PLATFORM)

TOOLS_PATH_OVERRIDE := \
    HIP_PATH=none \
    PERL5LIB=$(BUILD_TOP)/prebuilts/tools-lineage/common/perl-base \
    BISON_PKGDATADIR=$(BUILD_TOP)/prebuilts/build-tools/common/bison \
    LD_LIBRARY_PATH=$(TARGET_KERNEL_CLANG_PATH)/lib64:$$LD_LIBRARY_PATH \
    PATH=$(abspath $(HOST_OUT_EXECUTABLES)):$(TARGET_KERNEL_CLANG_PATH)/bin:$(BUILD_TOP)/prebuilts/tools-lineage/$(HOST_PREBUILT_TAG)/bin:$(BUILD_TOP)/prebuilts/build-tools/$(HOST_PREBUILT_TAG)/bin:$$PATH

KERNEL_CLANG_TRIPLE := CLANG_TRIPLE=aarch64-linux-gnu-
KERNEL_CC := CC="$(CCACHE_BIN) clang" LD=ld.lld

define internal-make-kernel-target
$(TOOLS_PATH_OVERRIDE) $(KERNEL_MAKE_CMD) $(KERNEL_MAKE_FLAGS) -C $(KERNEL_SRC) O=$(abspath $(1)) ARCH=$(KERNEL_ARCH) $(KERNEL_CLANG_TRIPLE) $(KERNEL_CC) $(2)
endef

define make-kernel-config
	mkdir -p $(1) && \
	cp $(word 1,$(2)) $(1)/.config && \
	$(call internal-make-kernel-target,$(1),olddefconfig)
endef

$(KERNEL_CONFIG): $(ALL_KERNEL_DEFCONFIG_SRCS) $(DTC)
	@echo "Building Kernel Config"
	$(call make-kernel-config,$(KERNEL_OUT),$(ALL_KERNEL_DEFCONFIG_SRCS))

KERNEL_IMG := $(KERNEL_OUT)/arch/$(KERNEL_ARCH)/boot/$(BOARD_KERNEL_IMAGE_NAME)
$(KERNEL_IMG): $(KERNEL_CONFIG) $(DTC)
	@echo "Building Kernel Image ($(BOARD_KERNEL_IMAGE_NAME))"
	$(call internal-make-kernel-target,$(KERNEL_OUT),$(BOARD_KERNEL_IMAGE_NAME))

$(PRODUCT_OUT)/kernel: $(KERNEL_IMG)
	$(transform-prebuilt-to-target)

ifeq ($(BOARD_INCLUDE_DTB_IN_BOOTIMG),true)
$(PRODUCT_OUT)/dtb.img: $(DTC) $(MKDTBOIMG) $(ALL_KERNEL_DEFCONFIG_SRCS) $(BOARD_DTB_CFG)
	@echo "Building dtb.img"
	$(hide) mkdir -p $(DTB_OUT)
	$(hide) find $(DTB_OUT)/arch/$(KERNEL_ARCH)/boot/dts -type f -name "*.dtb" 2>/dev/null | xargs -r rm -f
	$(call make-kernel-config,$(DTB_OUT),$(ALL_KERNEL_DEFCONFIG_SRCS))
	$(call internal-make-kernel-target,$(DTB_OUT),dtbs)
	$(MKDTBOIMG) cfg_create $@ $(BOARD_DTB_CFG) -d $(DTB_OUT)/arch/$(KERNEL_ARCH)/boot/dts
	$(hide) touch -c $(DTB_OUT)
endif

ifeq ($(BOARD_KERNEL_SEPARATED_DTBO),true)
$(BOARD_PREBUILT_DTBOIMAGE): $(DTC) $(MKDTBOIMG) $(ALL_KERNEL_DEFCONFIG_SRCS) $(BOARD_DTBO_CFG)
	@echo "Building prebuilt_dtbo.img"
	$(hide) mkdir -p $(DTBO_OUT)
	$(hide) find $(DTBO_OUT)/arch/$(KERNEL_ARCH)/boot/dts -type f -name "*.dtbo" 2>/dev/null | xargs -r rm -f
	$(call make-kernel-config,$(DTBO_OUT),$(ALL_KERNEL_DEFCONFIG_SRCS))
	$(call internal-make-kernel-target,$(DTBO_OUT),dtbs)
	$(MKDTBOIMG) cfg_create $@ $(BOARD_DTBO_CFG) -d $(DTBO_OUT)/arch/$(KERNEL_ARCH)/boot/dts
	$(hide) touch -c $(DTBO_OUT)
endif

.PHONY: kernel dtbimage dtboimage
kernel: $(PRODUCT_OUT)/kernel
dtbimage: $(PRODUCT_OUT)/dtb.img
dtboimage: $(PRODUCT_OUT)/dtbo.img

endif # TARGET_NO_KERNEL_OVERRIDE
endif # TARGET_NO_KERNEL
