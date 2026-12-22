"""市區外圍：縣道（雙向各一車道）、鄉間小路（不劃線、會車寬度）、山路（連續彎與坡度），以及農田、地形與樹。"""
import math
from collections import Counter, defaultdict

from geo import add, cut, ease, length, mul, norm, offset, point_at, poly_len, r2, right_of, seg_dist, smooth, sub

COLS_W = [-1290.0, -1115.0, -945.0, -770.0]
COLS_E = [770.0, 945.0, 1115.0, 1290.0]
ROWS_N = [-1150.0, -960.0, -780.0]
NORTH_TO = 300.0       # 市區北側農地到這個 x 為止，再往東是山區
UNDER = -945.0         # 只有這一條南北向小路從高架橋下穿過
FARM_LW = 2.5          # 鄉間小路每方向寬度（全寬約 5.3m，會車要慢）
MOUNTAIN = [(380, -1150), (470, -1135), (560, -1155), (660, -1130), (770, -1150), (900, -1135), (935, -1095), (890, -1060),
            (780, -1075), (680, -1050), (570, -1070), (500, -1040), (490, -990), (540, -965), (650, -985), (760, -960),
            (870, -985), (980, -960), (1080, -985), (1170, -950), (1180, -900), (1120, -875), (1010, -895), (900, -870),
            (830, -840), (835, -790), (900, -770), (1010, -790), (1110, -765), (1210, -775), (1290, -720), (1290, -640)]
TOP = 75.0             # 山路最高點
FLAT = 60.0            # 山路兩端平路長度
REGION = (330.0, -1300.0, 1400.0, -640.0)   # 山區地形範圍（四周高度為 0）
PEAKS = [(1040, -1060, 105.0), (690, -860, 110.0), (1290, -960, 80.0), (700, -1010, 88.0)]
CELL = 8.0
BENCH = 12.5           # 路旁這個範圍內地形貼著路面（大於格子對角線，地形才不會凸出路面）


def fillet(pts, r=22.0):
    """把折線的每個轉角換成圓弧（半徑約 r，太短的線段自動縮小）。"""
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        u, v = norm(sub(a, b)), norm(sub(c, b))
        half = math.acos(max(-1.0, min(1.0, u[0] * v[0] + u[1] * v[1]))) / 2
        if half > math.radians(88):
            out.append(b)
            continue
        t = min(r / math.tan(half), 0.48 * length(sub(a, b)), 0.48 * length(sub(c, b)))
        rad = t * math.tan(half)
        o = add(b, mul(norm(add(u, v)), rad / math.sin(half)))
        p, q = add(b, mul(u, t)), add(b, mul(v, t))
        a0 = math.atan2(p[1] - o[1], p[0] - o[0])
        d = math.atan2(q[1] - o[1], q[0] - o[0]) - a0
        d = (d + math.pi) % math.tau - math.pi
        n = max(2, math.ceil(abs(d) * rad / 5.0))
        out += [add(o, (rad * math.cos(a0 + d * k / n), rad * math.sin(a0 + d * k / n))) for k in range(n + 1)]
    return out + [pts[-1]]


