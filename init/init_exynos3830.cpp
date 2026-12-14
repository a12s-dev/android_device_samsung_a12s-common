/*
 * Copyright (C) 2021-2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#define _REALLY_INCLUDE_SYS__SYSTEM_PROPERTIES_H_
#include <sys/_system_properties.h>
#include <android-base/properties.h>
#include <android-base/logging.h>
#include <vector>

#include "property_service.h"
#include "vendor_init.h"

using android::base::GetProperty;
using std::string;

static const std::vector<string> ro_props_default_source_order = {
    "",
    "odm.",
    "product.",
    "system.",
    "system_ext.",
    "vendor.",
};

static void property_override(const string &prop, const string &value) {
    auto pi = (prop_info*) __system_property_find(prop.c_str());

    if (pi != nullptr)
        __system_property_update(pi, value.c_str(), value.size());
    else
        __system_property_add(prop.c_str(), prop.size(), value.c_str(), value.size());
}

static void set_ro_build_prop(const string &prop, const string &value, bool product = true) {
    string prop_name;

    for (const auto &source : ro_props_default_source_order) {
        if (product)
            prop_name = "ro.product." + source + prop;
        else
            prop_name = "ro." + source + "build." + prop;

        property_override(prop_name, value);
    }
}

void vendor_load_properties() {
    string model = GetProperty("ro.boot.product.model", "");
    if (model.empty()) {
        model = GetProperty("ro.boot.em.model", "");
    }
    string bootloader = GetProperty("ro.boot.bootloader", "");
    string hw_sku = GetProperty("ro.boot.product.hardware.sku", "");

    bool is_f12 = (model.rfind("SM-F127", 0) == 0) || (bootloader.rfind("F127", 0) == 0);
    bool is_m12 = is_f12 || (model.rfind("SM-M127", 0) == 0) || (bootloader.rfind("M127", 0) == 0);
    bool nfc_disabled = (hw_sku == "disabled");

    if (!model.empty()) {
        set_ro_build_prop("model", model);
    }

    // Preserve ro.boot.product.hardware.sku from S-Boot for ODM NFC sku_* gating
    // and route RROs + vendor VINTF manifests through ro.boot.product.vendor.sku.
    if (is_m12) {
        const string marketname = is_f12 ? "Galaxy F12" : "Galaxy M12";
        const string vendor_sku = is_f12 ? "f12" : "m12";

        set_ro_build_prop("marketname", marketname);
        property_override("ro.boot.product.vendor.sku", vendor_sku);
        property_override("bluetooth.device.default_name", marketname);

        // Galaxy M12/F12 90Hz adaptive refresh rate & SF high-FPS pacing
        property_override("ro.surface_flinger.set_display_power_timer_ms", "300");
        property_override("ro.surface_flinger.set_idle_timer_ms", "600");
        property_override("ro.surface_flinger.set_touch_timer_ms", "300");
        property_override("ro.surface_flinger.use_content_detection_for_refresh_rate", "true");
        property_override("debug.sf.high_fps_late_sf_duration", "7500000");
        property_override("debug.sf.high_fps_late_app_duration", "11100000");
        property_override("debug.sf.high_fps_early_sf_duration", "9500000");
        property_override("debug.sf.high_fps_early_app_duration", "11100000");

        property_override("ro.vendor.nfc.feature.chipname", nfc_disabled ? "disabled" : "SLSI");
    } else {
        set_ro_build_prop("marketname", "Galaxy A12s");
        property_override("ro.boot.product.vendor.sku", "a12s");
        if (!hw_sku.empty() && !nfc_disabled && hw_sku.rfind("a12s_", 0) != 0) {
            property_override("ro.boot.product.hardware.sku", "a12s_" + hw_sku);
        }
        property_override("bluetooth.device.default_name", "Galaxy A12s");
        property_override("ro.vendor.nfc.feature.chipname",
                          nfc_disabled ? "disabled" : "NXP_SN100U");
    }
}
