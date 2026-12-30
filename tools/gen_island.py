"""縮小版台灣：海岸線、六座城市的位置與城外道路——高架的國道 1、3 號與建國高架、台 9 線、北橫、中橫、南橫、陽明山與中央山脈。

城市依真實相對位置大幅壓縮後擺放，全島南北約 13 km；各城市的路網在 gen_towns.py。國道是 gen_highway 的高架結構，兩端降到地面接平面道路；
山路依地形高度算出縱斷面（坡度不超過 MAX_GRADE），由 gen_country.lift 抬高路面並產生地形網格。
座標：+x 東、-z 北（公尺），與遊戲座標相同。
"""
import math
from collections import defaultdict

import gen_highway
import gen_river
import gen_streets
import gen_towns
from geo import add, length, mul, point_at, poly_len, right_of, smooth, sub

# 海岸線：Natural Earth 1:10m（公眾領域）的台灣輪廓縮到這張地圖，道路與城市太靠海的地方（主要是北部）往外推後磨圓
COAST = [(810, -2349), (954, -2334), (1033, -2286), (1202, -2070), (1345, -2007), (1389, -1903), (1459, -1838), (2161, -1662),
         (2177, -1631), (2175, -1500), (2234, -1387), (2317, -1330), (2492, -1295), (2521, -1247), (2496, -1206), (2298, -1104),
         (2237, -1002), (2166, 207), (2114, 655), (2018, 1049), (1845, 1446), (1856, 1526), (1945, 1754), (1950, 1860), (1924, 1991),
         (1869, 2105), (1781, 2206), (1516, 2364), (1165, 2850), (1060, 3150), (1073, 3225), (1130, 3337), (1132, 3409), (923, 4192),
         (872, 4277), (726, 4354), (667, 4434), (520, 5215), (379, 5426), (320, 5562), (284, 5990), (214, 6124), (79, 6253),
         (-21, 6464), (-94, 6713), (-259, 6950), (-481, 7151), (-505, 7247), (-469, 7393), (-471, 7459), (-642, 7832), (-716, 7900),
         (-879, 7943), (-949, 8011), (-1340, 9014), (-1441, 9142), (-1610, 9244), (-1670, 9317), (-1690, 9409), (-1677, 10230),
         (-1732, 10402), (-1825, 10514), (-1830, 10673), (-1852, 10709), (-1899, 10713), (-1985, 10653), (-2067, 10625),
         (-2164, 10639), (-2261, 10694), (-2344, 10648), (-2354, 10502), (-2420, 10354), (-2414, 10139), (-2384, 10033),
         (-2385, 9959), (-2634, 9334), (-2684, 9272), (-2754, 9235), (-2833, 9228), (-2976, 9249), (-3077, 9204), (-3121, 9134),
         (-3198, 8785), (-3235, 8717), (-3408, 8584), (-3559, 8556), (-3735, 8426), (-3904, 8200), (-3945, 8073), (-4059, 7947),
         (-4079, 7899), (-4050, 7784), (-4055, 7701), (-4236, 7358), (-4249, 7180), (-4327, 7001), (-4381, 6717), (-4495, 6567),
         (-4604, 6466), (-4771, 6390), (-4789, 6325), (-4754, 6202), (-4756, 5921), (-4701, 5826), (-4690, 5743), (-4579, 5435),
         (-4531, 5219), (-4448, 5048), (-4520, 4544), (-4459, 4416), (-4446, 4067), (-4408, 3938), (-4349, 3831), (-4291, 3573),
         (-4162, 3372), (-4072, 3284), (-4017, 3135), (-3894, 3011), (-3692, 2519), (-3563, 2418), (-3456, 2287), (-3422, 2218),
         (-3398, 2071), (-3211, 1868), (-3127, 1743), (-3058, 1508), (-2931, 1299), (-2882, 1153), (-2531, 750), (-2441, 478),
         (-2401, -57), (-2401, -412), (-2328, -732), (-2214, -975), (-2019, -1231), (-1868, -1358), (-1656, -1443), (-1591, -1515),
         (-1569, -1610), (-1613, -1964), (-1594, -2040), (-1550, -2111), (-1423, -2191), (-1272, -2187), (-1149, -2100),
         (-1073, -1903), (-991, -1819), (-916, -1796), (-565, -1796), (-490, -1819), (-268, -1972), (-168, -2001), (18, -2009),
         (299, -2182), (498, -2242), (652, -2315)]
