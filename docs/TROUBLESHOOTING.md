# Troubleshooting and capturing errors

The test phone has no adb and no developer options, so nothing here relies on
`logcat`. Everything below writes into `/sdcard/Download`, where it can be
picked up from a file manager or attached to an issue.

- [1. Is the driver loading at all?](#1-is-the-driver-loading-at-all)
- [2. Driver logs without adb](#2-driver-logs-without-adb)
- [3. A CTS case fails](#3-a-cts-case-fails)
- [4. GPU fault, hang or device lost](#4-gpu-fault-hang-or-device-lost)
- [5. A game or app misbehaves](#5-a-game-or-app-misbehaves)
- [6. Something is slow](#6-something-is-slow)
- [7. Environment variables](#7-environment-variables)
- [8. Common symptoms](#8-common-symptoms)

All commands assume the Termux layout used for development:

| Path | What |
|---|---|
| `~/mesa/mesa-27.0-upstream` | Mesa source tree with the port patches |
| `~/mesa/build-android-driver.sh` | build script; prints `DRIVER BUILD: PASS` and `CHECKS: PASS` |
| `~/vk-mesa27/` | the driver under test (`libvulkan_panfrost.so` + `panvk_icd.json`) |
| `~/vk-old/` | the previous build, kept for A/B comparisons |
| `~/deqp-vk`, `~/deqp-run` | CTS binary and its data archive |
| `~/mesa/deqp-termux-loader` | Vulkan loader used by Termux programs |
| `~/PanVK-Mali/tools` | the scripts from this repository |

Build and install:

```sh
~/mesa/build-android-driver.sh && cp ~/mesa/mesa-27.0-upstream/build-android/libvulkan_panfrost.so ~/vk-mesa27/
```

---

## 1. Is the driver loading at all?

```sh
cd ~ && LD_LIBRARY_PATH=$HOME/mesa/deqp-termux-loader VK_ICD_FILENAMES=$HOME/vk-mesa27/panvk_icd.json \
  ./deqp-vk --deqp-archive-dir=$HOME/deqp-run --deqp-case='dEQP-VK.info.device*' \
  --deqp-log-filename=/sdcard/Download/info.qpa | tail -5
```

`Passed: 1/1` means the loader found the ICD, the kbase device opened and a
Vulkan device was created. If it fails:

- `ERROR_INCOMPATIBLE_DRIVER` or no device: wrong `VK_ICD_FILENAMES` path, or the
  `.so` in `~/vk-mesa27` is not the one just built (compare `md5sum`).
- `dlopen` errors: the build linked against a library the phone does not have.
  The build script's `NEEDED:` line should only list `libc libdl liblog libm
  libnativewindow libsync`.
- Add `PANVK_DEBUG=startup` to print why device creation was refused.

## 2. Driver logs without adb

The driver writes its log to a file per process when this folder exists:

```sh
mkdir -p /sdcard/Download/mesa-logs
```

Every Vulkan process then writes `/sdcard/Download/mesa-logs/<process>-<pid>.log`.
No environment variable is needed, so this also works for apps you cannot set
variables in (adrenotools apps, emulators). The app needs permission to write to
shared storage; if no file appears, that is usually why.

Useful additions:

| Variable | Effect |
|---|---|
| `MESA_LOG_LEVEL=debug` | include info and debug messages, not just warnings and errors |
| `MESA_LOG_FILE=/sdcard/Download/x.log` | one explicit file instead of the folder |
| `PANVK_DEBUG=startup` | device/feature selection details at startup |

Delete the folder when you are done; logging costs a little time on every message.

## 3. A CTS case fails

### Capture it

[`tools/capture.sh`](../tools/capture.sh) runs a case pattern and packs the log,
the failure list, device and driver info and any driver logs into one archive:

```sh
sh ~/PanVK-Mali/tools/capture.sh 'dEQP-VK.dynamic_state.monolithic.vp_state.viewport_array*' vp
```

```
pass=0 fail=2 notsup=0
archive: /sdcard/Download/panvk-capture-vp-20261210-192500.tar.gz
```

Extra variables go in front, e.g. `PANVK_BC_EXACT=1 sh ~/PanVK-Mali/tools/capture.sh ...`.

### Read it

- **Failure list:** [`tools/qpa_fails.py`](../tools/qpa_fails.py) prints one line per
  non-passing case with the result message, the first error text, and the case
  that ran before it (useful when one case corrupts state for the next):

  ```sh
  python ~/PanVK-Mali/tools/qpa_fails.py /sdcard/Download/x.qpa
  ```

- **Images:** [`tools/qpa_images.py`](../tools/qpa_images.py) extracts the
  Result / Reference / ErrorMask images into PNGs you can open in the gallery:

  ```sh
  python ~/PanVK-Mali/tools/qpa_images.py /sdcard/Download/x.qpa
  ```

- **Shaders:** the `.qpa` contains every shader's GLSL and SPIR-V in
  `<ShaderSource>` / `<SpirVAssemblySource>`, so the case can be understood
  without the CTS source.

### Narrow it down

1. **Re-run just that case** with `--deqp-case=<full name>`. If it passes alone,
   the failure depends on a previous case (`prev=` in the failure list).
2. **A/B against the old build:** run the same case with
   `VK_ICD_FILENAMES=$HOME/vk-old/panvk_icd.json`. Pass on old and fail on new
   means a regression from the latest patch.
3. **Group runs:** a wildcard over a whole group (`'dEQP-VK.synchronization2.*'`)
   gives the failure pattern. Many failures with the same message usually share
   one cause.
4. **BC formats:** BC4–BC7 are transcoded with a small loss by default, so CTS
   compares fail by design. Run BC cases with `PANVK_BC_EXACT=1`, or use
   [`tools/bc_cts.sh`](../tools/bc_cts.sh) which runs both modes:

   ```sh
   sh ~/PanVK-Mali/tools/bc_cts.sh exact
   ```

## 4. GPU fault, hang or device lost

Symptoms: `VK_ERROR_DEVICE_LOST`, a case stuck forever, the CTS process dying,
or `UNFINISHED (crash/hang)` in `capture.sh` output.

1. **Find the submission.** `PANVK_DEBUG=sync` waits for every submission and logs
   `kbase submission N done` or `TIMED OUT` with per-subqueue error codes
   (VERTEX_TILER, FRAGMENT, COMPUTE). It is slow, but it points at the exact
   submission.
2. **Decode only the bad submission:**

   ```sh
   mkdir -p /sdcard/Download/mesa-logs
   PANVK_DEBUG=trace PANVK_TRACE_ON_FAULT=1 \
   PANDECODE_DUMP_FILE=/sdcard/Download/mesa-logs/pandecode \
     sh ~/PanVK-Mali/tools/capture.sh '<the case>' fault
   ```

   Without `PANVK_TRACE_ON_FAULT=1`, `trace` writes a dump for every submission,
   which is huge. The dump shows the command stream and the descriptors of the
   draw or dispatch that faulted.
3. **Geometry/tessellation draws:** `PANVK_POLY_LOG=1` logs one line per
   geometry-shader draw, to match a fault address against the draw's parameters.
4. **The device is stuttering or the phone gets hot** during long runs (the
   synchronization groups do this): that is CTS load, not a hang. Run the groups
   in smaller pieces.

## 5. A game or app misbehaves

Always collect three things: the **driver log** (section 2), the **app's own log**,
and **what you saw** (screenshot or short recording).

**Wine / DXVK** (set in the launcher's environment-variable settings):

| Variable | Effect |
|---|---|
| `DXVK_LOG_LEVEL=info` | DXVK log, including the device and extensions it found |
| `DXVK_LOG_PATH=/sdcard/Download/mesa-logs` | write DXVK logs next to the driver logs |
| `DXVK_HUD=devinfo,fps,frametimes` | confirm the game really runs on PanVK, and see stutter |

DXVK older than 3.0 does not work on this build. Use DXVK 3.x.

**adrenotools apps (Eden, Lemon):** environment variables cannot be set, so rely on
the `mesa-logs` folder and the emulator's own log export.

**Rendering bugs:** compare with another driver on the same scene. If only PanVK
shows it, note which effect is wrong (shadows, transparency, post-processing).
Those map to features: depth bias, blending, geometry/tessellation, BC textures.

## 6. Something is slow

pvbench (a small benchmark kept on the phone in `~/pvbench`) times the paths
this port emulates:

```sh
cd ~/pvbench && LD_LIBRARY_PATH=$HOME/mesa/deqp-termux-loader \
  VK_ICD_FILENAMES=$HOME/vk-mesa27/panvk_icd.json ./pvbench -m tess -t gs
```

| Mode | Measures |
|---|---|
| `-m tess` | tessellation and geometry shaders (`-t gs`, `-t tess_gs`, ...) |
| `-m frag` | fragment throughput: ALU, textures, discard, MRT, varyings |
| `-m bc -t bc7 -B 4096 -D coherent` | BC upload / transcode time (`-D noise\|coherent\|zero`) |

`-t` matches by substring (`-t bc1_rgb` also runs `bc1_rgba`). Compare `gpu_ms`
between builds; `hash=` must stay the same unless a change is meant to alter output.

Stage timing:

- `PANVK_TESS_PROFILE=1|2|3` drops later tessellation stages so each stage's cost
  shows in the difference (the image is wrong on purpose).
- `PANVK_BC_SKIP=raw|decode|all` skips parts of a BC upload for timing.

## 7. Environment variables

Diagnostic switches only. All are off unless set.

| Variable | Use |
|---|---|
| `PANVK_DEBUG=startup` | device/feature selection at startup |
| `PANVK_DEBUG=sync` | wait after every submission, log timeouts and subqueue errors |
| `PANVK_DEBUG=trace` | decode submitted command streams (`PANDECODE_DUMP_FILE` = path) |
| `PANVK_TRACE_ON_FAULT=1` | with `trace`: decode only faulted or hung submissions |
| `PANVK_DEBUG=nir` | dump shaders as NIR (very verbose) |
| `PANVK_DEBUG=noafbc` / `linear` | disable compression / tiling, to rule them out |
| `PANVK_DEBUG=no_bc_emul` | do not emulate BC4–BC7 (formats become unsupported) |
| `PANVK_BC_EXACT=1` | decode emulated BC to RGBA8 exactly (for CTS) instead of transcoding |
| `PANVK_POLY_LOG=1` | one line per geometry-shader draw |
| `PANVK_TESS_PROFILE=1..3` | tessellation stage timing (wrong images) |
| `PANVK_BC_SKIP=raw\|decode\|all` | BC upload stage timing (wrong images) |

## 8. Common symptoms

| Symptom | Likely area | First step |
|---|---|---|
| Black screen, game still running | swapchain / presentation | driver log, `DXVK_HUD=devinfo` |
| Missing geometry, grass, particles | geometry shader / transform feedback | `PANVK_POLY_LOG=1`, capture the scene |
| Spiky or broken terrain/characters | tessellation | `pvbench -m tess`, related CTS group |
| Blocky or wrong-coloured textures | BC emulation | retry with `PANVK_BC_EXACT=1`; if fixed, it is the transcode |
| Only part of a split-screen/multi-view drawn | multi-viewport | known open issue (geometry work) |
| `VK_ERROR_DEVICE_LOST` | GPU fault | section 4 |
| Short hitch the first time a BC format is used | the transcode shader for that format compiles on first use | expected for now; precompiling is on the roadmap |
