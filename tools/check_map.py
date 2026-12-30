#!/usr/bin/env python3
"""檢查地圖的可行駛性：車道中心線與路口連接線（與 traffic.gd 的 _options/_link 相同接法）
不得碰到路緣或房子；號誌燈桿與行人號誌不得立在路面上（含路口範圍與轉角圓角）；山的地形不得蓋住車道與路口。

  python3 tools/check_map.py [maps/taiwan.json ...]

有問題時印出位置並以非 0 結束。
"""
import json
import math
import sys
from collections import defaultdict
from pathlib import Path

from gen_country import terrain_at

ROOT = Path(__file__).resolve().parent.parent
CLEAR = 0.6          # 車道/連接線中心到牆面的最小距離（急彎時車身可略擦過路緣）
STEP = 0.5           # 取樣間距
CELL = 10.0
MAJOR = {"trunk", "primary", "secondary"}


def sub(a, b): return (a[0] - b[0], a[1] - b[1])
def add(a, b): return (a[0] + b[0], a[1] + b[1])
def mul(a, k): return (a[0] * k, a[1] * k)
def dot(a, b): return a[0] * b[0] + a[1] * b[1]
def cross(a, b): return a[0] * b[1] - a[1] * b[0]
def length(a): return math.hypot(a[0], a[1])


def norm(a):
    L = length(a)
    return (a[0] / L, a[1] / L) if L > 1e-9 else (0.0, 0.0)


def height(p): return p[2] if len(p) > 2 else 0.0


def seg_dist(p, a, b):
    ab = sub(b, a)
    l2 = dot(ab, ab)
    t = 0.0 if l2 == 0 else max(0.0, min(1.0, dot(sub(p, a), ab) / l2))
    return length(sub(p, add(a, mul(ab, t))))


def inside(p, poly):
    hit = False
    for i in range(len(poly)):
        a, b = poly[i], poly[(i + 1) % len(poly)]
        if (a[1] > p[1]) != (b[1] > p[1]) and p[0] < a[0] + (p[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1]):
            hit = not hit
    return hit


def resample(pts, step):
    out = [pts[0]]
    for a, b in zip(pts, pts[1:]):
        L = length(sub(b, a))
        n = max(1, math.ceil(L / step))
        out += [(*add(a, mul(sub(b, a), k / n)), height(a) + (height(b) - height(a)) * k / n) for k in range(1, n + 1)]
    return out


def bezier(p0, c0, c1, p1, step):
    L = length(sub(p1, p0)) + 1
    n = max(2, math.ceil(L / step))
    out = []
    for k in range(n + 1):
        t = k / n
        u = 1 - t
        out.append((u ** 3 * p0[0] + 3 * u * u * t * c0[0] + 3 * u * t * t * c1[0] + t ** 3 * p1[0],
                    u ** 3 * p0[1] + 3 * u * u * t * c0[1] + 3 * u * t * t * c1[1] + t ** 3 * p1[1]))
    return out


