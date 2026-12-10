#!/usr/bin/env python3
"""memreport.py memwatch-<date>.csv

Summarises a memwatch.sh recording: how fast free memory goes down overall and
between markers, and draws a chart next to the CSV (memwatch-<date>.svg, open it
in a browser). Pure Python, no extra packages.

How to read it: a game that is not leaking settles after loading. Memory then
stays flat, or drops at a load and comes back. A leak shows as a steady
downward slope that does not recover, especially when the same action
(reloading a save, changing area) repeats.
"""
import csv, os, sys


def slope(pts):
    """Least-squares slope in MB per minute for [(t_seconds, mb)]."""
    if len(pts) < 3:
        return None
    n = len(pts)
    mt = sum(t for t, _ in pts) / n
    mv = sum(v for _, v in pts) / n
    d = sum((t - mt) ** 2 for t, _ in pts)
    if d == 0:
        return None
    return sum((t - mt) * (v - mv) for t, v in pts) / d * 60.0


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    path = sys.argv[1]
    rows = []
    with open(path) as f:
        for r in csv.DictReader(f):
            try:
                rows.append((int(r['time']), int(r['avail_mb']), int(r['swap_used_mb'] or 0),
                             r.get('gpu_kb') or ''))
            except (ValueError, KeyError):
                pass
    if len(rows) < 3:
        sys.exit('not enough samples in ' + path)
    t0 = rows[0][0]
    marks = []
    mp = os.path.join(os.path.dirname(path), 'memwatch-marks.txt')
    if os.path.exists(mp):
        for line in open(mp):
            ts, _, label = line.strip().partition(',')
            if ts.isdigit() and rows[0][0] <= int(ts) <= rows[-1][0]:
                marks.append((int(ts), label))

    avail = [(t, a) for t, a, _, _ in rows]
    dur = (rows[-1][0] - t0) / 60.0
    print('recording   %.1f min, %d samples' % (dur, len(rows)))
    print('available   start %d MB, end %d MB, lowest %d MB' %
          (avail[0][1], avail[-1][1], min(a for _, a in avail)))
    print('swap used   start %d MB, end %d MB' % (rows[0][2], rows[-1][2]))
    # Ignore the first quarter: loading the game is not a leak.
    settled = [p for p in avail if p[0] >= t0 + (rows[-1][0] - t0) / 4]
    s_all, s_set = slope(avail), slope(settled)
    print('trend       %+.1f MB/min overall, %+.1f MB/min after loading (last 3/4)' %
          (s_all or 0, s_set or 0))
    gpu = [(t, int(g)) for t, _, _, g in rows if g.isdigit()]
    if len(gpu) > 2:
        print('GPU counter start %d, end %d (units depend on the kernel)' % (gpu[0][1], gpu[-1][1]))

    if marks:
        print('\nbetween markers:')
        edges = [(t0, 'start')] + marks + [(rows[-1][0], 'end')]
        for (a, la), (b, lb) in zip(edges, edges[1:]):
            seg = [p for p in avail if a <= p[0] <= b]
            if len(seg) >= 2:
                s = slope(seg)
                print('  %-22s -> %-22s %6d -> %6d MB  %s' % (
                    la[:22], lb[:22], seg[0][1], seg[-1][1],
                    '%+.1f MB/min' % s if s is not None else ''))

    if s_set is not None and s_set < -5:
        print('\nverdict: free memory keeps falling after loading (%.1f MB/min).' % s_set)
        print('         Likely a leak. Compare with DXVK_HUD=memory (see the troubleshooting guide).')
    elif s_set is not None:
        print('\nverdict: no steady loss after loading.')

    # ---- chart
    W, H, L, R, T, B = 1000, 420, 70, 20, 40, 50
    ymax = max(a for _, a in avail)
    ymin = min(a for _, a in avail)
    pad = max(50, (ymax - ymin) * 0.1)
    ymax, ymin = ymax + pad, max(0, ymin - pad)
    span = max(1, rows[-1][0] - t0)
    X = lambda t: L + (t - t0) / span * (W - L - R)
    Y = lambda v: T + (ymax - v) / (ymax - ymin) * (H - T - B)
    o = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" font-family="sans-serif">' % (W, H),
         '<rect width="100%" height="100%" fill="#0d1117"/>',
         '<text x="%d" y="26" font-size="16" fill="#e6edf3">Available memory (MB) - %s</text>' %
         (L, os.path.basename(path))]
    for i in range(6):
        v = ymin + (ymax - ymin) * i / 5
        o.append('<line x1="%d" x2="%d" y1="%.1f" y2="%.1f" stroke="#30363d"/>' % (L, W - R, Y(v), Y(v)))
        o.append('<text x="%d" y="%.1f" font-size="12" fill="#8b949e" text-anchor="end">%d</text>' %
                 (L - 6, Y(v) + 4, v))
    for i in range(6):
        t = t0 + span * i / 5
        o.append('<text x="%.1f" y="%d" font-size="12" fill="#8b949e" text-anchor="middle">%.0f min</text>' %
                 (X(t), H - B + 18, (t - t0) / 60))
    for t, label in marks:
        o.append('<line x1="%.1f" x2="%.1f" y1="%d" y2="%d" stroke="#d29922" stroke-dasharray="4 3"/>' %
                 (X(t), X(t), T, H - B))
        o.append('<text x="%.1f" y="%d" font-size="11" fill="#d29922" transform="rotate(-90 %.1f %d)">%s</text>' %
                 (X(t) + 12, H - B - 4, X(t) + 12, H - B - 4,
                  label.replace('&', '&amp;').replace('<', '&lt;')[:40]))
    o.append('<polyline fill="none" stroke="#58a6ff" stroke-width="2" points="%s"/>' %
             ' '.join('%.1f,%.1f' % (X(t), Y(a)) for t, a in avail))
    o.append('</svg>')
    svg = os.path.splitext(path)[0] + '.svg'
    open(svg, 'w').write('\n'.join(o))
    print('\nchart: ' + svg)


if __name__ == '__main__':
    main()
