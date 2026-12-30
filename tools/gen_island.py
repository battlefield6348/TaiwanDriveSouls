"""縮小版台灣：海岸線、台中／高雄／花蓮／宜蘭／台東的街區、高架的國道 1、3 號、台 9 線、北橫、中橫、南橫與中央山脈。

台北是 gen_streets 原本生成的市區（座標原點，完全不動）；其他城市與路線依真實相對位置大幅壓縮後擺放，全島南北約 13 km。
台中是從車站往西北放射的扇形路網，高雄是南北長、東西短的棋盤且南北幹道特別寬，其他城市是簡單的街廓；國道沿用 gen_highway 的高架結構，兩端降到地面接平面道路；
山路依地形高度算出縱斷面（坡度不超過 MAX_GRADE），由 gen_country.lift 抬高路面並產生地形網格。
座標：+x 東、-z 北（公尺），與遊戲座標相同。
"""
import math
from collections import defaultdict

import gen_highway
import gen_streets
from geo import add, length, mul, norm, point_at, poly_len, right_of, seg_dist, smooth, sub

# 海岸線：Natural Earth 1:10m（公眾領域）的台灣輪廓縮到這張地圖，道路與城市太靠海的地方（主要是北部）往外推後磨圓
COAST = [(810, -2349), (978, -2326), (1033, -2286), (1202, -2070), (1270, -2030), (1353, -2011), (1450, -1933), (1528, -1918),
         (1869, -1916), (1989, -1863), (2084, -1722), (2171, -1648), (2167, -1505), (2213, -1394), (2305, -1329), (2492, -1295),
         (2521, -1247), (2496, -1206), (2278, -1104), (2205, -1049), (2107, -939), (2074, -864), (2069, -84), (2015, 144),
         (2029, 219), (2086, 324), (2008, 461), (1949, 951), (1776, 1344), (1776, 1423), (1842, 1609), (1806, 1985), (1775, 2048),
         (1719, 2104), (1555, 2160), (1478, 2219), (1167, 2789), (1061, 3151), (1088, 3247), (1188, 3380), (1205, 3488),
         (1072, 4120), (990, 4239), (918, 4276), (757, 4312), (670, 4413), (520, 5215), (379, 5426), (320, 5562), (282, 5995),
         (214, 6124), (79, 6253), (-21, 6464), (-94, 6713), (-259, 6950), (-481, 7151), (-505, 7247), (-485, 7518), (-615, 7875),
         (-702, 7960), (-884, 8005), (-963, 8064), (-1162, 8538), (-1328, 8996), (-1421, 9117), (-1624, 9259), (-1677, 9337),
         (-1690, 9412), (-1677, 10230), (-1732, 10402), (-1825, 10514), (-1830, 10673), (-1852, 10709), (-1899, 10713),
         (-1985, 10653), (-2067, 10625), (-2164, 10639), (-2261, 10694), (-2344, 10648), (-2354, 10502), (-2420, 10354),
         (-2414, 10139), (-2384, 10033), (-2385, 9959), (-2611, 9390), (-2661, 9329), (-2731, 9291), (-2810, 9284), (-2986, 9308),
         (-3116, 9249), (-3178, 9153), (-3269, 8737), (-3305, 8670), (-3426, 8576), (-3563, 8554), (-3735, 8426), (-3904, 8200),
         (-3945, 8073), (-4059, 7947), (-4079, 7899), (-4050, 7784), (-4055, 7701), (-4236, 7358), (-4249, 7180), (-4327, 7001),
         (-4381, 6717), (-4495, 6567), (-4604, 6466), (-4771, 6390), (-4789, 6325), (-4754, 6202), (-4756, 5921), (-4701, 5826),
         (-4690, 5743), (-4579, 5435), (-4531, 5219), (-4448, 5048), (-4520, 4544), (-4459, 4416), (-4446, 4067), (-4408, 3938),
         (-4349, 3831), (-4290, 3569), (-4162, 3372), (-4072, 3284), (-4017, 3135), (-3894, 3011), (-3784, 2779), (-3693, 2520),
         (-3567, 2423), (-3456, 2287), (-3422, 2218), (-3398, 2071), (-3211, 1868), (-3127, 1743), (-3058, 1508), (-2931, 1299),
         (-2882, 1153), (-2835, 1082), (-2541, 768), (-2502, 628), (-2353, 315), (-2235, 245), (-2121, 114), (-1961, 36),
         (-1891, -36), (-1867, -112), (-1859, -516), (-1814, -847), (-1697, -1194), (-1577, -1397), (-1446, -1513), (-1265, -1591),
         (194, -1905), (339, -2028), (421, -2168), (515, -2249), (657, -2317)]

