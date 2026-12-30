"""各城市的路網：每座城市是一組「有名字的道路線」，交會處自動變成路口。

幹道照各城市實際的道路特色擺（台北棋盤加斜切的羅斯福路、基隆路；台中從車站放射；高雄南北長；宜蘭舊城一圈環狀路；
花蓮順著海岸；台東斜交）。巷弄（loc）鋪在幹道之間，會撞到幹道路口附近或變成斷頭路的那幾段自動拿掉。
主要幹道（primary）的快車道禁行機車；四車道的次要幹道（secondary）不禁。
座標：+x 東、-z 北（公尺）。
"""
import math
from collections import Counter, defaultdict

import gen_streets
from gen_streets import crossings, inside, near_line
from geo import add, length, mul, point_at, poly_len, right_of, sub

NEAR = 60.0           # 巷弄路口離幹道上其他路口至少多遠
SHORT = 38.0          # 巷弄路段至少多長
SNAP = 3.0            # 這麼近的交點算同一個路口


def road(pts, hw="primary", name="", lanes=4, open_=False, **extra):
    """open_：兩端不必接在別條路上（之後接城外的路）；其他的路超出最外側路口的部分會切掉。"""
    return {"pts": [tuple(map(float, p)) for p in pts], "hw": hw, "name": name, "lanes": lanes, "open": open_, "extra": extra,
            "loc": hw == "residential"}


def loc(pts, **extra):
    return road(pts, "residential", "", None, **extra)


def grid(c, rot, cols, rows, skew=0.0):
    """棋盤：cols 是南北向的路 (離中心的東西距離, 等級, 路名, 車道數[, 慢車道])，rows 是東西向的；只有距離的是巷弄。
    skew：南北向的路再多轉幾度，變成斜交。回傳 (道路線, 外框)。"""
    a, b = math.radians(rot), math.radians(rot + skew)
    at = lambda u, v: (c[0] + u * math.cos(a) - v * math.sin(b), c[1] + u * math.sin(a) + v * math.cos(b))
    us, vs = [x[0] for x in cols], [x[0] for x in rows]
    over = 5.0
    out = []
    for items, line in ((cols, lambda u: [at(u, vs[0] - over), at(u, vs[-1] + over)]), (rows, lambda v: [at(us[0] - over, v), at(us[-1] + over, v)])):
        for d, *spec in items:
            if not spec:
                out.append(loc(line(d)))
            else:
                hw, name, lanes, *slow = spec
                out.append(road(line(d), hw, name, lanes, **({"slow": True} if slow else {})))
    return out, [at(us[0], vs[0]), at(us[-1], vs[0]), at(us[-1], vs[-1]), at(us[0], vs[-1])], at


def radial(c, axis, spokes, arcs):
    """放射加環狀：spokes 是 (離中軸角度, 起半徑, 迄半徑, 等級, 路名, 車道數[, 慢車道])，arcs 是 (半徑, 起角, 迄角, 等級, 路名, 車道數)。
    等級 None 是巷弄。回傳 (道路線, 外框, 座標函式)。"""
    at = lambda r, a: (c[0] + r * math.sin(math.radians(axis + a)), c[1] - r * math.cos(math.radians(axis + a)))
    out = []
    for a, r0, r1, hw, name, lanes, *slow in spokes:
        pts = [at(r0 - 4.0 if r0 else 0.0, a), at(r1 + 4.0, a)]
        out.append(road(pts, hw, name, lanes, **({"slow": True} if slow else {})) if hw else loc(pts))
    for r, a0, a1, hw, name, lanes in arcs:
        # 折點落在每 1 度的整數角，放射道路剛好交在折點上
        step = max(1, int(math.degrees(12.0 / r)))
        pts = [at(r, a) for a in sorted({*range(a0, a1 + 1, step), a1, *(s[0] for s in spokes if a0 <= s[0] <= a1)})]
        out.append(road(pts, hw, name, lanes) if hw else loc(pts))
    reach = lambda a: max([r for r, a0, a1, *_ in arcs if any(a0 <= x <= a1 for x in (a, a + 360, a - 360))], default=0.0)
    return out, [at(reach(a) + 1.0, a) for a in range(0, 360, 6)], at


