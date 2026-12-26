# Performance logs, profiles and crash logs

What to record when a game is slow, stutters or disappears, and how to read
it. Everything runs on the phone, without root, adb or a PC. Files go to
`/sdcard/Download`; the launcher app needs permission to write there.

| Question | Use | Slows the game |
|---|---|---|
| Is the GPU or the CPU the limit? What takes the time? | [performance log](#1-performance-log) | no |
| Which setting is faster in this game? | [A/B test](#2-ab-test-while-playing) | no |
| How does it compare to another driver? | [gpu_compare](#3-comparing-with-another-driver) | no |
| Which render pass or shader is expensive? | [GPU profile](#4-gpu-profile) | yes, a lot |
| The game disappears without a message | [crash log](#5-crash-log) | no |
| Textures are black, missing or wrong | [texture check](#6-wrong-textures), [picture capture](#7-pictures-of-a-frame) | a little |

Turn everything off again when you are done.

## 1. Performance log

```
PANVK_PERF_LOG=/sdcard/Download/game_perf.txt
```

Play for two or three minutes in the scene in question, then close the game.
The driver adds to the file, so delete an old one first. It stops at 64 MB
(`PANVK_PERF_LOG_MB=200` for more).

```sh
python ~/PanVK-Mali/tools/perfread.py /sdcard/Download/game_perf.txt
```

```
    s   fps  MHz busy | cycles pixels vertex compute idle | k tris draws passes | read write MB
   20  53.3 1428  91% |   26.8   15.9    8.4     3.0  2.4 |   3757  2024     80 |  123   109
  100  32.3 1315  90% |   40.7   24.4   12.8     4.3  3.9 |   4483  4165    190 |  142   126
```

Cycles are millions per frame, memory is MB per frame.

| What you see | What it means |
|---|---|
| busy near 90 to 100 %, low fps | the **GPU** is the limit. The biggest of pixels, vertex and compute is what to reduce |
| pixels are most of it | resolution, effects, shadows and post-processing |
| vertex is high | view distance, foliage, shadow quality |
| busy well below 80 %, low fps | the **CPU** (box64, Wine, the game) or a frame limit. Graphics settings won't help |
| MHz falls after a few minutes | heat. Only compare recordings with the same MHz |

<details>
<summary>Lines in the file</summary>

| Line | Meaning |
|---|---|
| `#` | process, build ID of the driver, and the settings it ran with |
| `A` | engine and application: DXVK, vkd3d, version |
| `G` | hardware counters, for each second: `F` front end, `T` tiler, `M` memory, `S` shader cores |
| `Q` | a submission: draws, passes, barriers, waits, constant copies, CPU time to record it |
| `D` | when the GPU was done with it |
| `P` | a frame was presented |
| `S` | a shader was compiled: milliseconds, instructions, registers, spills |
| `M`, `C`, `T` | memory, CPU clocks, CPU time by thread |
| `K` | a shader that takes long to compile, or which barriers wait the most |
| `X` | a wait for another queue; with `status=`, a GPU error |

`# normal exit` at the end: the game closed by itself. If it is missing, the
process crashed or was killed.
</details>

## 2. A/B test while playing

Two recordings of a game are hard to compare: another view, a hotter phone. So
the driver can switch a setting on and off every 20 frames while you play:

```
PANVK_AB=dvs
PANVK_PERF_LOG=/sdcard/Download/game_ab.txt
```

Options: `dvs`, `tiles`, `hsr`, `shadow`, `overlap`, `effects`, `lights`,
`join` (D3D12), several with commas. One at a time gives the clearest answer.
Play three minutes in one area, then read it with `perfread.py`:

```
PANVK_AB: against everything at its default, in the same scene
  dvs      changed: frame time -1.2%, GPU cycles -1.2% (pixels +0.6%, vertex -3.4%), 62 blocks
```

`changed` is the opposite of the default: negative means that the other
setting is faster. Uneven frame times during the test are normal. The driver
also writes its own summary to `/sdcard/Download/panvk_ab.txt`
(`PANVK_AB_LOG=<file>` for another place).

## 3. Comparing with another driver

`gpu_compare.sh` reads the GPU's counters from Termux, so it works with the
stock driver too. It needs `pkg install clang python`.

```sh
bash ~/PanVK-Mali/tools/gpu_compare.sh mygame stock      # with the stock driver in the launcher
bash ~/PanVK-Mali/tools/gpu_compare.sh mygame panvk      # the same place, with PanVK
bash ~/PanVK-Mali/tools/gpu_compare.sh mygame compare stock panvk
```

Each recording waits 20 seconds and takes 2 minutes. Stand still in the same
place with the same view for the last minute. The comparison is per triangle
of the scene, and a `NOTE` warns when the scenes or the GPU's clock differed too
much to compare.

## 4. GPU profile

```
PANVK_PROF=/sdcard/Download/game_prof_%p.txt
```

`%p` becomes the process number, as Wine starts several. Every 2 seconds the
file gets the GPU time of each kind of render pass, dispatch and barrier, and
`game_prof_<number>.txt.draws.txt` the draws and shaders in each.

- Games run much slower with it: read the **shares**, not the fps.
- One or two minutes are enough.
- `PANVK_PROF_DETAIL=1` also times the parts of barriers (slower still).

## 5. Crash log

```
PANVK_CRASH_LOG=/sdcard/Download/game_crash.txt
```

It costs almost nothing, so it can stay on for as long as a game is unstable.

| Last lines | What happened |
|---|---|
| `M`, with little available memory or swap used up | Android closed the game to free memory. See [RAM](TROUBLESHOOTING.md#5-ram-leaks-and-out-of-memory) |
| `M`, with plenty of memory left | closed from outside, or by the game itself without cleaning up |
| `F` with `panvk+<number>` | **a crash in the driver.** Please report it: the lines below it say where |
| `F` somewhere else | Wine, box64 or the game. Earlier `F` lines are normal: Wine handles errors that way |
| `V` | an error the driver returned, such as `VK_ERROR_DEVICE_LOST` or out of memory |
| `# exit` | the game closed normally |

For a GPU hang or `VK_ERROR_DEVICE_LOST`, see
[section 6 of the troubleshooting guide](TROUBLESHOOTING.md#6-crashes-freezes-and-device-lost).

## 6. Wrong textures

```
PANVK_TEXWATCH=/sdcard/Download/game_tex.txt
```

A thread checks the textures in memory while you play and reports what is
wrong with them: `EMPTY`, `NOT LOADED`, `MOVE WRONG`, `OVERWRITTEN`, `CHANGED`,
`GONE`, `OVERLAP`. If textures look wrong and the file has none of these, the
data is right and reading it goes wrong: try `PANVK_SAFE=sync` and
`PANVK_SAFE=shaders`.

## 7. Pictures of a frame

```
PANVK_CAPTURE=/sdcard/Download/game_cap
```

Saves small pictures of what each render pass drew, two frames every 15
seconds, 6 times. The pass where the error first shows is what a report needs.
`PANVK_CAPTURE_EVERY` (seconds), `PANVK_CAPTURE_COUNT` and
`PANVK_CAPTURE_FRAMES` change that; `PANVK_CAPTURE_MB=128` is for games with
many passes. The game stutters while it captures.

## What to send

For a slow game: the performance log and where you were. For a crash: the
crash log. For wrong rendering: a screenshot, and which `PANVK_SAFE` group
fixes it ([SWITCHES](SWITCHES.md)). Then [open an issue](../../../issues/new/choose).