# 棋盤式城市：中心、東西半寬、南北半高（街距的倍數）、旋轉角（度）、幹道每幾條街一條、幹道名。
# 高雄另外指定每條街：cols 是南北向的路（離中心的東西距離）、rows 是東西向的路，(位置, 等級, 路名, 車道數, 有沒有慢車道)
CITIES = {
    "高雄": {"c": (-2700, 7900), "rot": -12,
           "cols": [(-500, "col", "鼓山路", 2, False), (-330, "art", "中華路", 8, True), (-175, "loc"), (-20, "art", ("博愛路", "中山路"), 8, True),
                    (140, "loc"), (300, "art", "民族路", 8, True), (500, "col", "大順路", 2, False)],
           "rows": [(-1100, "col", "明誠路", 2, False), (-975, "loc"), (-850, "art", "同盟路", 4, False), (-665, "loc"), (-480, "art", "九如路", 6, False),
                    (-355, "loc"), (-230, "art", "建國路", 4, False), (-105, "loc"), (20, "art", "七賢路", 4, False), (145, "loc"),
                    (270, "art", "中正路", 6, False), (395, "loc"), (520, "art", "五福路", 4, False), (660, "loc"), (800, "art", "三多路", 4, False),
                    (950, "loc"), (1100, "col", "凱旋路", 2, False)]},
    "花蓮": {"c": (620, 3700), "hw": 300, "hh": 300, "rot": 12, "art": 3, "names": ["中正路", "中山路", "中華路", "林森路"]},
    "宜蘭": {"c": (1400, 1750), "hw": 200, "hh": 150, "rot": 5, "art": 99, "names": ["中山路", "神農路"]},
    "台東": {"c": (-950, 7550), "hw": 200, "hh": 150, "rot": 20, "art": 99, "names": ["中華路", "更生路"]},
}
# 台中：車站（扇心）、扇形中軸（台灣大道）的方位角；放射道路依離中軸的角度、弧形道路依半徑
STATION = (-1950, 3750)
AXIS = 306.0
SPOKES = {-84: "復興路", -56: "五權西路", -28: "向上路", 0: "台灣大道", 28: "中清路", 56: "崇德路", 84: "進化路"}
ARCS = {170: "三民路", 300: "五權路", 410: "", 520: "忠明路", 640: "", 760: "文心路", 895: "", 1030: "環中路"}
COAST_LOOP = COAST + COAST[:1]
STEP = 100.0          # 街距
JITTER = 14.0         # 每條街偏移，街廓才不會一樣大
CLEAR = 140.0         # 城市外圍這個距離內地形是平地

# 中央山脈與其他山：控制點 (x, z, 山頂高度)、半寬。高度壓縮過（真實高度約 1/40）；國道 3 號是高架、不跟著地形，山腳要在它東邊
RIDGES = [
    ([(400, 1750, 50), (200, 2300, 75), (-50, 3000, 95), (-320, 3700, 95), (-600, 4700, 95), (-900, 5700, 75), (-1400, 6800, 85), (-1650, 7700, 85),
      (-1650, 8700, 60), (-1680, 9500, 30)], 540.0),
    ([(1050, 1350, 32), (1300, 1250, 32)], 260.0),                      # 北宜
    ([(950, 2350, 34), (720, 2900, 38)], 260.0),                        # 蘇花
    ([(500, 4500, 34), (250, 5300, 38), (-130, 6100, 34), (-420, 6700, 30)], 230.0),   # 海岸山脈
]
# 橫貫公路翻越山脊的埡口：山脊在這附近降低（x, z, 半徑, 降低比例）
PASSES = [(-330, 3800, 600.0, 0.5), (-900, 5650, 600.0, 0.45), (250, 2150, 500.0, 0.4)]
TERRAIN = (-2400.0, 250.0, 2100.0, 10400.0)   # 山區地形網格範圍（不與台北的山區重疊）
CELL = 20.0
MAX_GRADE = 0.095
TAIPEI = (-1750.0, -2000.0, 1900.0, 1250.0)   # 台北市區地圖的範圍，這裡面沒有山

# 國道：控制點、出口名稱（依序對應跨過的道路）
FREEWAY1 = [(-1850, 520), (-2050, 900), (-2350, 1500), (-2600, 2200), (-3000, 2750), (-3350, 3400), (-3550, 4500), (-3600, 5700),
            (-3500, 6200), (-3350, 6620)]