class Town:
    """clear：城市外圍這個距離內地形是平地。"""

    def __init__(self, name, lines, outline, clear=140.0):
        self.name, self.lines, self.outline, self.clear = name, lines, outline, clear
        self.loop = outline + outline[:1]
        self.nodes = []
        self.used = set()
        self.stops = [[] for _ in lines]      # 每條路上的路口 [(里程, 點)]

    def _node(self, p):
        q = next((q for q in self.nodes if length(sub(q, p)) < SNAP), None)
        if q is None:
            q = (round(p[0], 2), round(p[1], 2))
            self.nodes.append(q)
        return q

    def _stop(self, i, s, q):
        if all(q != x for _, x in self.stops[i]) or abs(s - next(t for t, x in self.stops[i] if x == q)) > 30.0:   # 繞一圈的路頭尾是同一個路口
            self.stops[i].append((s, q))
            self.stops[i].sort()

    def interchange(self, name, freeway, reach):
        """名為 name 的路跨過國道 freeway：在兩側 reach 公尺（垂直國道量）各留一個接匝道的路口。回傳 (國道里程, 行進方向右側的路口, 左側的路口)。"""
        for i, w in enumerate(self.lines):
            hits = crossings(w["pts"], freeway) if w["name"] == name else []
            if hits:
                s, at = hits[0]
                sf = min(crossings(freeway, w["pts"]), key=lambda h: length(sub(h[1], at)))[0]
                df, dw = point_at(freeway, sf)[1], point_at(w["pts"], s)[1]
                k = reach / abs(df[0] * dw[1] - df[1] * dw[0])
                pair = []
                for t in (s - k, s + k):
                    q = self._node(point_at(w["pts"], t)[0])
                    self._stop(i, t, q)
                    pair.append(q)
                side = lambda q: sub(q, at)[0] * right_of(df)[0] + sub(q, at)[1] * right_of(df)[1]
                return (sf, *sorted(pair, key=side, reverse=True))
        raise ValueError(f"{name} 沒有跨過國道")

    def junction_at(self, name, p):
        """名為 name 的路上離 p 最近處留一個路口（接城外的路用）。"""
        best = None
        for i, w in enumerate(self.lines):
            if w["name"] != name:
                continue
            run = 0.0
            for a, b in zip(w["pts"], w["pts"][1:]):
                ab = sub(b, a)
                L = length(ab)
                t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / (L * L)))
                q = add(a, mul(ab, t))
                if best is None or length(sub(q, p)) < best[0]:
                    best = (length(sub(q, p)), i, run + t * L, q)
                run += L
        q = self._node(best[3])
        self._stop(best[1], best[2], q)
        return q

    def build(self, rng, dead=0, oneway=0.0, low=(), hill=lambda p: 0.0):
        """算出所有路口。dead：死巷數；oneway：巷弄裡單行道的比例；low：巷弄不能穿過的線（高架橋降到地面處）；hill：山的高度，巷弄不上山。"""
        climbs = lambda a, b: any(hill(add(a, mul(sub(b, a), k / 10))) > 1.0 for k in range(11))
        main = [i for i, w in enumerate(self.lines) if not w["loc"]]
        local = [i for i, w in enumerate(self.lines) if w["loc"]]
        for i in main:
            for j in main:
                if j != i:
                    for s, p in crossings(self.lines[i]["pts"], self.lines[j]["pts"]):
                        self._stop(i, s, self._node(p))
        for i in main:
            w = self.lines[i]
            if w["open"]:
                for s, p in ((0.0, w["pts"][0]), (poly_len(w["pts"]), w["pts"][-1])):
                    if all(abs(s - t) > SNAP for t, _ in self.stops[i]):
                        self._stop(i, s, self._node(p))
            for (s0, a), (s1, b) in zip(self.stops[i], self.stops[i][1:]):
                if s1 - s0 < 45.0:
                    print(f"{self.name}：{w['name']} 的路口太近 {s1 - s0:.0f}m，在 {a}")
        # 巷弄：離幹道既有路口太近的交點不能用
        segs = []       # (第幾條, 里程, 點, 里程, 點)
        on_main = defaultdict(list)   # 幹道 -> [(里程, 路口)]
        for i in main:
            on_main[i] = list(self.stops[i])
        ends = {i: (min(s for s, _ in on_main[i]), max(s for s, _ in on_main[i])) for i in main if on_main[i]}
        for i in local:
            pts, hits = self.lines[i]["pts"], []
            for j in range(len(self.lines)):
                if j == i:
                    continue
                for s, p in crossings(pts, self.lines[j]["pts"]):
                    if self.lines[j]["loc"]:
                        hits.append((s, self._node(p), True))
                        continue
                    sj = min(crossings(self.lines[j]["pts"], pts), key=lambda h: length(sub(h[1], p)))[0]
                    if j not in ends or not ends[j][0] - 1.0 <= sj <= ends[j][1] + 1.0:
                        continue   # 幹道這一段已經切掉
                    q = self._node(p)
                    here = any(q == x for _, x in on_main[j])
                    ok = here or all(abs(sj - t) >= NEAR for t, _ in on_main[j])
                    if ok and not here:
                        on_main[j].append((sj, q))
                    hits.append((s, q, ok))
            hits.sort()
            for (s0, a, ok0), (s1, b, ok1) in zip(hits, hits[1:]):
                if ok0 and ok1 and s1 - s0 >= SHORT and not any(crossings([a, b], line) for line in low) and not climbs(a, b):
                    segs.append((i, s0, a, s1, b))
        through = {q for i in main for _, q in on_main[i]}
        while True:   # 斷頭的巷弄一段一段收掉
            deg = Counter(q for _, _, a, _, b in segs for q in (a, b))
            keep = [x for x in segs if all(q in through or deg[q] > 1 for q in (x[2], x[4]))]
            if len(keep) == len(segs):
                break
            segs = keep
        self.segs = segs
        live = {q for _, _, a, _, b in segs for q in (a, b)}
        for i in main:
            for s, q in on_main[i]:
                if q in live:
                    self._stop(i, s, q)
        self.oneway = {i for i in local if rng.random() < oneway}
        self.dead = []
        for i, s0, a, s1, b in rng.sample(segs, len(segs)):
            if len(self.dead) >= dead:
                break
            if s1 - s0 < 95.0 or i in self.oneway:
                continue
            q, d = point_at(self.lines[i]["pts"], (s0 + s1) / 2)
            side = mul(right_of(d), rng.choice((-1, 1)))
            tip = add(q, mul(side, 42.0))
            others = [w["pts"] for j, w in enumerate(self.lines) if j != i]
            if all(near_line(add(q, mul(side, t)), o) > 24.0 for t in (20.0, 42.0) for o in others) and not climbs(q, tip):
                self.dead.append((i, (s0 + s1) / 2, self._node(q), tip))

    def ways(self, node, way):
        for i, w in enumerate(self.lines):
            if w["loc"] or len(self.stops[i]) < 2:
                continue
            way([node(p) for p in self._run(w["pts"], self.stops[i])], w["hw"], w["name"], w["lanes"], **w["extra"])
        for i, s0, a, s1, b in self.segs:
            mid = [(s, q) for j, s, q, _ in self.dead if j == i and s0 < s < s1]
            way([node(p) for p in self._run(self.lines[i]["pts"], [(s0, a), *mid, (s1, b)])], "residential", "", None, i in self.oneway, **self.lines[i]["extra"])
        for _, _, q, tip in self.dead:
            way([node(q), node(tip)], "living_street", "")

    @staticmethod
    def _run(pts, stops):
        """沿著路從第一個到最後一個路口的點；離路口太近的折點拿掉，路口方向才穩定。"""
        run, shape = 0.0, []
        for k, p in enumerate(pts):
            run += length(sub(p, pts[k - 1])) if k else 0.0
            if stops[0][0] < run < stops[-1][0] and all(abs(run - s) > 6.0 for s, _ in stops):
                shape.append((run, p))
        return [p for _, p in sorted([*stops, *shape], key=lambda x: x[0])]

    # ---------- 給國道、台 9 線等城外道路接 ----------

    def port(self, target):
        """外圍上離 target 最近、還沒用過的幹道路口。"""
        ends = {q for i, w in enumerate(self.lines) if not w["loc"] for _, q in self.stops[i] if near_line(q, self.loop) < 6.0} - self.used
        p = min(ends, key=lambda q: length(sub(q, target)))
        self.used.add(p)
        return p

    def inside(self, p, pad=0.0):
        return self.outside(p, pad) <= 0.0

    def outside(self, p, pad=0.0):
        """p 在（往外擴 pad 的）城市範圍外多遠，在範圍內是 0。"""
        return 0.0 if inside(p, self.outline) else max(0.0, near_line(p, self.loop) - pad)


