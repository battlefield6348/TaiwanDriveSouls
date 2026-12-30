"""平地的河：河面低於地面，兩側是斜的護岸，岸邊有擋車的矮牆。道路跨過河面的那一段就是橋（路面與平地同高）。"""
import math

import gen_streets
from geo import add, cut, offset, point_at, poly_len, r2

FLAT_Y = -4.0                              # 河面高度
BANK = 6.0                                 # 護岸（斜面）的水平寬度
WALK = 2.6                                 # 市區橋兩側的人行道寬


class Rivers:
    """lines：[(中心線（上游在前）, 水面半寬)]。"""

    def __init__(self, lines):
        self.lines = [(line, w, min(p[0] for p in line), min(p[1] for p in line), max(p[0] for p in line), max(p[1] for p in line)) for line, w in lines]

    def gap(self, p):
        """p 離最近的水邊多遠（在水面上是負的）；150m 以外一律回傳 150。"""
        best = 150.0
        for line, w, x0, z0, x1, z1 in self.lines:
            if x0 - 200 < p[0] < x1 + 200 and z0 - 200 < p[1] < z1 + 200:
                best = min(best, gen_streets.near_line(p, line) - w)
        return best


def build(m, edges, rivers, paved, land):
    """land(p)：p 在不在陸地上（海裡不立矮牆）。"""
    m["river"] = []
    for line, w, *_ in rivers.lines:
        end = max(i for i, p in enumerate(line) if land(p)) + 3   # 出海後不遠就收尾
        m["river"].append({"pts": [[*r2(p), FLAT_Y] for p in line[:end]], "w": [w] * len(line[:end])})
    gap = rivers.gap
    far = lambda pts: all(gap(point_at(pts, s)[0]) > 40 for s in range(0, int(poly_len(pts)) + 20, 20))
    # 平地的橋：道路在河岸線之間的那一段
    spans = []   # (中心線, 左半寬, 右半寬, 橋欄離橫向道路至少多遠)
    for e, r in zip(edges, m["roads"]):
        if e["kind"] == "mountain":
            continue
        pts = [tuple(p) for p in r["pts"]]
        L, run = poly_len(pts), None
        if far(pts):
            continue
        for k in range(int(L) + 2):
            over = k <= L and gap(point_at(pts, k)[0]) < BANK + 0.5
            if over and run is None:
                run = k
            if not over and run is not None:
                walk = 0.45 if e["kind"] else WALK
                seg = cut(pts, max(0, run - 3), min(L, k + 3))
                m["bridges"].append({"pts": [r2(p) for p in seg], "wl": round(r["wl"] + walk, 2), "wr": round(r["wr"] + walk, 2), "walk": walk})
                spans.append((seg, r["wl"] + walk, r["wr"] + walk, min(1.0, walk - 0.1)))
                run = None
    # 橋欄與河岸矮牆
    flat3 = lambda pts: [[*r2(p), 0.0] for p in pts]

    def wall(line, blocked):
        """沿 line 立矮牆，blocked(p) 的地方斷開。"""
        L, keep = poly_len(line), []
        for k in range(int(L) + 2):
            p = point_at(line, k)[0] if k <= L else None
            if p and not blocked(p):
                keep.append(p)
                continue
            if len(keep) > 2:
                m["barriers"].append({"pts": flat3(keep[:-1:4] + [keep[-1]])})
            keep = []
    for seg, wl, wr, room in spans:   # 橋頭緊接路口時，橋欄不伸進橫向道路
        for side in (-wl, wr):
            wall(offset(seg, side), lambda p: any(paved.dist_in(add(p, q)) > 0 for q in ((0, 0), (room, 0), (-room, 0), (0, room), (0, -room))))
    shut = lambda p: not land(p) or gap(p) < BANK or any(gen_streets.near_line(p, seg) < max(wl, wr) + 0.1 for seg, wl, wr, _ in spans)
    for line, w, *_ in rivers.lines:
        sides = [offset(line, side * (w + BANK + 0.4)) for side in (-1, 1)]
        for side in sides:
            wall(side, shut)
        m["barriers"].append({"pts": flat3([side[0] for side in sides])})   # 上游的盡頭
    # 橋上沒有水溝也不種樹：路緣在河岸線切開
    curbs = []
    for c in m["curbs"]:
        pts = [tuple(p[:2]) for p in c["pts"]]
        if c.get("corner") or c.get("island") or len(c["pts"][0]) > 2 or far(pts):
            curbs.append(c)
            continue
        L = poly_len(pts)
        n = max(1, math.ceil(L))
        over = [gap(point_at(pts, L * k / n)[0]) < BANK + 0.5 for k in range(n + 1)]
        if not any(over):
            curbs.append(c)
            continue
        i = 0
        while i < n:
            j = i + 1
            while j < n and over[j] == over[i]:
                j += 1
            piece = {**c, "pts": [r2(p) for p in cut(pts, L * i / n, L * j / n)]}
            if not over[i]:
                curbs.append(piece)
            elif not c.get("kind"):
                curbs.append({**piece, "bridge": True})
            i = j
    m["curbs"] = curbs
    for p in m["piers"]:
        if gap(p["pos"][:2]) < BANK + 2:
            p["base"] = FLAT_Y - 1.0
