# Stock camera reconstruction — SM-A127F (Galaxy A12s, Exynos 850 / Exynos 3830)

Source of truth: **stock OneUI 5.1 firmware `A127FXXSDDXJ5`** (Android 13,
`AP_A127FXXSDDXJ5_...OS13.tar.md5` → `super.img` → `vendor`).

This documents the *entire* stock camera stack, how each processing step works,
how it maps onto the Evolution X (N23 source HAL) build, what was reconstructed,
and what remains.

---

## 1. The stock camera stack (what ships on OneUI)

**HAL / services**
| File | Role |
|------|------|
| `vendor/bin/hw/vendor.samsung.hardware.camera.provider@4.0-service_64` | camera provider service |
| `vendor/lib64/vendor.samsung.hardware.camera.provider@4.0.so` / `@4.0-legacy.so` | provider interface |
| `vendor/lib64/vendor.samsung.hardware.camera.device@5.0.so` / `@5.0-impl.so` | Samsung device HAL |
| `vendor/lib64/libexynoscamera3.so` | Exynos camera HAL core (Cam3) |
| `vendor/lib64/libexynoscamera_plugin.so` / `_plugin_utils.so` | HAL plugin framework |
| `vendor/lib64/hw/camera.exynos850.so` | HAL module entry |
| `vendor/apex/com.samsung.android.camera.unihal.signed.apex` | Samsung camera UniHAL |
| `vendor/etc/init/vendor.samsung.hardware.camera.provider@4.0-service_64.rc` | service rc |

**Sensors** (`BoardConfigCommon.mk` soong_config)
`S5KGM2` (48 MP main), `GC5035` (5 MP ultrawide), `GC02M1` (2 MP macro),
`SR846` (8 MP front); `S5K4HA` is the shared front fallback.

**Processing libraries (the "glory")**
| Feature | Libraries |
|---------|-----------|
| Temporal denoise (TDNR) | `libexynoscamera_tdnr_plugin.so`, `libmfb.so` |
| Multi‑frame + fusion | `libmfb.so`, (HAL reprocessing) |
| Local tone mapping (LTM) | `libLocalTM_capture_core.camera.samsung.so`, `libLocalTM_wrapper.camera.samsung.so` |
| Remosaic (48 MP) | `libremosaic_wrapper.so` → **`libremosaiclib_s5kgm2_cpu.so`** |
| Beauty / retouch | `libBeauty_v4.camera.samsung.so`, `libbeautyshot.arcsoft.so`, `libvideobeauty*.arcsoft.so` |
| Face landmarks / recogn. | `libFace_Landmark_API.camera.samsung.so`, `libface_landmark_lite.arcsoft.so`, `libHprFace_GAE_api`, `libHpr_RecGAE_cvFeature_v1.0`, `libFaceService.so` |
| Portrait / bokeh / live focus | `libDualCamBokehCapture.camera.samsung.so`, `libhigh_dynamic_range_bokeh.so`, `liblivefocus_{capture,preview}_{engine,interface}.so` |
| Vision helper | `libOpenCv.camera.samsung.so` |
| ISP plugin bridge | `libuniapi.so`, `libuniplugin.so`, `libSEF.quram.so`, `libsensorlistener.so` |

**Data / tuning**
| File | Role |
|------|------|
| `vendor/firmware/setfile_{gm2,gc5035,gc02m1,gc02m1_macro,sr846,4ha}.bin` | per‑sensor ISP/3AA **setfiles** (AE/AWB/DE/… tuning) |
| `vendor/firmware/tdnr_{S5KGM2,GC5035,GC02M1,SR846,S5K4HA}.json` | per‑sensor **TDNR tuning** (loaded by `libmfb.so`) |
| `vendor/etc/beauty/settings.dat` | beauty defaults |

---

## 2. How each feature works

**Sensor → ISP pipeline.** Each sensor streams through `CSIS → 3AA (ISP) → MCSC`.
The 3AA loads its `setfile_<sensor>.bin`; this is what gives stock its colour,
exposure and detail character. Anything without the correct setfile looks flat/noisy.

