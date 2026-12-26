# Troubleshooting PC games (Wine + DXVK) on PanVK

This guide covers Windows games run through a Wine launcher (Winlator-style
launchers, panvklauncher and similar) with **box64**, **Wine/Proton** and
**DXVK** on top of the PanVK driver. The test phone has no adb and no developer
options, so nothing here needs `logcat` or a PC. Everything is written to
`/sdcard/Download/mesa-logs`, where a file manager can reach it.

- [1. Before anything: check the setup](#1-before-anything-check-the-setup)
- [2. Turn on logging](#2-turn-on-logging)
- [3. Find which layer failed](#3-find-which-layer-failed)
- [4. Common errors and what they mean](#4-common-errors-and-what-they-mean)
- [5. RAM leaks and out-of-memory](#5-ram-leaks-and-out-of-memory)
- [6. Crashes, freezes and device lost](#6-crashes-freezes-and-device-lost)
- [7. Stutter and low FPS](#7-stutter-and-low-fps)
- [8. Sending a report](#8-sending-a-report)
- [9. Variable reference](#9-variable-reference)

Two more pages go with this one:

- [SWITCHES.md](SWITCHES.md): turn optimizations off, when something looks
  wrong or a game got worse with a new build
- [PROFILING.md](PROFILING.md): performance logs, A/B tests, GPU profiles and
  crash logs

The scripts mentioned here are in [`tools/`](../tools). Run them from Termux,
e.g. `sh ~/PanVK-Mali/tools/memwatch.sh`.

---

## 1. Before anything: check the setup

| Check | Why |
|---|---|
| **DXVK 3.0 or newer** (D3D9 to 11), **vkd3d-proton 3.x** (D3D12) | Older DXVK does not run on this driver. If a game offers both, try **D3D11** first: it is still faster here. |
| **The game really uses PanVK** | Set `DXVK_HUD=devinfo`. The top-left overlay must name **Mali-G925** and the Mesa/PanVK driver version. If it names something else, the launcher picked a different driver. |
| **One graphics wrapper only** | The game must go through DXVK (`d3d11.dll`, `dxgi.dll`). Turn off launcher options that wrap D3D another way (WineD3D, other translation layers) while testing. |
| **The driver build** | Note the date or name of the driver package installed in the launcher. Every report needs it. |
| **A known-good comparison** | If the game worked with an earlier driver build, keep that package. Switching back is the fastest way to tell a regression from a game problem. |

## 2. Turn on logging

Create the log folder once. The driver writes its own log there automatically,
one file per process, with no variable needed:

```sh
mkdir -p /sdcard/Download/mesa-logs
```

The launcher app needs permission to write to shared storage, otherwise no
driver log appears. Grant "Files and media" or "All files access" in Android's
app settings.

Then set these in the launcher's **environment variables** for the container or
game:

| Variable | Gives you |
|---|---|
| `DXVK_LOG_LEVEL=info` | DXVK log: device, extensions, memory, errors |
| `DXVK_LOG_PATH=/sdcard/Download/mesa-logs` | DXVK logs next to the driver logs (`<game>_d3d11.log`, `<game>_dxgi.log`) |
| `DXVK_HUD=devinfo,fps,frametimes,memory` | the on-screen check of driver, FPS, frame pacing and GPU memory |
| `MESA_LOG_LEVEL=debug` | more detail in the driver log (default is warnings and errors) |
| `BOX64_LOG=1` | box64 messages (raise to `2` only for a crash at start: it is slow) |
| `BOX64_SHOWSEGV=1` | box64 reports where a segfault happened |
| `BOX64_TRACE_FILE=/sdcard/Download/mesa-logs/box64-%pid.txt` | box64 output to a file instead of the launcher console |
| `WINEDEBUG=+seh,+loaddll` | Wine: exceptions, and which DLLs loaded (confirms DXVK's DLLs are used) |

Turn the extra logging off again when you are done. Logs cost frame time, and
`WINEDEBUG` and `BOX64_LOG=2` cost a lot.

## 3. Find which layer failed

A problem in a Wine game can come from five layers. Use the logs to see which
one stopped first:

```
 Game (Windows .exe)
   └─ Wine / Proton ......... WINEDEBUG, launcher console
       └─ box64 ............. BOX64_LOG, BOX64_SHOWSEGV
           └─ DXVK .......... DXVK_LOG_LEVEL, DXVK_HUD
               └─ PanVK ..... /sdcard/Download/mesa-logs/<process>-<pid>.log
                   └─ kbase / GPU
```

| What you see | Where to look first |
|---|---|
| Launcher closes before any window | box64 / Wine log: missing DLL, unsupported CPU feature, segfault |
| Black window, game audio plays | DXVK log: device or swapchain creation; driver log: surface/swapchain errors |
| Error box from the game ("D3D11 device", "feature level") | DXVK log: which feature or format was refused |
| Runs, then closes with no message | section 5 (memory) and section 6 (crash) |
| Wrong colours, missing objects, flicker | driver issue most of the time: capture the scene (section 8) |

**Wrong rendering, or worse than before:** run once with `PANVK_SAFE=all`. If
that fixes it, one of the optimizations is at fault, and
[SWITCHES.md](SWITCHES.md) finds it in a few runs.

The **A/B test** settles most "is it the driver?" questions. Run the same scene
with the previous driver build and with another DXVK 3.x version. If only one
driver build shows the bug, it is a driver regression.

## 4. Common errors and what they mean

Search the DXVK and driver logs for these:

| Log line contains | Meaning | Next step |
|---|---|---|
| `VK_ERROR_FEATURE_NOT_PRESENT` / `Required feature not supported` | DXVK needs a Vulkan feature this build does not expose | send the DXVK log; the line before names the feature |
| `VK_ERROR_EXTENSION_NOT_PRESENT` | same, for an extension | send the DXVK log |
| `VK_ERROR_INITIALIZATION_FAILED` at start | the driver could not open the GPU | check the driver log; reinstall the driver package |
| `VK_ERROR_OUT_OF_DEVICE_MEMORY` / `Memory allocation failed` | the allocation was larger than what is free | section 5 |
| `VK_ERROR_OUT_OF_HOST_MEMORY` | system RAM ran out | section 5 |
| `VK_ERROR_DEVICE_LOST` | the GPU stopped on a command (fault or hang) | section 6 |
| `acquire` / `swapchain` / `surface` errors, `dma_buf` | presentation: the image could not be shown | send the driver log with the launcher's display settings (resolution, renderer) |
| `err:module:import_dll` (Wine) | a DLL the game needs is missing in the prefix | install the runtime it names (vcrun, d3dx, ...) |
| `SIGSEGV` / `segfault` with no Vulkan error | box64 or Wine crash, usually not the driver | try another box64 preset; send the box64 log |

## 5. RAM leaks and out-of-memory

The G925 has no memory of its own. Textures, buffers and shader caches come out
of the phone's RAM, the same RAM Android, the launcher, Wine and box64 use. When
it runs low, Android's low-memory killer closes the launcher, often with **no
error message at all**. So a game that "just closes after 20 minutes" is very
often a memory problem.

### Step 1: record memory while playing

`tools/memwatch.sh` samples the whole phone's memory every few seconds.
Termux cannot see the launcher's own processes without root, but a leak in any
of them shows in the phone total.

```sh
sh ~/PanVK-Mali/tools/memwatch.sh 5        # Termux session 1: start, then switch to the game
```

To mark what you were doing, open a second Termux session (swipe from the left
edge → New session) and add a marker:

```sh
sh ~/PanVK-Mali/tools/memwatch.sh mark "loaded save"
sh ~/PanVK-Mali/tools/memwatch.sh mark "entered town"
```

Play for at least 15–20 minutes, ideally **repeating one action**: reload the
same save, or go in and out of the same area. Then press Ctrl-C in session 1.

### Step 2: read the result

```sh
python ~/PanVK-Mali/tools/memreport.py /sdcard/Download/mesa-logs/memwatch-<date>.csv
```

```
recording   33.2 min, 400 samples
available   start 8985 MB, end 5120 MB, lowest 5073 MB
trend       -78.9 MB/min overall, -72.1 MB/min after loading (last 3/4)

between markers:
  start        -> loaded save   8985 -> 6813 MB  -140.9 MB/min
  loaded save  -> reload save   6813 -> 5955 MB  -72.4 MB/min
  reload save  -> end           5955 -> 5120 MB  -71.2 MB/min

verdict: free memory keeps falling after loading (-72.1 MB/min).
chart: /sdcard/Download/mesa-logs/memwatch-<date>.svg
```

Open the `.svg` chart in a browser. How to read it:

- **Drop at loading, then flat:** normal. The game loaded its assets.
- **Drops at a load and comes back when you leave:** normal streaming.
- **Steady downward slope that never recovers**, and that gets worse with each
  reload of the same save: **a leak**.
- **Swap used climbing** while available memory sits near the bottom: the phone
  is about to kill something. Stutter usually starts here.

### Step 3: find whose leak it is

Play with `DXVK_HUD=memory`. It shows how much GPU memory DXVK has
**allocated** and **used**.

| DXVK `memory` overlay | memwatch trend | Most likely |
|---|---|---|
| grows with the leak | falling | the game or DXVK keeps creating resources. Test another DXVK version. |
| flat | falling | below DXVK: **the driver**, Wine or box64. Do the A/B in step 4. |
| flat | flat, but the game still closes | not a leak: one large allocation fails. Check section 4 for `OUT_OF_*_MEMORY`. |

### Step 4: confirm a driver leak

1. Record the same 15-minute routine with the **current** and the **previous**
   driver build. If only one build leaks, the leak is in the driver.
2. Record with `DXVK_HUD=memory` visible. A screenshot at the start and at the
   end is enough.
3. Send both CSV files, both charts, and the driver logs (section 8). Say which
   action you repeated. The marker names say it if you used `mark`.

### Out-of-memory without a leak

If memory is simply too tight:

- close other apps, and avoid split-screen and floating windows while playing;
- lower texture quality in the game first. On this GPU, textures are the
  largest user of RAM;
- lower the render resolution in the launcher;
- give the Wine container less video memory if the launcher has that setting,
  so DXVK does not plan for more than the phone can spare.

## 6. Crashes, freezes and device lost

**Crash to the launcher, no message:** set
`PANVK_CRASH_LOG=/sdcard/Download/game_crash.txt` and let it happen again. The
end of that file tells whether Android closed the game for memory, the driver
crashed or something else did
([how to read it](PROFILING.md#5-crash-log)). Without it, first rule out memory (section 5). If
memory was fine, look at the last lines of the box64 log (`BOX64_SHOWSEGV=1`)
and the DXVK log. A segfault inside box64 with no Vulkan error is usually not
the driver.

**Freeze, picture stops, sound continues:** usually a GPU hang. Wait 10
seconds: the kernel resets the GPU and the game normally exits with
`VK_ERROR_DEVICE_LOST` in the DXVK log.

**Device lost or a reproducible GPU hang:** capture the failing GPU work. It is
slow, so only do this when the problem shows up within a few minutes:

| Variable | Effect |
|---|---|
| `PANVK_DEBUG=trace` | follow GPU submissions (the game becomes slow) |
| `PANVK_TRACE_ON_FAULT=1` | only write a dump for the submission that faulted or hung |
| `PANDECODE_DUMP_FILE=/sdcard/Download/mesa-logs/pandecode` | where the dump goes |

Then send the `pandecode.*` file with the driver and DXVK logs, and note where
in the game it happened.

**Same spot every time** (a cutscene, a level, an effect): say so in the report.
A fixed spot points to one draw, and that is much easier to fix than a random
hang.

## 7. Stutter and low FPS

Use `DXVK_HUD=fps,frametimes,memory,pipelines` (or `full`). For what the GPU
spends its time on, record a
[performance log](PROFILING.md#1-performance-log).

| What the HUD shows | Cause | What helps |
|---|---|---|
| spikes the first time an effect or area appears, then smooth | shaders being compiled | normal on first run. Later runs are smoother when the launcher keeps its shader cache, so do not clear it between runs |
| steady low FPS in one heavy scene | GPU-bound | lower resolution or effects; tell us the scene, as it feeds the optimization work |
| stutter getting worse over time | memory pressure (swap) | section 5 |
| FPS drops after a few minutes, phone hot | thermal throttling, also with the stock driver | a frame limit such as `PANVK_MAX_FPS=40`, or a cooler |
| pixelated smoke or effects | they were shaded at a reduced rate in builds before December 26, 2026 | a newer build, or `PANVK_EFFECT_RATE=1x1` |
| blurry distance | low resolution and upscaling | `PANVK_LOD_BIAS=-0.5` |

## 8. Sending a report

After reproducing the problem with logging on (section 2):

```sh
sh ~/PanVK-Mali/tools/collect.sh mygame /sdcard/Download/<driver package>.zip
```

`collect.sh` packs `/sdcard/Download/mesa-logs` (driver, DXVK, box64 logs,
memwatch recordings and charts) with the phone details and the driver's
checksum into `/sdcard/Download/panvk-report-<tag>-<date>.tar.gz`. It also
writes `errors-summary.txt`, which counts the error lines in all logs.

Clear the folder before the next session so old logs do not mix in:

```sh
rm -f /sdcard/Download/mesa-logs/*
```

Open an issue with the **Game or app problem** template and attach the archive,
plus a screenshot or short recording for anything visual.

## 9. Variable reference

| Variable | Layer | Use |
|---|---|---|
| `DXVK_HUD=devinfo,fps,frametimes,memory` | DXVK | on-screen driver name, FPS, frame pacing, GPU memory |
| `DXVK_LOG_LEVEL=info` / `debug` | DXVK | log detail |
| `DXVK_LOG_PATH=<folder>` | DXVK | where the DXVK logs go |
| `MESA_LOG_LEVEL=debug` | PanVK | more driver log detail |
| `MESA_LOG_FILE=<file>` | PanVK | one fixed log file instead of the folder |
| `PANVK_DEBUG=trace` + `PANVK_TRACE_ON_FAULT=1` | PanVK | dump only the GPU work that faulted (slow) |
| `PANDECODE_DUMP_FILE=<path>` | PanVK | where that dump goes |
| `PANVK_SAFE=all` / `sync`, `tiles`, `shaders`, `bc`, `mem` | PanVK | groups of optimizations off ([SWITCHES.md](SWITCHES.md)) |
| `PANVK_CRASH_LOG=<file>` | PanVK | why a game disappeared ([PROFILING.md](PROFILING.md#5-crash-log)) |
| `PANVK_PERF_LOG=<file>` | PanVK | performance log ([PROFILING.md](PROFILING.md#1-performance-log)) |
| `PANVK_AB=<option>` | PanVK | compare a setting while playing |
| `PANVK_MAX_FPS=<n>` | PanVK | frame limit |
| `PANVK_BC_EXACT=1` | PanVK | exact BC texture decode: rule out texture conversion when textures look wrong |
| `PANVK_DEBUG=noafbc` | PanVK | turn off framebuffer compression: rule it out for corruption |
| `BOX64_LOG=1` / `2` | box64 | log detail (`2` is slow) |
| `BOX64_SHOWSEGV=1` | box64 | report segfault locations |
| `BOX64_TRACE_FILE=<file>` | box64 | box64 output to a file (`%pid` allowed) |
| `WINEDEBUG=+seh,+loaddll` | Wine | exceptions and DLL loading |