# ---------- 台北 ----------

CIRCLE = ((610.0, 145.0), 58.0)       # 仁愛敦化圓環：中心、半徑


def taipei():
    """棋盤：忠孝、仁愛、信義等東西向 × 中山、復興、敦化等南北向；羅斯福路、基隆路斜切；西、南以淡水河與新店溪為界，過橋是三重、永和。"""
    x0, x1 = -1200, 1255
    bank = gen_streets.spline([(-1115, -1010), (-1118, -600), (-1138, -100), (-1168, 400), (-1112, 850), (-770, 1115), (-240, 1226), (150, 1196), (440, 1228)])
    (cx, cz), r = CIRCLE
    circle = [(cx + r * math.cos(math.radians(a)), cz - r * math.sin(math.radians(a))) for a in range(90, 451, 9)]
    lines = [
        road(bank, "trunk", "環河快速道路", 4),
        road([(-870, -1005), (-870, -60)], "secondary", "延平路", 2), road([(-870, -65), (-870, 1080)], "primary", "中華路", 4),
        road([(-620, -1585), (-620, -1000)], "primary", "承德路", 4), road([(-620, -1005), (-620, 1455)], "primary", "重慶路", 4),
        road([(-370, -1585), (-370, 325)], "primary", "中山路", 6, slow=True),
        road([(-110, -1005), (-110, 905)], "primary", "新生路", 4),
        road([(370, -1005), (370, 745)], "primary", "復興路", 6),
        road([(610, -1005), (610, cz - r + 4)], "primary", "敦化北路", 6), road([(610, cz + r - 4), (610, 565)], "primary", "敦化南路", 6),
        road([(850, -1585), (850, -795)], "primary", "成功路", 4), road([(850, -805), (850, 150)], "primary", "光復路", 4),
        road(gen_streets.spline([(1152, -805), (1130, -610), (1040, -60), (868, 320), (755, 560), (570, 800), (430, 960), (325, 1135)]), "primary", "基隆路", 6),
        road([(1250, -805), (1250, 325)], "secondary", "松仁路", 2),
        road(gen_streets.spline([(-370, 320), (-320, 420), (-250, 560), (-120, 880), (50, 1060), (325, 1130), (432, 1290), (445, 1450), (430, 1750), (428, 2000)]),
             "primary", "羅斯福路", 6),
        road([(x0, -1000), (615, -1000)], "secondary", "民族路", 4),
        road([(-1485, -800), (x1, -800)], "primary", "民權路", 6),
        road([(x0, -610), (x1, -610)], "primary", "民生路", 4),
        road([(x0, -410), (x1, -410)], "primary", "南京路", 6),
        road([(-2230, -60), (1250, -60)], "primary", "忠孝路", 6, True, slow=True),
        road([(-375, cz), (cx - r + 4, cz)], "primary", "仁愛路", 6), road([(cx + r - 4, cz), (1000, cz)], "primary", "仁愛路", 6),
        road([(-1210, 320), (1990, 320)], "primary", "信義路", 6),
        road([(-1210, 560), (760, 560)], "primary", "和平路", 4),
        road([(-115, 740), (620, 740)], "secondary", "辛亥路", 4),
        road(circle, "primary", "仁愛圓環", 3, oneway=True),
        # 名字各自不同的次要街道
        road([(-245, -805), (-245, 150)], "tertiary", "林森路", None), road([(-1200, -250), (1255, -250)], "tertiary", "長安路", None),
        # 北岸：士林、內湖；對岸：三重、永和
        road(gen_streets.spline([(-900, -1580), (-370, -1580), (300, -1580), (850, -1580), (1350, -1640), (1800, -1570), (2030, -1400), (2060, -1180), (2060, -900),
                                 (2030, -400), (1985, 320), (1900, 850), (1740, 1250), (1495.93, 1503.21)]), "secondary", "台2線", 2, True, kind="rural"),
        road(gen_streets.spline([(1250, -60), (1330, -90), (1450, -400), (1530, -850), (1700, -1120), (2065, -1180)]), "secondary", "台5線", 2, kind="rural"),
        road(gen_streets.spline([(-1480, -805), (-1480, -60), (-1500, 450), (-1330, 1080), (-950, 1420), (-620, 1450), (0, 1450), (450, 1450)]), "primary", "中正路", 4),
        road([(-1615, -400), (-1475, -400)], "tertiary", "三和路", None), road([(-1615, 250), (-1475, 250)], "tertiary", "重新路", None),
    ]
    for x in (-745, -495, 0, 250, 490, 730, 970):
        lines.append(loc([(x, -1000), (x, 1230)]))
    lines.append(loc([(-990, -1000), (-990, 1000)]))
    for z in (-905, -705, -510, -322, -148, 35, 225, 440, 650, 850, 1000):
        lines.append(loc([(-1200, z), (1250, z)]))
    for x in (-495, -200, 100, 350, 600):
        lines.append(loc([(x, -1585), (x, -1490)]))
    lines += [loc([(-620, -1490), (850, -1490)]), loc([(-1610, -800), (-1610, 440)]), loc([(-1610, -600), (-1475, -600)]), loc([(-1610, -230), (-1475, -230)]),
              loc([(-1610, 100), (-1475, 100)]), loc([(-1610, 440), (-1475, 440)]),
              loc([(-400, 1450), (-400, 1600)]), loc([(-150, 1450), (-150, 1600)]), loc([(150, 1450), (150, 1600)]), loc([(-620, 1600), (435, 1600)]), loc([(-620, 1450), (-620, 1605)])]
    outline = [(-1100, -1045), (-900, -1625), (900, -1625), (1340, -1000), (1340, 400), (900, 640), (480, 1215), (150, 1205), (-240, 1238), (-780, 1125),
               (-1125, 855), (-1180, 400), (-1150, -100), (-1130, -600)]
    return Town("台北", lines, outline, clear=20.0)


