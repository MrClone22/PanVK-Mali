<p align="center">
  <img src="docs/assets/banner.svg" alt="PanVK-Mali: Mesa 27 PanVK on Mali-G925 Immortalis MC12" width="100%">
</p>

<p align="center">
  <img alt="Vulkan" src="https://img.shields.io/badge/Vulkan-1.4-AC162C?logo=vulkan&logoColor=white">
  <img alt="Mesa" src="https://img.shields.io/badge/Mesa-27%20upstream-6E4A7E">
  <img alt="GPU" src="https://img.shields.io/badge/GPU-Mali--G925%20MC12-0091BD">
  <img alt="Kernel driver" src="https://img.shields.io/badge/kernel-kbase%20CSF-orange">
  <img alt="Android" src="https://img.shields.io/badge/Android-16-3DDC84?logo=android&logoColor=white">
  <img alt="Status" src="https://img.shields.io/badge/status-active%20development-yellow">
</p>

This repository tracks the port of **PanVK**, Mesa's open-source Vulkan driver
for Arm Mali, to the **Mali-G925 Immortalis MC12** (MediaTek MT6991), running on
Android's vendor **kbase** kernel driver instead of the upstream Panthor one.

The goal is a driver that runs **D3D11 games through Wine + DXVK**, **Switch
emulators through adrenotools** (Eden, Lemon) and the **Bannerlator** Wayland
compositor, implemented properly rather than by patching around missing
features.

> **What is here:** progress, measurements, the test and debugging workflow,
> and the helper scripts. The driver source and patches are not published yet.
> A release build (Android X11, adrenotools format) is planned once the CTS and
> performance work below is finished.

---

## Contents

