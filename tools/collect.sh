#!/data/data/com.termux/files/usr/bin/sh
# collect.sh: pack everything from a game session into one archive for a bug report.
#
#   sh collect.sh [tag] [driver.so]
#
# Takes everything in /sdcard/Download/mesa-logs (driver logs, DXVK logs, box64
# logs, memwatch recordings and charts) plus phone and driver details, and
# writes /sdcard/Download/panvk-report-<tag>-<date>.tar.gz.
# Give the path of the driver .so (or the driver .zip) you installed in the
# launcher as the second argument to include its checksum.

TAG=${1:-game}
DRV=$2
DIR=/sdcard/Download/mesa-logs
STAMP=$(date +%Y%m%d-%H%M%S)
WORK=$HOME/.panvk-report/$TAG-$STAMP
OUT=/sdcard/Download/panvk-report-$TAG-$STAMP.tar.gz
mkdir -p "$WORK"

[ -d "$DIR" ] || { echo "no $DIR: create it before playing (mkdir -p $DIR)"; exit 1; }

{
  echo "date:     $(date)"
  echo "device:   $(getprop ro.product.manufacturer 2>/dev/null) $(getprop ro.product.model 2>/dev/null) ($(getprop ro.board.platform 2>/dev/null))"
  echo "android:  $(getprop ro.build.version.release 2>/dev/null) / SDK $(getprop ro.build.version.sdk 2>/dev/null)"
  echo "kernel:   $(uname -r)"
  echo "RAM:      $(awk '/^MemTotal:/{printf "%d MB", $2/1024}' /proc/meminfo)"
  [ -n "$DRV" ] && echo "driver:   $(md5sum "$DRV" 2>/dev/null | cut -c1-32)  $(basename "$DRV")  $(stat -c %y "$DRV" 2>/dev/null)"
} > "$WORK/info.txt"

cp -r "$DIR" "$WORK/logs"
# Crash, performance and texture logs in /sdcard/Download, with the names that
# docs/PROFILING.md uses. Large ones are cut: their start and end tell the most.
for f in /sdcard/Download/*_crash.txt /sdcard/Download/*_perf.txt \
         /sdcard/Download/*_ab.txt /sdcard/Download/*_tex.txt; do
  [ -f "$f" ] || continue
  if [ "$(wc -c < "$f")" -gt 20000000 ]; then
    { head -c 5000000 "$f"; echo; echo "[cut]"; tail -c 15000000 "$f"; } > "$WORK/logs/$(basename "$f")"
  else
    cp "$f" "$WORK/logs/"
  fi
done
N=$(find "$WORK/logs" -type f | wc -l)
echo "files collected: $N" >> "$WORK/info.txt"

# One-line summary of the errors found, so the report is readable at a glance.
grep -rhiE "VK_ERROR|device lost|out of (device |host )?memory|allocation failed|err:|segfault|SIGSEGV|panic|fault" \
  "$WORK/logs" 2>/dev/null | sort | uniq -c | sort -rn | head -40 > "$WORK/errors-summary.txt"

tar -czf "$OUT" -C "$(dirname "$WORK")" "$(basename "$WORK")"
cat "$WORK/info.txt"
echo "top errors:"; head -8 "$WORK/errors-summary.txt"
echo "archive: $OUT"
echo "Start the next session clean with: rm -f $DIR/*"
