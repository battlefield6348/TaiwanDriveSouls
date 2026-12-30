"""市區外圍的地景：山路（路面高度、護欄與山壁、地形網格、標誌）與農田。山區的地形在 gen_island.Range。"""
import math
from collections import defaultdict

import gen_streets
from geo import add, length, mul, norm, offset, point_at, poly_len, r2, right_of, seg_dist, sub

SPAN = 1.5             # 溪谷比路面低超過這個深度就是橋
SINK = 0.2             # 地形至少比路面低這麼多
VERGE = 3.0            # 路面外這個寬度內也不能被地形蓋住（護欄、號誌桿）


def terrain_at(t, p):
    """地形網格在 p 的高度與所在三角形的三個頂點 [(索引, 權重)]；三角形切法與 landscape.gd 的 _terrain 相同。範圍外是 None。"""
    n = t["nx"] + 1
    u, v = (p[0] - t["x"]) / t["cell"], (p[1] - t["z"]) / t["cell"]
    i, j = math.floor(u), math.floor(v)
    if not (0 <= i < n - 1 and 0 <= j < len(t["ys"]) // n - 1):
        return None
    u, v, k = u - i, v - j, j * n + i
    tri = [(k, 1 - u), (k + 1, u - v), (k + n + 1, v)] if u >= v else [(k, 1 - v), (k + n + 1, u), (k + n, v - u)]
    return sum(t["ys"][c] * w for c, w in tri), tri


def carve(t, m):
    """把蓋住路面的地形往下壓：網格一格 20m，兩個頂點之間的坡面可能高過中間的路。"""
    def press(p, y):
        hit = terrain_at(t, p)
        if hit and hit[0] > y - SINK:
            for c, _ in hit[1]:   # 三個頂點降一樣多，這一點就剛好降這麼多
                t["ys"][c] -= hit[0] - (y - SINK)

    for r in m["roads"]:
        L = poly_len(r["pts"])
        n = max(1, math.ceil(L / 4.0))
        wide = r["wl"] + r["wr"] + 2 * VERGE
        across = math.ceil(wide / 3.0)
        run, k = 0.0, 0
        for a, b in zip(r["pts"], r["pts"][1:]):
            seg = length(sub(b, a))
            while k <= n and L * k / n <= run + seg + 1e-6:
                f = (L * k / n - run) / seg if seg else 0.0
                y = a[2] + (b[2] - a[2]) * f if len(a) > 2 else 0.0
                p, side = add(a, mul(sub(b, a), f)), right_of(norm(sub(b, a)))
                for w in range(across + 1):
                    press(add(p, mul(side, wide * w / across - r["wl"] - VERGE)), y)
                k += 1
            run += seg
    for j in m["junctions"]:
        for r in (0.0, j["r"] / 2, j["r"]):
            for a in range(0, 360, 20):
                press((j["pos"][0] + r * math.cos(math.radians(a)), j["pos"][1] + r * math.sin(math.radians(a))), j.get("y", 0.0))
    t["ys"] = [math.floor(y * 10 + 1e-6) / 10 for y in t["ys"]]


def lift(m, edges, mt):
    """把山路的路面、車道、標線抬到路面高度，路緣分成山壁、護欄與橋欄，並產生地形網格。"""
    lifted = {i for i, e in enumerate(edges) if e["kind"] == "mountain"}
    height = lambda p: round(mt.on_road(p)[1], 2)

    def up(pts, step=None):
        if step:
            L = poly_len(pts)
            n = max(1, math.ceil(L / step))
            pts = [point_at(pts, L * k / n)[0] for k in range(n + 1)]
        return [[round(p[0], 2), round(p[1], 2), height(p)] for p in pts]

    m["bridges"] = []
    for i in lifted:
        road = m["roads"][i]
        road["pts"] = up(road["pts"])
        # 橋：溪谷比路面低的那一段，兩端各多留 4m 落在坡上
        L, run = poly_len(road["pts"]), None
        for k in range(int(L / 2) + 2):
            p = point_at(road["pts"], min(L, k * 2.0))[0]
            over = k * 2.0 <= L and mt.valley(p) < height(p) - SPAN
            if over and run is None:
                run = k * 2.0
            if not over and run is not None:
                seg = [point_at(road["pts"], s)[0] for s in (max(0.0, run - 4), *[run + j * 6.0 for j in range(int((k * 2.0 - run) / 6) + 1)], min(L, k * 2.0 + 2))]
                m["bridges"].append({"pts": up(seg), "wl": round(road["wl"] + 0.45, 2), "wr": round(road["wr"] + 0.45, 2), "walk": 0.0})
                run = None
    for key in ("lanes", "lines"):
        for f in m[key]:
            if int(f["id"][1:].split("_")[0].rstrip("fb")) in lifted:
                pts = "center" if key == "lanes" else "pts"
                f[pts] = up(f[pts])
    for j in m["junctions"]:
        if mt.on_road(j["pos"])[0] < 1.0 and height(j["pos"]) > 1.0:
            j["y"] = height(j["pos"])
    on_bridge = lambda p: any(gen_streets.near_line(p[:2], [q[:2] for q in b["pts"]]) < 4.5 for b in m["bridges"])
    curbs = []
    for c in m["curbs"]:
        corner = c.get("corner") and mt.on_road(c["pts"][4])[0] < 25 and height(c["pts"][4]) > 1.0
        if c.get("kind") != "mountain" and not corner:
            curbs.append(c)
            continue
        pts = up(c["pts"], None if corner else 6.0)
        if corner:
            curbs.append({**c, "pts": pts, "kind": "rail"})
            continue
        far = offset([p[:2] for p in pts], 14.0)
        kinds = ["parapet" if on_bridge(p) else "rock" if mt.ground(q) > p[2] + 0.6 else "rail" for p, q in zip(pts, far)]
        i = 0
        while i < len(pts) - 1:   # 交界處共用端點，不留缺口
            j = i + 1
            while j < len(pts) - 1 and kinds[j] == kinds[i]:
                j += 1
            part = {"pts": pts[i:j + 1], "major": False, "kind": kinds[i]}
            if kinds[i] == "rock":   # 旁邊的山比路面高多少，山壁就最多多高
                part["up"] = [round(max(0.3, mt.ground(q) - p[2]), 1) for p, q in zip(pts[i:j + 1], far[i:j + 1])]
            curbs.append(part)
            i = j
    m["curbs"] = curbs

    x0, z0, x1, z1 = mt.region
    nx, nz = round((x1 - x0) / mt.cell), round((z1 - z0) / mt.cell)
    ys = [mt.surface((x0 + i * mt.cell, z0 + j * mt.cell)) for j in range(nz + 1) for i in range(nx + 1)]
    m["terrains"] = [{"x": x0, "z": z0, "cell": mt.cell, "nx": nx, "ys": ys}]
    carve(m["terrains"][0], m)

    # 彎道警告標誌與山路速限，立在行進方向右側護欄外
    for road in mt.roads:
        line = [p[:2] for p in road]
        L = poly_len(line)
        for path in (line, line[::-1]):
            m["signs"].append(_post(mt, path, 40.0, "limit", "40"))
            s = 90.0
            while s < L - 120.0:
                a, b = point_at(path, s + 45.0)[1], point_at(path, s + 105.0)[1]
                if a[0] * b[0] + a[1] * b[1] < 0.3 and height(point_at(path, s)[0]) > 1.0:
                    # 往前找右側不是山壁的位置立牌，附近都是山壁就不立
                    for back in range(0, 60, 6):
                        post = _post(mt, path, s - back, "curve", "")
                        p, d = point_at(path, s - back)
                        if not on_bridge(p) and all(mt.ground(add(add(p, mul(d, k)), mul(right_of(d), 17.4))) <= post["pos"][2] + 0.6 for k in (-8, 0, 8)):
                            m["signs"].append(post)
                            break
                    s += 150.0
                s += 10.0


def _post(mt, path, s, kind, text):
    p, d = point_at(path, s)
    q = add(p, mul(right_of(d), 3.45 + 0.9))
    return {"kind": kind, "text": text, "pos": [*r2(q), round(mt.on_road(p)[1], 2)], "dir": [round(d[0], 4), round(d[1], 4)]}


def fields(m, rng, farms):
    """農田色塊，避開路面、橋面與房子。farms：農地街廓。"""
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
    for face in farms:   # 沿街廓最長的邊排成 28×45m 的田
        a, b = max(zip(face, face[1:] + face[:1]), key=lambda s: length(sub(s[1], s[0])))
        u = norm(sub(b, a))
        v = right_of(u)
        c = gen_streets.centroid(face)
        to = lambda x, y: add(add(c, mul(u, x)), mul(v, y))
        reach = max(length(sub(p, c)) for p in face)
        for i in range(-int(reach / 28) - 1, int(reach / 28) + 1):
            for j in range(-int(reach / 45) - 1, int(reach / 45) + 1):
                quad = [to(28 * (i + x), 45 * (j + y)) for x, y in ((0.03, 0.02), (0.97, 0.02), (0.97, 0.98), (0.03, 0.98))]
                edge = [add(p, mul(sub(q, p), t)) for p, q in zip(quad, quad[1:] + quad[:1]) for t in (0, 0.25, 0.5, 0.75)]
                if all(gen_streets.inside(p, face) for p in quad) and all(clear(p, 3.5) for p in edge):
                    m["fields"].append({"pts": [r2(p) for p in quad], "c": rng.randrange(5)})