def network(rng, nodes, node, way, g, xs, zs, hz, ramp_nodes):
    """外圍路網。市區外圍的格點 g 是起點；hz：國道兩端的 z。回傳山路中心線（含高度）等資料。"""
    nx, nz = len(xs) - 1, len(zs) - 1
    rows = ROWS_N + list(zs)
    n0 = len(ROWS_N)
    at = {}
    for ci, x in enumerate(COLS_W):
        for ri, z in enumerate(rows):
            # 縣道的格點不抖動；高架橋下那條與國道旁的列只小幅抖動
            amp = 0 if ci == 0 or ri in (0, len(rows) - 1) else (5 if x == UNDER or abs(z - hz) < 120 else 22)
            at["w", ci, ri] = node((x + rng.uniform(-amp, amp), z + rng.uniform(-amp, amp)))
    for ci, x in enumerate(COLS_E):
        for ri, z in enumerate(rows):
            if z > hz + 40:
                amp = 0 if ci == 3 or ri == len(rows) - 1 else (5 if z < hz + 120 else 22)
                at["e", ci, ri] = node((x + rng.uniform(-amp, amp), z + rng.uniform(-amp, amp)))
    north = [i for i, x in enumerate(xs) if x <= NORTH_TO]
    for i in north:
        for ri in range(n0):
            amp = 0 if ri == 0 else 18
            at["n", i, ri] = node((xs[i] + rng.uniform(-amp, amp), rows[ri] + rng.uniform(-amp, amp)))

    county, farm = [], []
    last = len(rows) - 1
    for ri in range(len(rows)):
        kind = county if ri in (0, last) else farm
        line = [at["w", c, ri] for c in range(4)]
        line += [at["n", i, ri] for i in north] if ri < n0 else [g[0, ri - n0]]
        kind += list(zip(line, line[1:]))
        if ("e", 0, ri) in at:
            line = [g[nx, ri - n0]] + [at["e", c, ri] for c in range(4)]
            kind += list(zip(line, line[1:]))
    west, east = ramp_nodes["terminal", -1], ramp_nodes["terminal", 1]
    for side in "we":
        for c in range(4):
            col = [at[side, c, ri] for ri in range(len(rows)) if (side, c, ri) in at]
            out = c == (0 if side == "w" else 3)
            for a, b in zip(col, col[1:]):
                if nodes[a][1] < hz < nodes[b][1]:
                    if out:
                        county += [(a, west), (west, b)]
                    elif COLS_W[c] == UNDER:
                        farm.append((a, b))
                    continue
                (county if out else farm).append((a, b))
    for i in north:
        col = [at["n", i, ri] for ri in range(n0)] + [g[i, 0]]
        farm += list(zip(col, col[1:]))
    top_e = min((k for k in at if k[:2] == ("e", 3)), key=lambda k: k[2])
    county.append((east, at[top_e]))

    # 拿掉部分小路，農地大小才有變化；兩端都還要有三條以上的路
    degree = Counter(n for e in county + farm for n in e)
    for i in range(nx + 1):
        degree[g[i, 0]] += 3
    for j in range(nz + 1):
        degree[g[0, j]] += 3
        degree[g[nx, j]] += 3
    keep = []
    for a, b in farm:
        if rng.random() < 0.45 and degree[a] > 3 and degree[b] > 3:
            degree[a] -= 1
            degree[b] -= 1
        else:
            keep.append((a, b))
    for a, b in county:
        way([a, b], "tertiary", "縣道101", kind="rural")
    for a, b in keep:
        pa, pb = nodes[a], nodes[b]
        near = min(abs(pa[1] - hz), abs(pb[1] - hz)) < 120
        amp = rng.uniform(4, 6 if near else 15) * rng.choice((-1, 1))
        wave = rng.choice((1, 2))
        d = norm(sub(pb, pa))
        mid = [node(add(add(pa, mul(sub(pb, pa), k / 10)), mul(right_of(d), amp * math.sin(math.pi * wave * k / 10) ** 2
                        * (1 if wave == 1 or k < 5 else -1)))) for k in range(1, 10)]
        way([a, *mid, b], "unclassified", "", kind="rural", lw=FARM_LW)

    # 山路：從北邊縣道盡頭翻過山，下到國道東端
    start = at["n", north[-1], 0]
    line = fillet([nodes[start]] + [(float(x), float(z)) for x, z in MOUNTAIN[:-1]] + [(1290.0, -640.0)] + [nodes[east]])
    L = poly_len(line)
    end_flat = 120.0 + abs(nodes[east][1] + 640.0)   # 最後一段縣道是平的
    road = []
    run = 0.0
    pts = []
    for a, b in zip(line, line[1:]):   # 每段不超過 10m，高度才平滑
        n = max(1, math.ceil(length(sub(b, a)) / 10.0))
        pts += [add(a, mul(sub(b, a), k / n)) for k in range(n)]
    pts.append(line[-1])
    for i, p in enumerate(pts):
        run += length(sub(p, pts[i - 1])) if i else 0.0
        up, down = (run - FLAT) / ((L - FLAT - end_flat) * 0.5), (L - end_flat - run) / ((L - FLAT - end_flat) * 0.44)
        road.append((p[0], p[1], TOP * min(ease(up, 0.12), ease(down, 0.12))))
    # 分成約 300m 一段（分段點選在直線上，兩段的標線才接得起來）
    def bend(i):
        u, v = norm(sub(pts[i], pts[i - 1])), norm(sub(pts[i + 1], pts[i]))
        return abs(u[0] * v[1] - u[1] * v[0])
    ids, prev = [start], 0
    for i in range(1, len(pts) - 1):
        nid = node(pts[i])
        ids.append(nid)
        if i - prev > 34 and len(pts) - i > 20 and bend(i) < 0.001:
            way(ids, "tertiary", "山區產業道路", kind="mountain")
            ids, prev = [nid], i
    way(ids + [east], "tertiary", "山區產業道路", kind="mountain")
    cells = [[at[s, c, r], at[s, c + 1, r], at[s, c + 1, r + 1], at[s, c, r + 1]] for s in "we" for c in range(3) for r in range(last)
             if (s, c, r) in at]
    cells += [[at["w", 3, r], g[0, r - n0], g[0, r - n0 + 1], at["w", 3, r + 1]] for r in range(n0, last)]
    cells += [[g[nx, r - n0], at["e", 0, r], at["e", 0, r + 1], g[nx, r - n0 + 1]] for r in range(n0, last) if ("e", 0, r) in at]
    cells += [[at["w", 3, r], at["n", 0, r], at["n", 0, r + 1], at["w", 3, r + 1]] for r in range(n0 - 1)]
    cells += [[at["n", i, r], at["n", i + 1, r], at["n", i + 1, r + 1], at["n", i, r + 1]] for i in north[:-1] for r in range(n0 - 1)]
    cells += [[at["n", i, n0 - 1], at["n", i + 1, n0 - 1], g[i + 1, 0], g[i, 0]] for i in north[:-1]]
    return {"road": road, "cells": [[nodes[n] for n in c] for c in cells]}


