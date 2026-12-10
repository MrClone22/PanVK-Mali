#!/bin/sh
# BC-related CTS cases on the PanVK build in ~/vk-mesa27.
#   sh bc_cts.sh           both modes: default (lossy transcode) and PANVK_BC_EXACT=1
#   sh bc_cts.sh exact     only PANVK_BC_EXACT=1 (should be all Pass)
#   sh bc_cts.sh lossy     only the default transcode (BC cases Fail by design)
# Logs: /sdcard/Download/cts_bc/<mode>_<group>.qpa, summary in summary.txt.
cd "$HOME" || exit 1
export LD_LIBRARY_PATH="$HOME/mesa/deqp-termux-loader"
export VK_ICD_FILENAMES="$HOME/vk-mesa27/panvk_icd.json"
OUT=/sdcard/Download/cts_bc
mkdir -p "$OUT"

MODES=${1:-both}
[ "$MODES" = both ] && MODES="lossy exact"

# group-name pattern
GROUPS="
tex2d dEQP-VK.texture.compressed.bc*
tex3d dEQP-VK.texture.compressed_3D.bc*
view_mono dEQP-VK.pipeline.monolithic.image_view.*bc*
view_so dEQP-VK.pipeline.shader_object_unlinked_spirv.image_view.*bc*
view_fast dEQP-VK.pipeline.fast_linked_library.image_view.*bc*
hostcopy dEQP-VK.image.host_image_copy.*bc*
"

for MODE in $MODES; do
  if [ "$MODE" = exact ]; then export PANVK_BC_EXACT=1; else unset PANVK_BC_EXACT; fi
  echo "$GROUPS" | while read -r G P; do
    [ -z "$G" ] && continue
    Q="$OUT/${MODE}_$G.qpa"
    ./deqp-vk --deqp-archive-dir="$HOME/deqp-run" --deqp-case="$P" \
      --deqp-log-filename="$Q" > /dev/null 2>&1
    T=$(grep -c '<TestCaseResult' "$Q" 2>/dev/null)
    PA=$(grep -c 'StatusCode="Pass"' "$Q" 2>/dev/null)
    FA=$(grep -c 'StatusCode="Fail"' "$Q" 2>/dev/null)
    NS=$(grep -c 'StatusCode="NotSupported"' "$Q" 2>/dev/null)
    OT=$((T - PA - FA - NS))
    printf "%-6s %-10s cases=%-5s pass=%-5s fail=%-5s notsup=%-5s other=%s\n" \
      "$MODE" "$G" "$T" "$PA" "$FA" "$NS" "$OT"
  done
done | tee "$OUT/summary.txt"
echo "logs: $OUT"
