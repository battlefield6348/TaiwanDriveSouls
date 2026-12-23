"""路網：骨架（幹道、環路、河岸路、縣道、山路）用控制點指定，街道與巷弄由骨架圍出的街廓反覆切分而成。

切分時每一刀從街廓兩側的路各接一個丁字路口，離既有路口太近就改接到那個路口（變成十字路口），
所以街廓大小、角度都不一樣，不會是棋盤。舊市區切得最細，外圍農地切得最粗。
座標：+x 東、-z 北（公尺）。
"""
import math
from collections import defaultdict

from geo import add, length, mul, norm, point_at, poly_len, right_of, seg_dist, sub, offset

STATION = (-60, -30)          # 車站前（中正路與中山路口）
BAND = 48.0                   # 河岸兩側道路離河中心線
RIVER_W = 26.0                # 平地河道水面半寬
FOOT = 1230.0                 # 河流出山區處的 x（山腳縣道的橋）
RAMP_NODE = 50.0              # 匝道平面端離國道中心線（沿幹道量）
RAMP_CLEAR = 370.0            # 交流道這個範圍內，國道旁不開新路（留給匝道）

RING = [(1215, 150), (1130, 480), (850, 745), (430, 880), (-60, 850), (-500, 800), (-890, 650), (-1150, 330), (-1200, -90),
        (-1080, -500), (-770, -790), (-350, -890), (120, -790), (560, -760), (930, -560), (1170, -230)]
RIVER = [(1470, -1720), (1460, -1600), (1440, -1480), (1430, -1330), (1390, -1130), (1370, -930), (1300, -740), (1200, -540), (1060, -400),
         (860, -270), (640, -185), (500, -70), (440, 70), (380, 240), (250, 360), (110, 400), (-80, 435), (-270, 450), (-450, 420),
         (-640, 430), (-850, 490), (-1030, 520), (-1230, 640), (-1420, 860), (-1500, 1010), (-1760, 1170)]
STREAM = [(1190, -1720), (1195, -1600), (1200, -1480), (1190, -1330), (1235, -1220), (1330, -1165), (1395, -1090)]
MOUNT_N = [(300, -1435), (480, -1475), (620, -1400), (560, -1280), (700, -1210), (830, -1290), (800, -1420), (950, -1490), (1100, -1420),
           (1060, -1290), (1180, -1200), (1330, -1260), (1300, -1400), (1440, -1480), (1590, -1400), (1520, -1250), (1590, -1120),
           (1480, -1020), (1560, -900), (1665, -800), (1560, -690), (1430, -620), (1500, -510), (1640, -440), (1600, -290), (1640, -100)]
MOUNT_S = [(960, -830), (1060, -930), (960, -1010), (1010, -1110), (1130, -1060), (1250, -990), (1290, -1090), (1180, -1200)]
PEAK = (1180, -1200)          # 兩條山路的交會點