# 過橋的市街也是市區（鋪面、車流）：三重、永和
SUBURBS = [[(-1660, -850), (-1310, -850), (-1310, 450), (-1660, 450)], [(-660, 1400), (470, 1400), (470, 1640), (-660, 1640)]]


# ---------- 其他城市 ----------

STATION = (-1950.0, 3750.0)           # 台中車站


def taichung():
    """從車站往西北放射：台灣大道是中軸，五權、忠明、文心、環中路一圈圈串起來；車站後方是比較小的東區、南區。"""
    spokes = [(0, 0, 1030, "primary", "台灣大道", 6, True), (-84, 0, 1030, "primary", "復興路", 4), (84, 0, 1030, "primary", "進化路", 4),
              (-56, 170, 1030, "primary", "五權西路", 4), (-28, 170, 1030, "primary", "向上路", 4), (28, 170, 1030, "primary", "中清路", 4),
              (56, 170, 1030, "primary", "崇德路", 4), (180, 0, 520, "primary", "建成路", 4)]
    spokes += [(a, 520, 1030, "secondary", n, 2) for a, n in ((-70, "南屯路"), (-42, "大墩路"), (-14, "精誠路"), (14, "漢口路"), (42, "山西路"), (70, "北屯路"))]
    spokes += [(a, 760, 1030, None, "", None) for a in range(-77, 78, 14)]
    spokes += [(a, 170, 520, None, "", None) for a in (116, 148, 212, 244)]
    arcs = [(170, 0, 360, "primary", "三民路", 4), (300, -84, 84, "secondary", "五權路", 4), (300, 84, 276, "secondary", "和平街", 2),
            (520, 84, 276, "secondary", "振興路", 4), (520, -84, 84, "primary", "忠明路", 4), (760, -84, 84, "primary", "文心路", 4),
            (1030, -84, 84, "primary", "環中路", 6)]
    arcs += [(r, -84, 84, None, "", None) for r in (410, 640, 895)]
    lines, outline, at = radial(STATION, 306.0, spokes, arcs)
    town = Town("台中", lines, outline)
    town.at = at
    return town