FREEWAY3 = [(-250, 1430), (-400, 1850), (-650, 2300), (-950, 2900), (-1150, 3700), (-1400, 4700), (-1800, 5700), (-2200, 6150), (-2600, 6480)]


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
    """棋盤狀街區。沒有指定街道的：每條街位置稍微錯開，中央與每 art 條是幹道（雙向各兩車道），外圍與偶數條是有劃線的街道，其他是巷道。"""

    def __init__(self, name, spec, rng):
        self.name = name
        self.c, self.rot = spec["c"], math.radians(spec["rot"])
        if "cols" in spec:
            self.cols, self.rows = spec["cols"], spec["rows"]
        else:
            names = list(spec["names"])
            self.cols = self._streets(spec["hw"], spec["art"], names, rng)
            self.rows = self._streets(spec["hh"], spec["art"], names, rng)
        self.us, self.vs = [c[0] for c in self.cols], [r[0] for r in self.rows]
        self.nx, self.nz = len(self.us) - 1, len(self.vs) - 1
        self.outline = [self.at(i, j) for i, j in ((0, 0), (self.nx, 0), (self.nx, self.nz), (0, self.nz))]

    @staticmethod
    def _streets(half, art, names, rng):
        n = round(2 * half / STEP)
        out = []
        for i in range(n + 1):
            at = -half + i * STEP + (rng.uniform(-JITTER, JITTER) if 0 < i < n else 0)
            if (i - n // 2) % art == 0:
                out.append((at, "art", names.pop(0) if names else "", 4, False))
            else:
                out.append((at, "col", None, 2, False) if i in (0, n) or i % 2 == 0 else (at, "loc"))
        return out

    def at(self, i, j):
        u, v = self.us[i], self.vs[j]
        cs, sn = math.cos(self.rot), math.sin(self.rot)
        return (self.c[0] + u * cs - v * sn, self.c[1] + u * sn + v * cs)

    def port(self, target, used):
        """外圍上、朝 target 那側的幹道或街道端點（沒用過的）。"""
        ends = [(i, j) for i in range(self.nx + 1) for j in (0, self.nz) if self.cols[i][1] != "loc"] + \
               [(i, j) for j in range(self.nz + 1) for i in (0, self.nx) if self.rows[j][1] != "loc"]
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
        for axis, streets, m in (("i", self.cols, self.nz), ("j", self.rows, self.nx)):
            for k, (_, g, *spec) in enumerate(streets):
                ids = [node(self.at(k, q) if axis == "i" else self.at(q, k)) for q in range(m + 1)]
                if g == "loc":
                    way(ids, "residential", "")
                    continue
                name, lanes, slow = spec
                hw = "primary" if g == "art" else "secondary"
                extra = {"slow": True} if slow else {}
                if name is None:
                    name = street_names.pop() if street_names else ""
                if isinstance(name, tuple):   # 同一條路北段、南段不同名：以九如路為界
                    mid = next(j for j, r in enumerate(self.rows) if r[2:3] == ("九如路",))
                    way(ids[:mid + 1], hw, name[0], lanes, **extra)
                    way(ids[mid:], hw, name[1], lanes, **extra)
                else:
                    way(ids, hw, name, lanes, **extra)


class Fan:
    """台中：放射道路從車站往西北散開，弧形道路一圈圈串起來；愈外圈街廓愈大，中間再插巷道。"""
    name = "台中"

    def __init__(self):
        edge = max(SPOKES)
        r = max(ARCS)
        self.outline = [STATION] + [self.at(r, a) for a in range(-edge, edge + 1, 7)]
        self.loop = self.outline + self.outline[:1]

    def at(self, r, a):
        b = math.radians(AXIS + a)
        return (STATION[0] + r * math.sin(b), STATION[1] - r * math.cos(b))

    def inside(self, p, pad=0.0):
        return self.outside(p, pad) <= 0.0

    def outside(self, p, pad=0.0):
        return 0.0 if gen_streets.inside(p, self.outline) else max(0.0, nearest_on(self.loop, p)[0] - pad)

    def ways(self, node, way, rng, street_names):
        radii, edge = sorted(ARCS), max(SPOKES)
        # 每條放射道路從哪一圈開始：幹道從車站前的三民路，14° 的街道從 410 m、7° 的巷道從 760 m
        start = {a: 0 if a in (0, -edge, edge) else 170 if a in SPOKES else 410 if a % 14 == 0 else 760 for a in range(-edge, edge + 1, 7)}
        for a, r0 in start.items():
            ids = [node(self.at(r, a) if r else STATION) for r in [0, *radii] if r >= r0]
            if a == 0:
                way(ids, "primary", SPOKES[a], 6, slow=True)
            elif a in SPOKES:
                way(ids, "primary", SPOKES[a], 4)
            elif a % 14 == 0:
                way(ids, "secondary", street_names.pop(), 2)
            else:
                way(ids, "residential", "")
        for r in radii:
            ids = []
            for a in range(-edge, edge + 1, 7):
                ids.append(node(self.at(r, a)))
                n = math.ceil(math.radians(7) * r / 12.0)
                if a < edge:
                    ids += [node(self.at(r, a + 7 * k / n)) for k in range(1, n)]
            if ARCS[r]:
                way(ids, "primary", ARCS[r], 6 if r == max(ARCS) else 4)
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
        self.cities["台中"] = Fan()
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
        tc_w = C["台中"].at(max(ARCS), 0)
        yl_w = port("宜蘭", (1100, 1750))
        t7, t8, t20 = (-400, 2300), (-900, 4010), (-1350, 5650)   # 平地四車道接山路的地方
        roads = [
            # (控制點, 等級, 車道數, 路名, 山路, 國道出口 [(國道, 出口名)])
            ([(-2950, 2130), (-2550, 2190), (-1500, 2260), (-850, 2300), t7], "primary", 4, "台7線", False, [(1, "新竹"), (3, "大溪")]),
            ([t7, (-50, 2230), (300, 2100), (650, 2020), (950, 1850), yl_w], "tertiary", None, "台7線", True, []),
            ([tc_w, (-3550, 2612)], "primary", 4, "台灣大道", False, [(1, "台中")]),
            ([STATION, (-1580, 3930), (-1220, 4010), t8], "primary", 4, "台8線", False, [(3, "台中")]),
            ([t8, (-780, 3995), (-600, 3890), (-420, 3930), (-200, 3780), (50, 3820), port("花蓮", (200, 3700))], "tertiary", None, "台8線", True, []),
            ([(-4050, 5640), (-3600, 5700), (-2700, 5730), (-1800, 5720), t20], "primary", 4, "台20線", False, [(1, "台南"), (3, "新化")]),
        ]
        guanshan = (-350, 5900)
        roads.append(([t20, (-1100, 5560), (-850, 5700), (-600, 5700), guanshan], "tertiary", None, "台20線", True, []))
        # 台 9 線：台北 → 宜蘭 → 蘇花 → 花蓮 → 花東縱谷 → 台東 → 南迴 → 高雄
        roads += [
            ([self.t9, (1790, 520), (1800, 850), (1650, 1200), port("宜蘭", (1500, 1500))], "tertiary", None, "台9線", True, []),
            ([port("宜蘭", (1400, 2000)), (1340, 2100), (1180, 2400), (1020, 2700), (900, 3050), port("花蓮", (750, 3300))],
             "tertiary", None, "台9線", True, []),
            ([port("花蓮", (500, 4100)), (330, 4350), (120, 4900), (-150, 5450), guanshan], "secondary", 2, "台9線", False, []),
            ([guanshan, (-520, 6400), (-700, 6950), port("台東", (-850, 7300))], "secondary", 2, "台9線", False, []),
            ([port("台東", (-1000, 7800)), (-1150, 8050), (-1330, 8500), (-1500, 8950), (-1780, 9100), (-1950, 8850), port("高雄", (-2000, 8500))],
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
        for at in (t7, t8, t20):
            way([node(at), node((at[0] + 15, at[1] - 130)), node((at[0] + 40, at[1] - 220))], "residential", "")
        # 國道兩端：台北的縣道上兩個路口；高雄北側外圍街道上兩個路口
        ends1 = {"a": self.n1, "b": [port("高雄", (-3420, 6920)), port("高雄", (-3250, 6880))]}
        ends3 = {"a": self.n3, "b": [port("高雄", (-2640, 6760)), port("高雄", (-2440, 6720))]}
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

    def places(self):
        """全圖上標的城市名。"""
        out = [{"name": "台北", "at": [0, 0]}]
        for c in self.cities.values():
            n = len(c.outline)
            out.append({"name": c.name, "at": [round(sum(p[k] for p in c.outline) / n) for k in (0, 1)]})
        return out

    def towns(self):
        """各城市的範圍（鋪面、市區判定用）。"""
        return [[[round(x, 2), round(z, 2)] for x, z in c.outline] for c in self.cities.values()]