class Walls:
    def __init__(self, m):
        self.segs = defaultdict(list)
        self.polys = defaultdict(list)
        for ci, c in enumerate(m["curbs"]):
            for a, b in zip(c["pts"], c["pts"][1:]):
                for k in self._cells(a, b, CLEAR):
                    self.segs[k].append((tuple(a), tuple(b), ci, min(height(a), height(b)), max(height(a), height(b)) + 1.2))
        for bi, r in enumerate(m.get("barriers", [])):   # 國道護欄：低處下方是擋土牆，高處只擋橋面上的車
            for a, b in zip(r["pts"], r["pts"][1:]):
                low = min(height(a), height(b))
                for k in self._cells(a, b, CLEAR):
                    self.segs[k].append((tuple(a), tuple(b), ("r", bi), 0.0 if low < 6 else low - 0.5, max(height(a), height(b)) + 1.2))
        for pi, r in enumerate(m.get("piers", [])):
            d = r["dir"]
            c = [add(add(r["pos"], mul(d, x)), mul((-d[1], d[0]), y)) for x, y in ((-0.8, -1), (0.8, -1), (0.8, 1), (-0.8, 1))]
            for a, b in zip(c, c[1:] + c[:1]):
                for k in self._cells(a, b, CLEAR):
                    self.segs[k].append((a, b, ("p", pi), 0.0, r["pos"][2] - 1.2))
        for bi, b in enumerate(m["buildings"]):
            pts = [tuple(p) for p in b["pts"]]
            for a, q in zip(pts, pts[1:] + pts[:1]):
                for k in self._cells(a, q, CLEAR):
                    self.segs[k].append((a, q, ("b", bi), 0.0, b["h"]))
            xs, zs = [p[0] for p in pts], [p[1] for p in pts]
            for k in self._cells((min(xs), min(zs)), (max(xs), max(zs)), 0):
                self.polys[k].append((pts, bi))

    @staticmethod
    def _cells(a, b, pad):
        for i in range(math.floor((min(a[0], b[0]) - pad) / CELL), math.floor((max(a[0], b[0]) + pad) / CELL) + 1):
            for j in range(math.floor((min(a[1], b[1]) - pad) / CELL), math.floor((max(a[1], b[1]) + pad) / CELL) + 1):
                yield (i, j)

    def hit(self, p):
        k = (math.floor(p[0] / CELL), math.floor(p[1] / CELL))
        y = height(p)
        for a, b, who, lo, hi in self.segs.get(k, ()):
            if y + 1.5 > lo and y < hi and seg_dist(p, a, b) < CLEAR:
                return who
        for poly, bi in self.polys.get(k, ()) if y < 6 else ():
            if inside(p, poly):
                return ("b", bi)
        return None


class Paved:
    """路面範圍：道路兩側寬度內、路口圓盤內、轉角圓角內側。"""
    def __init__(self, m):
        self.roads = defaultdict(list)
        self.discs = defaultdict(list)
        self.fans = defaultdict(list)
        for r in m["roads"]:
            for a, b in zip(r["pts"], r["pts"][1:]):
                for k in Walls._cells(a, b, max(r["wl"], r["wr"])):
                    self.roads[k].append((tuple(a), tuple(b), r["wl"], r["wr"]))
        for j in m["junctions"]:
            r = j.get("pave", j["r"])   # 路口中央實際鋪柏油的範圍
            for k in Walls._cells(j["pos"], j["pos"], r):
                self.discs[k].append((tuple(j["pos"]), r))
        for c in m["curbs"]:
            if "ctrl" in c:
                poly = [tuple(c["ctrl"])] + [tuple(p) for p in c["pts"]]
                xs, zs = [p[0] for p in poly], [p[1] for p in poly]
                for k in Walls._cells((min(xs), min(zs)), (max(xs), max(zs)), 0):
                    self.fans[k].append(poly)

    def dist_in(self, p):
        """p 在路面內時回傳到路面邊緣的大約距離（>0），不在路面內回傳 0。"""
        k = (math.floor(p[0] / CELL), math.floor(p[1] / CELL))
        best = 0.0
        for a, b, wl, wr in self.roads.get(k, ()):
            ab = sub(b, a)
            l2 = dot(ab, ab)
            if l2 == 0:
                continue
            t = dot(sub(p, a), ab) / l2
            if not 0 <= t <= 1:
                continue
            v = sub(p, add(a, mul(ab, t)))
            side = cross(ab, v)   # >0：行進方向右側（+x 東、-z 北，與 right_of 相同）
            w = wr if side > 0 else wl
            best = max(best, w - length(v))
        for c, r in self.discs.get(k, ()):
            best = max(best, r - length(sub(p, c)))
        for poly in self.fans.get(k, ()):
            if inside(p, poly):
                best = max(best, 0.1)
        return best


