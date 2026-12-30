"""高架國道與快速道路：雙向各三車道加路肩、中央護欄。

沿路線里程 s 定位；每個行進方向用自己的里程 t，t 永遠往前增加：sgn = 1 順著路線，sgn = -1 反方向。
每座交流道跨過一條幹道，兩個方向各一進一出：出口匝道在幹道之前落地，入口匝道從幹道之後上去，
平面端接在幹道上離中線 RAMP_NODE 的路口（兩側各一個）。
橋面 decks 與路面 roads 分開存：同一個位置可能橋上橋下各有一層路。
"""
import math
from bisect import bisect_left
from itertools import accumulate

from geo import add, length, mul, norm, right_of, smooth, sub

H = 10.0             # 橋面高度：橋下淨高要讓 8m 路燈與跨路牌通過
MID = 1.0            # 中線到內側車道
LANE_W = 3.3
SHOULDER = 13.4      # 外側護欄（路肩外緣）離中線
AUX = 12.55          # 加減速車道中心離中線
RAMP_W = 2.5         # 匝道半寬
RAMP_OFF = 26.0      # 匝道落地時離中線
FOOT = 80.0          # 匝道落地處離交流道中心（沿路線）
SPLIT, DROP = 80.0, 170.0   # 匝道與主線分開的長度、下降的長度
AUX_L = 110.0        # 加減速車道長（含漸變段）
RAMP_NODE = 50.0     # 匝道接上平面道路的路口離中線
GAP = 35.0           # 車道分段之間留給 NPC 變換車道的長度
S0 = -FOOT - SPLIT - DROP   # 出口匝道開始離開主線處，相對交流道中心
SIDE_OPEN = 6.0      # 橋面低於這個高度時兩側做實心擋土牆


def ramp_off(u):
    """出口匝道中心離中線多遠（u：相對交流道中心的里程）；入口匝道是 ramp_off(-u)。"""
    if u < S0 + SPLIT:
        return AUX + (17.5 - AUX) * smooth((u - S0) / SPLIT)
    return 17.5 + (RAMP_OFF - 17.5) * smooth((u - S0 - SPLIT) / DROP)


def ramp_y(u):
    return H if u < S0 + SPLIT else H * (1 - smooth((u - S0 - SPLIT) / DROP))


END_DROP = 260.0     # 兩端主線從橋面降到地面的長度
SEP = S0             # 匝道內側護欄離開主線護欄的位置
while ramp_off(SEP) - RAMP_W < SHOULDER + 0.4:
    SEP += 1.0


class Line:
    """高架國道：兩端各 drop 公尺降到地面，接平面道路上的路口（ends：起點、終點各兩個）。
    exits：(里程, 出口名稱, 行進方向右側的路口, 左側的路口)。"""

    def __init__(self, pts, exits, road, prefix, ends, limit=110, drop=END_DROP):
        self.pts, self.exits, self.road, self.prefix, self.ends, self.limit, self.drop = pts, exits, road, prefix, ends, limit, drop
        self.run = [0.0, *accumulate(length(sub(b, a)) for a, b in zip(pts, pts[1:]))]
        self.len = self.run[-1]

    def s_of(self, sgn, t):
        """行進方向 sgn 的里程 t 換成路線里程 s。"""
        return min(self.len, max(0.0, t if sgn == 1 else self.len - t))

    def _pt(self, s):
        s = min(self.len, max(0.0, s))
        i = min(max(bisect_left(self.run, s), 1), len(self.pts) - 1)
        a, b = self.pts[i - 1], self.pts[i]
        return add(a, mul(sub(b, a), (s - self.run[i - 1]) / (self.run[i] - self.run[i - 1])))

    def at(self, sgn, t, off, y=None):
        """行進方向 sgn、里程 t、離中線右側 off 處。"""
        s = self.s_of(sgn, t)
        p = self._pt(s)
        d = norm(sub(self._pt(s + 6), self._pt(s - 6)))
        q = add(p, mul(right_of(mul(d, sgn)), off))
        return [round(q[0], 2), round(q[1], 2)] + ([] if y is None else [round(y, 2)])

    def direction(self, sgn, t):
        return norm(sub(self.at(sgn, t + 2, 0), self.at(sgn, t - 2, 0)))

    def height(self, sgn, t):
        """主線橋面高度。"""
        s = self.s_of(sgn, t)
        return H * min(smooth(s / self.drop), smooth((self.len - s) / self.drop))

    def stops(self, sgn):
        """這個方向依序經過的交流道 [(t, 名稱, 平面路口, 右側路口, 左側路口)]，t 遞增。"""
        return sorted((s if sgn == 1 else self.len - s, name, right if sgn == 1 else left, right, left) for s, name, right, left in self.exits)


