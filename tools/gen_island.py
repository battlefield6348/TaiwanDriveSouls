"""縮小版台灣：海岸線、台中／高雄／花蓮／宜蘭／台東的街區、高架的國道 1、3 號、台 9 線、北橫、中橫、南橫與中央山脈。

台北是 gen_streets 原本生成的市區（座標原點，完全不動）；其他城市與路線依真實相對位置大幅壓縮後擺放，全島南北約 18 km。
城市先用簡單的街廓（之後一個一個補細節）；國道沿用 gen_highway 的高架結構，兩端降到地面接平面道路；
山路依地形高度算出縱斷面（坡度不超過 MAX_GRADE），由 gen_country.lift 抬高路面並產生地形網格。
座標：+x 東、-z 北（公尺），與遊戲座標相同。
"""
import math
from collections import defaultdict

import gen_highway
import gen_streets
from geo import add, length, mul, norm, point_at, poly_len, right_of, seg_dist, smooth, sub

# 海岸線（逆時針，從北端富貴角開始）
COAST = [(-600, -2300), (400, -2350), (1200, -2200), (2050, -2050), (2600, -1700), (2750, -900), (2700, -300), (2950, 800),
         (3100, 2000), (3050, 3000), (2950, 4300), (2700, 5600), (2350, 7300), (2050, 8300), (1700, 9500), (1250, 10700),
         (750, 11850), (200, 12800), (-450, 13700), (-700, 14800), (-900, 16000), (-1500, 15900), (-1800, 14700), (-2100, 13500),
         (-2800, 13300), (-3500, 12900), (-3700, 12000), (-4100, 10900), (-4500, 9600), (-4400, 8600), (-4300, 7600),
         (-4000, 5700), (-3400, 3800), (-3100, 2700), (-2900, 1600), (-2700, 900), (-2500, 200), (-2300, -600), (-1900, -1500),
         (-1300, -2050)]

# 城市：中心、東西半寬、南北半高（都是街距的倍數）、旋轉角（度）、幹道每幾條街一條、幹道名
CITIES = {
    "台中": {"c": (-1900, 4500), "hw": 600, "hh": 500, "rot": 8, "art": 4, "names": ["台灣大道", "文心路", "五權路", "中清路", "崇德路", "東興路"]},
    "高雄": {"c": (-2500, 11900), "hw": 700, "hh": 600, "rot": -5, "art": 4, "names": ["中山路", "博愛路", "民族路", "九如路", "建國路", "七賢路", "中正路", "五福路"]},
    "花蓮": {"c": (2150, 5650), "hw": 400, "hh": 300, "rot": -12, "art": 4, "names": ["中正路", "中山路", "中華路", "林森路"]},
    "宜蘭": {"c": (2400, 1750), "hw": 300, "hh": 200, "rot": 5, "art": 99, "names": ["中山路", "神農路"]},
    "台東": {"c": (450, 11300), "hw": 300, "hh": 200, "rot": 20, "art": 99, "names": ["中華路", "更生路"]},
}
COAST_LOOP = COAST + COAST[:1]
STEP = 100.0          # 街距
JITTER = 14.0         # 每條街偏移，街廓才不會一樣大
CLEAR = 140.0         # 城市外圍這個距離內地形是平地

# 中央山脈與其他山：控制點 (x, z, 山頂高度)、半寬。高度壓縮過（真實高度約 1/20）
RIDGES = [
    ([(1000, 1300, 55), (950, 2300, 95), (650, 4300, 150), (150, 7000, 150), (-300, 9300, 130), (-650, 12000, 100), (-850, 13600, 60)], 1300.0),
    ([(1850, 650, 40), (2350, 1050, 45)], 380.0),                       # 北宜
    ([(2600, 2400, 55), (2650, 3400, 60), (2450, 4500, 50)], 380.0),    # 蘇花
    ([(2350, 6500, 50), (1950, 8500, 55), (1350, 10500, 45)], 330.0),   # 海岸山脈
]
# 橫貫公路翻越山脊的埡口：山脊在這附近降低（x, z, 半徑, 降低比例）
PASSES = [(450, 4250, 1250.0, 0.55), (-350, 9330, 1150.0, 0.5), (300, 2250, 700.0, 0.4)]
TERRAIN = (-2200.0, 250.0, 3150.0, 14950.0)   # 山區地形網格範圍（不與台北的山區重疊）
CELL = 20.0
MAX_GRADE = 0.095
TAIPEI = (-1750.0, -2000.0, 1900.0, 1250.0)   # 台北市區地圖的範圍，這裡面沒有山

