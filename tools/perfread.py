#!/usr/bin/env python3
"""perfread.py: what a PANVK_PERF_LOG says, in a table.

  python perfread.py /sdcard/Download/game_perf.txt           every 10 seconds
  python perfread.py /sdcard/Download/game_perf.txt 30        every 30 seconds

With PANVK_AB in the log, it also compares the two settings, block by block
in the same scene. Cycles are millions per frame.
"""
import collections, os, re, sys


def load(path):
    head, counters, queue = "", [], []
    with open(path, errors="replace") as f:
        for line in f:
            if line.startswith("# panvk"):
                # Wine starts several processes: the game is the last one
                head, counters, queue = line, [], []
            elif line[:2] == "G " and " us=" in line:
                d = {k: float(v) for k, v in
                     re.findall(r"(\w+)=(\d+)(?=\s|$)", line)}
                d["t"] = int(line.split()[1]) / 1e6
                if d.get("frames") and d.get("us") and d.get("F4"):
                    counters.append(d)
            elif line[:2] == "Q ":
                p = line.split()
                d = dict(x.split("=", 1) for x in p[2:] if "=" in x)
                d["t"] = int(p[1]) / 1e6
                queue.append(d)
    return head, counters, queue


def num(s):
    try:
        return int(s)
    except (TypeError, ValueError):
        return 0


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    step = float(sys.argv[2]) if len(sys.argv) > 2 else 10.0
    head, G, Q = load(sys.argv[1])
    settings = re.findall(r"(?:PANVK|PAN|KBASE)_\w+=\S+", head)
    build = re.search(r"build=(\w+)", head)
    print("driver build:", build.group(1) if build else "?")
    print("settings:    ", " ".join(settings) or "defaults")
    if not G:
        sys.exit("No counter lines (G): log too short, or PANVK_COUNTERS=0.")

    t0 = G[0]["t"]
    B = collections.defaultdict(collections.Counter)
    for d in G:
        b = B[int((d["t"] - t0) / step)]
        for k, v in d.items():
            b[k] += v
    for q in Q:
        b = B[int((q["t"] - t0) / step)] if q["t"] >= t0 else None
        if b is None:
            continue
        for k in ("draws", "passes", "bar"):
            b["q" + k] += num(q.get(k))

    print("\n    s   fps  MHz busy | cycles pixels vertex compute idle |"
          " k tris draws passes | read write MB")
    for k in sorted(B):
        b = B[k]
        n = b["frames"]
        if not n or not b["F4"]:
            continue
        print("%5d %5.1f %4.0f %3.0f%% | %6.1f %6.1f %6.1f %7.1f %4.1f |"
              " %6.0f %5.0f %6.0f | %4.0f %5.0f" % (
                  k * step, n / (b["us"] / 1e6), b["F4"] / b["us"],
                  100 * b["F6"] / b["F4"], b["F4"] / n / 1e6,
                  b["F48"] / n / 1e6, b["F64"] / n / 1e6, b["F32"] / n / 1e6,
                  (b["F4"] - b["F6"]) / n / 1e6, b["T6"] / n / 1e3,
                  b["qdraws"] / n, b["qpasses"] / n,
                  b["M32"] * 16 / n / 1e6, b["M47"] * 16 / n / 1e6))

    print("""
fps low, busy near 100%  the GPU is the limit: look at the biggest of
                         pixels, vertex and compute (they overlap, so they
                         can add up to more than cycles)
fps low, busy well below the CPU or a frame limit is
MHz falling over time    heat: compare only recordings with the same MHz""")

    if not any(d.get("ab") for d in G):
        return
    pairs = []
    for x, y in zip(G, G[1:]):
        if (x["ab"] == 0) == (y["ab"] == 0):
            continue
        a, b = (x, y) if x["ab"] == 0 else (y, x)
        ta, tb = a["T6"] / a["frames"], b["T6"] / b["frames"]
        if min(ta, tb) > 1e5 and abs(ta / tb - 1) < 0.05 and \
           min(a["frames"], b["frames"]) >= 8:
            pairs.append((a, b))
    names = re.search(r"PANVK_AB=(\S+)", head)
    names = names.group(1).split(",") if names else []
    print("\nPANVK_AB: against everything at its default,"
          " in the same scene")
    for v, name in enumerate(names, 1):
        p = [(a, b) for a, b in pairs if b["ab"] == v]
        if len(p) < 5:
            print("  %-8s only %d blocks to compare, play longer in one place"
                  % (name, len(p)))
            continue

        def med(key):
            r = sorted((b[key] / b["frames"]) / (a[key] / a["frames"])
                       for a, b in p if a.get(key))
            return "%+.1f%%" % (100 * (r[len(r) // 2] - 1)) if r else "?"
        print("  %-8s changed: frame time %s, GPU cycles %s (pixels %s,"
              " vertex %s), %d blocks" % (
                  name, med("us"), med("F4"), med("F48"), med("F64"), len(p)))


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        os._exit(0)