**TDNR (temporal denoise).** `libmfb.so` runs a temporal filter across
consecutive frames. It loads the per‑sensor `tdnr_*.json`,
`loadTdnrTuningData()`, then per frame `checkSkipFlag(noiseIndex)` decides
whether to denoise (skips low‑ISO/clean frames). The noise index is the
`udm.ni` value from the 3AA (or ISO as a fallback). Stock routes this through
`libexynoscamera_tdnr_plugin.so`; Evo instead calls `libmfb.so` directly from
`ExynosCameraPipeSWMCSC` (patch `0004`).

**MFNR (multi‑frame noise reduction).** The HAL captures N frames and merges
them in the reprocessing pipe for stills; combined with TDNR it's what removes
hand‑held low‑light noise.

**LTM (local tone mapping).** `libLocalTM_capture_core/wrapper` apply
locally‑adaptive tone curves to lift shadows and protect highlights (the
"punchy HDR look").

**Remosaic (48 MP).** The GM2 is a Quad‑Bayer sensor; full‑resolution stills
need a software remosaic. `libremosaic_wrapper.so` dlopens
`libremosaiclib_s5kgm2_cpu.so` (`RemosaicLib`, `configure_s5kgm2`) to do it.

**Beauty / portrait.** ArcSoft `beautyshot` + Samsung `Beauty_v4` + face
landmarks (`libFace_Landmark_API`, `libHpr…`, `libface_landmark_lite`) drive
skin smoothing / face brightening. `libDualCamBokehCapture` +
`libhigh_dynamic_range_bokeh` + `liblivefocus_*` drive portrait/bokeh.

---

## 3. Evolution X approach (what Evo does today)

Evo does **not** use the stock (Android 13) HAL blobs. It builds Samsung's
**"N23" Exynos camera HAL from source** (`hardware/samsung_slsi-linaro/camera/N23`,
module `camera.universal3830`) configured for exynos3830, and patches it:

- **patch 0004** — `ExynosCameraPipeSWMCSC` dlopens `libmfb.so` and runs TDNR on
  the MCSC preview/still path, plus sensor‑info for GC5035 + front lens + RAW
  output lists + FULL level + RAW/MANUAL capabilities for all a12s sensors.
- **patch 0005** — Aperture gains a native `libaperturecamera`
  (`app/native/src/aperture_camera_engine.cpp`) implementing motion‑gated
  **MFNR**, **adaptive LTM**, **chroma denoise** and **edge‑aware sharpening**.

So the processing is re‑implemented rather than reused.

---

## 4. Gap analysis → what was reconstructed

Stock camera files that were **missing** from the a12s‑common vendor blob set
(the crucial one first):

| Missing | Why it matters |
|---------|----------------|
| `libremosaiclib_s5kgm2_cpu.so` | **`libremosaic_wrapper.so` (already shipped) dlopens it** — without it, 48 MP remosaic is dead. |
| `libLocalTM_capture_core/wrapper.camera.samsung.so` | stock local tone mapping |
| `libexynoscamera_tdnr_plugin.so` | stock TDNR entry point |
| `libBeauty_v4`, `libbeautyshot.arcsoft`, `libvideobeauty*`, `libFace_Landmark_API`, `libHpr*`, `libface_landmark_lite`, `libFaceService` | beauty / face retouch |
| `libDualCamBokehCapture`, `libhigh_dynamic_range_bokeh`, `liblivefocus_*` | portrait / bokeh |
| `libOpenCv.camera.samsung.so` | vision helper used by the above |
| `vendor/etc/beauty/settings.dat` | beauty defaults |

These were added to `proprietary_vendor_samsung_a12s-common` (lib + lib64 +
`Android.bp`/`-vendor.mk`) and to `proprietary-files.txt`.

---

## 5. Remaining plan (needs a build + on‑device validation)

1. **Build & boot** Evo with the added blobs; confirm the camera service starts
   and 48 MP remosaic now works (the clearest win).
2. **Verify which stock libs the N23 HAL dlopens.** It references a *different*
   plugin family (`libexynoscamera_{arcsoftfusion,combine_*,exynoslec,fakefusion,
   hifills,hifi,lowlightshot,vdis,vpl}_plugin.so`). If those code paths are
   reachable on the a12s, port the a12s equivalents or guard them off.
3. **Enable stock LTM/setfile usage** in the N23 HAL config for exynos3830
   (`hal3/exynos3830/ExynosCameraConfig.h`) and confirm the `setfile_*.bin`/
   `tdnr_*.json` are actually loaded per sensor.
4. **Aperture engine parity** — extend `libaperturecamera` toward stock's
   output (LTM curve, noise‑index‑driven denoise strength) so JPEGs match.
