#!/bin/sh
# capture.sh: run dEQP-VK cases on the PanVK build and pack everything needed
# to look at a failure into one archive in /sdcard/Download.
#
#   sh capture.sh '<deqp case pattern>' [tag]
#   sh capture.sh 'dEQP-VK.dynamic_state.monolithic.vp_state.viewport_array*' vp
#
# Extra environment variables are passed through, e.g.
#   PANVK_BC_EXACT=1 sh capture.sh 'dEQP-VK.texture.compressed.bc7*' bc7
#
# Output: /sdcard/Download/panvk-capture-<tag>-<date>.tar.gz containing
#   cases.qpa   full log, with result/reference images and shader sources
#   fails.txt   one line per non-passing case (qpa_fails.py)
#   info.txt    device, kernel, driver checksum, Mesa commit, PANVK_* settings
#   stdout.txt  deqp-vk console output (crash messages end up here)
#   mesa-logs/  driver logs written during the run, if any

PAT=$1
TAG=${2:-capture}
[ -z "$PAT" ] && { sed -n '2,18p' "$0"; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)
ICD_DIR=${ICD_DIR:-$HOME/vk-mesa27}
MESA=${MESA:-$HOME/mesa/mesa-27.0-upstream}
STAMP=$(date +%Y%m%d-%H%M%S)
WORK=$HOME/.panvk-capture/$TAG-$STAMP
OUT=/sdcard/Download/panvk-capture-$TAG-$STAMP.tar.gz
mkdir -p "$WORK" /sdcard/Download/mesa-logs

# Driver logs: with this folder present the driver writes
# <process>-<pid>.log into it (no adb/logcat needed). Start clean.
MARK=$WORK/.start; : > "$MARK"

{
  echo "date:    $(date)"
  echo "pattern: $PAT"
  echo "device:  $(getprop ro.product.manufacturer 2>/dev/null) $(getprop ro.product.model 2>/dev/null) ($(getprop ro.board.platform 2>/dev/null))"
  echo "android: $(getprop ro.build.version.release 2>/dev/null) / SDK $(getprop ro.build.version.sdk 2>/dev/null)"
  echo "kernel:  $(uname -r)"
  echo "driver:  $(md5sum "$ICD_DIR/libvulkan_panfrost.so" 2>/dev/null | cut -c1-32)  $(stat -c %y "$ICD_DIR/libvulkan_panfrost.so" 2>/dev/null)"
  echo "mesa:    $(git -C "$MESA" log -1 --format='%h %s' 2>/dev/null)"
  echo "local changes: $(git -C "$MESA" status --porcelain 2>/dev/null | wc -l) files"
  echo "env:"
  env | grep -E '^(PANVK_|MESA_|PAN_|NIR_)' | sort | sed 's/^/  /'
} > "$WORK/info.txt"

cd "$HOME" || exit 1
LD_LIBRARY_PATH=$HOME/mesa/deqp-termux-loader \
VK_ICD_FILENAMES=$ICD_DIR/panvk_icd.json \
  ./deqp-vk --deqp-archive-dir="$HOME/deqp-run" --deqp-case="$PAT" \
            --deqp-log-filename="$WORK/cases.qpa" > "$WORK/stdout.txt" 2>&1
echo "exit code: $?" >> "$WORK/info.txt"

python "$HERE/qpa_fails.py" "$WORK/cases.qpa" > "$WORK/fails.txt" 2>&1

# Last case that started without finishing = crash or hang.
awk '/^#beginTestCaseResult/{n=$2; o=1} /^#endTestCaseResult/{o=0}
     END{if (o) print "UNFINISHED (crash/hang): " n}' "$WORK/cases.qpa" >> "$WORK/fails.txt"

mkdir -p "$WORK/mesa-logs"
find /sdcard/Download/mesa-logs -type f -newer "$MARK" -exec cp {} "$WORK/mesa-logs/" \; 2>/dev/null

P=$(grep -c 'StatusCode="Pass"' "$WORK/cases.qpa" 2>/dev/null)
F=$(grep -c 'StatusCode="Fail"' "$WORK/cases.qpa" 2>/dev/null)
N=$(grep -c 'StatusCode="NotSupported"' "$WORK/cases.qpa" 2>/dev/null)
echo "pass=$P fail=$F notsup=$N" | tee -a "$WORK/info.txt"
tail -3 "$WORK/fails.txt"

tar -czf "$OUT" -C "$(dirname "$WORK")" "$(basename "$WORK")"
echo "archive: $OUT"
