#!/data/data/com.termux/files/usr/bin/bash
# Records what the GPU does in a game, and compares two recordings: stock
# driver and ours, dx11 and dx12, two settings... Works with any driver, slows
# nothing down.
#
#   bash ~/PanVK-Mali/tools/gpu_compare.sh sz dx11
#   bash ~/PanVK-Mali/tools/gpu_compare.sh sz dx12
#   bash ~/PanVK-Mali/tools/gpu_compare.sh sz compare dx11 dx12
#
# The first two record, each on its own, whenever you like. A recording waits
# 20 seconds and then takes 2 minutes: be in the same scene of the game for
# at least the last minute, with the same view and settings.
#   TIME=60 bash ...  records another number of seconds
# Results: /sdcard/Download/gpu_<game>_<name>.txt, gpu_<game>_compare.txt
DIR=${DIR:-/sdcard/Download}
GAME=${1:?which game? e.g. sz} WHO=${2:?a name for the recording, or compare}
case "$GAME$WHO$3$4" in *[!A-Za-z0-9_-]*) echo "only letters and digits in the names"; exit 1 ;; esac

if [ "$WHO" != compare ]; then
   HERE=$(cd "$(dirname "$0")" && pwd)
   BIN=$(mktemp -d)/gpu_compare
   clang -O1 -o "$BIN" "$HERE/gpu_compare.c" || { echo "did not compile"; exit 1; }
   OUT="$DIR/gpu_${GAME}_$WHO.txt"
   T=${TIME:-120}
   command -v termux-wake-lock > /dev/null && termux-wake-lock
   echo "Recording '$WHO'. Switch to the game: it starts in ${WAIT:-20} seconds and takes $T."
   sleep "${WAIT:-20}"
   { echo "# $GAME $WHO $(date '+%F %T')"; "$BIN" "$T" "${MS:-1000}"; } > "$OUT" 2> "$OUT.err"
   [ -s "$OUT.err" ] && cat "$OUT.err"
   rm -f "$OUT.err"
   rm -r "$(dirname "$BIN")"
   echo "saved: $OUT"
   A=$OUT B=$OUT N1=$WHO N2=$WHO
else
   N1=${3:?compare what? e.g. compare dx11 dx12} N2=${4:?compare with what?}
   A="$DIR/gpu_${GAME}_$N1.txt" B="$DIR/gpu_${GAME}_$N2.txt"
   for f in "$A" "$B"; do [ -s "$f" ] || { echo "no $f: record it first"; exit 1; }; done
