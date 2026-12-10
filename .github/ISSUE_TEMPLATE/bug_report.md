---
name: Bug report
about: A CTS failure, GPU fault, or a game/app problem on the PanVK build
title: "[bug] "
labels: bug
---

**What happened**
<!-- One or two sentences. For rendering bugs, attach a screenshot. -->

**Where**
- [ ] dEQP-VK case(s): `dEQP-VK....`
- [ ] Game / app (name, version, launcher):
- [ ] DXVK version (if Wine):

**Build**
<!-- Paste the first lines of info.txt from capture.sh, or: -->
- Driver md5 (`md5sum ~/vk-mesa27/libvulkan_panfrost.so`):
- Last patch applied:
- Did it work on the previous build (`~/vk-old`)? yes / no / not tried

**Capture**
<!-- See docs/TROUBLESHOOTING.md. Attach what applies: -->
- [ ] `panvk-capture-*.tar.gz` from `tools/capture.sh`
- [ ] `/sdcard/Download/mesa-logs/*.log`
- [ ] DXVK log
- [ ] pandecode dump (GPU fault, with `PANVK_TRACE_ON_FAULT=1`)

**Environment variables set**
<!-- e.g. PANVK_BC_EXACT=1 -->
