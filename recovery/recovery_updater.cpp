/*
 * Copyright (C) 2021-2025, The LineageOS Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
#include <android-base/properties.h>
#include "edify/expr.h"
#include "otautil/error_code.h"

static bool IsBootloaderAtLeast(char rev, char min_rev) {
  auto toRank = [](char c) -> int {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'A' && c <= 'Z') return 10 + (c - 'A');
    if (c >= 'a' && c <= 'z') return 10 + (c - 'a');
    return -1;
  };
  int r = toRank(rev);
  int m = toRank(min_rev);
  return r >= 0 && m >= 0 && r >= m;
}

Value* VerifyBootloader(const char* name, State* state,
                        const std::vector<std::unique_ptr<Expr>>& /*argv*/) {
  std::string bootloader = android::base::GetProperty("ro.boot.bootloader", "");
  if (bootloader.empty()) {
    return ErrorAbort(state, kFileGetPropFailure,
                      "%s() failed to read current bootloader version", name);
  }

  if (bootloader.length() < 9) {
    return ErrorAbort(state, kArgsParsingFailure,
                      "%s() bootloader string too short: %s", name, bootloader.c_str());
  }

  char ninth_char = bootloader[8]; // index 8 = 9th character (Samsung binary/bit version)
  bool ok = false;
  if (bootloader.rfind("M127", 0) == 0 || bootloader.rfind("F127", 0) == 0) {
    // Galaxy M12 / F12 OneUI 5.1 (Android 13) bootloaders start at binary 5+ (e.g. M127FXXS9DXJ3)
    ok = IsBootloaderAtLeast(ninth_char, '5');
  } else {
    // Galaxy A12s (A127F/M) OneUI 5.1 (Android 13) bootloaders start at binary C+ (C, D, ...)
    ok = IsBootloaderAtLeast(ninth_char, 'C');
  }

  return StringValue(ok ? "1" : "0");
}

void Register_librecovery_updater_exynos850() {
  RegisterFunction("exynos850.verify_bootloader_min", VerifyBootloader);
}
