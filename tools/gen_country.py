"""市區外圍的地景：山區（兩條山路的高度、溪谷、地形、護欄與山壁）、農田、樹。路線本身在 gen_streets.py。"""
import math
from collections import defaultdict

import gen_river
import gen_streets
from geo import add, ease, length, mul, norm, offset, point_at, poly_len, r2, right_of, seg_dist, smooth, sub

PEAK_Y = 65.0          # 兩條山路交會處的高度
BRIDGE_Y = 72.0        # 北線跨溪谷處的高度（全線最高點）
FLAT = 60.0            # 山路兩端平路長度
REGION = (296.0, -1688.0, 1840.0, -40.0)   # 山區地形範圍；西南側以山腳縣道為界，界外高度為 0
PEAKS = [(700, -1330, 92.0), (1000, -1250, 95.0), (1200, -1500, 105.0), (1330, -1330, 98.0), (1700, -1580, 120.0), (1640, -1240, 100.0),
         (1700, -950, 80.0), (1150, -960, 62.0), (1430, -860, 50.0), (960, -1580, 90.0), (560, -1580, 60.0), (1750, -600, 55.0)]
CELL = 8.0
BENCH = 12.5           # 路旁這個範圍內地形貼著路面（大於格子對角線，地形才不會凸出路面）
SPAN = 1.5             # 溪谷比路面低超過這個深度就是橋