# (控制點, 等級, 路名, 是否封閉)。等級：blvd 快慢車道分隔的幹道、arterial 幹道、ring 外環路、bank 環河快速道路、county 縣道
SKELETON = [
    ([(-1620, -130), (-1200, -90), (-800, -110), (-420, -70), (-60, -30), (300, 60), (700, 90), (1150, 170), (1650, 200)], "blvd", "中正路", False),
    ([(-560, -1400), (-430, -880), (-330, -560), (-150, -280), (-60, -30), (30, 260), (230, 560), (420, 860), (520, 1130)], "blvd", "中山路", False),
    ([(960, -830), (800, -690), (560, -430), (330, -200), (300, 60), (150, 200), (-50, 290), (-165, 370), (-225, 485), (-290, 610), (-420, 740), (-560, 860), (-720, 1115)],
     "arterial", "復興路", False),
    ([(600, 330), (450, 530), (130, 600), (-190, 610), (-520, 560), (-700, 290), (-640, -90), (-560, -330), (-330, -560), (20, -420),
      (330, -470), (560, -430), (640, -190), (560, 70)], "arterial", "環城路", True),
    ([(1010, 430), (770, 630), (400, 755), (-60, 730), (-480, 680), (-790, 560), (-1010, 280), (-1080, -90), (-960, -440), (-690, -680),
      (-350, -770), (130, -670), (520, -640), (820, -490), (1040, -210), (1085, 165)], "ring", "外環路", True),
    ([(-1600, 900), (-1300, 1070), (-720, 1115), (-400, 1100), (0, 1160), (520, 1130), (1000, 1040), (1450, 900), (1640, 560)],
     "county", "縣道102", False),
    ([(-1600, 900), (-1640, 500), (-1620, -130), (-1630, -500), (-1560, -900), (-1350, -1300), (-900, -1420), (-560, -1400), (0, -1440),
      (300, -1435), (410, -1180), (640, -960), (960, -830), (1240, -590), (1410, -280), (1640, -100), (1650, 200), (1640, 560)],
     "county", "縣道101", False),
]
# 同一條路離既有路口至少多遠才能再開路口；另一側的巷道要對齊或錯開這個距離
SPACING = {"blvd": 90.0, "arterial": 80.0, "bank": 75.0, "ring": 70.0, "county": 70.0, "farm": 60.0, "tertiary": 55.0, "alley": 34.0}
MIN_ANGLE = 60.0              # 街道與所接道路的最小交角
STREET_NAMES = ["文化街", "成功街", "自由街", "光明街", "長安街", "福德街", "永康街", "青田街", "溫州街", "龍泉街", "泰順街", "麗水街",
                "新生路", "公園路", "大學路", "市場路", "學府路", "興隆路", "博愛路", "府前路", "站前路", "林森路", "民生路", "民權路",
                "建國路", "大同路", "民族路", "自強路", "中興路", "北門路", "西門路", "南門路", "東門路", "育樂街", "崇德路", "文心路", "五權路", "健行路", "進化路", "太平路", "成功路", "四維路", "九如路", "和平路", "信義路", "忠孝路", "仁愛路", "光復路", "中華路", "三民路", "五福路", "六合街", "七賢路", "八德路"]


def spline(p, closed=False, step=15.0):
    """通過控制點的平滑曲線（Catmull-Rom），約每 step 公尺一點。"""
    n, out = len(p), []
    at = (lambda i: p[i % n]) if closed else (lambda i: p[max(0, min(n - 1, i))])
    for i in range(n if closed else n - 1):
        a, b, c, d = at(i - 1), at(i), at(i + 1), at(i + 2)
        k = max(2, int(length(sub(c, b)) / step))
        for j in range(k):
            t = j / k
            out.append(tuple(0.5 * (2 * b[q] + (c[q] - a[q]) * t + (2 * a[q] - 5 * b[q] + 4 * c[q] - d[q]) * t * t
                                    + (3 * b[q] - a[q] - 3 * c[q] + d[q]) * t ** 3) for q in (0, 1)))
    return out + [tuple(map(float, p[0] if closed else p[-1]))]


def near_line(p, line):
    """點到多段線的距離。切街廓時會呼叫幾百萬段，所以直接展開計算。"""
    x, z = p
    best = 1e18
    ax, az = line[0]
    for bx, bz in line[1:]:
        dx, dz, ex, ez = bx - ax, bz - az, x - ax, z - az
        t = (ex * dx + ez * dz) / ((dx * dx + dz * dz) or 1.0)
        t = 0.0 if t < 0 else 1.0 if t > 1 else t
        ex, ez = ex - dx * t, ez - dz * t
        best = min(best, ex * ex + ez * ez)
        ax, az = bx, bz
    return math.sqrt(best)


def crossings(p, q):
    """兩條多段線的交點 [(p 上的里程, 點)]。"""
    out, run = [], 0.0
    for a, b in zip(p, p[1:]):
        r = sub(b, a)
        for c, d in zip(q, q[1:]):
            if max(a[0], b[0]) < min(c[0], d[0]) or max(c[0], d[0]) < min(a[0], b[0]) or \
                    max(a[1], b[1]) < min(c[1], d[1]) or max(c[1], d[1]) < min(a[1], b[1]):
                continue
            s = sub(d, c)
            den = r[0] * s[1] - r[1] * s[0]
            if abs(den) < 1e-9:
                continue
            w = sub(c, a)
            t, u = (w[0] * s[1] - w[1] * s[0]) / den, (w[0] * r[1] - w[1] * r[0]) / den
            if -1e-6 <= t <= 1 + 1e-6 and -1e-6 <= u <= 1 + 1e-6:
                at = run + t * length(r)
                if all(abs(at - s0) > 1.0 for s0, _ in out):   # 剛好交在折點上會算到兩次
                    out.append((at, add(a, mul(r, t))))
        run += length(r)
    return out