def _crossing(a, b, c, d):
    """線段 ab 與 cd 是否相交。"""
    o = lambda p, q, r: (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    return o(a, b, c) * o(a, b, d) < 0 and o(c, d, a) * o(c, d, b) < 0


def stubs(ring, node, way):
    """匝道的平面段：落地處到幹道路口的單行道。回傳 {(方向, 第幾座, 'off'|'on'): 落地節點}。"""
    feet = {}
    for sgn in (1, -1):
        for k, (t, _, junction, *pair) in enumerate(ring.stops(sgn)):
            for kind, side in (("off", -1), ("on", 1)):
                p = tuple(ring.at(sgn, t + side * FOOT, RAMP_OFF))
                d = mul(ring.direction(sgn, t + side * FOOT), -side)   # 從落地處往路口
                foot = feet[sgn, k, kind] = node(p)
                across = right_of(norm(sub(pair[1], pair[0])))   # 垂直接上幹道
                if across[0] * d[0] + across[1] * d[1] < 0:
                    across = mul(across, -1)
                h = length(sub(junction, p)) * 0.4
                c0, c1 = add(p, mul(d, h)), sub(junction, mul(across, h))
                mids = [tuple((1 - u) ** 3 * p[q] + 3 * u * (1 - u) ** 2 * c0[q] + 3 * u * u * (1 - u) * c1[q] + u ** 3 * junction[q]
                              for q in (0, 1)) for u in (0.15, 0.3, 0.45, 0.6, 0.75, 0.88)]
                ids = [foot, *(node(q) for q in mids), node(junction)]
                way(ids if kind == "off" else ids[::-1], "motorway_link", "國道匝道", 1, True, kind="barrier", lw=2 * RAMP_W)
    # 兩端落地後接平面道路：每個方向一條三車道單行道，兩個方向接到兩端路口中不會互相交叉的那個
    off = MID + 1.5 * LANE_W
    pick = {}
    for end in ("a", "b"):
        ts = [(sgn, 0.0 if (end == "a") == (sgn == 1) else ring.len) for sgn in (1, -1)]
        ps = [tuple(ring.at(sgn, t, off)) for sgn, t in ts]
        js = list(ring.ends[end])
        if _crossing(ps[0], js[0], ps[1], js[1]) or \
                (not _crossing(ps[0], js[1], ps[1], js[0]) and length(sub(ps[0], js[1])) + length(sub(ps[1], js[0])) < length(sub(ps[0], js[0])) + length(sub(ps[1], js[1]))):
            js.reverse()
        pick[ts[0]], pick[ts[1]] = js
    for sgn in (1, -1):
        for which, t in (("start", 0.0), ("end", ring.len)):
            p = tuple(ring.at(sgn, t, off))
            d = mul(ring.direction(sgn, t), -1 if which == "start" else 1)   # 從落地處往外
            junction = pick[sgn, t]
            foot = feet[sgn, which] = node(p)
            h = length(sub(junction, p)) * 0.4
            c0 = add(p, mul(d, h))
            c1 = add(junction, mul(norm(sub(c0, junction)), h))
            mids = [tuple((1 - u) ** 3 * p[q] + 3 * u * (1 - u) ** 2 * c0[q] + 3 * u * u * (1 - u) * c1[q] + u ** 3 * junction[q]
                          for q in (0, 1)) for u in (0.2, 0.4, 0.6, 0.8)]
            ids = [foot, *(node(q) for q in mids), node(junction)]
            way(ids if which == "end" else ids[::-1], "motorway", ring.road, 3, True, kind="barrier")
    return feet


def build(m, paved, ring, feet):
    for key in ("decks", "barriers", "piers"):
        m.setdefault(key, [])
    T = ring.len
    P = ring.prefix

    def path(sgn, t0, t1, off, y=None, step=10.0):
        y = y or (lambda t: ring.height(sgn, t))
        n = max(1, math.ceil(abs(t1 - t0) / step))
        ts = [t0 + (t1 - t0) * k / n for k in range(n + 1)]
        return [ring.at(sgn, t, off(t) if callable(off) else off, y(t)) for t in ts]

    m["decks"].append({"pts": path(1, 0, T, 0.0), "wl": SHOULDER, "wr": SHOULDER})
    m["barriers"].append({"pts": path(1, 0, T, 0.0)})
    for sgn, tag in ((1, "e"), (-1, "w")):
        stops = ring.stops(sgn)
        n_ic = len(stops)
        Y = lambda t, sgn=sgn: ring.height(sgn, t)

        def lanes(key, t0, t1, offs, j0, j1, nexts, limit, y=None, step=10.0):
            for i, off in enumerate(offs):
                ln = {"id": f"{P}{tag}{key}f_l{i}", "type": "through", "road": "國道匝道" if key.endswith("r") else ring.road, "hw": "motorway",
                      "center": path(sgn, t0, t1, off, y, step), "j0": j0, "j1": j1, "i": i, "n": len(offs), "group": "",
                      "limit": limit, "no_scooter": True, "oneway": True}
                if nexts:   # NPC 只能接這些車道（其他車道在 traffic.gd 依路口角度推算）
                    ln["next"] = [f"{P}{tag}{k}f_l{n}" for k, n in nexts[i]]
                m["lanes"].append(ln)

        def line(key, t0, t1, off, style, y=None):
            m["lines"].append({"id": f"{P}{tag}_{key}", "pts": path(sgn, t0, t1, off, y), "style": style})

        def gantry(t, post, text):   # 跨路牌的立柱在護欄外（road_signs.gd：立柱在寬度一半再往外 0.85m）
            m["signs"].append({"kind": "gantry", "pos": ring.at(sgn, t, post - 6.35, Y(t)), "dir": list(ring.direction(sgn, t)),
                               "width": 11.0, "text": text})

        def run(name, t0, t1):
            """主線一段切成約 200m 的車道段，NPC 才會平均分布。"""
            n = max(1, round((t1 - t0) / 200))
            return [(f"{name}{j}", t0 + (t1 - t0) * j / n, t0 + (t1 - t0) * (j + 1) / n) for j in range(n)]

        three = [MID + (i + 0.5) * LANE_W for i in range(3)]
        edge = MID + 3 * LANE_W + 0.05
        for k in (1, 2):
            line(f"d{k}", 0, T, MID + k * LANE_W, "dashed")
        line("in", 0, T, MID - 0.15, "yellow_solid")
        # 主線依序的車道段
        main = []
        for k, (c, *_) in enumerate(stops):
            last = stops[k - 1][0] - S0 + AUX_L if k else -GAP
            main += run(f"{k}p", last + GAP, c + S0 - AUX_L) + run(f"{k}m", c + S0 - AUX_L + GAP, c - S0 + AUX_L)
        main += run("e", stops[-1][0] - S0 + AUX_L + GAP, T)
        for i, (key, t0, t1) in enumerate(main):
            nxt = main[i + 1][0] if i + 1 < len(main) else None
            nexts = [[(nxt, j)] for j in range(3)] if nxt else None
            if nxt and nxt.endswith("m0"):
                nexts[2].append((f"{nxt[:-2]}x", 0))
            j0 = str(feet[sgn, "start"]) if i == 0 else f"{P}{tag}{key}0"
            j1 = str(feet[sgn, "end"]) if nxt is None else f"{P}{tag}{key}1"
            lanes(key, t0, t1, three, j0, j1, nexts, ring.limit)
        for k, (c, name, *_) in enumerate(stops):
            first = k == 0
            final = k == n_ic - 1
            last = stops[k - 1][0] - S0 + AUX_L if k else 0.0      # 上一座交流道的加速車道終點
            a, z = c + S0 - AUX_L, c - S0 + AUX_L          # 減速車道起點、加速車道終點
            after = "e0" if final else f"{k + 1}p0"
            # 出口：減速車道 → 匝道 → 平面段；入口相反
            lanes(f"{k}x", a + GAP, c + S0, [AUX], f"{P}{tag}{k}x0", f"{P}{tag}{k}x1", [[(f"{k}xr", 0)]], 80)
            lanes(f"{k}xr", c + S0, c - FOOT, [lambda t: ramp_off(t - c)], f"{P}{tag}{k}x1", str(feet[sgn, k, "off"]), None, 40,
                  lambda t: ramp_y(t - c), 8.0)
            lanes(f"{k}nr", c + FOOT, c - S0, [lambda t: ramp_off(c - t)], str(feet[sgn, k, "on"]), f"{P}{tag}{k}n0", [[(f"{k}n", 0)]], 60,
                  lambda t: ramp_y(c - t), 8.0)
            lanes(f"{k}n", c - S0, z, [AUX], f"{P}{tag}{k}n0", f"{P}{tag}{k}n1", [[(after, 2)]], 90)

            # 外側邊線；加減速車道旁是可變換車道的虛線，匝道分岔處是雙白實線
            for key, t0, t1, style in (("s", last, a, "shoulder"), ("x", a, c + S0, "dashed"), ("xg", c + S0, c + SEP, "double_white"),
                                       ("t", c + SEP, c - SEP, "shoulder"), ("ng", c - SEP, c - S0, "double_white"), ("n", c - S0, z, "dashed")):
                line(f"{k}{key}", t0, t1, edge, style)
            if final:
                line(f"{k}e", z, T, edge, "shoulder")
            half = (last + a) / 2
            for f, y, name_, far in ((lambda u: u, ramp_y, "x", (0.0 if first else half) - c), (lambda u: -u, lambda u: ramp_y(-u), "n", None)):
                if far is None:   # 入口側到下一座交流道的中點；最後一座到終點
                    far = (T if final else (z + stops[k + 1][0] + S0 - AUX_L) / 2) - c
                o = lambda t, f=f: ramp_off(f(t - c))
                yt = lambda t, y=y: y(t - c)
                rng = lambda u0, u1, f=f: sorted((c + f(u0), c + f(u1)))
                line(f"{k}{name_}r", *rng(S0, -FOOT), lambda t: o(t) + 1.75, "edge", yt)
                line(f"{k}{name_}l", *rng(SEP, -FOOT), lambda t: o(t) - 1.75, "edge", yt)
                line(f"{k}{name_}a", *rng(S0 - AUX_L + GAP, S0), AUX + 1.75, "edge")
                m["decks"].append({"pts": path(sgn, *rng(S0 - AUX_L, S0), 14.1), "wl": 1.0, "wr": 0.95})
                m["decks"].append({"pts": path(sgn, *rng(S0, -FOOT), o, yt, 8.0), "wl": RAMP_W, "wr": RAMP_W})
                # 護欄在加減速車道處往外讓
                outer = lambda t, f=f: SHOULDER + (AUX + RAMP_W - SHOULDER) * smooth((f(t - c) - (S0 - AUX_L)) / 30)
                m["barriers"].append({"pts": path(sgn, c + far, c + f(S0), outer)
                                      + path(sgn, c + f(S0), c + f(-FOOT), lambda t: o(t) + RAMP_W, yt, 8.0)[1:]})
                m["barriers"].append({"pts": [ring.at(sgn, c + f(SEP), SHOULDER, y(f(SEP)))]
                                      + path(sgn, c + f(SEP), c + f(-FOOT), lambda t: o(t) - RAMP_W, yt, 8.0)})
            m["barriers"].append({"pts": path(sgn, c + SEP, c - SEP, SHOULDER)})

            if c + S0 - half > 150:
                gantry(half, SHOULDER + 0.6, f"{name}出口 {round((c + S0 - half) / 50) * 50}m")
            gantry(a + 60, AUX + RAMP_W + 0.6, f"{name}出口")
            if not final:
                gantry(c + SEP + 60, SHOULDER + 0.6, f"下一出口 {stops[k + 1][1]}")
            m["signs"].append({"kind": "limit", "text": str(ring.limit), "pos": ring.at(sgn, c + 20.0, SHOULDER + 0.35, H),
                               "dir": list(ring.direction(sgn, c + 20.0))})

    # 橋墩：找離路面夠遠的位置，放不下就跳過（跨越馬路時跨距較長）
    circle = [(math.cos(k * math.pi / 8), math.sin(k * math.pi / 8)) for k in range(16)]
    free = lambda p: all(paved.dist_in(add(p, mul(o, r))) == 0 for o in circle for r in (0.1, 2.2, 4.5))

    def piers(y, pos, t0, t1, w, d):
        t, last = t0, t0 - 99
        while t <= t1:
            if y(t) > SIDE_OPEN and t - last >= 28 and free(pos(t)[:2]):
                m["piers"].append({"pos": pos(t), "dir": list(d(t)), "w": w})
                last = t
            t += 4.0

    piers(lambda t: ring.height(1, t), lambda t: ring.at(1, t, 0.0, ring.height(1, t)), 0, T - 28, 2 * SHOULDER - 4, lambda t: ring.direction(1, t))
    for sgn in (1, -1):
        for c, *_ in ring.stops(sgn):
            for k in (1, -1):   # 出口、入口匝道
                lo, hi = sorted((c + k * (S0 + SPLIT), c - k * FOOT))
                y = lambda t, k=k: ramp_y(k * (t - c))
                piers(y, lambda t, k=k: ring.at(sgn, t, ramp_off(k * (t - c)), y(t)), lo, hi, 3.0, lambda t: ring.direction(sgn, t))
    for s in m["signs"]:
        s["dir"] = [round(v, 4) for v in s["dir"]]
