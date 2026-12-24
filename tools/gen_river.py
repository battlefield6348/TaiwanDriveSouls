"""河道：從山區往西南流過市區。山區的溪谷由 gen_country.py 的地形往下切；平地的河面低於地面，
兩側是斜的護岸，岸邊有擋車的矮牆。道路跨過河面的那一段就是橋（路面與平地同高）。"""
import math
from collections import defaultdict

import gen_streets
from geo import add, cut, length, mul, norm, offset, point_at, poly_len, r2, right_of, sub

FLAT_Y = -4.0                              # 平地的河面高度
BANK = 6.0                                 # 護岸（斜面）的水平寬度
EDGE = gen_streets.RIVER_W + BANK          # 平地河岸線離河中心線
WALK = 2.6                                 # 市區橋兩側的人行道寬
SLOPE = 1.1                                # 溪谷兩側的坡度


def attach(net):
    """幫 net 加上 water（各條河的 [點, 河面高度, 水面半寬]）與 valley(p)。"""
    river, stream = net.river, net.stream
    run, s = [0.0], 0.0
    for a, b in zip(river, river[1:]):
        s += length(sub(b, a))
        run.append(s)
    near = lambda line, p: min(range(len(line)), key=lambda i: length(sub(line[i], p)))
    s_join, s_foot = run[near(river, stream[-1])], run[near(river, (gen_streets.FOOT, -590))]
    keys = [(0, 52.0), (s_join, 24.0), (s_foot - 110, 1.0), (s_foot - 50, FLAT_Y), (s + 1, FLAT_Y)]

    def lerp(keys, s):
        (s0, y0), (s1, y1) = next((a, b) for a, b in zip(keys, keys[1:]) if s <= b[0])
        return y0 + (y1 - y0) * (s - s0) / (s1 - s0)
    wide = lambda s: 8.0 + (gen_streets.RIVER_W - 8.0) * max(0.0, min(1.0, (s - s_join) / (s_foot - 100 - s_join)))
    main = [(p, lerp(keys, s), wide(s)) for p, s in zip(river, run)]
    n = len(stream) - 1
    cross = near(stream, (1246, -1209))
    side = [(p, lerp([(0, 60.0), (cross, 50.0), (n + 1, 24.0)], i), 4.5) for i, p in enumerate(stream)]
    net.water = [main, side]
    grid = defaultdict(list)
    for line in net.water:
        for a, b in zip(line, line[1:]):
            x0, x1 = sorted((a[0][0], b[0][0]))
            z0, z1 = sorted((a[0][1], b[0][1]))
            for i in range(int(x0 - 110) // 50, int(x1 + 110) // 50 + 1):
                for j in range(int(z0 - 110) // 50, int(z1 + 110) // 50 + 1):
                    grid[i, j].append((*a, *b))

    def valley(p):
        """溪谷的地面最高能到哪裡：河床往兩側以 SLOPE 上升；離河 110m 以上不受影響。"""
        best = 1e9
        for a, ya, wa, b, yb, wb in grid.get((int(p[0] // 50), int(p[1] // 50)), ()):
            ab = sub(b, a)
            t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / (ab[0] ** 2 + ab[1] ** 2)))
            d = length(sub(p, add(a, mul(ab, t))))
            best = min(best, ya + (yb - ya) * t - 1.0 + max(0.0, d - (wa + (wb - wa) * t)) * SLOPE)
        return best
    net.valley = valley


def build(m, edges, net, paved):
    m["river"] = [{"pts": [[*r2(p), round(y, 2)] for p, y, _ in line], "w": [round(w, 1) for *_, w in line]} for line in net.water]
    flat = [p for p, y, _ in net.water[0] if y <= FLAT_Y]
    # 平地的橋：道路在河岸線之間的那一段
    spans = []   # (中心線, 左半寬, 右半寬, 橋欄離橫向道路至少多遠)
    for e, r in zip(edges, m["roads"]):
        if e["kind"] == "mountain":
            continue
        pts = [tuple(p) for p in r["pts"]]
        L, run = poly_len(pts), None
        if min(gen_streets.near_line(p, flat) for p in pts) > EDGE + 20:
            continue
        for k in range(int(L) + 2):
            over = k <= L and gen_streets.near_line(point_at(pts, k)[0], flat) < EDGE + 0.5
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
    for seg, wl, wr, gap in spans:   # 橋頭緊接路口時，橋欄不伸進橫向道路
        for side in (-wl, wr):
            wall(offset(seg, side), lambda p: any(paved.dist_in(add(p, q)) > 0 for q in ((0, 0), (gap, 0), (-gap, 0), (0, gap), (0, -gap))))
    for side in (-1, 1):
        wall(offset(flat, side * (EDGE + 0.4)), lambda p: any(gen_streets.near_line(p, seg) < max(wl, wr) + 0.1 for seg, wl, wr, _ in spans))
    # 橋上沒有水溝也不種樹：路緣在河岸線切開
    curbs = []
    for c in m["curbs"]:
        pts = [tuple(p[:2]) for p in c["pts"]]
        if c.get("corner") or c.get("island") or len(c["pts"][0]) > 2 or min(gen_streets.near_line(p, flat) for p in pts) > EDGE + 90:
            curbs.append(c)
            continue
        L = poly_len(pts)
        n = max(1, math.ceil(L))
        over = [gen_streets.near_line(point_at(pts, L * k / n)[0], flat) < EDGE + 0.5 for k in range(n + 1)]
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
        if gen_streets.near_line(p["pos"][:2], flat) < EDGE + 2:
            p["base"] = FLAT_Y - 1.0
