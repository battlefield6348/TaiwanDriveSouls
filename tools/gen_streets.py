"""多段線與多邊形的共用幾何：平滑曲線、交點、點到線的距離。座標：+x 東、-z 北（公尺）。"""
import math

from geo import add, length, mul, sub

FARM_LW = 2.5                 # 鄉間小路每方向寬度（全寬約 5.3m，會車要慢）


def spline(p, closed=False, step=15.0):
    """通過控制點的平滑曲線（Catmull-Rom），約每 step 公尺一點。"""
    n, out = len(p), []
    at = (lambda i: p[i % n]) if closed else (lambda i: p[max(0, min(n - 1, i))])
    for i in range(n if closed else n - 1):
        a, b, c, d = at(i - 1), at(i), at(i + 1), at(i + 2)
        k = max(2, int(length(sub(c, b)) / step))
        for j in range(k):
            t = j / k
            out.append(tuple(0.5 * (2 * b[q] + (c[q] - a[q]) * t + (2 * a[q] - 5 * b[q] + 4 * c[q] - d[q]) * t * t
                                    + (3 * b[q] - a[q] - 3 * c[q] + d[q]) * t ** 3) for q in (0, 1)))
    return out + [tuple(map(float, p[0] if closed else p[-1]))]


def near_line(p, line):
    """點到多段線的距離。切街廓時會呼叫幾百萬段，所以直接展開計算。"""
    x, z = p
    best = 1e18
    ax, az = line[0]
    for bx, bz in line[1:]:
        dx, dz, ex, ez = bx - ax, bz - az, x - ax, z - az
        t = (ex * dx + ez * dz) / ((dx * dx + dz * dz) or 1.0)
        t = 0.0 if t < 0 else 1.0 if t > 1 else t
        ex, ez = ex - dx * t, ez - dz * t
        best = min(best, ex * ex + ez * ez)
        ax, az = bx, bz
    return math.sqrt(best)


def crossings(p, q):
    """兩條多段線的交點 [(p 上的里程, 點)]。"""
    out, run = [], 0.0
    for a, b in zip(p, p[1:]):
        r = sub(b, a)
        for c, d in zip(q, q[1:]):
            if max(a[0], b[0]) < min(c[0], d[0]) or max(c[0], d[0]) < min(a[0], b[0]) or \
                    max(a[1], b[1]) < min(c[1], d[1]) or max(c[1], d[1]) < min(a[1], b[1]):
                continue
            s = sub(d, c)
            den = r[0] * s[1] - r[1] * s[0]
            if abs(den) < 1e-9:
                continue
            w = sub(c, a)
            t, u = (w[0] * s[1] - w[1] * s[0]) / den, (w[0] * r[1] - w[1] * r[0]) / den
            if -1e-6 <= t <= 1 + 1e-6 and -1e-6 <= u <= 1 + 1e-6:
                at = run + t * length(r)
                if all(abs(at - s0) > 1.0 for s0, _ in out):   # 剛好交在折點上會算到兩次
                    out.append((at, add(a, mul(r, t))))
        run += length(r)
    return out


def area(f):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(f, f[1:] + f[:1])) / 2


def centroid(f):
    k = 6 * area(f)
    cr = [(a, b, a[0] * b[1] - b[0] * a[1]) for a, b in zip(f, f[1:] + f[:1])]
    return (sum((a[0] + b[0]) * c for a, b, c in cr) / k, sum((a[1] + b[1]) * c for a, b, c in cr) / k)


def inside(p, poly):
    hit = False
    for a, b in zip(poly, poly[1:] + poly[:1]):
        if (a[1] > p[1]) != (b[1] > p[1]) and p[0] < a[0] + (p[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1]):
            hit = not hit
    return hit


def key(p):
    return round(p[0], 1), round(p[1], 1)
