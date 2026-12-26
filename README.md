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

The goal is a driver that runs **D3D11 and D3D12 games through Wine** (DXVK and
vkd3d-proton), **Switch emulators through adrenotools** (Eden, Lemon) and the
**Bannerlator** Wayland compositor, implemented properly rather than by patching
around missing features.

> **Something wrong in a game?** Set `PANVK_SAFE=all`. If that fixes it, one of
> the optimizations is at fault: [docs/SWITCHES.md](docs/SWITCHES.md) finds it
> in a few runs.

> **What is here:** progress, measurements, the test and debugging workflow,
> and the helper scripts. The driver itself (adrenotools package) is under
> [Releases](../../releases). The source and patches are not published yet.

---

## Contents

- [Where it stands](#where-it-stands)
- [How it works](#how-it-works)
- [Conformance](#conformance)
- [Performance work](#performance-work)
- [Roadmap](#roadmap)
- [Switches](#switches)
- [Logs and profiling](#logs-and-profiling)
- [Troubleshooting PC games](#troubleshooting-pc-games)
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
| ✅ | **BC1–BC7 textures**: transcoded on the GPU (BC1 to ETC2, BC2/3/7 to ASTC, BC4/5 to EAC, BC6H to ASTC HDR), with an exact mode for CTS |
| ✅ | **BC host image copy** (`VK_EXT_host_image_copy`) for the emulated formats |
| ✅ | **VK_EXT_shader_object**, depth/stencil and query fixes, robustness and memory fixes |
| ✅ | **Geometry shaders and tessellation** batched on the compute queue, with a tessellation pattern cache |
| ✅ | **D3D11 performance**: barriers, render passes, draws, lights and shadows ([below](#performance-work)) |
| ✅ | **Switches and logs**: optimizations can be turned off one by one or in groups, and performance, A/B and crash logs work on the phone |
| 🔧 | **D3D12 performance** (current): constants and render passes done, still slower than D3D11 |
| 🧪 | Mesh and task shaders: emulated on compute, experimental |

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
- **BC textures** are converted to formats the GPU can sample (ETC2, EAC,
  ASTC), by a compute job at every upload. The original blocks are dropped
  where the game can't read them back.
- **Constants** are copied into the shader core's fast registers, by one job for
  all draws of a render pass.
- **Waits**: a barrier in a D3D game says that everything has to wait. The
  driver tracks what each part of the GPU really reads and writes, and skips
  or delays the rest.
- **Depth bounds, clip distances, multi-viewport**: when a draw needs one of
  these, a fragment-shader variant compiled for that case drops the fragments
  that should not be drawn. Other draws keep early depth testing.

## Conformance

Testing uses the Khronos **dEQP-VK** conformance suite (vulkan-cts 1.4.6.2), run
on the phone in Termux. Every change is checked on the groups it can affect,
usually 50,000 to 300,000 cases. Not a conformant driver, and not submitted as
one.

| Still open | |
|---|---|
| `glsl.texture_functions`, mirrored repeat | 196 cases |
| BC textures in the default (converted) mode | not pixel exact, by design. With `PANVK_BC_EXACT=1` the BC groups pass |

## Performance work

<p align="center"><img src="docs/assets/d3d11-perf.svg" alt="D3D11 performance" width="100%"></p>

What made the difference in D3D11 games:

| | |
|---|---|
| **Constants** | copied by one job per render pass. Before, every draw stopped the GPU for about 1000 cycles |
| **System level cache** | GPU memory uses the Dimensity 9400's system cache: 12 to 17 % less GPU work in Kakarot's menu, 7 to 9 % in the open world |
| **Overlap** | vertices, pixels and compute of different passes run side by side where nothing depends on it |
| **Hidden surfaces** | removed per tile, only in passes that win from it |
| **Shaders** | less spilling to memory, and a scheduler that keeps heavy shaders in registers |

Tried and left off:

- Deferred vertex shading: 1 % in Kakarot, nothing in Darksiders Genesis
  (`PANVK_DVS=1`)
- Effects at a reduced rate: up to 1 %, but pixelated (`PANVK_EFFECT_RATE=2x2`)

**D3D12** needed its own work. vkd3d-proton hands over constants as raw memory
addresses on Mali, so shaders loaded them again and again. The driver now copies
them before the draw, as for D3D11. In Sparking Zero's fights that took GPU work
from 86 to 116 million cycles per frame down to 67 to 76, and 11 to 15 fps became
17 to 19 (similar scenes, not identical ones). It also keeps render passes
together that vkd3d-proton interrupts (2 to 5 %). For the same number of triangles
it still costs more than D3D11, so **if a game offers both, try D3D11 first.**

<p align="center"><img src="docs/assets/bc-perf.svg" alt="BC upload performance" width="100%"></p>

## Roadmap

<p align="center"><img src="docs/assets/roadmap.svg" alt="Roadmap" width="100%"></p>

1. **D3D12:** vertex work and memory traffic.
2. **AFRC**, Arm's fixed-rate image compression.
3. **Mesh and task shaders** complete, then fragment shader interlock,
   barycentrics and device generated commands.
4. **Ray tracing**, then presentation (HDR10, AFBC in Bannerlator), Switch titles
   and the Android X11 adrenotools release.

## Switches

The ones you are most likely to need. Set them as environment variables in the
launcher. All of them, with defaults: **[docs/SWITCHES.md](docs/SWITCHES.md)**.

| Variable | For |
|---|---|
| `PANVK_SAFE=all` | wrong rendering: is it an optimization? Then `sync`, `tiles`, `shaders`, `bc`, `mem` |
| `PANVK_LOD_BIAS=-0.5` | blurry distant textures |
| `PANVK_MAX_FPS=40` | uneven frame rate, or a hot phone |

## Logs and profiling

No root, adb or PC needed. How to use and read them:
**[docs/PROFILING.md](docs/PROFILING.md)**.

| Variable | Gives you |
|---|---|
| `PANVK_CRASH_LOG=/sdcard/Download/game_crash.txt` | why a game disappeared: memory, driver, or something else |
| `PANVK_PERF_LOG=/sdcard/Download/game_perf.txt` | what limits the frame rate; read it with `tools/perfread.py` |
| `PANVK_AB=<option>` | which setting is faster, compared while you play |
| `PANVK_PROF=/sdcard/Download/game_prof_%p.txt` | GPU time of every render pass (slows the game) |

## Troubleshooting PC games

<p align="center"><img src="docs/assets/troubleshoot.svg" alt="Troubleshooting flow" width="100%"></p>

The full guide is **[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)**. It
covers Windows games run through Wine, box64, DXVK and vkd3d-proton in an Android launcher,
with no adb or PC needed:

- turning on driver, DXVK, box64 and Wine logs, all written to `/sdcard/Download/mesa-logs`;
- telling which layer failed (game, Wine, box64, DXVK or the driver);
- what the common `VK_ERROR_*` and Wine errors mean;
- **finding RAM leaks**: recording memory while playing, reading the trend, and
  telling a game/DXVK leak from a driver leak;
- crashes, freezes and `VK_ERROR_DEVICE_LOST`;
- stutter and low FPS.

The short version:

```sh
mkdir -p /sdcard/Download/mesa-logs                  # once: driver logs go here
sh ~/PanVK-Mali/tools/memwatch.sh                    # while playing, if the game closes or slows over time
sh ~/PanVK-Mali/tools/collect.sh mygame <driver.zip> # afterwards: one archive for the report
```

Then open an issue with the **Game or app problem** template and attach the
`/sdcard/Download/panvk-report-*.tar.gz` it creates.

## Tools in this repository

| Script | What it does |
|---|---|
| [`tools/memwatch.sh`](tools/memwatch.sh) | Records the phone's free memory, swap and (where readable) GPU memory every few seconds while a game runs; `mark "text"` adds markers |
| [`tools/memreport.py`](tools/memreport.py) | Reads a memwatch recording: overall and per-marker trend in MB/min, a leak verdict, and a chart |
| [`tools/perfread.py`](tools/perfread.py) | Turns a performance log into a table, and reads A/B tests |
| [`tools/gpu_compare.sh`](tools/gpu_compare.sh) | Records the GPU's counters in a game with any driver, and compares two recordings |
| [`tools/collect.sh`](tools/collect.sh) | Packs all driver, crash, performance, DXVK and box64 logs and memory recordings with phone and driver details into one archive, with a summary of the error lines |

## Credits

- **[Mesa](https://gitlab.freedesktop.org/mesa/mesa)**: PanVK, the Panfrost compiler and `libpoly` (geometry and tessellation)
- **JimVulkan / mali-panvk (XclipseTools)**: the kbase kernel-driver layer this port builds on
- **GunaCharanTeja / panvk-kbase-android**: the starting point for BC emulation; its correctness mismatches were fixed here
- **The412Banner / Banners-Turnip**: reference for the mesh shader work
- **Khronos VK-GL-CTS**: the conformance suite used throughout

*Mali and Immortalis are trademarks of Arm Limited. This is an independent
community project, not affiliated with Arm, MediaTek or Khronos.*