def kaohsiung():
    """南北長、東西短：中華、中山／博愛、民族路是最寬的南北幹道，西邊臨港；愛河由北往南穿過市區再往西出海。"""
    P, S = "primary", "secondary"
    rows = [(-1100, S, "明誠路", 2), (-975,), (-850, S, "同盟路", 4), (-665,), (-480, P, "九如路", 6), (-355,), (-230, P, "建國路", 4), (-105,),
            (20, S, "七賢路", 4), (145,), (270, P, "中正路", 6), (540, P, "五福路", 4), (670,), (800, S, "三多路", 4), (950,), (1100, S, "凱旋路", 2)]
    cols = [(-500, P, "成功路", 4), (-330, P, "中華路", 8, True), (140,), (300, P, "民族路", 8, True), (500, S, "大順路", 2)]
    lines, outline, at = grid((-2700, 7900), -12, cols, rows)
    lines += [road([at(-20, -1105), at(-20, -480)], P, "博愛路", 8, slow=True), road([at(-20, -480), at(-20, 1105)], P, "中山路", 8, slow=True),
              loc([at(-175, 535), at(-175, 1105)]), loc([at(-25, 400), at(505, 400)])]   # 其餘是愛河
    town = Town("高雄", lines, outline)
    town.at = at
    return town