def on_road(road, p):
    """山路上離 p 最近處：(距離, 路面高度)。"""
    best, y = 1e9, 0.0
    for a, b in zip(road, road[1:]):
        if min(abs(a[0] - p[0]), abs(a[1] - p[1])) > best + 12 and best < 1e8:
            continue
        ab = sub(b, a)
        l2 = ab[0] ** 2 + ab[1] ** 2
        t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / l2)) if l2 else 0.0
        d = length(sub(p, add(a, mul(ab, t))))
        if d < best:
            best, y = d, a[2] + (b[2] - a[2]) * t
    return best, y


def ground_y(road, p):
    """山區地形高度：路面、山頂與範圍邊界（高度 0）依距離加權內插。"""
    x0, z0, x1, z1 = REGION
    edge = min(p[0] - x0, x1 - p[0], p[1] - z0, z1 - p[1])
    if edge <= 0:
        return 0.0
    num, den = 0.0, 3.0 / max(edge, 1.0) ** 3
    for q in road[::2]:
        w = 1.0 / max(length(sub(p, q)), 1.0) ** 3
        num, den = num + w * q[2], den + w
    for x, z, h in PEAKS:
        w = 6.0 / max(length(sub(p, (x, z))), 12.0) ** 3
        num, den = num + w * h, den + w
    return num / den


def lift(m, edges, country):
    """把山路的路面、車道、標線抬到路面高度，路緣分成山壁與護欄，並產生地形網格。"""
    road = country["road"]
    lifted = {i for i, e in enumerate(edges) if e["kind"] == "mountain"}

    def up(pts, step=None):
        if step:
            L = poly_len(pts)
            n = max(1, math.ceil(L / step))
            pts = [point_at(pts, L * k / n)[0] for k in range(n + 1)]
        return [[round(p[0], 2), round(p[1], 2), round(on_road(road, p)[1], 2)] for p in pts]

    for i in lifted:
        m["roads"][i]["pts"] = up(m["roads"][i]["pts"])
    for key in ("lanes", "lines"):
        for f in m[key]:
            if int(f["id"][1:].split("_")[0].rstrip("fb")) in lifted:
                pts = "center" if key == "lanes" else "pts"
                f[pts] = up(f[pts])
    curbs = []
    for c in m["curbs"]:
        if c.get("kind") != "mountain":
            curbs.append(c)
            continue
        pts = up(c["pts"], 6.0)
        flat = [p[:2] for p in pts]
        far = offset(flat, 14.0)
        rock = [ground_y(road, q) > p[2] + 0.6 for p, q in zip(pts, far)]
        i = 0
        while i < len(pts) - 1:   # 山壁、護欄交界處共用端點，不留缺口
            j = i + 1
            while j < len(pts) - 1 and rock[j] == rock[i]:
                j += 1
            curbs.append({"pts": pts[i:j + 1], "major": False, "kind": "rock" if rock[i] else "rail"})
            i = j
    m["curbs"] = curbs

    x0, z0, x1, z1 = REGION
    nx, nz = round((x1 - x0) / CELL), round((z1 - z0) / CELL)
    ys = []
    for j in range(nz + 1):
        for i in range(nx + 1):
            p = (x0 + i * CELL, z0 + j * CELL)
            d, y = on_road(road, p)
            u = smooth((d - BENCH) / 12.0)
            ys.append(round((y - 0.35) * (1 - u) + ground_y(road, p) * u, 1))
    m["terrain"] = {"x": x0, "z": z0, "cell": CELL, "nx": nx, "ys": ys}

    # 彎道警告標誌與山路速限，立在行進方向右側護欄外
    line = [p[:2] for p in road]
    L = poly_len(line)
    for path in (line, line[::-1]):
        m["signs"].append(_post(road, path, 40.0, "limit", "40"))
        s = 90.0
        while s < L - 520.0:
            a, b = point_at(path, s + 45.0)[1], point_at(path, s + 105.0)[1]
            if a[0] * b[0] + a[1] * b[1] < 0.3 and on_road(road, point_at(path, s)[0])[1] > 1.0:
                # 往前找右側不是山壁的位置立牌，附近都是山壁就不立
                for back in range(0, 60, 6):
                    post = _post(road, path, s - back, "curve", "")
                    p, d = point_at(path, s - back)
                    if all(ground_y(road, add(add(p, mul(d, k)), mul(right_of(d), 17.4))) <= post["pos"][2] + 0.6 for k in (-8, 0, 8)):
                        m["signs"].append(post)
                        break
                s += 150.0
            s += 10.0


