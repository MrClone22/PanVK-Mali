---
name: Game or app problem
about: A PC game (Wine + DXVK) that crashes, leaks memory, renders wrong or runs slowly on PanVK
title: "[game] "
labels: game
---

**Game**
- Name and version (Steam / GOG / other):
- Launcher and version (Winlator-style, panvklauncher, ...):
- Wine / Proton version:
- box64 version and preset:
- D3D version, and DXVK or vkd3d-proton version:

**Driver**
- Driver package (file name or date):
- Did it work on an earlier driver build? yes (which) / no / not tried

**With `PANVK_SAFE=all`** (docs/SWITCHES.md)
- [ ] Same problem
- [ ] Fixed. The group that fixes it (sync / tiles / shaders / bc / mem):
- [ ] Not tried

**What happens**
<!-- One or two sentences, and when: at start, after loading, after N minutes, in a specific place. -->
- [ ] Closes with no message
- [ ] Black screen / does not start
- [ ] Wrong visuals (attach a screenshot or short recording)
- [ ] Freeze / VK_ERROR_DEVICE_LOST
- [ ] Memory keeps growing / out of memory
- [ ] Stutter / low FPS

**Same spot every time?**
<!-- Level, cutscene, menu, effect. -->

**Attached** (see docs/TROUBLESHOOTING.md)
- [ ] `panvk-report-*.tar.gz` from `tools/collect.sh`
- [ ] `memreport.py` output and the chart (for memory problems)
- [ ] `DXVK_HUD=memory` screenshots at start and end (for memory problems)
- [ ] `PANVK_CRASH_LOG` file (for games that disappear, docs/PROFILING.md)
- [ ] `PANVK_PERF_LOG` file (for stutter and low FPS, docs/PROFILING.md)
- [ ] pandecode dump (for device lost, with `PANVK_TRACE_ON_FAULT=1`)

**Environment variables set in the launcher**
<!-- e.g. DXVK_HUD=devinfo,fps,memory DXVK_LOG_LEVEL=info -->