def links(m):
    """重現 traffic.gd 的接法，回傳 [(從車道, 到車道, 轉向)]。"""
    lanes = []
    for d in m["lanes"]:
        pts = [tuple(p) for p in d["center"]]
        key = d["id"].split("_")[0]
        lanes.append({"id": d["id"], "pts": pts, "j0": d["j0"], "j1": d["j1"], "i": d["i"], "n": d["n"], "turns": d.get("turns", ""), "next": d.get("next"),
                      "key": key, "edge": key[:-1], "start": pts[0], "end": pts[-1],
                      "start_dir": norm(sub(pts[1], pts[0])), "end_dir": norm(sub(pts[-1], pts[-2]))})
    by_start = defaultdict(list)
    for i, l in enumerate(lanes):
        by_start[l["j0"]].append(i)
    out = []
    index = {l["id"]: i for i, l in enumerate(lanes)}
    for i, l in enumerate(lanes):
        if l["next"]:   # 國道：地圖直接指定
            out += [(i, index[k], 0) for k in l["next"]]
            continue
        cand = [k for k in by_start[l["j1"]] if lanes[k]["edge"] != l["edge"]]
        if not cand:
            for k, o in enumerate(lanes):
                v = sub(o["start"], l["end"])
                if o["j0"] != "" and o["edge"] != l["edge"] and abs(height(o["start"]) - height(l["end"])) < 3 and length(v) < 30 and dot(v, l["end_dir"]) > 0 \
                        and dot(o["start_dir"], l["end_dir"]) > -0.3:
                    cand.append(k)
        by_key = defaultdict(list)
        for k in cand:
            by_key[lanes[k]["key"]].append(k)
        allowed, every = [], []
        for ks in by_key.values():
            ks.sort(key=lambda k: lanes[k]["i"])
            sd = lanes[ks[0]]["start_dir"]
            ang = math.atan2(cross(l["end_dir"], sd), dot(l["end_dir"], sd))
            if abs(ang) > math.radians(120):   # 與 traffic.gd 相同：銳角路口的髮夾彎不走
                continue
            turn = 0 if abs(ang) < 0.6 else (1 if ang > 0 else -1)
            target = ks[0] if turn == -1 else (ks[-1] if turn == 1 else ks[min(l["i"], len(ks) - 1)])
            every.append((target, turn))
            ok = ("LSR"[turn + 1] in l["turns"]) if l["turns"] else \
                (l["n"] == 1 or turn == 0 or (turn == -1 and l["i"] == 0) or (turn == 1 and l["i"] == l["n"] - 1))
            if ok:
                allowed.append((target, turn))
        opts = allowed or every
        if not opts:
            opts = [(k, 2) for k in by_start[l["j1"]] if lanes[k]["edge"] == l["edge"] and lanes[k]["i"] == 0][:1]
        out += [(i, k, t) for k, t in opts]
    return lanes, out


RIGHT_R = 6.0


def link_path(la, lb):
    """與 traffic.gd 的 link_points 相同：右轉沿原車道直走到延長線交點前 RIGHT_R 再小半徑轉入，其他一段三次曲線。"""
    p0, d0, p1, d1 = la["end"], la["end_dir"], lb["start"], lb["start_dir"]
    ang = math.atan2(cross(d0, d1), dot(d0, d1))
    den = cross(d0, d1)
    if ang > 0.6 and abs(den) > 0.1:
        v = sub(p1, p0)
        s, u = cross(v, d1) / den, -cross(v, d0) / den   # 終點到交點、交點到起點的距離
        if s > 0 and u > 0:
            x = add(p0, mul(d0, s))
            t = min(RIGHT_R, s, u)
            h = t * 0.55
            a, b = sub(x, mul(d0, t)), add(x, mul(d1, t))
            return resample([p0, a], STEP) + bezier(a, add(a, mul(d0, h)), sub(b, mul(d1, h)), b, STEP) + resample([b, p1], STEP)
    k = length(sub(p0, p1)) * 0.45
    return bezier(p0, add(p0, mul(d0, k)), sub(p1, mul(d1, k)), p1, STEP)