def _post(road, path, s, kind, text):
    p, d = point_at(path, s)
    q = add(p, mul(right_of(d), 3.45 + 0.9))
    return {"kind": kind, "text": text, "pos": [*r2(q), round(on_road(road, p)[1], 2)], "dir": [round(d[0], 4), round(d[1], 4)]}


def scenery(m, rng, country):
    """農田色塊與山區的樹。都避開路面、橋面與房子。"""
    grid = defaultdict(list)
    for r in m["roads"] + m["decks"]:
        w = max(r["wl"], r["wr"])
        for a, b in zip(r["pts"], r["pts"][1:]):
            for i in range(math.floor((min(a[0], b[0]) - 30) / 60), math.floor((max(a[0], b[0]) + 30) / 60) + 1):
                for j in range(math.floor((min(a[1], b[1]) - 30) / 60), math.floor((max(a[1], b[1]) + 30) / 60) + 1):
                    grid[i, j].append((a[:2], b[:2], w))
    houses = defaultdict(list)
    for b in m["buildings"]:
        c = tuple(sum(p[k] for p in b["pts"]) / 4 for k in (0, 1))
        houses[math.floor(c[0] / 60), math.floor(c[1] / 60)].append(c)

    def clear(p, gap):
        k = (math.floor(p[0] / 60), math.floor(p[1] / 60))
        return all(seg_dist(p, a, b) > w + gap for a, b, w in grid[k]) and \
            all(length(sub(p, c)) > 14 for i in (-1, 0, 1) for j in (-1, 0, 1) for c in houses[k[0] + i, k[1] + j])

    m["fields"] = []
    for a, b, c, d in country["cells"]:
        nu = max(2, round(length(sub(b, a)) / 28))
        nv = max(2, round(length(sub(d, a)) / 45))
        at = lambda u, v: add(add(mul(a, (1 - u) * (1 - v)), mul(b, u * (1 - v))), add(mul(c, u * v), mul(d, (1 - u) * v)))
        for i in range(nu):
            for j in range(nv):
                quad = [at((i + du) / nu, (j + dv) / nv) for du, dv in ((0.03, 0.02), (0.97, 0.02), (0.97, 0.98), (0.03, 0.98))]
                edge = [add(p, mul(sub(q, p), t)) for p, q in zip(quad, quad[1:] + quad[:1]) for t in (0, 0.25, 0.5, 0.75)]
                if all(clear(p, 2.5) for p in edge):
                    m["fields"].append({"pts": [r2(p) for p in quad], "c": rng.randrange(5)})

    x0, z0, x1, z1 = REGION
    road = country["road"]
    m["trees"] = []
    for _ in range(3200):
        p = (rng.uniform(x0 + 10, x1 - 10), rng.uniform(z0 + 10, z1 - 10))
        y = ground_y(road, p)
        if y > 2.0 and on_road(road, p)[0] > 24.0:
            m["trees"].append([*r2(p), round(y - 0.3, 1)])
    for _ in range(900):   # 山腳與市區之間的樹林
        p = (rng.uniform(640, 1270), rng.uniform(-620, -340))
        if clear(p, 6.0):
            m["trees"].append([*r2(p), 0.0])
    g = m["ground"]
    m["ground"] = [min(g[0], x0 - 50), min(g[1], z0 - 50), max(g[2], x1 + 50), g[3]]