# 國道：控制點、出口名稱（依序對應跨過的道路）
FREEWAY1 = [(-1850, 520), (-2050, 900), (-2250, 1800), (-2400, 2400), (-2600, 3300), (-2750, 4500), (-3000, 6000), (-3300, 7500),
            (-3450, 8800), (-3420, 9600), (-3200, 10400), (-2950, 10980)]
FREEWAY3 = [(-250, 1430), (-350, 1900), (-650, 2400), (-900, 3200), (-1050, 4500), (-1300, 6000), (-1600, 7500), (-1900, 8800),
            (-2000, 9600), (-1950, 10400), (-2000, 10980)]


def spline(p, step=8.0):
    return gen_streets.spline(p, step=step)


def bump(u):
    return (1 - u * u) ** 2 if u < 1 else 0.0


def nearest_on(line, p):
    """多段線上離 p 最近處：(距離, 里程, 點)。"""
    best, run, out = 1e18, 0.0, (1e18, 0.0, line[0])
    for a, b in zip(line, line[1:]):
        ab = sub(b, a)
        l2 = ab[0] ** 2 + ab[1] ** 2
        t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / l2)) if l2 else 0.0
        q = add(a, mul(ab, t))
        d = length(sub(p, q))
        if d < best:
            best, out = d, (d, run + t * math.sqrt(l2), q)
        run += math.sqrt(l2)
    return out


