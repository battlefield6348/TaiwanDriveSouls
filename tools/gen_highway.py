"""環狀高架國道：繞市區一圈，雙向各三車道加路肩、中央護欄。

沿環線里程 s（順時針）定位；每個行進方向用自己的里程 t = 方向 × s，t 永遠往前增加：
sgn = 1 順時針走內側（靠市區），sgn = -1 逆時針走外側。
每座交流道跨過一條幹道，兩個方向各一進一出：出口匝道在幹道之前落地，入口匝道從幹道之後上去，
平面端接在幹道上離環線中心 gen_streets.RAMP_NODE 的路口（內、外側各一個）。
橋面 decks 與路面 roads 分開存：同一個位置可能橋上橋下各有一層路。
"""
import math

from geo import add, length, mul, norm, point_at, poly_len, right_of, smooth, sub

H = 10.0             # 橋面高度：橋下淨高要讓 8m 路燈與跨路牌通過
MID = 1.0            # 中線到內側車道
LANE_W = 3.3
SHOULDER = 13.4      # 外側護欄（路肩外緣）離中線
AUX = 12.55          # 加減速車道中心離中線
RAMP_W = 2.5         # 匝道半寬
RAMP_OFF = 26.0      # 匝道落地時離中線
FOOT = 80.0          # 匝道落地處離交流道中心（沿環線）
SPLIT, DROP = 80.0, 170.0   # 匝道與主線分開的長度、下降的長度
AUX_L = 110.0        # 加減速車道長（含漸變段）
GAP = 35.0           # 車道分段之間留給 NPC 變換車道的長度
S0 = -FOOT - SPLIT - DROP   # 出口匝道開始離開主線處，相對交流道中心
SIDE_OPEN = 6.0      # 橋面低於這個高度時兩側做實心擋土牆
NAMES = {"中正路": ("中正東路", "中正西路"), "中山路": ("中山北路", "中山南路"), "復興路": ("復興北路", "復興南路")}


def ramp_off(u):
    """出口匝道中心離中線多遠（u：相對交流道中心的里程）；入口匝道是 ramp_off(-u)。"""
    if u < S0 + SPLIT:
        return AUX + (17.5 - AUX) * smooth((u - S0) / SPLIT)
    return 17.5 + (RAMP_OFF - 17.5) * smooth((u - S0 - SPLIT) / DROP)


def ramp_y(u):
    return H if u < S0 + SPLIT else H * (1 - smooth((u - S0 - SPLIT) / DROP))


SEP = S0             # 匝道內側護欄離開主線護欄的位置
while ramp_off(SEP) - RAMP_W < SHOULDER + 0.4:
    SEP += 1.0


class Ring:
    def __init__(self, net):
        self.pts = net.ring
        self.len = poly_len(self.pts)
        self.exits = []   # (里程, 名稱, 內側路口, 外側路口)
        for s, name, inner, outer in net.interchanges:
            p, k = point_at(self.pts, s)[0], 0 if name == "中正路" else 1
            self.exits.append((s, NAMES[name][int(p[k] < 0) if k == 0 else int(p[k] > 0)], inner, outer))

    def at(self, sgn, t, off, y=None):
        """行進方向 sgn、里程 t、離中線右側 off 處。"""
        s = (sgn * t) % self.len
        p = point_at(self.pts, s)[0]
        d = norm(sub(point_at(self.pts, (s + 6) % self.len)[0], point_at(self.pts, (s - 6) % self.len)[0]))
        q = add(p, mul(right_of(mul(d, sgn)), off))
        return [round(q[0], 2), round(q[1], 2)] + ([] if y is None else [round(y, 2)])

    def direction(self, sgn, t):
        return norm(sub(self.at(sgn, t + 2, 0), self.at(sgn, t - 2, 0)))

    def stops(self, sgn):
        """這個方向依序經過的交流道 [(t, 名稱, 平面路口, 內側路口, 外側路口)]，t 遞增且在一圈之內。"""
        return sorted(((sgn * s) % self.len, name, inner if sgn == 1 else outer, inner, outer) for s, name, inner, outer in self.exits)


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
    return feet