def check(path):
    m = json.loads(Path(path).read_text(encoding="utf-8"))
    walls = Walls(m)
    lanes, conns = links(m) if all("j0" in d for d in m["lanes"]) else (None, [])
    if lanes is None:   # 測試路口沒有車道接續資料，只查車道中心線
        lanes = [{"id": d["id"], "pts": [tuple(p) for p in d["center"]]} for d in m["lanes"]]
    problems = {}

    def scan(pts, what):
        for p in pts:
            who = walls.hit(p)
            if who is not None:
                k = (what[0], who)
                if k not in problems:
                    problems[k] = (p, what[1])
                return

    for l in lanes:
        scan(resample(l["pts"], STEP), ("lane", l["id"]))
    for a, b, turn in conns:
        la, lb = lanes[a], lanes[b]
        pts = link_path(la, lb)
        y0, y1 = height(la["end"]), height(lb["start"])
        pts = [(*p[:2], y0 + (y1 - y0) * k / (len(pts) - 1)) for k, p in enumerate(pts)]
        kind = {0: "直行", 1: "右轉", -1: "左轉", 2: "迴轉"}[turn]
        scan(pts, ("link", f"{la['id']} → {lb['id']}（{kind}）"))
    paved = Paved(m)
    for s in m["signals"]:
        for h in s["heads"]:
            d = paved.dist_in(tuple(h["pole"]))
            if d > 0:
                problems[("pole", s["id"] + h["group"])] = (tuple(h["pole"]), f"號誌 {h['group']} 的燈桿立在路面上（深入 {d:.1f}m）")
    for i, x in enumerate(m.get("crosswalks", [])):   # 行人號誌立在穿越道兩端往外 0.4m（signal_system.gd）
        for at, to in ((x["a"], x["b"]), (x["b"], x["a"])):
            d = norm(sub(to, at))
            pole = sub(tuple(at), mul(d, 0.4))
            depth = paved.dist_in(pole)
            if depth > 0:
                problems[("pole", f"x{i}{at}")] = (pole, f"行人穿越道 {x['walk']} 的行人號誌立在路面上（深入 {depth:.1f}m）")
    for i, g in enumerate(m.get("signs", [])):
        if len(g["pos"]) > 2:   # 橋上、山路的標誌立在護欄外
            continue
        depth = paved.dist_in(tuple(g["pos"]))
        if depth > 0:
            problems[("pole", f"g{i}")] = (tuple(g["pos"]), f"{g['kind']} 標誌立在路面上（深入 {depth:.1f}m）")
    for i, f in enumerate(m.get("flashers", [])):
        depth = paved.dist_in(tuple(f["pole"]))
        if depth > 0:
            problems[("pole", f"f{i}")] = (tuple(f["pole"]), f"閃光號誌燈桿立在路面上（深入 {depth:.1f}m）")
    for t in m.get("terrains", []):
        spots = [(p, l["id"]) for l in lanes for p in resample(l["pts"], 4.0)] + [((*j["pos"], j.get("y", 0.0)), "路口") for j in m["junctions"]]
        for p, name in spots:
            hit = terrain_at(t, p)
            if hit and hit[0] > height(p) + 0.05:
                problems[("pole", f"t{name}{p if name == '路口' else ''}")] = (p, f"{name} 被地形蓋住 {hit[0] - height(p):.1f}m")
    for (kind, who), (p, what) in sorted(problems.items(), key=lambda x: str(x)):
        if kind == "pole":
            print(f"  ({p[0]:.1f}, {p[1]:.1f})  {what}")
            continue
        wall = {"b": "房子", "r": "國道護欄", "p": "橋墩"}[who[0]] + f" #{who[1]}" if isinstance(who, tuple) else f"路緣 #{who}" + ("（轉角）" if m["curbs"][who].get("corner") else "")
        print(f"  ({p[0]:.1f}, {p[1]:.1f})  {what}  撞到 {wall}")
    return len(problems)


def main():
    files = sys.argv[1:] or sorted(str(p) for p in (ROOT / "maps").glob("*.json"))
    bad = 0
    for f in files:
        print(Path(f).name)
        n = check(f)
        print(f"  {'OK' if n == 0 else f'{n} 處問題'}")
        bad += n
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