fi
REP="$DIR/gpu_${GAME}_compare.txt"
[ "$WHO" = compare ] || REP=/dev/null
python3 - "$A" "$B" "$N1" "$N2" <<'PY' | tee "$REP"
import re, sys
def load(p):
    rows = []
    for l in open(p, errors="replace"):
        if l.startswith("C "):
            rows.append({k: float(v) for k, v in re.findall(r"(\w+)=([\d.]+)", l)})
    rows = [r for r in rows if r.get("T6") and r.get("F4")]
    if not rows:
        sys.exit("no GPU work in " + p)
    # Only the seconds with the game in the foreground: near the busiest ones
    rate = lambda r: r["T6"] / r["ms"]
    top = sorted(map(rate, rows))[-max(1, len(rows) // 5)]
    keep = [r for r in rows if rate(r) > top * 0.6]
    # The shader cores have a clock of their own, which nothing reports. It
    # shows in how busy they get while pixels are drawn. If it changed on the
    # way, use the longer part.
    clk = lambda r: r.get("S4", 0) / 12 / r["F48"] if r.get("F48") else 0
    c = sorted(map(clk, keep))
    if c[-1] > c[0] * 1.2:
        mid = (c[0] + c[-1]) / 2
        lo, hi = [r for r in keep if clk(r) < mid], [r for r in keep if clk(r) >= mid]
        keep = lo if len(lo) >= len(hi) else hi
    s = {}
    for r in keep:
        for k, v in r.items():
            s[k] = s.get(k, 0) + v
    return s, len(keep), len(rows)
(a, na, ta), (b, nb, tb) = load(sys.argv[1]), load(sys.argv[2])
if sys.argv[1] == sys.argv[2]:
    print("%d of %d seconds show the game steadily: %s" %
          (na, ta, "good" if na >= 20 else "too few, record it again in the game itself"))
    print("%.0f M triangles/s, GPU %.0f MHz, %.0f%% of the time busy" %
          (a["T6"] / a["ms"] / 1e3, a["F4"] / a["ms"] / 1e3, 100 * a.get("F6", 0) / a["F4"]))
    sys.exit()
na1, nb1 = sys.argv[3], sys.argv[4]
for n, k in ((na1, na), (nb1, nb)):
    if k < 20:
        print("NOTE: only %d steady seconds of the game in '%s', record it again\n" % (k, n))
if any(abs(a.get(k, 0) / a["T6"] - b.get(k, 0) / b["T6"]) > 0.06 for k in ("T9", "T13")):
    print("NOTE: the triangles are not the same kind: probably two different scenes\n")
g = lambda s, ks: sum(s.get(k, 0) for k in ks.split("+"))
print("%s\n%s" % (open(sys.argv[1]).readline().strip(), open(sys.argv[2]).readline().strip()))
print("seconds used: %s %d of %d, %s %d of %d" % (na1, na, ta, nb1, nb, tb))
print("\n%-44s %9s %9s  %s/%s" % ("", na1[:9], nb1[:9], nb1, na1))
def row(name, x, y, f="%9.2f"):
    print(("%-44s " + f + " " + f + "  %s") % (name, x, y, "%.2fx" % (y / x) if x else "-"))
row("triangles per second, millions (= speed)", a["T6"] / a["ms"] / 1e3, b["T6"] / b["ms"] / 1e3)
row("GPU clock while busy, MHz", a["F4"] / a["ms"] / 1e3, b["F4"] / b["ms"] / 1e3)
busy = lambda s: 100 * s.get("S4", 0) / 12 / s["F48"] if s.get("F48") else 0
row("shader cores busy during pixel work, %", busy(a), busy(b))
if busy(a) and busy(b) and not 0.83 < busy(b) / busy(a) < 1.2:
    print("  NOTE: the hidden shader clock probably differed, one run was slowed\n"
          "  down by heat or power. Repeat the faster one now, or let both cool.")
print("\nfor each triangle of the scene (less is better):")
for s in (a, b):
    s["IDLE"] = max(0, s["F4"] - s.get("F6", 0))
for name, ks in [
    ("GPU cycles", "F4"), ("  vertex + tiler", "F64"), ("  pixels", "F48"), ("  compute", "F32"),
    ("  nothing running", "IDLE"),
    ("vertex: position groups", "T21"), ("vertex: varying groups", "T36"),
    ("triangles left after culling", "T11"),
    ("pixels: quads rasterized", "S11"), ("pixels: groups shaded", "S9"),
    ("pixels: of those in the prepass", "S104"), ("pixels: tiles", "S18"),
    ("pixels: quads killed early by depth", "S14"), ("pixels: quads tested late", "S15"),
    ("shader: engine cycles", "S26"), ("shader: arithmetic instructions", "S27+S28+S29"),
    ("shader: waits for textures", "S112"), ("shader: waits for buffers", "S116"),
    ("shader: waits for attributes", "S117"), ("shader: waits for varyings", "S113"),
    ("textures: quads", "S43"), ("textures: filter cycles", "S39"),
    ("textures: cycles waiting for memory", "S38"),
    ("textures: data from the cache", "S58"), ("textures: data from memory", "S59"),
    ("buffers: reads", "S44+S45"), ("buffers: writes", "S46+S47"),
    ("varyings read", "S50+S51"), ("tiles written out", "S62"),
    ("all memory reads", "M32"), ("all memory writes", "M47"),
    ("cache flushes, per 1000", "F13"), ("fragment jobs, per 1000", "F49"),
    ("compute jobs, per 1000", "F33"), ("draws, per 1000", "F65")]:
    x, y = g(a, ks) / a["T6"], g(b, ks) / b["T6"]
    if name.endswith("1000"):
        x, y = x * 1000, y * 1000
    if x or y:
        row(name, x, y, "%9.3f")
PY
[ "$WHO" = compare ] && echo "saved: $REP"
exit 0