5. Re‑dump stock `system`/`product` and run the full `extract-files.py` flow so
   `proprietary-files.txt` and the vendor repo stay reproducible.

> Status: blobs reconstructed & pushed. Steps 1–4 require an Evo build.

---

## 6. Final findings (this pass)

**The N23 HAL is the processing engine, and it is feature‑complete for exynos3830.**
`hal3/exynos3830/ExynosCameraConfig.h` already enables: HW + SW remosaic
(`SUPPORT_SENSOR_REMOSAIC_HW/SW`, `SUPPORT_REMOSAIC_CAPTURE/DNG`,
`USE_PURE_BAYER_REMOSAIC_REPROCESSING`), `USE_3DNR_ALWAYS`, MFNR/HDR vendor tags
(`SUPPORT_VENDOR_TAG_MULTI_FRAME_DENOISE`, `_3DHDR`, `SUPPORT_VENDOR_TAG_HDR`),
`OIS_CAPTURE`, always‑on face detect, SW VDIS, long exposure, x10 zoom, UHD/WQHD
recording. So the ISP output is already close to stock; it is not fixed by adding
blobs.

**The stock plugin blobs are largely *not consumed* by the N23 HAL.**
The N23 HAL `dlopen`s only `libmfb.so` literally, and its PlugIn framework loads
its own family (`libexynoscamera_{arcsoftfusion,combine_*,exynoslec,fakefusion,
hifills,hifi,lowlightshot,vdis,vpl}_plugin.so`) — none of which exist on the a12s.
The a12s stock plugins (`libLocalTM_*`, `libBeauty_v4`, `libDualCamBokehCapture`,
`libremosaiclib_s5kgm2_cpu`, …) are therefore inert here. Their real consumers
were the stock (Android 13) HAL.

**Therefore** the reconstruction keeps the stock libs that are **safe to ship**
(all dependencies resolve) and useful if anything links/loads them:

| Shipped | Role |
|---|---|
| `libremosaiclib_s5kgm2_cpu.so` | GM2 software‑remosaic engine (`libremosaic_wrapper.so` dlopens it) |
| `libexynoscamera_tdnr_plugin.so` | stock TDNR entry (deps: `libexynoscamera_plugin`, `libexynosutils`, `libmfb`) |
| `libLocalTM_capture_core` / `libLocalTM_wrapper` | local tone mapping |
| `libFace_Landmark_API`, `libHprFace_GAE_api`, `libHpr_RecGAE_cvFeature` | face landmarks / recognition |
| `libOpenCv.camera.samsung.so` | vision helper |
| `libhigh_dynamic_range_bokeh.so` | HDR bokeh |
| `libmpbase.so` | shared base for the above |
| `etc/beauty/settings.dat` | beauty defaults |

Dropped (would need a deep, missing Samsung web — `libdualcam_refocus_*`,
`libsecfr_engine/model`, biometrics face NDK — and are unused by the N23 HAL):
`libBeauty_v4`, `libDualCamBokehCapture`, `libbeautyshot.arcsoft`,
`libface_landmark_lite.arcsoft`, `libFaceService`, `libvideobeauty*`,
`liblivefocus_*`.

**No "one flag" win.** `USE_3DNR_ALWAYS` is already on; `USE_GYRO_HISTORY_FOR_TNR`
can't be used (the A12s has **no gyroscope**); `USE_HW_BEAUTY_CONTROL` is off
because the a12s did beauty in SW (ArcSoft).

## 7. Where real "stock parity" effort goes next
1. **Aperture engine** (`patches/0005-aperture-mfnr-ltm-low-fps.patch`,
   `app/native/src/aperture_camera_engine.cpp`): widen MFNR frames, add a
   noise‑index‑driven denoise profile and stock‑style LTM curve; this is the
   user‑visible JPEG quality path.
2. **N23 HAL tuning** for exynos3830 (scene/3AA/LTM parameters) — validate on
   device per sensor.
3. **Optionally** the stock‑HAL path (`vendor.samsung.hardware.camera.provider@
   4.0-legacy.so` + `libexynoscamera3` + `hw/camera.exynos850.so` + the UniHAL
   apex) — the only way to run the *actual* stock processing, but Android‑13
   blobs on an Android‑16 ROM is high‑risk and would need bring‑up.
