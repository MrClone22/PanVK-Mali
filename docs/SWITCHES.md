# Switches: turning optimizations off

Every optimization in the driver can be turned off with an environment
variable, without a new build. Set them in the launcher's **environment
variables** for the container or game, one per line, and restart the game.

- [Something looks wrong: find the cause in a few runs](#something-looks-wrong-find-the-cause-in-a-few-runs)
- [Image quality](#image-quality)
- [Speed and frame rate](#speed-and-frame-rate)
- [One optimization at a time](#one-optimization-at-a-time)
- [Textures](#textures)

## Something looks wrong: find the cause in a few runs

`PANVK_SAFE` turns off a whole group at once:

| Set | Turns off | Try it for |
|---|---|---|
| `PANVK_SAFE=all` | everything below | first run: is it an optimization at all? |
| `PANVK_SAFE=sync` | skipped and delayed waits, joined passes, batched copies | flicker, things missing for a frame, shadows that jump |
| `PANVK_SAFE=tiles` | framebuffer compression, hidden surface removal | blocks, garbage at edges, wrong colours |
| `PANVK_SAFE=shaders` | compiler and constant shortcuts | wrong lighting, exploding or missing objects |
| `PANVK_SAFE=bc` | texture conversion shortcuts | wrong, black or blurry textures (**needs much more memory**: heavy games may close) |
| `PANVK_SAFE=mem` | system cache for GPU memory | random garbage, crashes |

1. Run with `PANVK_SAFE=all`. Still wrong? Then it isn't an optimization:
   report it with logs ([TROUBLESHOOTING](TROUBLESHOOTING.md)).
2. Fixed? Try the groups one by one, e.g. `PANVK_SAFE=sync`.
3. The group that fixes it is what the report needs. If you like, narrow it
   down with the single switches below.

Groups can be combined (`PANVK_SAFE=sync,shaders`). A variable you set yourself
keeps your value. **Remove `PANVK_SAFE` afterwards**: games run much slower
with it.

## Image quality

| Variable | Default | What it does |
|---|---|---|
| `PANVK_EFFECT_RATE=2x2` | `1x1` | smoke, particles and other see-through effects at a quarter of the resolution (`1x2`, `2x1`: half). Up to 1 % faster in the games tested, but effects look pixelated. **In R2 the default is still `2x2` for DX11 and DX12 games: set `1x1` there** |
| `PANVK_LOD_BIAS=-0.5` | `0` | sharper distant textures. `-0.3` to `-0.7` is reasonable; lower values flicker in motion and cost memory bandwidth |
| `PANVK_BC_EXACT=1` | `0` | exact texture decoding instead of conversion: **needs much more memory** |

## Speed and frame rate

| Variable | Default | What it does |
|---|---|---|
| `PANVK_MAX_FPS=40` | off | frame limit. Steady 40 looks better than 35 to 60, and the phone stays cooler |
| `PANVK_MEM_GROUP=0` | `6` on the Dimensity 9400 | GPU memory without the system level cache |
| `PANVK_DVS=1` | `0` | deferred vertex shading: 0 to 1 % in the games tested so far |
| `PANVK_TILER_HEAP=<first>,<most>` | automatic | memory for geometry, in chunks. Only for testing |
| `PANVK_THREAD_RULES=0` | on | leaves thread priorities to the game and Android |

## One optimization at a time

Set the variable to `0` to turn it off.

| Variable | Group | What it does |
|---|---|---|
| `PANVK_UBO_PUSH` | shaders | copies constants into the shader core before a draw, so that shaders don't load them from memory |
| `PANVK_CBV_PUSH` | shaders | the same for D3D12 root constant buffers |
| `PANVK_UBO_BATCH` | sync | one job makes those copies for all draws of a pass, instead of each draw on its own |
| `PANVK_JOIN_PASSES` | sync | D3D12: a render pass that vkd3d interrupts for a moment stays one pass |
| `PANVK_BARRIER_ELIDE` | sync | skips waits for work that is already done |
| `PANVK_LAZY_VT`, `PANVK_LAZY_CF` | sync | vertex and compute work waits for pixels only when it reads what they wrote |
| `PANVK_OVERLAP` | sync | vertices of the next pass run beside the pixels of this one |
| `PANVK_LIGHTS` | sync | light grid geometry shaders don't wait for pixels |
| `PANVK_XFER_TRACK`, `PANVK_FAST_UPDATE` | sync | cheaper buffer updates between draws |
| `PANVK_FAST_SUBMIT` | sync | fewer cache flushes and CPU wake-ups for each submission |
| `PANVK_XQUEUE_GPU_WAIT` | sync | queues wait for each other on the GPU, not on the CPU |
| `PANVK_HSR` | tiles | hidden surface removal, for the passes that win from it |
| `PANVK_DRAW_BBOX` | tiles | only processes the part of the screen that was drawn to |
| `PANVK_TILE_MEM=half` | tiles | smaller tiles for passes with many render targets |
| `PANVK_SSBO_MERGE` | shaders | combines loads from structured buffers |
| `PAN_LESS_SPILL`, `PAN_GROUP_SCHED` | shaders | keep heavy shaders in registers instead of memory |
| `PANVK_TESS_CACHE`, `PANVK_POLY_BATCH` | | tessellation patterns are reused; tessellation and geometry shaders run in batches |
| `PANVK_ASYNC_QUEUE` | | the separate compute and upload queue |

Shader settings are part of the shader cache's key, so nothing has to be
cleared after changing one. The first run compiles the shaders again.

## Textures

| Variable | What it does |
|---|---|
| `PANVK_BC_ETC=0` | BC1 to ASTC instead of ETC2 |
| `PANVK_BC_EAC=0` | BC4 and BC5 (normal maps) uncompressed instead of EAC |
| `PANVK_BC_DROP_RAW=0` | keeps the original blocks as well (more memory) |
| `PANVK_DEBUG=noafbc` | no framebuffer compression |