class Mountain:
    def __init__(self, net):
        north, south = net.mount
        foot = [p for p, _, n in net.lines if n == "縣道101"][0]
        a, b = (min(range(len(foot)), key=lambda i: length(sub(foot[i], q))) for q in (north[0], north[-1]))
        self.foot = foot[a:b + 1]
        x0, z0, x1, z1 = REGION
        self.area = [(self.foot[0][0], z0), *self.foot, (x1, self.foot[-1][1]), (x1, z0)]
        self.net = net
        L = poly_len(north)
        run, at = 0.0, {}
        for i, p in enumerate(north):
            run += length(sub(p, north[i - 1])) if i else 0.0
            at[i] = run
        s_peak = at[min(at, key=lambda i: length(sub(north[i], gen_streets.PEAK)))]
        s_bridge = gen_streets.crossings(north, net.river)[0][0]
        self.roads = [self._profile(north, [(0, 0), (FLAT, 0), (s_peak, PEAK_Y), (s_bridge, BRIDGE_Y), (L - FLAT, 0), (L, 0)]),
                      self._profile(south, [(0, 0), (30.0, 0), (poly_len(south), PEAK_Y)])]
        self.grid = defaultdict(list)
        for road in self.roads:
            for p, q in zip(road, road[1:]):
                for i in range(int(min(p[0], q[0]) - 30) // 32, int(max(p[0], q[0]) + 30) // 32 + 1):
                    for j in range(int(min(p[1], q[1]) - 30) // 32, int(max(p[1], q[1]) + 30) // 32 + 1):
                        self.grid[i, j].append((p, q))
        self.anchors = [(*p, 1.0) for r in self.roads for p in r[::4]] + [(x, z, y, 4.0) for x, z, y in PEAKS]

    @staticmethod
    def _profile(line, keys):
        """每段不超過 10m，依里程的關鍵高度平滑爬升。"""
        L = poly_len(line)
        n = math.ceil(L / 8.0)
        out = []
        for k in range(n + 1):
            s = L * k / n
            (s0, y0), (s1, y1) = next((a, b) for a, b in zip(keys, keys[1:]) if s <= b[0] + 1e-6)
            out.append((*point_at(line, s)[0], y0 + (y1 - y0) * ease((s - s0) / (s1 - s0), 0.12)))
        return out

    def on_road(self, p):
        """山路上離 p 最近處：(距離, 路面高度)；30m 內沒有山路回傳 (1e9, 0)。"""
        best, y = 1e9, 0.0
        for a, b in self.grid.get((int(p[0] // 32), int(p[1] // 32)), ()):
            ab = sub(b, a)
            l2 = ab[0] ** 2 + ab[1] ** 2
            t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / l2)) if l2 else 0.0
            d = length(sub(p, add(a, mul(ab, t))))
            if d < best:
                best, y = d, a[2] + (b[2] - a[2]) * t
        return best, y

    def ground(self, p):
        """山坡高度（不含路旁平台）：山路與山頂依距離加權內插，往山腳縣道降到 0；溪谷往下切。"""
        if not gen_streets.inside(p, self.area):
            return 0.0
        edge = gen_streets.near_line(p, self.foot) - 14.0
        if edge <= 0:
            return 0.0
        num, den = 0.0, 3.0 / edge ** 3
        for x, z, y, k in self.anchors:
            d = max(math.hypot(p[0] - x, p[1] - z), 1.0 if k == 1.0 else 12.0)
            w = k / (d * d * d)
            num, den = num + w * y, den + w
        return min(num / den, self.net.valley(p))

    region, cell = REGION, CELL

    def valley(self, p):
        return self.net.valley(p)

    def covers(self, p):
        return REGION[0] <= p[0] <= REGION[2] and REGION[1] <= p[1] <= REGION[3]

    def surface(self, p):
        """地形高度：路旁貼著路面，溪谷處則往下切（路面以橋跨過）。"""
        d, y = self.on_road(p)
        u = smooth((d - BENCH) / 12.0)
        g = self.ground(p)
        return g if u >= 1 or y < 0.1 else min((y - 0.35) * (1 - u) + g * u, self.net.valley(p))

    def ways(self, node, way):
        """山路分成約 300m 一段（分段點挑最直的地方，兩段的標線才接得起來）。"""
        for name, road in zip(("山路北線", "山路南線"), self.roads):
            bend = lambda i: abs(math.sin(math.atan2(*sub(road[i + 1], road[i])[:2]) - math.atan2(*sub(road[i], road[i - 1])[:2])))
            peak = min(range(len(road)), key=lambda i: length(sub(road[i], gen_streets.PEAK)))
            cuts = [0]
            for stop in sorted({peak, len(road) - 1}):
                while stop - cuts[-1] > 60:
                    cuts.append(min(range(cuts[-1] + 28, cuts[-1] + 45), key=bend))
                if stop > cuts[-1]:
                    cuts.append(stop)
            for a, b in zip(cuts, cuts[1:]):
                ends = {0: road[0][:2], peak: gen_streets.PEAK, len(road) - 1: road[-1][:2]}
                pts = [ends.get(i, road[i][:2]) for i in range(a, b + 1)]
                way([node(p) for p in pts], "tertiary", name, kind="mountain")


class Multi:
    """幾個山區合起來給 lift 用：路面高度取最近的山路；地形、溪谷依位置交給涵蓋那裡的山區（範圍不重疊）。"""

    def __init__(self, parts):
        self.parts = parts
        self.roads = [r for q in parts for r in q.roads]

    def on_road(self, p):
        return min((q.on_road(p) for q in self.parts), key=lambda r: r[0])

    def _at(self, p):
        return next((q for q in self.parts if q.covers(p)), self.parts[-1])

    def ground(self, p):
        return self._at(p).ground(p)

    def valley(self, p):
        return self._at(p).valley(p)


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
            curbs.append({"pts": pts[i:j + 1], "major": False, "kind": kinds[i]})
            i = j
    m["curbs"] = curbs

    m["terrains"] = []
    for part in getattr(mt, "parts", [mt]):   # 每個山區各一張地形網格
        x0, z0, x1, z1 = part.region
        cell = part.cell
        nx, nz = round((x1 - x0) / cell), round((z1 - z0) / cell)
        ys = [round(part.surface((x0 + i * cell, z0 + j * cell)), 1) for j in range(nz + 1) for i in range(nx + 1)]
        m["terrains"].append({"x": x0, "z": z0, "cell": cell, "nx": nx, "ys": ys})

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


def scenery(m, rng, net, mt):
    """農田色塊與山區、綠帶的樹。都避開路面、橋面、河道與房子。"""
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
            all(length(sub(p, c)) > 14 for i in (-1, 0, 1) for j in (-1, 0, 1) for c in houses[k[0] + i, k[1] + j]) and \
            gen_streets.near_line(p, net.river) > gen_river.EDGE + 4

    m["fields"] = []
    for face in net.farms:   # 沿街廓最長的邊排成 28×45m 的田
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
                if all(gen_streets.inside(p, face) and not gen_streets.inside(p, net.city) for p in quad) and all(clear(p, 3.5) for p in edge):
                    m["fields"].append({"pts": [r2(p) for p in quad], "c": rng.randrange(5)})

    x0, z0, x1, z1 = REGION
    m["trees"] = []
    for _ in range(9000):
        p = (rng.uniform(x0 + 10, x1 - 10), rng.uniform(z0 + 10, z1 - 10))
        if not gen_streets.inside(p, mt.area) or mt.on_road(p)[0] < 24.0:
            continue
        y = mt.ground(p)
        if y > 2.0 and net.valley(p) > y + 3.0:
            m["trees"].append([*r2(p), round(y - 0.3, 1)])
    for _ in range(2600):   # 外環路與國道之間的綠帶
        p = (rng.uniform(-1200, 1200), rng.uniform(-900, 900))
        if gen_streets.inside(p, net.ring[:-1]) and not gen_streets.inside(p, net.city) and clear(p, 7.0):
            m["trees"].append([*r2(p), 0.0])
    m["ground"] = [m["ground"][0], m["ground"][1] - 40, m["ground"][2] + 40, m["ground"][3]]