- [Where it stands](#where-it-stands)
- [How it works](#how-it-works)
- [Conformance](#conformance)
- [Performance work](#performance-work)
- [Roadmap](#roadmap)
- [Testing workflow](#testing-workflow)
- [Troubleshooting and reporting bugs](#troubleshooting-and-reporting-bugs)
- [Tools in this repository](#tools-in-this-repository)
- [Credits](#credits)

---

## Where it stands

<p align="center"><img src="docs/assets/status.svg" alt="Feature status" width="100%"></p>

### Milestones

| | Milestone |
|:-:|---|
| ✅ | Rebased onto **Mesa 27 upstream** with a kbase CSF backend (from JimVulkan/mali-panvk) plus MT6991-specific fixes |
| ✅ | **Android surface and swapchain** through the system Vulkan loader, with no custom PanVK window-system layer |
| ✅ | **Tessellation and geometry shaders** on Mesa's upstream `libpoly` instead of the older out-of-tree pre-rasterization patches |
| ✅ | **Transform feedback** with geometry streams, primitives-generated and pipeline-statistics queries |
| ✅ | Hardware gaps filled with fragment-shader variants: **depth bounds**, **clip/cull distance**, **multi-viewport**, **non-solid polygon modes** |
| ✅ | **BC1–BC7 textures**: BC1–3 decoded natively, BC4/5 transcoded to EAC, BC6H/BC7 to ASTC on the GPU, with an exact mode for CTS. Uploads now **18–81 % faster** (BC3 and BC6H also improved) |
| ✅ | **BC host image copy** (`VK_EXT_host_image_copy`) for the emulated formats |
| ✅ | **Synchronization**: in-process sync objects with opaque-fd export, tessellation stages on the right CSF subqueues, so **0 failures in 52,603** synchronization CTS cases |
| ✅ | **VK_EXT_shader_object**, depth/stencil and query fixes, robustness and memory fixes across about 180 patches |
| 🔧 | Geometry shader redesign and multi-viewport fixes (current) |
| 🧪 | Mesh shaders: emulated, experimental; CTS pass comes after DX11 tuning |

## How it works

<p align="center"><img src="docs/assets/architecture.svg" alt="Architecture" width="100%"></p>

The G925 (Panfrost architecture v13) is fed through a **Command Stream
Frontend (CSF)**. Work runs on three hardware subqueues: **vertex/tiler**,
**fragment** and **compute**. The parts of Vulkan the hardware does not do
directly are built on top of these:

- **Geometry and tessellation** run as compute shaders (Mesa's `libpoly`). Their
  output then goes through the normal vertex/tiler path, so these stages must be
  correctly ordered against the compute subqueue. Getting that ordering right
  fixed the last synchronization failures.
- **BC textures**: the hardware decodes BC1–3 only. BC4–7 images keep the
  original blocks and a transcoded copy (EAC or ASTC). A GPU pass writes the
  copy on every upload, and the shader samples it.
- **Depth bounds, clip distances, multi-viewport**: when a draw needs one of
  these, a fragment-shader variant compiled for that case drops the fragments
  that should not be drawn. Other draws keep early depth testing.

## Conformance

<p align="center"><img src="docs/assets/cts.svg" alt="CTS status" width="100%"></p>

Testing uses the Khronos **dEQP-VK** conformance suite (vulkan-cts 1.4.6.2), about
3 million cases, run on the phone in Termux. Every change is checked on the
affected groups. The full suite is rerun at each milestone.

- **Lossy BC (392 cases):** the default BC4–7 transcode is lossy, so pixel-exact
  CTS comparisons fail by design. With `PANVK_BC_EXACT=1` all BC texture,
  image-view and host-copy groups pass.
- **Multi-viewport (44 cases):** a geometry or mesh shader picks the viewport
  (`dynamic_state.*.vp_state.viewport_array`), or the fragment library is linked
  separately (`fast_linked_library ... 2_viewports / 2_scissors`). Both are part
  of the current geometry work.

## Performance work

<p align="center"><img src="docs/assets/bc-perf.svg" alt="BC upload performance" width="100%"></p>

Every optimization is checked for identical output: an md5 of the transcoded
data before and after, or a measured PSNR change where an encoder heuristic
changed. Ideas that measured slower were reverted (e.g. removing BC6H's shared
cache: +30 %, and a BC7 per-mode texel cache: +35 % on noisy data).

<p align="center"><img src="docs/assets/gs-baseline.svg" alt="Geometry shader baseline" width="100%"></p>

This is the starting point for the geometry redesign. Tessellation feeding a
geometry shader is where most of the time goes, so it is what the redesign is
measured against.

## Roadmap

<p align="center"><img src="docs/assets/roadmap.svg" alt="Roadmap" width="100%"></p>

1. **Geometry shader redesign:** fix the multi-viewport cases, then cut the
   geometry and tessellation-plus-geometry cost measured above.
2. **API CTS groups:** the remaining few thousand API-level failures, the
   pipeline-cache tessellation cases and the calibrated timestamp.
3. **DX11 optimization:** fragment and compute shader codegen, and BC transcode
   shaders precompiled at device creation (no first-use hitch). Then profile
   real DXVK games.
4. **Mesh shader CTS** once DX11 is tuned.
5. **Presentation:** HDR10 colours and AFBC for Bannerlator. Then Switch titles,
   D3D12, and the Android X11 adrenotools release build.

## Testing workflow

Everything is built and tested on the phone itself, in Termux:

```sh
# build and install the driver under test
~/mesa/build-android-driver.sh && cp ~/mesa/mesa-27.0-upstream/build-android/libvulkan_panfrost.so ~/vk-mesa27/

# run a CTS group
cd ~ && LD_LIBRARY_PATH=$HOME/mesa/deqp-termux-loader VK_ICD_FILENAMES=$HOME/vk-mesa27/panvk_icd.json \
  ./deqp-vk --deqp-archive-dir=$HOME/deqp-run --deqp-case='dEQP-VK.synchronization2.*' \
  --deqp-log-filename=/sdcard/Download/sync2.qpa

# list what failed
python ~/PanVK-Mali/tools/qpa_fails.py /sdcard/Download/sync2.qpa
```

Each change follows the same loop:

```mermaid
flowchart LR
    A[Failure or slow path] --> B[Capture: qpa, images, logs]
    B --> C[Find the cause in the driver]
    C --> D[Patch, compile-checked]
    D --> E[Build on the phone]
    E --> F[Re-run the failing group]
    F -->|still failing| C
    F -->|clean| G[A/B against the previous build]
    G --> H[Wider CTS rerun at each milestone]
```

## Troubleshooting and reporting bugs

The full guide is in **[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)**: driver
logs without adb, capturing CTS failures with their images, decoding GPU faults,
Wine/DXVK logging, and a symptom table.

The short version:

```sh
mkdir -p /sdcard/Download/mesa-logs          # driver logs, one file per process
sh ~/PanVK-Mali/tools/capture.sh 'dEQP-VK.<case pattern>' mytag
```

Then open an issue with the bug report template and attach the resulting
`/sdcard/Download/panvk-capture-*.tar.gz`.

## Tools in this repository

| Script | What it does |
|---|---|
| [`tools/capture.sh`](tools/capture.sh) | Runs CTS cases and packs the log, failures, device/driver info and driver logs into one archive |
| [`tools/qpa_fails.py`](tools/qpa_fails.py) | One line per non-passing case: status, message, first error, previous case |
| [`tools/qpa_images.py`](tools/qpa_images.py) | Extracts Result / Reference / ErrorMask images from a `.qpa` as PNGs |
| [`tools/bc_cts.sh`](tools/bc_cts.sh) | All BC-related CTS groups in lossy and exact mode, with a summary |

## Credits

- **[Mesa](https://gitlab.freedesktop.org/mesa/mesa)**: PanVK, the Panfrost compiler and `libpoly` (geometry and tessellation)
- **JimVulkan / mali-panvk (XclipseTools)**: the kbase kernel-driver layer this port builds on
- **GunaCharanTeja / panvk-kbase-android**: the starting point for BC emulation; its correctness mismatches were fixed here
- **The412Banner / Banners-Turnip**: reference for the mesh shader work
- **Khronos VK-GL-CTS**: the conformance suite used throughout

*Mali and Immortalis are trademarks of Arm Limited. This is an independent
community project, not affiliated with Arm, MediaTek or Khronos.*