class City:
    """棋盤狀街區（每條街位置稍微錯開）：中央與每 art 條是幹道（雙向各兩車道），外圍與偶數條是有劃線的街道，其他是巷道。"""

    def __init__(self, name, spec, rng):
        self.name = name
        self.c, self.rot = spec["c"], math.radians(spec["rot"])
        nx, nz = round(2 * spec["hw"] / STEP), round(2 * spec["hh"] / STEP)
        self.us = [-spec["hw"] + i * STEP + (rng.uniform(-JITTER, JITTER) if 0 < i < nx else 0) for i in range(nx + 1)]
        self.vs = [-spec["hh"] + j * STEP + (rng.uniform(-JITTER, JITTER) if 0 < j < nz else 0) for j in range(nz + 1)]
        self.nx, self.nz, self.art, self.names = nx, nz, spec["art"], spec["names"]
        self.outline = [self.at(i, j) for i, j in ((0, 0), (nx, 0), (nx, nz), (0, nz))]

    def at(self, i, j):
        u, v = self.us[i], self.vs[j]
        cs, sn = math.cos(self.rot), math.sin(self.rot)
        return (self.c[0] + u * cs - v * sn, self.c[1] + u * sn + v * cs)

    def grade(self, i, n):
        if (i - n // 2) % self.art == 0:
            return "art"
        return "col" if i in (0, n) or i % 2 == 0 else "loc"

    def port(self, target, used):
        """外圍上、朝 target 那側的幹道或街道端點（沒用過的）。"""
        ends = [(i, j) for i in range(self.nx + 1) for j in (0, self.nz) if self.grade(i, self.nx) != "loc"] + \
               [(i, j) for j in range(self.nz + 1) for i in (0, self.nx) if self.grade(j, self.nz) != "loc"]
        p = min((self.at(i, j) for i, j in ends if self.at(i, j) not in used), key=lambda q: length(sub(q, target)))
        used.add(p)
        return p

    def inside(self, p, pad=0.0):
        cs, sn = math.cos(-self.rot), math.sin(-self.rot)
        d = sub(p, self.c)
        u, v = d[0] * cs - d[1] * sn, d[0] * sn + d[1] * cs
        return self.us[0] - pad < u < self.us[-1] + pad and self.vs[0] - pad < v < self.vs[-1] + pad

    def outside(self, p, pad=0.0):
        """p 在（往外擴 pad 的）城市範圍外多遠，在範圍內是 0。"""
        cs, sn = math.cos(-self.rot), math.sin(-self.rot)
        d = sub(p, self.c)
        u, v = d[0] * cs - d[1] * sn, d[0] * sn + d[1] * cs
        return math.hypot(max(0.0, u - self.us[-1] - pad, self.us[0] - pad - u), max(0.0, v - self.vs[-1] - pad, self.vs[0] - pad - v))

    def ways(self, node, way, rng, street_names):
        arts = list(self.names)
        for axis, n, m in (("i", self.nx, self.nz), ("j", self.nz, self.nx)):
            for k in range(n + 1):
                g = self.grade(k, n)
                pts = [self.at(k, q) if axis == "i" else self.at(q, k) for q in range(m + 1)]
                ids = [node(p) for p in pts]
                if g == "art":
                    way(ids, "primary", arts.pop(0) if arts else "", 4)
                elif g == "col":
                    way(ids, "secondary", street_names.pop() if street_names else "", 2)
                else:
                    way(ids, "residential", "")


class Range:
    region, cell = TERRAIN, CELL
    """山區高度：山脈依距離平滑隆起，城市周圍壓平；山路依地形算出縱斷面，路旁的地形貼著路面。
    介面與 gen_country.Mountain 相同（on_road、ground、surface、valley、roads），給 gen_country.lift 用。"""

    def __init__(self, cities):
        self.cities = cities
        self.ridges = [([(x, z) for x, z, _ in pts], [h for *_, h in pts], w) for pts, w in RIDGES]
        self.roads = []           # 山路的縱斷面 [(x, z, y)]
        self.flat = []            # 平地道路（地形在路旁壓平）
        self.grid = defaultdict(list)

    def raw(self, p):
        """地形高度：山脊隆起，埡口降低；往台北市區、城市與海岸線降到 0。"""
        out = math.hypot(max(0.0, TAIPEI[0] - p[0], p[0] - TAIPEI[2]), max(0.0, TAIPEI[1] - p[1], p[1] - TAIPEI[3]))
        if out <= 0.0:
            return 0.0
        best = 0.0
        for line, hs, w in self.ridges:
            d, s, _ = nearest_on(line, p)
            if d >= w:
                continue
            # 沿山脊內插山頂高度
            run, h = 0.0, hs[-1]
            for (a, b), h0, h1 in zip(zip(line, line[1:]), hs, hs[1:]):
                seg = length(sub(b, a))
                if run + seg >= s:
                    h = h0 + (h1 - h0) * (s - run) / seg
                    break
                run += seg
            wave = 0.82 + 0.18 * math.sin(p[0] * 0.0042 + 1.3) * math.sin(p[1] * 0.0031) + 0.08 * math.sin(p[0] * 0.013 + p[1] * 0.009)
            best = max(best, h * bump(d / w) * wave)
        if best <= 0.0:
            return 0.0
        for x, z, r, k in PASSES:
            best *= 1 - k * bump(math.hypot(p[0] - x, p[1] - z) / r)
        for c in self.cities:
            if c.inside(p, CLEAR + 200):
                best *= smooth(c.outside(p, CLEAR) / 200)
        shore = nearest_on(COAST_LOOP, p)[0] if gen_streets.inside(p, COAST) else 0.0
        return best * smooth(out / 350) * smooth((shore - 20) / 230)

    def profile(self, line):
        """沿路線取地形高度，平滑後限制坡度（只會往下切，路面不會比地形高太多）。兩端貼地。"""
        L = poly_len(line)
        n = max(2, math.ceil(L / 8.0))
        pts = [point_at(line, L * k / n)[0] for k in range(n + 1)]
        ys = [self.raw(p) for p in pts]
        win = 9
        ys = [sum(ys[max(0, i - win):i + win + 1]) / len(ys[max(0, i - win):i + win + 1]) for i in range(len(ys))]
        ys[0] = ys[-1] = 0.0
        ds = L / n
        for i in range(1, len(ys)):
            ys[i] = min(ys[i], ys[i - 1] + MAX_GRADE * ds)
        for i in range(len(ys) - 2, -1, -1):
            ys[i] = min(ys[i], ys[i + 1] + MAX_GRADE * ds)
        return [(p[0], p[1], max(0.0, y)) for p, y in zip(pts, ys)]

    def add(self, road, mountain):
        """road：[(x, z, y)]（平地道路 y 為 0）。"""
        if mountain:
            self.roads.append(road)
        for p, q in zip(road, road[1:]):
            for i in range(int(min(p[0], q[0]) - 30) // 32, int(max(p[0], q[0]) + 30) // 32 + 1):
                for j in range(int(min(p[1], q[1]) - 30) // 32, int(max(p[1], q[1]) + 30) // 32 + 1):
                    self.grid[i, j].append((p, q))

    def on_road(self, p):
        best, y = 1e9, 0.0
        for a, b in self.grid.get((int(p[0] // 32), int(p[1] // 32)), ()):
            ab = sub(b, a)
            l2 = ab[0] ** 2 + ab[1] ** 2
            t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / l2)) if l2 else 0.0
            d = length(sub(p, add(a, mul(ab, t))))
            if d < best:
                best, y = d, a[2] + (b[2] - a[2]) * t
        return best, y

    def covers(self, p):
        return True   # 台北的山區另有 gen_country.Mountain，gen_country.Multi 會先問它

    def ground(self, p):
        return self.raw(p)

    def valley(self, p):
        return self.raw(p)

    def surface(self, p):
        d, y = self.on_road(p)
        g = self.raw(p)
        u = smooth((d - 12.5) / 14.0)
        return g if u >= 1 else min((y - 0.35) * (1 - u) + g * u, g)


class Island:
    def __init__(self, net, rng):
        self.net = net
        self.rng = rng
        self.cities = {name: City(name, spec, rng) for name, spec in CITIES.items()}
        self.range = Range(list(self.cities.values()))
        self.used = set()
        county = {n: p for p, _, n in net.lines if n.startswith("縣道")}
        # 台北的接點：縣道上的點插成路口（gen_streets.to_ways 會把 net.degree 裡的點插進經過的路）
        self.n1 = self._on(county["縣道101"], (-1625, 450), 35.0)
        self.n3 = self._on(county["縣道102"], (-250, 1135), 35.0)
        self.t9 = self._on(county["縣道101"], (1645, 380), 0.0)[0]

    def _on(self, line, target, gap):
        """縣道上離 target 最近的點（gap > 0 時回傳前後兩點），加進 net.degree。"""
        _, s, _ = nearest_on(line, target)
        pts = [point_at(line, s + k)[0] for k in ((-gap, gap) if gap else (0.0,))]
        for p in pts:
            self.net.degree[p] = 3
        return pts

    def ways(self, node, way):
        """城市、國道兩端與交流道的平面道路、台 9 線與三條橫貫公路。回傳國道（gen_highway.Line）。"""
        names = list(gen_streets.STREET_NAMES)
        self.rng.shuffle(names)
        for c in self.cities.values():
            c.ways(node, way, self.rng, names)
        C = self.cities
        port = lambda city, target: C[city].port(target, self.used)
        fw1, fw3 = spline(FREEWAY1, 15.0), spline(FREEWAY3, 15.0)
        exits = {1: [], 3: []}

        # 三條東西向的聯絡道路跨過兩條國道：北橫西段、台中、南橫西段
        tc_w, tc_e = port("台中", (-3000, 4500)), port("台中", (-800, 4400))
        yl_w = port("宜蘭", (1500, 1800))
        roads = [
            # (控制點, 等級, 車道數, 路名, 山路, 國道出口 [(國道, 出口名)])
            ([(-2650, 2370), (-2000, 2390), (-1300, 2410), (-650, 2400), (-250, 2380)], "primary", 4, "台7線", False, [(1, "新竹"), (3, "大溪")]),
            ([(-250, 2380), (250, 2300), (700, 2150), (1100, 2000), (1500, 1950), (1850, 1820), yl_w], "tertiary", None, "台7線", True, []),
            ([tc_w, (-2950, 4560)], "primary", 4, "台灣大道", False, [(1, "台中")]),
            ([tc_e, (-850, 4430), (-500, 4380)], "primary", 4, "台8線", False, [(3, "台中")]),
            ([(-500, 4380), (0, 4250), (450, 4200), (800, 4380), (1150, 4650), (1450, 4900), (1650, 5150), port("花蓮", (1500, 5400))],
             "tertiary", None, "台8線", True, []),
            ([(-3650, 9500), (-2800, 9560), (-2000, 9600), (-1400, 9500)], "primary", 4, "台20線", False, [(1, "台南"), (3, "新化")]),
        ]
        guanshan = (1200, 9300)
        roads.append(([(-1400, 9500), (-900, 9420), (-400, 9300), (100, 9330), (600, 9380), guanshan], "tertiary", None, "台20線", True, []))
        # 台 9 線：台北 → 宜蘭 → 蘇花 → 花蓮 → 花東縱谷 → 台東 → 南迴 → 高雄
        roads += [
            ([self.t9, (1900, 560), (2120, 900), (2300, 1250), port("宜蘭", (2400, 1300))], "tertiary", None, "台9線", True, []),
            ([port("宜蘭", (2600, 2300)), (2750, 2550), (2880, 3200), (2850, 3900), (2700, 4600), (2500, 5000), port("花蓮", (2300, 5000))],
             "tertiary", None, "台9線", True, []),
            ([port("花蓮", (2000, 6300)), (1850, 6900), (1550, 8100), guanshan], "secondary", 2, "台9線", False, []),
            ([guanshan, (950, 10200), port("台東", (600, 10900))], "secondary", 2, "台9線", False, []),
            ([port("台東", (200, 11700)), (-150, 12300), (-550, 12950), (-1100, 13250), (-1550, 12900), port("高雄", (-1600, 12300))],
             "tertiary", None, "台9線", True, []),
        ]
        for pts, hw, lanes, name, mountain, ics in roads:
            line = spline(pts)
            joints = []
            for fw_no, ic_name in ics:
                fw = fw1 if fw_no == 1 else fw3
                hit = gen_streets.crossings(line, fw)
                assert hit, f"{name} 沒有跨過國道 {fw_no} 號"
                s_line, at = hit[0]
                s_fw = nearest_on(fw, at)[1]
                d_fw = point_at(fw, s_fw)[1]
                d_line = point_at(line, s_line)[1]
                reach = gen_streets.RAMP_NODE / abs(d_fw[0] * d_line[1] - d_fw[1] * d_line[0])
                pair = [point_at(line, s_line + k * reach)[0] for k in (-1, 1)]
                pair.sort(key=lambda q: -(sub(q, at)[0] * right_of(d_fw)[0] + sub(q, at)[1] * right_of(d_fw)[1]))
                joints += [s_line - reach, s_line + reach]
                exits[fw_no].append((s_fw, ic_name, pair[0], pair[1]))
            self._route(line, hw, lanes, name, mountain, joints, node, way)
        # 四車道接兩車道山路處做成丁字路口（接一條村里道路），路口面與路緣轉角才接得起來
        for at in ((-250, 2380), (-500, 4380), (-1400, 9500)):
            way([node(at), node((at[0] + 15, at[1] - 130)), node((at[0] + 40, at[1] - 220))], "residential", "")
        # 國道兩端：台北的縣道上兩個路口；高雄北側外圍街道上兩個路口
        ends1 = {"a": self.n1, "b": [port("高雄", (-3000, 11100)), port("高雄", (-2800, 11100))]}
        ends3 = {"a": self.n3, "b": [port("高雄", (-2050, 11100)), port("高雄", (-1850, 11100))]}
        self.freeways = [gen_highway.Line(fw1, sorted(exits[1]), "國道1號", "a", ends1),
                         gen_highway.Line(fw3, sorted(exits[3]), "國道3號", "b", ends3)]
        return self.freeways

    def _route(self, line, hw, lanes, name, mountain, joints, node, way):
        """一條路線：交流道的路口插成節點，再約每 400m 在最直的地方切一段（兩段的標線才接得起來）。"""
        L = poly_len(line)
        stops = sorted({0.0, L, *joints})
        dense = []
        for s0, s1 in zip(stops, stops[1:]):
            n = max(1, math.ceil((s1 - s0) / 8.0))
            dense += [(point_at(line, s0 + (s1 - s0) * k / n)[0], k == 0) for k in range(n)]
        dense.append((tuple(line[-1]), True))
        pts = [p for p, _ in dense]
        pts[0], pts[-1] = tuple(line[0]), tuple(line[-1])
        prof = self.range.profile(pts) if mountain else [(p[0], p[1], 0.0) for p in pts]
        self.range.add(prof, mountain)
        forced = [i for i, (_, f) in enumerate(dense) if f]

        def bend(i):
            a, b, c = pts[i - 1], pts[i], pts[i + 1]
            return abs(math.atan2(*sub(c, b)) - math.atan2(*sub(b, a)))
        cuts = [0]
        for stop in forced[1:]:
            while stop - cuts[-1] > 70:
                cuts.append(min(range(cuts[-1] + 40, cuts[-1] + 60), key=bend))
            if stop > cuts[-1]:
                cuts.append(stop)
        extra = {"kind": "mountain"} if mountain else {"kind": "rural"}
        for a, b in zip(cuts, cuts[1:]):
            ids = [node(pts[i]) for i in range(a, b + 1)]
            way(ids, hw, name, lanes, **extra)

    def buildable(self, p):
        return gen_streets.inside(p, COAST) and self.range.raw(p) < 1.0

    def scenery(self, m, rng):
        """山上的樹（離路 24m 以上）。"""
        x0, z0, x1, z1 = TERRAIN
        for _ in range(30000):
            p = (rng.uniform(x0, x1), rng.uniform(z0, z1))
            y = self.range.raw(p)
            if y > 3.0 and self.range.on_road(p)[0] > 24.0 and gen_streets.inside(p, COAST):
                m["trees"].append([round(p[0], 2), round(p[1], 2), round(y - 0.3, 1)])

    def towns(self):
        """各城市的範圍（鋪面、市區判定用）。"""
        return [[[round(x, 2), round(z, 2)] for x, z in c.outline] for c in self.cities.values()]