COAST_LOOP = COAST + COAST[:1]

# 山：控制點 (x, z, 山頂高度)、半寬。高度壓縮過（真實高度約 1/40）
RIDGES = [
    ([(600, 2150, 50), (250, 2400, 75), (-50, 3000, 95), (-320, 3700, 95), (-600, 4700, 95), (-900, 5700, 75), (-1400, 6800, 85), (-1650, 7700, 85),
      (-1650, 8700, 60), (-1680, 9500, 30)], 540.0),
    ([(-450, -2060, 70), (100, -2100, 125), (700, -2080, 115), (1150, -2000, 60)], 420.0),   # 陽明山
    ([(1450, 620, 60), (1130, 880, 60)], 330.0),                        # 台北東南邊的四獸山
    ([(720, 2010, 42), (880, 2000, 42)], 260.0),                        # 北宜
    ([(950, 2350, 34), (720, 2900, 38)], 260.0),                        # 蘇花
    ([(500, 4500, 34), (250, 5300, 38), (-130, 6100, 34), (-420, 6700, 30)], 230.0),   # 海岸山脈
]
# 橫貫公路翻越山脊的埡口：山脊在這附近降低（x, z, 半徑, 降低比例）
PASSES = [(-330, 3800, 600.0, 0.5), (-900, 5650, 600.0, 0.45), (250, 2150, 500.0, 0.4)]
TERRAIN = (-2400.0, -2550.0, 2100.0, 10410.0)   # 山區地形網格範圍
CELL = 20.0
MAX_GRADE = 0.095

FREEWAY1 = [(1985, -965), (1700, -980), (1350, -1095), (1050, -1170), (850, -1180), (400, -1180), (-620, -1180), (-1250, -1180), (-1650, -1060), (-1960, -700),
            (-2065, -330), (-2080, -60), (-2080, 350), (-2110, 800), (-2350, 1500), (-2600, 2200), (-3000, 2750), (-3350, 3400), (-3550, 4500), (-3600, 5700),
            (-3500, 6200), (-3350, 6620)]
FREEWAY3 = [(1955, -560), (1800, -480), (1690, -200), (1670, 320), (1560, 850), (1250, 1330), (850, 1720), (430, 1880), (-50, 1960), (-420, 2090), (-630, 2300),
            (-800, 2620), (-950, 2950), (-1130, 3700), (-1400, 4700), (-1800, 5700), (-2200, 6150), (-2600, 6480)]
RAMP = gen_highway.RAMP_OFF
# 每座城市的死巷數、單行巷比例
TOWN_LOCAL = {"台北": (24, 0.3), "台中": (8, 0.1), "高雄": (8, 0.1), "花蓮": (3, 0.0), "宜蘭": (2, 0.0), "台東": (2, 0.0)}
JIANGUO = [(125, -715), (125, 660)]
T7, T8, T20, GUANSHAN = (-400, 2300), (-900, 4010), (-1350, 5650), (-350, 5900)   # 平地四車道接山路的地方；關山


def rivers():
    """[(中心線（上游在前）, 水面半寬)]：新店溪接淡水河、基隆河、愛河。"""
    k = gen_towns.kaohsiung().at
    return [(spline([(1080, 1150), (850, 1270), (600, 1325), (250, 1322), (-240, 1332), (-600, 1310), (-840, 1250), (-1090, 1090), (-1225, 900), (-1325, 420),
                     (-1312, -100), (-1300, -600), (-1292, -1000), (-1292, -1400), (-1330, -1800), (-1420, -2300), (-1500, -2900)], 15.0), 26.0),
            (spline([(1500, -1330), (1100, -1370), (500, -1385), (-300, -1372), (-800, -1380), (-1292, -1400)], 15.0), 18.0),
            (spline([k(-175, -1050), k(-175, -600), k(-178, 0), k(-178, 230), k(-200, 340), k(-260, 398), k(-340, 408), k(-500, 408), k(-800, 408), k(-1300, 408)], 12.0), 13.0)]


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