def area(f):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(f, f[1:] + f[:1])) / 2


def centroid(f):
    k = 6 * area(f)
    cr = [(a, b, a[0] * b[1] - b[0] * a[1]) for a, b in zip(f, f[1:] + f[:1])]
    return (sum((a[0] + b[0]) * c for a, b, c in cr) / k, sum((a[1] + b[1]) * c for a, b, c in cr) / k)


def inside(p, poly):
    hit = False
    for a, b in zip(poly, poly[1:] + poly[:1]):
        if (a[1] > p[1]) != (b[1] > p[1]) and p[0] < a[0] + (p[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1]):
            hit = not hit
    return hit


def key(p):
    return round(p[0], 1), round(p[1], 1)


class Net:
    def __init__(self, rng):
        self.rng = rng
        self.ring = spline(RING, True)
        self.river, self.stream = spline(RIVER), spline(STREAM)
        self.mount = [spline(MOUNT_N, step=10.0), spline(MOUNT_S, step=10.0)]
        self.lines = [(spline(p, c), k, n) for p, k, n, c in SKELETON]
        self.city = next(p for p, k, _ in self.lines if k == "ring")[:-1]   # 外環路以內是市區
        west = min(range(len(self.river)), key=lambda i: length(sub(self.river[i], (-1490, 985))))
        foot = min(range(len(self.river)), key=lambda i: length(sub(self.river[i], (FOOT, -590))))
        for side, k, n in ((BAND, "bank", "環河快速道路"), (-BAND, "tertiary", "河堤路")):
            self.lines.append((offset(self.river[foot - 6:west + 7], side), k, n))
        self.lines.append(([(-1190.0, 755.0), (-1330.0, 625.0)], "farm", "農路橋"))   # 郊區的小橋
        self.degree = {}          # 路口 -> 幾條路
        self.streets = []         # (點, 等級, 路名)
        self.farms = []           # 農地街廓
        self._cut()
        self._interchanges()
        for p in (MOUNT_N[0], MOUNT_N[-1]):   # 山路接上縣道的路口
            self.degree[tuple(map(float, p))] = 4
        for f in sorted(self._faces(), key=lambda f: -abs(area([p for p, _ in f]))):
            self._split(f)

    # ---------- 骨架 ----------

    def _cut(self):
        """骨架互相切成路口到路口的路段。"""
        self.edges = []
        loose = {}
        for i, (p, k, n) in enumerate(self.lines):
            hits = sorted(h for j, (q, _, _) in enumerate(self.lines) if j != i for h in crossings(p, q))
            total, closed = poly_len(p), p[0] == p[-1]
            stops = []
            for s, at in hits:
                at = next((q for q in self.degree if length(sub(q, at)) < 2.0), at)
                self.degree.setdefault(at, 4)
                if not stops or s - stops[-1][0] > 2.0:
                    stops.append((s, at))
            runs = list(zip(stops, stops[1:]))
            if closed:
                runs.append((stops[-1], (stops[0][0] + total, stops[0][1])))
                p = p + p[1:]
            for (s0, a), (s1, b) in runs:
                mid = [q for s, q in self._along(p) if s0 + 1.0 < s < s1 - 1.0]
                cls = k
                if n in ("環河快速道路", "河堤路") and not inside(point_at(p, (s0 + s1) / 2)[0], self.city):
                    cls = "farm"   # 市區外的河岸路是農路
                self.edges.append(([a, *mid, b], cls, n))
        ends = defaultdict(int)
        for p, _, _ in self.edges:
            ends[p[0]] += 1
            ends[p[-1]] += 1
        self.degree = dict(ends)

    @staticmethod
    def _along(p):
        run, out = 0.0, [(0.0, p[0])]
        for a, b in zip(p, p[1:]):
            run += length(sub(b, a))
            out.append((run, b))
        return out

    def _interchanges(self):
        """國道跨越幹道處：[(環線里程, 路名, 內側路口, 外側路口)]。兩個路口是匝道的平面端，先佔位不讓街道接在附近。"""
        self.interchanges = []
        for name in ("中正路", "中山路", "復興路"):
            line = next(p for p, _, n in self.lines if n == name)
            on_ring = crossings(self.ring, line)
            for s, at in crossings(line, self.ring):
                ts = min(on_ring, key=lambda h: length(sub(h[1], at)))[0]
                d_ring = point_at(self.ring, ts)[1]
                d_line = point_at(line, s)[1]
                reach = RAMP_NODE / abs(d_ring[0] * d_line[1] - d_ring[1] * d_line[0])
                pair = [point_at(line, s + k * reach)[0] for k in (-1, 1)]
                pair.sort(key=lambda q: not inside(q, self.ring[:-1]))
                for q in pair:
                    self.degree[q] = 4
                self.interchanges.append((ts, name, *pair))
        self.interchanges.sort()
        self.ic_at = [point_at(self.ring, s)[0] for s, *_ in self.interchanges]

    def _faces(self):
        """骨架圍出的街廓：[(點, 到下一點的道路等級), ...]。最大的一塊是外側，不算。"""
        out = defaultdict(list)
        for p, k, _ in self.edges:
            for q in (p, p[::-1]):
                d = sub(q[1], q[0])
                out[q[0]].append((math.atan2(d[1], d[0]), q, k))
        for v in out.values():
            v.sort(key=lambda x: x[0])
        ident = lambda q: (q[0], q[1], q[-1])
        seen, faces = set(), []
        for v in list(out.values()):
            for _, q, k in v:
                face = []
                while ident(q) not in seen:
                    seen.add(ident(q))
                    face += [(a, k) for a in q[:-1]]
                    o = out[q[-1]]
                    i = next(i for i, x in enumerate(o) if x[1][1] == q[-2] and x[1][-1] == q[0])
                    _, q, k = o[i - 1]
                if face:
                    faces.append(face)
        faces.remove(max(faces, key=lambda f: abs(area([p for p, _ in f]))))
        return faces

    # ---------- 切街廓 ----------

    def _zone(self, c):
        if not inside(c, self.city):
            return "farm"
        return "old" if length(((c[0] + 190) / 1.1, c[1] - 130)) < 330 else "city"

    def _near_ramp(self, line):
        return any(length(sub(p, c)) < RAMP_CLEAR for p in line for c in self.ic_at) and \
            any(near_line(p, self.ring) < 80.0 for p in line if any(length(sub(p, c)) < RAMP_CLEAR for c in self.ic_at))

    def _end(self, face, i, p):
        """切線端點落在 face 第 i 段的 p：附近有路口就改接過去。回傳 (第幾段, 點)，不能接回傳 None。"""
        cls = face[i][1]
        near = [q for q in self.degree if length(sub(p, q)) < SPACING[cls]]
        if near:
            q = min(near, key=lambda q: length(sub(p, q)))
            pts = [a for a, _ in face]
            d, k = min((seg_dist(q, a, b), k) for k, (a, b) in enumerate(zip(pts, pts[1:] + pts[:1])))
            if d > 0.5 or self.degree[q] != 3:
                return None
            others = [o for o in near if o is not q]
            if any(length(sub(q, o)) < 30.0 for o in others):
                return None
            return k, q
        return i, p

    def _split(self, face):
        pts = [p for p, _ in face]
        n, c, size = len(pts), centroid(pts), abs(area(pts))
        if all(near_line(p, self.river) < BAND + 6 for p in pts[::3]):   # 兩岸道路之間是河
            return
        zone, rng = self._zone(c), self.rng
        limit = {"old": 7500, "city": 15000 if length(c) < 650 else 24000, "farm": 75000}[zone] * rng.uniform(0.8, 1.5)
        if size < limit:
            if zone == "farm":
                self.farms.append(pts)
            return

        def extent(t):
            v = [p[0] * math.cos(t) + p[1] * math.sin(t) for p in pts]
            return max(v) - min(v)
        axis = min((math.atan2(b[1] - a[1], b[0] - a[0]) for a, b in zip(pts, pts[1:] + pts[:1])), key=lambda t: extent(t) * extent(t + math.pi / 2))
        if extent(axis) < extent(axis + math.pi / 2):
            axis += math.pi / 2
        best = None
        for _ in range(60):
            t = axis + math.pi / 2 + rng.gauss(0, 0.13)
            o = add(c, mul((math.cos(axis), math.sin(axis)), rng.uniform(-0.17, 0.17) * extent(axis)))
            got = self._try(face, pts, size, zone, o, (math.cos(t), math.sin(t)))
            if got and (best is None or got[0] < best[0]):
                best = got
        if not best:
            if zone == "farm":
                self.farms.append(pts)
            return
        _, line, f1, f2 = best
        cls = "farm" if zone == "farm" else "tertiary" if size > (38000 if zone == "old" else 62000) else "alley"
        self.streets.append((line, cls, ""))
        for q in (line[0], line[-1]):
            self.degree[q] = self.degree.get(q, 2) + 1
        for f in (f1, f2):
            self._split([(p, k or cls) for p, k in f])

    def _try(self, face, pts, size, zone, o, d):
        """過 o、方向 d 的一刀。可行就回傳 (扣分, 線, 兩塊街廓)。"""
        n, hits = len(pts), []
        for i, (a, b) in enumerate(zip(pts, pts[1:] + pts[:1])):
            r = sub(b, a)
            den = d[0] * r[1] - d[1] * r[0]
            if abs(den) < 1e-9:
                continue
            w = sub(a, o)
            u = (w[0] * d[1] - w[1] * d[0]) / den
            if 0 <= u < 1:
                hits.append(((w[0] * r[1] - w[1] * r[0]) / den, i, add(a, mul(r, u))))
        ahead, behind = [h for h in hits if h[0] > 0], [h for h in hits if h[0] <= 0]
        if not ahead or not behind:
            return None
        ends = [self._end(face, *min(ahead)[1:]), self._end(face, *max(behind)[1:])]
        if None in ends:
            return None
        (i, p), (j, q) = sorted(ends, key=lambda e: e[0])
        span = length(sub(q, p))
        wide = {"blvd", "arterial", "bank"}
        if i == j or span < (45.0 if zone == "old" else 60.0) + 15.0 * sum(face[k][1] in wide for k in (i, j)):
            return None
        e = norm(sub(q, p))
        pen = 0.0
        for k, x in ((i, p), (j, q)):
            touching = [k, k - 1] if length(sub(pts[k], x)) < 0.5 else [k, (k + 1) % n] if length(sub(pts[(k + 1) % n], x)) < 0.5 else [k]
            for m in touching:
                r = norm(sub(pts[(m + 1) % n], pts[m]))
                cos = abs(r[0] * e[0] + r[1] * e[1])
                if cos > math.cos(math.radians(MIN_ANGLE)):
                    return None
                pen += cos
            pen += 0.35 * (face[k][1] in wide)   # 巷道少接在幹道上
        bow = self.rng.uniform(-0.06, 0.06) * span * (1.6 if zone in ("old", "farm") else 0.7)
        side = right_of(e)
        line = [add(add(p, mul(sub(q, p), k / 8)), mul(side, bow * math.sin(math.pi * k / 8))) for k in range(9)]
        line[0], line[-1] = p, q
        if not all(inside(x, pts) for x in line[1:-1]) or self._near_ramp(line):
            return None
        # 離街廓的邊太近（沿著路平行走）的不要
        if any(near_line(x, pts + pts[:1]) < (14.0 if zone == "old" else 20.0) for x in line[3:-3]):
            return None
        kp, kq = face[i][1], face[j][1]
        f1 = [(p, kp)] + face[i + 1:j + 1] + [(x, None) for x in line[:0:-1]]
        f2 = [(x, None) for x in line[:-1]] + [(q, kq)] + face[j + 1:] + face[:i + 1]
        out = []
        for f in (f1, f2):
            g = []
            for x, k in f:
                if g and length(sub(g[-1][0], x)) < 0.01:
                    g[-1] = (g[-1][0], k)
                else:
                    g.append((x, k))
            if length(sub(g[0][0], g[-1][0])) < 0.01:
                g.pop()
            out.append(g)
        a1, a2 = (abs(area([x for x, _ in f])) for f in out)
        if abs(a1 + a2 - size) > size * 0.02:
            return None
        return pen + abs(a1 - a2) / size * 0.8, line, *out


