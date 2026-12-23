"""地圖生成工具共用的俯視平面幾何（點為 (x, z)；+x 東、-z 北）。"""
import math


def sub(a, b): return (a[0] - b[0], a[1] - b[1])
def add(a, b): return (a[0] + b[0], a[1] + b[1])
def mul(a, k): return (a[0] * k, a[1] * k)
def length(a): return math.hypot(a[0], a[1])
def norm(a):
    n = length(a)
    return (a[0] / n, a[1] / n) if n > 1e-9 else (0.0, 0.0)
def right_of(d): return (-d[1], d[0])   # 行進方向右側（+x 東、-z 北）
def r2(p): return [round(p[0], 2), round(p[1], 2)]


def poly_len(pts) -> float:
    return sum(length(sub(pts[i + 1], pts[i])) for i in range(len(pts) - 1))


def cut(pts, s0: float, s1: float):
    """取多段線從起點算 s0 到 s1 公尺的部分。"""
    out, run = [], 0.0
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        seg = length(sub(b, a))
        if seg < 1e-9:
            continue
        lo, hi = max(s0, run), min(s1, run + seg)
        if hi > lo:
            pa = add(a, mul(sub(b, a), (lo - run) / seg))
            pb = add(a, mul(sub(b, a), (hi - run) / seg))
            if not out or length(sub(out[-1], pa)) > 1e-6:
                out.append(pa)
            out.append(pb)
        run += seg
    # 切點剛好在折點旁邊會留下幾公分的線段，之後往旁邊偏移時方向會反過來
    return [p for i, p in enumerate(out) if i in (0, len(out) - 1) or min(length(sub(p, out[0])), length(sub(p, out[-1]))) > 0.3]


def point_at(pts, s: float):
    """多段線上距起點 s 公尺的點與切線方向。"""
    run = 0.0
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        seg = length(sub(b, a))
        if run + seg >= s and seg > 1e-9:
            return add(a, mul(sub(b, a), (s - run) / seg)), norm(sub(b, a))
        run += seg
    return pts[-1], norm(sub(pts[-1], pts[-2]))


def offset(pts, d: float):
    """往行進方向右側偏移 d 公尺（負值往左），頂點用相鄰法向量平均。"""
    out = []
    for i, p in enumerate(pts):
        n1 = right_of(norm(sub(pts[i], pts[i - 1]))) if i > 0 else None
        n2 = right_of(norm(sub(pts[i + 1], pts[i]))) if i < len(pts) - 1 else None
        n = n1 if n2 is None else n2 if n1 is None else norm(add(n1, n2))
        out.append(add(p, mul(n, d)))
    return out


def smooth(u):
    """0～1 平滑過渡（兩端斜率為 0）。"""
    u = max(0.0, min(1.0, u))
    return u * u * (3 - 2 * u)


def ease(u, a=0.2):
    """0～1 的爬升曲線：頭尾各 a 段漸進、中間等坡度（最大坡度是平均的 1/(1-a) 倍）。"""
    u = max(0.0, min(1.0, u))
    v = 1 / (1 - a)
    if u < a:
        return v * u * u / (2 * a)
    if u > 1 - a:
        return 1 - v * (1 - u) ** 2 / (2 * a)
    return v * (u - a / 2)


def seg_dist(p, a, b):
    # 呼叫次數以百萬計，直接展開計算
    dx, dz, ex, ez = b[0] - a[0], b[1] - a[1], p[0] - a[0], p[1] - a[1]
    t = (ex * dx + ez * dz) / ((dx * dx + dz * dz) or 1.0)
    t = 0.0 if t < 0 else 1.0 if t > 1 else t
    return math.hypot(ex - dx * t, ez - dz * t)