class Range:
    region, cell = TERRAIN, CELL
    """山區高度：山脈依距離平滑隆起，城市周圍壓平；山路依地形算出縱斷面，路旁的地形貼著路面。
    on_road、ground、surface、valley、roads 給 gen_country.lift 用。"""

    def __init__(self, cities, low):
        """low：[(線, 距離)]，離線這麼近的地方沒有山（河、國道、平地道路）。"""
        self.cities = cities
        self.low = [(line, d, min(p[0] for p in line), min(p[1] for p in line), max(p[0] for p in line), max(p[1] for p in line)) for line, d in low]
        self.ridges = [([(x, z) for x, z, _ in pts], [h for *_, h in pts], w) for pts, w in RIDGES]
        self.roads = []           # 山路的縱斷面 [(x, z, y)]
        self.grid = defaultdict(list)

    def raw(self, p):
        """地形高度：山脊隆起，埡口降低；往城市、河、國道與海岸線降到 0。"""
        best = 0.0
        for line, hs, w in self.ridges:
            if not (min(q[0] for q in line) - w < p[0] < max(q[0] for q in line) + w and min(q[1] for q in line) - w < p[1] < max(q[1] for q in line) + w):
                continue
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
            if c.inside(p, c.clear + 200):
                best *= smooth(c.outside(p, c.clear) / 200)
        for line, d, x0, z0, x1, z1 in self.low:
            if x0 - d - 150 < p[0] < x1 + d + 150 and z0 - d - 150 < p[1] < z1 + d + 150:
                best *= smooth((gen_streets.near_line(p, line) - d) / 150)
        shore = nearest_on(COAST_LOOP, p)[0] if gen_streets.inside(p, COAST) else 0.0
        return best * smooth((shore - 20) / 230)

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
    def __init__(self, rng):
        self.rng = rng
        make = (gen_towns.taipei, gen_towns.taichung, gen_towns.kaohsiung, gen_towns.hualien, gen_towns.yilan, gen_towns.taitung)
        self.cities = {t.name: t for t in (f() for f in make)}
        self.rivers = gen_river.Rivers(rivers())
        self.fw = [spline(FREEWAY1, 15.0), spline(FREEWAY3, 15.0), spline(JIANGUO, 15.0)]
        main = [w["pts"] for w in self.cities["台北"].lines if not w["loc"]]
        self.range = Range(list(self.cities.values()), [(f, 45.0) for f in self.fw] + [(line, w + 50.0) for line, w, *_ in self.rivers.lines]
                           + [(p, 25.0) for p in main])

    def ways(self, node, way):
        """所有城市與城外道路。回傳國道（gen_highway.Line）。"""
        C, (fw1, fw3, jg) = self.cities, self.fw
        tp = C["台北"]
        exits = {1: [], 3: []}

        def cross(road, no, label):
            """台北的路跨過國道：留出接匝道的路口，登記出口。"""
            s, right, left = tp.interchange(road, fw1 if no == 1 else fw3, gen_highway.RAMP_NODE)
            exits[no].append((s, label, right, left))
            return right, left
        cross("成功路", 1, "內湖")
        cross("承德路", 1, "重慶北路")
        cross("忠孝路", 1, "三重")
        cross("信義路", 3, "信義")
        muzha = max(cross("羅斯福路", 3, "木柵"), key=lambda p: p[1])
        s, right, left = tp.interchange("忠孝路", jg, gen_highway.RAMP_NODE)
        pair = lambda road, *at: [tp.junction_at(road, p) for p in at]
        ends1 = {"a": pair("台2線", (2060, -1015), (2060, -915))}
        ends3 = {"a": pair("台2線", (2045, -620), (2040, -510))}
        jianguo = gen_highway.Line(jg, [(s, "忠孝路", right, left)], "建國高架道路", "c",
                                   {"a": pair("民權路", (75, -800), (175, -800)), "b": pair("辛亥路", (75, 740), (175, 740))}, 80, 150.0)
        yangming = [tp.junction_at("台2線", (-370, -1580)), tp.junction_at("台2線", (850, -1580))]
        yl_sw = C["宜蘭"].junction_at("環市路", (1186, 2029))
        # 高架橋降到地面的地方，底下的巷弄不能穿過去
        low = [[point_at(f, x)[0] for x in range(int(a), int(b), 10)] for f in self.fw for a, b in ((0, 130), (poly_len(f) - 130, poly_len(f)))]
        for sign in (-1, 1):   # 匝道落地的一段
            low += [[(125 + sign * x, -60 + end * z) for x, z in ((RAMP, 75), (RAMP, 145))] for end in (-1, 1)]
        for c in C.values():
            c.build(self.rng, *TOWN_LOCAL[c.name], low, self.range.raw)
        port = lambda city, target: C[city].port(target)

        tc_w = port("台中", (-2783, 3145))
        port("宜蘭", (1500, 1480))   # 北端已經接了台2線
        yl_w = port("宜蘭", (1100, 1780))
        s20 = (-2610, 5730)
        roads = [
            # (控制點, 等級, 車道數, 路名, 山路, 國道出口 [(國道, 出口名)])
            ([(-2950, 2130), (-2550, 2190), (-1500, 2260), (-850, 2300), T7], "primary", 4, "台7線", False, [(1, "新竹"), (3, "大溪")]),
            ([T7, (-50, 2230), (300, 2130), (650, 2170), (950, 2130), yl_sw], "tertiary", None, "台7線", True, []),
            ([tc_w, (-3550, 2612)], "primary", 4, "台灣大道", False, [(1, "台中")]),
            ([port("台中", (-1529, 4056)), (-1380, 4040), (-1220, 4010), T8], "primary", 4, "台8線", False, [(3, "台中")]),
            ([T8, (-780, 3995), (-600, 3890), (-420, 3930), (-200, 3780), (50, 3820), port("花蓮", (200, 3700))], "tertiary", None, "台8線", True, []),
            ([(-4050, 5640), (-3600, 5700), s20, (-1800, 5720), T20], "primary", 4, "台20線", False, [(1, "台南"), (3, "新化")]),
            ([T20, (-1100, 5560), (-850, 5700), (-600, 5700), GUANSHAN], "tertiary", None, "台20線", True, []),
            # 西部濱海：台北忠孝路 → 台7線 → 台灣大道 → 台20線的西端
            ([tp.junction_at("中正路", (-1480, -800)), (-1482, -1000), (-1530, -1230), (-1800, -1200), (-2090, -850), (-2225, -450), (-2230, -60)],
             "tertiary", None, "台15線", False, []),
            ([(-2230, -60), (-2260, 350), (-2330, 850), (-2640, 1600), (-2950, 2130)], "tertiary", None, "台15線", False, []),
            ([(-2950, 2130), (-3200, 2420), (-3550, 2612)], "tertiary", None, "台15線", False, []),
            ([(-3550, 2612), (-3760, 3200), (-3960, 4200), (-4080, 5000), (-4050, 5640)], "tertiary", None, "台15線", False, []),
            # 陽明山
            ([yangming[0], (-335, -1720), (-160, -1830), (60, -1820), (250, -1960), (480, -2060), (720, -1980), (830, -1800), yangming[1]],
             "tertiary", None, "仰德大道", True, []),
            # 台 9 線：台北 → 宜蘭 → 蘇花 → 花蓮 → 花東縱谷 → 台東 → 南迴 → 高雄
            ([muzha, (560, 2010), (720, 1960), (900, 1890), yl_w], "tertiary", None, "台9線", True, []),
            ([port("宜蘭", (1400, 2160)), (1340, 2320), (1180, 2520), (1020, 2760), (900, 3050), port("花蓮", (750, 3300))], "tertiary", None, "台9線", True, []),
            ([port("花蓮", (500, 4100)), (330, 4350), (120, 4900), (-150, 5450), GUANSHAN], "secondary", 2, "台9線", False, []),
            ([GUANSHAN, (-520, 6400), (-700, 6950), port("台東", (-850, 7300))], "secondary", 2, "台9線", False, []),
            ([port("台東", (-1000, 7800)), (-1150, 8050), (-1330, 8500), (-1500, 8950), (-1690, 9060), (-1800, 8820), (-1870, 8560), port("高雄", (-2000, 8500))],
             "tertiary", None, "台9線", True, []),
        ]
        for pts, hw, lanes, name, mountain, ics in roads:
            line = spline(pts)
            joints = [nearest_on(line, s20)[1]] if s20 in pts else []
            for fw_no, ic_name in ics:
                fw = fw1 if fw_no == 1 else fw3
                hit = gen_streets.crossings(line, fw)
                assert hit, f"{name} 沒有跨過國道 {fw_no} 號"
                s_line, at = hit[0]
                s_fw = nearest_on(fw, at)[1]
                d_fw = point_at(fw, s_fw)[1]
                d_line = point_at(line, s_line)[1]
                reach = gen_highway.RAMP_NODE / abs(d_fw[0] * d_line[1] - d_fw[1] * d_line[0])
                ends = [point_at(line, s_line + k * reach)[0] for k in (-1, 1)]
                ends.sort(key=lambda q: -(sub(q, at)[0] * right_of(d_fw)[0] + sub(q, at)[1] * right_of(d_fw)[1]))
                joints += [s_line - reach, s_line + reach]
                exits[fw_no].append((s_fw, ic_name, *ends))
            self._route(line, hw, lanes, name, mountain, joints, node, way)
        for c in C.values():
            c.ways(node, way)
        # 平原：縣道與農路
        plain, self.farms = gen_towns.plain(port("台中", (-2620, 4500)), tuple(map(float, s20)))
        plain.build(self.rng)
        plain.ways(node, way)
        # 四車道接兩車道山路處做成丁字路口（接一條村里道路），路口面與路緣轉角才接得起來
        for at in (T7, T8, T20):
            way([node(at), node((at[0] + 15, at[1] - 130)), node((at[0] + 40, at[1] - 220))], "residential", "")
        ends1["b"] = [port("高雄", (-3420, 6920)), port("高雄", (-3250, 6880))]
        ends3["b"] = [port("高雄", (-2640, 6760)), port("高雄", (-2440, 6720))]
        self.freeways = [gen_highway.Line(fw1, sorted(exits[1]), "國道1號", "a", ends1),
                         gen_highway.Line(fw3, sorted(exits[3]), "國道3號", "b", ends3), jianguo]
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
        return self.land(p) and self.range.raw(p) < 1.0 and self.rivers.gap(p) > gen_river.BANK + 14.0

    @staticmethod
    def land(p):
        return gen_streets.inside(p, COAST)

    def scenery(self, m, rng):
        """山上的樹（離路 24m 以上）。"""
        x0, z0, x1, z1 = TERRAIN
        m["trees"] = []
        for _ in range(40000):
            p = (rng.uniform(x0, x1), rng.uniform(z0, z1))
            y = self.range.raw(p)
            if y > 3.0 and self.range.on_road(p)[0] > 24.0 and self.land(p):
                m["trees"].append([round(p[0], 2), round(p[1], 2), round(y - 0.3, 1)])

    def places(self):
        """全圖上標的城市名。"""
        mean = lambda c: [round(sum(p[k] for p in c.outline) / len(c.outline)) for k in (0, 1)]
        return [{"name": c.name, "at": mean(c)} for c in self.cities.values()]

    def towns(self):
        """市區的範圍（鋪面、市區判定用）：順序與 places 相同，最後是過橋的市街。"""
        return [[[round(x, 2), round(z, 2)] for x, z in o] for o in [c.outline for c in self.cities.values()] + gen_towns.SUBURBS]