def build(m, paved, ring, feet):
    m["decks"], m["barriers"], m["piers"] = [], [], []
    T = ring.len

    def path(sgn, t0, t1, off, y=lambda t: H, step=10.0):
        n = max(1, math.ceil(abs(t1 - t0) / step))
        ts = [t0 + (t1 - t0) * k / n for k in range(n + 1)]
        return [ring.at(sgn, t, off(t) if callable(off) else off, y(t)) for t in ts]

    m["decks"].append({"pts": path(1, 0, T, 0.0), "wl": SHOULDER, "wr": SHOULDER})
    m["barriers"].append({"pts": path(1, 0, T, 0.0)})
    for sgn, tag in ((1, "e"), (-1, "w")):
        stops = ring.stops(sgn)
        n_ic = len(stops)

        def lanes(key, t0, t1, offs, j0, j1, nexts, limit, y=lambda t: H, step=10.0):
            for i, off in enumerate(offs):
                ln = {"id": f"h{tag}{key}f_l{i}", "type": "through", "road": "國道匝道" if key.endswith("r") else "環狀高速公路", "hw": "motorway",
                      "center": path(sgn, t0, t1, off, y, step), "j0": j0, "j1": j1, "i": i, "n": len(offs), "group": "",
                      "limit": limit, "no_scooter": True, "oneway": True}
                if nexts:   # NPC 只能接這些車道（其他車道在 traffic.gd 依路口角度推算）
                    ln["next"] = [f"h{tag}{k}f_l{n}" for k, n in nexts[i]]
                m["lanes"].append(ln)

        def line(key, t0, t1, off, style, y=lambda t: H):
            m["lines"].append({"id": f"h{tag}_{key}", "pts": path(sgn, t0, t1, off, y), "style": style})

        def gantry(t, post, text):   # 跨路牌的立柱在護欄外（road_signs.gd：立柱在寬度一半再往外 0.85m）
            m["signs"].append({"kind": "gantry", "pos": ring.at(sgn, t, post - 6.35, H), "dir": list(ring.direction(sgn, t)),
                               "width": 11.0, "text": text})

        three = [MID + (i + 0.5) * LANE_W for i in range(3)]
        edge = MID + 3 * LANE_W + 0.05
        for k in (1, 2):
            line(f"d{k}", 0, T, MID + k * LANE_W, "dashed")
        line("in", 0, T, MID - 0.15, "yellow_solid")
        for k, (c, name, *_) in enumerate(stops):
            before = stops[k - 1][0] - (T if k == 0 else 0)
            a, z = c + S0 - AUX_L, c - S0 + AUX_L          # 減速車道起點、加速車道終點
            last = before - S0 + AUX_L                      # 上一座交流道的加速車道終點
            nk = (k + 1) % n_ic
            # 兩座交流道之間 → 本座交流道旁，每段約 200m，NPC 才會平均分布
            segs = []
            for name_, t0, t1 in (("p", last + GAP, a), ("m", a + GAP, z)):
                n = max(1, round((t1 - t0) / 200))
                segs += [(f"{k}{name_}{j}", t0 + (t1 - t0) * j / n, t0 + (t1 - t0) * (j + 1) / n) for j in range(n)]
            keys = [s[0] for s in segs] + [f"{nk}p0"]
            for (key, t0, t1), nxt in zip(segs, keys[1:]):
                nexts = [[(nxt, i)] for i in range(3)]
                if nxt == f"{k}m0":
                    nexts[2].append((f"{k}x", 0))
                lanes(key, t0, t1, three, f"h{tag}{key}0", f"h{tag}{key}1", nexts, 100)
            # 出口：減速車道 → 匝道 → 平面段；入口相反
            lanes(f"{k}x", a + GAP, c + S0, [AUX], f"h{tag}{k}x0", f"h{tag}{k}x1", [[(f"{k}xr", 0)]], 80)
            lanes(f"{k}xr", c + S0, c - FOOT, [lambda t: ramp_off(t - c)], f"h{tag}{k}x1", str(feet[sgn, k, "off"]), None, 40,
                  lambda t: ramp_y(t - c), 8.0)
            lanes(f"{k}nr", c + FOOT, c - S0, [lambda t: ramp_off(c - t)], str(feet[sgn, k, "on"]), f"h{tag}{k}n0", [[(f"{k}n", 0)]], 60,
                  lambda t: ramp_y(c - t), 8.0)
            lanes(f"{k}n", c - S0, z, [AUX], f"h{tag}{k}n0", f"h{tag}{k}n1", [[(f"{nk}p0", 2)]], 90)

            # 外側邊線；加減速車道旁是可變換車道的虛線，匝道分岔處是雙白實線
            for key, t0, t1, style in (("s", last, a, "shoulder"), ("x", a, c + S0, "dashed"), ("xg", c + S0, c + SEP, "double_white"),
                                       ("t", c + SEP, c - SEP, "shoulder"), ("ng", c - SEP, c - S0, "double_white"), ("n", c - S0, z, "dashed")):
                line(f"{k}{key}", t0, t1, edge, style)
            half = (last + a) / 2
            nxt_c = stops[nk][0] + (T if nk == 0 else 0)
            for f, y, name_, far in ((lambda u: u, ramp_y, "x", half - c), (lambda u: -u, lambda u: ramp_y(-u), "n", None)):
                if far is None:   # 入口側到下一座交流道的中點
                    far = (z + nxt_c + S0 - AUX_L) / 2 - c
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

            gantry(half, SHOULDER + 0.6, f"{name}出口 {round((c + S0 - half) / 50) * 50}m")
            gantry(a + 60, AUX + RAMP_W + 0.6, f"{name}出口")
            gantry(c + SEP + 60, SHOULDER + 0.6, f"下一出口 {stops[nk][1]}")
            m["signs"].append({"kind": "limit", "text": "100", "pos": ring.at(sgn, c + 20.0, SHOULDER + 0.35, H),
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

    piers(lambda t: H, lambda t: ring.at(1, t, 0.0, H), 0, T - 28, 2 * SHOULDER - 4, lambda t: ring.direction(1, t))
    for sgn in (1, -1):
        for c, *_ in ring.stops(sgn):
            for k in (1, -1):   # 出口、入口匝道
                lo, hi = sorted((c + k * (S0 + SPLIT), c - k * FOOT))
                y = lambda t, k=k: ramp_y(k * (t - c))
                piers(y, lambda t, k=k: ring.at(sgn, t, ramp_off(k * (t - c)), y(t)), lo, hi, 3.0, lambda t: ring.direction(sgn, t))
    for s in m["signs"]:
        s["dir"] = [round(v, 4) for v in s["dir"]]