# ---------- 轉成 gen_city.build 的節點與道路 ----------

HIGHWAY = {"blvd": ("primary", 6), "arterial": ("primary", 6), "bank": ("trunk", 4), "ring": ("secondary", 4), "county": ("tertiary", None),
           "tertiary": ("tertiary", None), "alley": ("residential", None), "farm": ("unclassified", None), "dead": ("living_street", None)}
FARM_LW = 2.5                 # 鄉間小路每方向寬度（全寬約 5.3m，會車要慢）
ONEWAY = 14                   # 單行巷道數
DEAD_GAP = 20.0               # 死巷離其他道路中心線的最小距離


def road_name(name, p):
    """幹道以車站前（復興路以中正路口）為界分東西、南北段。"""
    if name == "中正路":
        return "中正東路" if p[0] > STATION[0] else "中正西路"
    if name in ("中山路", "復興路"):
        return name[:2] + ("南路" if p[1] > (STATION[1] if name == "中山路" else 60) else "北路")
    return name


def to_ways(net, rng):
    """回傳 (節點 {id: 點}, ways, 查節點用的函式)。所有路口都是共用節點。"""
    nodes, ids = {}, {}

    def node(p):
        k = key(p)
        if k not in ids:
            ids[k] = len(ids) + 1
            nodes[ids[k]] = (p[0], p[1])
        return ids[k]

    names = STREET_NAMES[:]
    rng.shuffle(names)
    lines = [(p, k, n) for p, k, n in net.edges]
    for p, k, _ in net.streets:
        lines.append((p, k, names.pop() if k == "tertiary" and names else ""))
    alleys = [i for i, (p, k, _) in enumerate(lines) if k == "alley" and poly_len(p) > 90]
    # 死巷：從巷道中點往街廓內伸
    dead = []
    for i in rng.sample(alleys, len(alleys)):
        if len(dead) >= 22:
            break
        p = lines[i][0]
        s = poly_len(p) * 0.5
        q, d = point_at(p, s)
        if any(length(sub(q, x)) < 34 for x in net.degree):
            continue
        side = right_of(d) if rng.random() < 0.5 else mul(right_of(d), -1)
        depth = 50.0
        while depth >= 30 and any(near_line(add(q, mul(side, t)), l) < DEAD_GAP for t in range(24, int(depth) + 1, 5) for l, _, _ in lines
                                  if l is not p):
            depth -= 5
        if depth >= 30:
            dead.append(([q, add(q, mul(side, depth))], "dead", ""))
            net.degree[q] = 3
    oneway = set(rng.sample([i for i in alleys if not any(near_line(x[0][0], lines[i][0]) < 1 for x in dead)], ONEWAY))
    lines += dead
    joints = list(net.degree)
    ways = []
    for i, (p, k, n) in enumerate(lines):
        x0, x1 = min(a[0] for a in p) - 1, max(a[0] for a in p) + 1
        z0, z1 = min(a[1] for a in p) - 1, max(a[1] for a in p) + 1
        here = [q for q in joints if x0 < q[0] < x1 and z0 < q[1] < z1]
        out = [p[0]]
        for a, b in zip(p, p[1:]):   # 接在這條路上的路口插成節點
            on = [q for q in here if seg_dist(q, a, b) < 0.3 and length(sub(q, a)) > 0.3 and length(sub(q, b)) > 0.3]
            out += sorted(on, key=lambda q: length(sub(q, a))) + [next((q for q in here if length(sub(q, b)) <= 0.3), b)]
        # 離路口太近的折點拿掉，路口方向才穩定
        js = {key(q) for q in here} | {key(p[0]), key(p[-1])}
        out = [q for q in out if key(q) in js or all(length(sub(q, x)) > 6.0 for x in here)]
        hw, lanes = HIGHWAY[k]
        tags = {"highway": hw}
        if lanes:
            tags["lanes"] = str(lanes)
        if k in ("county", "farm"):
            tags["kind"] = "rural"
        if k == "farm":
            tags["lw"], n = FARM_LW, ""
        if k == "blvd":
            tags["slow"] = True
        if i in oneway:
            tags["oneway"] = "yes"
        # 路名在車站前換段
        run = [out[0]]
        for q in out[1:]:
            run.append(q)
            if key(q) in js:
                ways.append({"nodes": [node(x) for x in run], "tags": {**tags, "name": road_name(n, point_at(run, poly_len(run) / 2)[0])}})
                run = [q]
        if len(run) > 1:
            ways.append({"nodes": [node(x) for x in run], "tags": {**tags, "name": road_name(n, run[0])}})
    return nodes, ways, node