def hualien():
    """棋盤順著海岸傾斜，南北長。"""
    P, S = "primary", "secondary"
    cols = [(-250, S, "中央路", 2), (-125,), (0, P, "中山路", 4), (120,), (250, S, "海岸路", 2)]
    rows = [(-400, S, "民權路", 2), (-290,), (-170, P, "中正路", 4), (-60,), (60, P, "中華路", 4), (175,), (290,), (400, S, "建國路", 2)]
    lines, outline, _ = grid((620, 3700), 15, cols, rows)
    return Town("花蓮", lines, outline)


def yilan():
    """舊城：中山路、神農路十字交會，外面兩圈環狀路，街道往外放射。"""
    S = "secondary"
    spokes = [(0, 0, 330, S, "中山路", 2), (180, 0, 330, S, "中山路", 2), (90, 0, 330, S, "神農路", 2), (270, 0, 330, S, "神農路", 2)]
    spokes += [(a, 145, 330, None, "", None) for a in (45, 135, 225, 315)]
    lines, outline, _ = radial((1450, 1830), 8.0, spokes, [(145, 0, 360, S, "舊城路", 2), (235, 0, 360, None, "", None), (330, 0, 360, S, "環市路", 2)])
    return Town("宜蘭", lines, outline)


def taitung():
    """斜交的棋盤：更生路、中華路與海岸路不是直角。"""
    S = "secondary"
    cols = [(-240, S, "更生路", 2), (-120,), (0, S, "中華路", 2), (120,), (240, S, "海濱路", 2)]
    rows = [(-180, S, "中興路", 2), (-90,), (0, S, "正氣路", 2), (90,), (180, S, "大同路", 2)]
    lines, outline, _ = grid((-950, 7550), 8, cols, rows, 17.0)
    return Town("台東", lines, outline)


# 彰化、雲林的平原：縣道與農路，中間是農田
PLAIN = {"x": (-3250, -2920, -2610, -2280, -1950), "z": (4760, 4990, 5220, 5450)}


def plain(north, south):
    """north、south：縣道153 兩端接台中與台20 線的路口。回傳 (Town, 農田範圍)。"""
    xs, zs = PLAIN["x"], PLAIN["z"]
    farm = {"kind": "rural", "lw": gen_streets.FARM_LW}
    lines = [road(gen_streets.spline([north, (xs[2], zs[0]), (xs[2], zs[2]), south]), "tertiary", "縣道153", None, True, kind="rural"),
             road([(xs[0] - 5, zs[1]), (xs[-1] + 5, zs[1])], "tertiary", "縣道145", None, kind="rural")]
    for z in (zs[0], zs[2], zs[3]):
        lines.append(road([(xs[0] - 5, z), (xs[-1] + 5, z)], "unclassified", "", None, **farm))
    for x in (xs[0], xs[1], xs[3], xs[4]):
        lines.append(road([(x, zs[0] - 5), (x, zs[-1] + 5)], "unclassified", "", None, **farm))
    faces = [[(a, c), (b, c), (b, d), (a, d)] for a, b in zip(xs, xs[1:]) for c, d in zip(zs, zs[1:])]
    return Town("平原", lines, [(xs[0], zs[0]), (xs[-1], zs[0]), (xs[-1], zs[-1]), (xs[0], zs[-1])], clear=20.0), faces
