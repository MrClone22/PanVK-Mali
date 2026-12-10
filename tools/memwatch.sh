#!/data/data/com.termux/files/usr/bin/sh
# memwatch.sh: record system memory while a game runs, to spot RAM leaks.
#
#   sh memwatch.sh [interval_seconds]     start recording (default 5 s), Ctrl-C to stop
#   sh memwatch.sh mark "loaded save 2"   add a marker (run from a second Termux session)
#
# Without root or adb, Termux cannot see the launcher's own processes, but
# /proc/meminfo shows the whole phone. On the G925 the GPU has no memory of its
# own: textures and buffers come out of the same RAM, so a driver leak shows up
# here too.
#
# Output (in /sdcard/Download/mesa-logs):
#   memwatch-<date>.csv     time, MemAvailable, Cached, swap used, ... in MB
#   memwatch-marks.txt      markers added with "mark"
# Then: python memreport.py /sdcard/Download/mesa-logs/memwatch-<date>.csv

DIR=/sdcard/Download/mesa-logs
mkdir -p "$DIR"

if [ "$1" = "mark" ]; then
  shift
  echo "$(date +%s),$*" >> "$DIR/memwatch-marks.txt"
  echo "marked: $*"
  exit 0
fi

INT=${1:-5}
OUT=$DIR/memwatch-$(date +%Y%m%d-%H%M%S).csv

[ -r /proc/meminfo ] || { echo "/proc/meminfo is not readable on this phone"; exit 1; }

# GPU memory counters: only some kernels let a normal app read them.
GPUF=""
for f in /proc/mtk_mali/gpu_memory /sys/kernel/debug/mali0/gpu_memory \
         /sys/class/misc/mali0/device/total_gpu_mem; do
  [ -r "$f" ] && cat "$f" > /dev/null 2>&1 && { GPUF=$f; break; }
done

# Keep Termux running while the launcher is in the foreground.
command -v termux-wake-lock > /dev/null && termux-wake-lock

echo "time,avail_mb,free_mb,cached_mb,swap_used_mb,gpu_kb" > "$OUT"
echo "recording every ${INT}s to $OUT"
[ -n "$GPUF" ] && echo "GPU counter: $GPUF" || echo "GPU counter: none readable (system RAM only)"
echo "start the game now; Ctrl-C here to stop"

trap 'command -v termux-wake-unlock > /dev/null && termux-wake-unlock; echo; echo "saved $OUT"; exit 0' INT TERM

while :; do
  T=$(date +%s)
  M=$(awk '/^MemAvailable:/{a=$2} /^MemFree:/{f=$2} /^Cached:/{c=$2}
           /^SwapTotal:/{st=$2} /^SwapFree:/{sf=$2}
           END{printf "%d,%d,%d,%d", a/1024, f/1024, c/1024, (st-sf)/1024}' /proc/meminfo)
  G=""
  # First number in the file (the per-device total on mtk/kbase kernels), in pages or kB
  # depending on the kernel; only its trend matters.
  [ -n "$GPUF" ] && G=$(grep -o '[0-9][0-9]*' "$GPUF" 2>/dev/null | head -1)
  echo "$T,$M,$G" >> "$OUT"
  A=${M%%,*}
  printf "\r%s  available %6s MB   " "$(date +%H:%M:%S)" "$A"
  sleep "$INT"
done
