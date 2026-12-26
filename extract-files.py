#!/usr/bin/env -S PYTHONPATH=../../../tools/extract-utils python3
#
# SPDX-FileCopyrightText: 2025 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

import struct
import subprocess

from extract_utils.fixups_blob import (
    blob_fixup,
    blob_fixups_user_type,
)
from extract_utils.fixups_lib import (
    lib_fixup_vendorcompat,
    lib_fixups_user_type,
    libs_proto_3_9_1,
)
from extract_utils.main import (
    ExtractUtils,
    ExtractUtilsModule,
)

namespace_imports = [
    'device/samsung/a12s-common',
    'hardware/samsung',
    'hardware/samsung_slsi-linaro/exynos',
    'hardware/samsung_slsi-linaro/graphics',
    'hardware/samsung_slsi-linaro/exynos/gralloc/gralloc4',
]

def lib_fixup_vendor_suffix(lib: str, partition: str, *args, **kwargs):
    return f'{lib}_{partition}' if partition == 'vendor' else None

lib_fixups: lib_fixups_user_type = {
    libs_proto_3_9_1: lib_fixup_vendorcompat,
    (
        'libuuid',
    ) : lib_fixup_vendor_suffix
} # fmt: skip

def patch_gpsd_preserve_fw(ctx):
    # gpsd reads appended Kepler FW blobs (K102/K103/K081/K080) backwards from EOF,
    # so strip them before patchelf adds sections and re-append afterwards
    data = open(ctx.file_path, 'rb').read()
    e_shoff = struct.unpack_from('<Q', data, 40)[0]
    e_shentsize = struct.unpack_from('<H', data, 58)[0]
    e_shnum = struct.unpack_from('<H', data, 60)[0]
    elf_end = e_shoff + e_shentsize * e_shnum
    payload = data[elf_end:]
    open(ctx.file_path, 'wb').write(data[:elf_end])
    subprocess.check_call([
        'patchelf',
        '--replace-needed', 'libssl.so', 'libssl-tm.so',
        '--replace-needed', 'libcrypto.so', 'libcrypto-tm.so',
        ctx.file_path,
    ])
    if payload:
        with open(ctx.file_path, 'ab') as f:
            f.write(payload)

blob_fixups: blob_fixups_user_type = {
    'vendor/lib64/libsec-ril.so': blob_fixup()
        .sig_replace('80 0E 40 F9 E1 03 16 AA 82 0C 80 52 E3 03 15 AA',
            '80 0E 40 F9 E1 03 16 AA 82 0C 80 52 08 00 80 D2')
        # Change fallback value of ro.build.version.oneui in SimManager (3 matches)
        .sig_replace('00 A4 2E 91 E1 03 1F 2A', '00 A4 2E 91 81 58 9D 52')
        .sig_replace('00 A4 2E 91 E1 03 1F 2A', '00 A4 2E 91 81 58 9D 52')
        .sig_replace('00 A4 2E 91 E1 03 1F 2A', '00 A4 2E 91 81 58 9D 52'),
    'vendor/bin/hw/gpsd': blob_fixup()
        .call(patch_gpsd_preserve_fw),
    'vendor/lib64/libssl-tm.so': blob_fixup()
        .replace_needed('libcrypto.so', 'libcrypto-tm.so'),
    (
    'vendor/lib/libsensorlistener.so',
    'vendor/lib64/libsensorlistener.so',
    ) : blob_fixup()
        .add_needed('libshim_sensorndkbridge.so'),
    (
        'vendor/lib64/libkeymaster_helper.so',
        'vendor/lib64/libskeymaster4device.so',
    ) : blob_fixup()
        .replace_needed('libcrypto.so', 'libcrypto-tm.so')
        .add_needed('libshim_crypto.so'),
}  # fmt: skip

module = ExtractUtilsModule(
    'a12s-common',
    'samsung',
    namespace_imports=namespace_imports,
    blob_fixups=blob_fixups,
    lib_fixups=lib_fixups,
)

if __name__ == '__main__':
    utils = ExtractUtils.device(module)
    utils.run()
