#!/usr/bin/env python3
"""匯入大安區地圖：OSM 路網與建物 ＋ 臺北市號誌時制 → maps/daan.json。

  python3 tools/import_daan.py            # 原始資料快取在 data_raw/（不進版控）
  python3 tools/import_daan.py --refresh  # 重新下載

座標：以大安森林公園為原點，+x 東、-z 北（公尺），與遊戲座標相同。
車道與標線依規則推算（M1b 再依現場照片校正）：
  幹道雙向 → 中央雙黃線；其他有劃線道路 → 黃虛線（分向線）
  同向車道間 → 白虛線，號誌路口前 30m 改白實線（禁止變換車道線）
  號誌路口 → 行人穿越道、機慢車停止線，同向 2 車道以上的幹道加機慢車停等區與汽車停止線
號誌：臺北市路口號誌時制計畫（平日 10:00 的計畫）。時相代碼（phaseorder）未公開，
  將時相前半歸主幹道（A 組）、後半歸交叉道路（B 組），週期總長不變；查無時制者用預設 40/30 秒。
"""
import argparse
import csv
import io
import json
import math
import sys
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "data_raw"
OUT = ROOT / "maps" / "daan.json"

ORIGIN = (25.0298, 121.5358)   # 大安森林公園
LANE_W = 3.3
NO_CHANGE = 30.0               # 號誌路口前禁止變換車道線長度
XWALK = 3.0                    # 行人穿越道寬
BOX = 3.3                      # 機慢車停等區縱深
GAME_HOUR = "1000"             # 遊戲固定白天，取平日 10:00 的時制
INCLUDE_BUILDINGS = False      # 先專注道路；改 True 即可加回建物（OSM 資料仍在快取）
CURB_STEP = 1.0                # 路緣取樣間距
GRID = 20.0                    # 路緣計算用的空間格大小

MAJOR = {"trunk", "primary", "secondary"}
DRIVABLE = {"trunk", "trunk_link", "primary", "primary_link", "secondary", "secondary_link",
            "tertiary", "tertiary_link", "unclassified", "residential", "living_street"}
DEFAULT_SIDE = {"trunk": 3, "primary": 2, "secondary": 2}
DEFAULT_ONEWAY = {"trunk": 3, "primary": 3, "secondary": 2, "tertiary": 2}

OVERPASS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
            "https://overpass.private.coffee/api/interpreter"]
QUERY = """[out:json][timeout:180];
area["name"="臺北市"]["admin_level"="4"]->.tp;
rel(area.tp)["boundary"="administrative"]["name"="大安區"]->.r;
.r map_to_area->.daan;
(
  way(area.daan)["highway"~"^(%s)$"];
  way(area.daan)["building"];
  node(area.daan)["highway"="traffic_signals"];
);
out body; >; out skel qt;
.r out geom;
""" % "|".join(sorted(DRIVABLE))
SOURCES = {
    "timing_plan.json": "https://tcgbusfs.blob.core.windows.net/dotapp/timing_plan.json",
    "timing_table.json": "https://tcgbusfs.blob.core.windows.net/dotapp/timing_plan_table.json",
    "timing_sites.csv": "https://data.taipei/api/dataset/0d639f73-cbcc-42c3-aa53-20efac199701/resource/9522d9e8-131e-4890-9379-f17c523238a0/download",
}
UA = {"User-Agent": "TaiwanDriveSouls-map-import/0.1"}


# ---------- 下載與快取 ----------

def fetch(refresh: bool) -> None:
    RAW.mkdir(exist_ok=True)
    (RAW / ".gdignore").touch()   # 原始資料只給匯入工具用，Godot 不要匯入（CSV 會被當成翻譯檔）
    osm = RAW / "osm_daan.json"
    if refresh or not osm.exists():
        print("下載 OSM（Overpass）…")
        body = urllib.parse.urlencode({"data": QUERY}).encode()
        for url in OVERPASS:   # 公用伺服器常忙碌，依序改用備援
            try:
                with urllib.request.urlopen(urllib.request.Request(url, body, UA), timeout=300) as r:
                    osm.write_bytes(r.read())
                break
            except OSError as err:
                print("  失敗，改用下一台：", url, err)
        else:
            sys.exit("Overpass 全部失敗，請稍後再試")
    for name, url in SOURCES.items():
        p = RAW / name
        if refresh or not p.exists():
            print("下載", name, "…")
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=300) as r:
                p.write_bytes(r.read())


# ---------- 幾何 ----------

def project(lat: float, lon: float) -> tuple:
    x = (lon - ORIGIN[1]) * math.cos(math.radians(ORIGIN[0])) * 111320.0
    z = -(lat - ORIGIN[0]) * 110540.0
    return (round(x, 2), round(z, 2))


def sub(a, b): return (a[0] - b[0], a[1] - b[1])
def add(a, b): return (a[0] + b[0], a[1] + b[1])
def mul(a, k): return (a[0] * k, a[1] * k)
def length(a): return math.hypot(a[0], a[1])
def norm(a):
    n = length(a)
    return (a[0] / n, a[1] / n) if n > 1e-9 else (0.0, 0.0)
def right_of(d): return (-d[1], d[0])   # 行進方向右側（+x 東、-z 北）
def r2(p): return [round(p[0], 2), round(p[1], 2)]


def poly_len(pts) -> float:
    return sum(length(sub(pts[i + 1], pts[i])) for i in range(len(pts) - 1))


def cut(pts, s0: float, s1: float):
    """取多段線從起點算 s0 到 s1 公尺的部分。"""
    out, run = [], 0.0
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        seg = length(sub(b, a))
        if seg < 1e-9:
            continue
        lo, hi = max(s0, run), min(s1, run + seg)
        if hi > lo:
            pa = add(a, mul(sub(b, a), (lo - run) / seg))
            pb = add(a, mul(sub(b, a), (hi - run) / seg))
            if not out or length(sub(out[-1], pa)) > 1e-6:
                out.append(pa)
            out.append(pb)
        run += seg
    return out


def point_at(pts, s: float):
    """多段線上距起點 s 公尺的點與切線方向。"""
    run = 0.0
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        seg = length(sub(b, a))
        if run + seg >= s and seg > 1e-9:
            return add(a, mul(sub(b, a), (s - run) / seg)), norm(sub(b, a))
        run += seg
    return pts[-1], norm(sub(pts[-1], pts[-2]))


def offset(pts, d: float):
    """往行進方向右側偏移 d 公尺（負值往左），頂點用相鄰法向量平均。"""
    out = []
    for i, p in enumerate(pts):
        n1 = right_of(norm(sub(pts[i], pts[i - 1]))) if i > 0 else None
        n2 = right_of(norm(sub(pts[i + 1], pts[i]))) if i < len(pts) - 1 else None
        n = n1 if n2 is None else n2 if n1 is None else norm(add(n1, n2))
        out.append(add(p, mul(n, d)))
    return out


# ---------- 路網 ----------

def lane_counts(t: dict, hw: str):
    """回傳 (順向車道數, 逆向車道數, 是否劃線)。"""
    def num(k):
        try:
            return max(1, int(float(t[k].split(";")[0])))
        except (KeyError, ValueError):
            return None
    base = hw.replace("_link", "")
    oneway = t.get("oneway") in ("yes", "1", "true", "-1") or t.get("junction") == "roundabout"
    lanes = num("lanes")
    marked = lanes is not None or base in MAJOR or base == "tertiary"
    if oneway:
        return (lanes or DEFAULT_ONEWAY.get(base, 1)), 0, marked
    f, b = num("lanes:forward"), num("lanes:backward")
    if f and b:
        return f, b, marked
    if lanes:
        half = max(1, lanes // 2)
        return max(1, lanes - half), half, marked
    side = DEFAULT_SIDE.get(base, 1)
    return side, side, marked


def build(refresh: bool) -> dict:
    fetch(refresh)
    osm = json.loads((RAW / "osm_daan.json").read_text(encoding="utf-8"))
    nodes, ways, signals_osm, boundary = {}, [], [], []
    for e in osm["elements"]:
        if e["type"] == "node":
            nodes[e["id"]] = project(e["lat"], e["lon"])
            if e.get("tags", {}).get("highway") == "traffic_signals":
                signals_osm.append(e["id"])
        elif e["type"] == "way":
            ways.append(e)
        elif e["type"] == "relation":
            for m in e.get("members", []):
                if m.get("role") == "outer" and "geometry" in m:
                    boundary += [project(g["lat"], g["lon"]) for g in m["geometry"]]

    roads = [w for w in ways if w.get("tags", {}).get("highway") in DRIVABLE]
    buildings = [w for w in ways if "building" in w.get("tags", {})]

    # 切成「路口到路口」的邊
    use = Counter()
    for w in roads:
        use.update(w["nodes"])
        use[w["nodes"][0]] += 1
        use[w["nodes"][-1]] += 1
    edges = []
    for w in roads:
        t = w["tags"]
        hw = t["highway"]
        f, b, marked = lane_counts(t, hw)
        ids = [n for n in w["nodes"] if n in nodes]
        if t.get("oneway") == "-1":
            ids.reverse()
        start = 0
        for i in range(1, len(ids)):
            if use[ids[i]] >= 2 or i == len(ids) - 1:
                seg = ids[start:i + 1]
                pts = [nodes[n] for n in seg]
                if len(pts) >= 2 and poly_len(pts) > 1.0:
                    edges.append({"a": seg[0], "b": seg[-1], "pts": pts, "hw": hw, "f": f, "b_lanes": b,
                                  "marked": marked, "name": t.get("name", "")})
                start = i

    degree = Counter()
    for e in edges:
        degree[e["a"]] += 1
        degree[e["b"]] += 1
    half_w = defaultdict(float)
    for e in edges:
        w = (e["f"] + e["b_lanes"]) * LANE_W / 2 + (0.15 if e["b_lanes"] else 0)
        for n in (e["a"], e["b"]):
            half_w[n] = max(half_w[n], w)
    junction = {n for n, d in degree.items() if d >= 3}

    # 號誌路口：臺北市號誌點位（含時制 icid）優先，OSM 號誌節點補充
    timing = load_timing()
    sites = load_sites()
    signal_of = {}   # 路口節點 -> icid 或 None
    jlist = [(n, nodes[n]) for n in junction]
    def nearest_junction(p, maxd):
        best, bd = None, maxd
        for n, q in jlist:
            d = length(sub(p, q))
            if d < bd:
                best, bd = n, d
        return best
    for icid, p in sites.items():
        n = nearest_junction(p, 35.0)
        if n is not None and (n not in signal_of or signal_of[n] is None):
            signal_of[n] = icid
    for sid in signals_osm:
        n = nearest_junction(nodes[sid], 25.0)
        if n is not None and n not in signal_of:
            signal_of[n] = None
    radius = {n: (half_w[n] + 1.0 if n in junction else 0.0) for n in degree}

    out = {"name": "大安區（OSM 自動生成，未校正）", "origin": {"lat": ORIGIN[0], "lon": ORIGIN[1]},
           "lines": [], "lanes": [], "stop_lines": [], "paints": [], "roads": [], "junctions": [],
           "buildings": [], "areas": [], "signals": []}
    approaches = defaultdict(list)   # 號誌路口 -> [(進入方向, 道路等級權重, 群組設定用)]
    crosswalks = []                  # 行人穿越道兩端，號誌分組後再決定行人跟哪一組走

    for idx, e in enumerate(edges):
        pts = e["pts"]
        L = poly_len(pts)
        out["roads"].append({"pts": [r2(p) for p in pts],
                             "wl": round(e["b_lanes"] * LANE_W + 0.15 if e["b_lanes"] else e["f"] * LANE_W / 2, 2),
                             "wr": round(e["f"] * LANE_W + 0.15 if e["b_lanes"] else e["f"] * LANE_W / 2, 2)})
        two_way = e["b_lanes"] > 0
        for direction, n_lanes, end, begin in ((1, e["f"], e["b"], e["a"]), (-1, e["b_lanes"], e["a"], e["b"])):
            if n_lanes == 0:
                continue
            path = pts if direction == 1 else list(reversed(pts))
            sig_end = end in signal_of
            box = sig_end and n_lanes >= 2 and e["hw"] in MAJOR
            stop_s = radius.get(end, 0) + XWALK + 0.5 if sig_end else radius.get(end, 0)
            car_s = stop_s + BOX if box else stop_s
            s0, s1 = radius.get(begin, 0) + (XWALK + 0.5 if begin in signal_of else 0), L - car_s
            if s1 - s0 < 4.0:
                continue
            body = cut(path, s0, s1)
            gap = 0.15 if two_way else -n_lanes * LANE_W / 2
            eid = f"e{idx}{'f' if direction == 1 else 'b'}"
            group_lanes = []
            for i in range(n_lanes):
                # j0/j1：起訖節點，NPC 依此接到下一條車道；i 由左（靠中線）往右數；group：終點的號誌群組
                lane = {"id": f"{eid}_l{i}", "type": "through", "road": e["name"], "hw": e["hw"],
                        "center": [r2(p) for p in offset(body, gap + (i + 0.5) * LANE_W)],
                        "j0": str(begin), "j1": str(end), "i": i, "n": n_lanes, "group": ""}
                out["lanes"].append(lane)
                group_lanes.append(lane)
            if e["marked"]:
                for k in range(1, n_lanes):
                    line = offset(body, gap + k * LANE_W)
                    blen = poly_len(line)
                    if sig_end and blen > NO_CHANGE + 2:
                        out["lines"].append({"id": f"{eid}_d{k}", "pts": [r2(p) for p in cut(line, 0, blen - NO_CHANGE)], "style": "dashed"})
                        out["lines"].append({"id": f"{eid}_s{k}", "pts": [r2(p) for p in cut(line, blen - NO_CHANGE, blen)], "style": "solid"})
                    else:
                        out["lines"].append({"id": f"{eid}_d{k}", "pts": [r2(p) for p in line], "style": "solid" if sig_end else "dashed"})
            if sig_end:
                w = n_lanes * LANE_W
                stops = []
                for kind, s in (("scooter", L - stop_s), ("car", L - car_s)) if box else (("all", L - stop_s),):
                    p, d = point_at(path, s)
                    rt = right_of(d)
                    a, b2 = add(p, mul(rt, gap + 0.1)), add(p, mul(rt, gap + w))
                    stops.append({"id": f"{eid}_{kind}", "kind": kind, "group": "",
                                  "a": r2(a), "b": r2(b2), "dir": [round(d[0], 4), round(d[1], 4)]})
                    mid = mul(add(a, b2), 0.5)
                    out["paints"].append(_paint(mid, w, 0.4, d, rot90=True))
                if box:
                    for side in (gap + 0.15, gap + w - 0.1):
                        p, d = point_at(path, L - stop_s - BOX / 2)
                        out["paints"].append(_paint(add(p, mul(right_of(d), side)), 0.15, BOX, d))
                approaches[end].append({"dir": d_at_end(path), "weight": n_lanes + (3 if e["hw"] in MAJOR else 0),
                                        "gap": gap, "w": n_lanes * LANE_W, "stops": stops, "lanes": group_lanes, "edge": idx})
                out["stop_lines"] += stops
        # 中央分向線
        if two_way and e["marked"]:
            s0 = radius.get(e["a"], 0) + (XWALK + 0.5 if e["a"] in signal_of else 0)
            s1 = L - radius.get(e["b"], 0) - (XWALK + 0.5 if e["b"] in signal_of else 0)
            if s1 - s0 > 4.0:
                out["lines"].append({"id": f"e{idx}_c", "pts": [r2(p) for p in cut(pts, s0, s1)],
                                     "style": "double_yellow" if e["hw"].replace("_link", "") in MAJOR else "yellow_dashed"})
        # 行人穿越道（號誌路口端）
        for end, s, d_sign in ((e["a"], 0.0, 1), (e["b"], L, -1)):
            if end not in signal_of or L < radius[end] + XWALK + 2:
                continue
            s_mid = radius[end] + XWALK / 2 + 0.25
            p, d = point_at(pts, s_mid if d_sign == 1 else L - s_mid)
            rt = right_of(d)
            wl = e["b_lanes"] * LANE_W + 0.15 if two_way else e["f"] * LANE_W / 2
            wr = e["f"] * LANE_W + 0.15 if two_way else e["f"] * LANE_W / 2
            crosswalks.append({"node": end, "edge": idx, "d": d, "a": add(p, mul(rt, -wl - 1.2)), "b": add(p, mul(rt, wr + 1.2))})
            x = -wl + 0.5
            while x < wr - 0.3:
                out["paints"].append(_paint(add(p, mul(rt, x)), 0.5, XWALK - 0.5, d))
                x += 1.0

    for n in degree:
        if radius.get(n, 0) > 0:
            out["junctions"].append({"pos": r2(nodes[n]), "r": round(radius[n] + (XWALK + 0.5 if n in signal_of else 0.5), 2)})
    out["curbs"] = make_curbs(edges, out["roads"], out["junctions"])

    # 號誌：每個路口分 A（主幹道軸向）/B 兩組
    main_axis = {}
    edge_group = {}   # (路口, 路段) -> 該路段進入路口車流的群組
    for n, apps in approaches.items():
        jid = f"J{n}"
        main = max(apps, key=lambda a: a["weight"])["dir"]
        heads = []
        for a in apps:
            d = a["dir"]
            cosang = abs(d[0] * main[0] + d[1] * main[1])
            group = f"{jid}:{'A' if cosang > math.cos(math.radians(45)) else 'B'}"
            for st in a["stops"]:
                st["group"] = group
            for ln in a["lanes"]:
                ln["group"] = group
            edge_group[(n, a["edge"])] = group
            far = radius[n] + 1.0
            rt = right_of(d)
            base = add(nodes[n], mul(d, far))
            heads.append({"group": group, "yaw": round(math.atan2(-d[0], -d[1]), 4),
                          "pole": r2(add(base, mul(rt, a["gap"] + a["w"] + 1.5))),
                          "head": r2(add(base, mul(rt, a["gap"] + a["w"] / 2)))})
        cycle, off = signal_cycle(timing.get(signal_of[n]))
        out["signals"].append({"id": jid, "icid": signal_of[n] or "", "cycle": cycle, "offset": off, "heads": heads})
        main_axis[n] = main
    # 穿越某條路的行人，跟「與這條路垂直」的車流同時通行
    out["crosswalks"] = []
    for c in crosswalks:
        if c["node"] not in main_axis:
            continue
        g = edge_group.get((c["node"], c["edge"]))
        if g:
            along_a = g.endswith(":A")
        else:   # 單行道駛離路口：沒有進入的車流，依角度判斷
            m = main_axis[c["node"]]
            along_a = abs(c["d"][0] * m[0] + c["d"][1] * m[1]) > math.cos(math.radians(45))
        out["crosswalks"].append({"a": r2(c["a"]), "b": r2(c["b"]), "walk": f"J{c['node']}:{'B' if along_a else 'A'}"})

    for w in buildings if INCLUDE_BUILDINGS else []:
        pts = [nodes[i] for i in w["nodes"] if i in nodes]
        if len(pts) < 4:
            continue
        t = w["tags"]
        h = None
        try:
            h = float(t.get("height", "").replace("m", "").strip())
        except ValueError:
            pass
        if h is None:
            try:
                h = float(t["building:levels"]) * 3.2
            except (KeyError, ValueError):
                h = 9.0 + (w["id"] % 4) * 3.0
        out["buildings"].append({"pts": [r2(p) for p in pts[:-1]], "h": round(max(3.0, h), 1)})

    xs = [p[0] for p in nodes.values()]
    zs = [p[1] for p in nodes.values()]
    out["ground"] = [min(xs) - 50, min(zs) - 50, max(xs) + 50, max(zs) + 50]
    out["boundary"] = [r2(p) for p in boundary[::4]]
    out["spawn"] = pick_spawn(out["lanes"], road="新生南路", heading=(0.0, -1.0))
    out["attribution"] = [
        "© OpenStreetMap contributors（ODbL 1.0）https://www.openstreetmap.org/copyright",
        "臺北市政府交通局，臺北市路口號誌時制計畫，2026，此開放資料依政府資料開放授權條款（Open Government Data License）進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。政府資料開放授權條款：https://data.gov.tw/license",
    ]
    return out


# ---------- 路緣 ----------

def _cells(a, b, pad):
    x0, x1 = sorted((a[0], b[0]))
    z0, z1 = sorted((a[1], b[1]))
    for i in range(math.floor((x0 - pad) / GRID), math.floor((x1 + pad) / GRID) + 1):
        for j in range(math.floor((z0 - pad) / GRID), math.floor((z1 + pad) / GRID) + 1):
            yield (i, j)


def _cell(p):
    return (math.floor(p[0] / GRID), math.floor(p[1] / GRID))


def _resample(pts, step):
    L = poly_len(pts)
    n = max(1, round(L / step))
    return [point_at(pts, L * k / n)[0] for k in range(n + 1)]


def _simplify(pts, tol=0.08):
    """Douglas-Peucker：直路只留兩端點，減少碰撞形狀。"""
    if len(pts) < 3:
        return pts
    a, b = pts[0], pts[-1]
    d = norm(sub(b, a))
    far, idx = 0.0, 0
    for i in range(1, len(pts) - 1):
        v = sub(pts[i], a)
        dist = abs(v[0] * d[1] - v[1] * d[0]) if d != (0.0, 0.0) else length(v)
        if dist > far:
            far, idx = dist, i
    if far <= tol:
        return [a, b]
    return _simplify(pts[:idx + 1], tol)[:-1] + _simplify(pts[idx:], tol)


def make_curbs(edges, roads, junctions):
    """沿每條路兩側邊緣產生路緣（人行道一律在行進方向右側），
    蓋在其他道路或路口範圍內的部分切掉，再把路口轉角兩側的路緣用曲線接起來。"""
    segs, grid, jgrid = [], defaultdict(list), defaultdict(list)
    for ri, r in enumerate(roads):
        pts = r["pts"]
        for k in range(len(pts) - 1):
            for c in _cells(pts[k], pts[k + 1], max(r["wl"], r["wr"]) + 1):
                grid[c].append(len(segs))
            segs.append((tuple(pts[k]), tuple(pts[k + 1]), r["wl"], r["wr"], ri))
    for j in junctions:
        for c in _cells(j["pos"], j["pos"], j["r"]):
            jgrid[c].append((tuple(j["pos"]), j["r"]))

    def covered(p, own):
        c = _cell(p)
        for jp, jr in jgrid[c]:
            if length(sub(p, jp)) < jr:
                return True
        for si in grid[c]:
            a, b, wl, wr, ri = segs[si]
            if ri == own:
                continue
            d = sub(b, a)
            l2 = d[0] * d[0] + d[1] * d[1]
            if l2 < 1e-9:
                continue
            t = max(0.0, min(1.0, ((p[0] - a[0]) * d[0] + (p[1] - a[1]) * d[1]) / l2))
            v = sub(p, add(a, mul(d, t)))
            side = v[0] * right_of(norm(d))[0] + v[1] * right_of(norm(d))[1]
            if length(v) < (wr if side > 0 else wl) - 0.2:
                return True
        return False

    curbs = []
    for ri, r in enumerate(roads):
        pts = [tuple(p) for p in r["pts"]]
        major = edges[ri]["hw"].replace("_link", "") in MAJOR
        for edge in (offset(pts, r["wr"]), list(reversed(offset(pts, -r["wl"])))):
            run = []
            for p in _resample(edge, CURB_STEP) + [None]:
                if p is not None and not covered(p, ri):
                    run.append(p)
                    continue
                if len(run) >= 2 and poly_len(run) >= 2.0:
                    curbs.append({"pts": _simplify(run), "major": major})
                run = []

    # 路口轉角：駛入路口的路緣末端，接到右手邊最近的駛出路緣起點
    corners = []
    for j in junctions:
        jp, reach = tuple(j["pos"]), j["r"] + 8.0
        ends = [c for c in curbs if length(sub(c["pts"][-1], jp)) < reach]
        starts = [c for c in curbs if length(sub(c["pts"][0], jp)) < reach]
        pairs = []
        for e in ends:
            pe, de = e["pts"][-1], norm(sub(e["pts"][-1], e["pts"][-2]))
            for s in starts:
                if s is e:
                    continue
                ps = s["pts"][0]
                v = sub(ps, pe)
                if v[0] * right_of(de)[0] + v[1] * right_of(de)[1] > 0.5 and length(v) < 2 * reach:
                    pairs.append((length(v), id(e), id(s), pe, de, ps, norm(sub(s["pts"][1], s["pts"][0]))))
        used = set()
        for dist, ie, is_, pe, de, ps, ds in sorted(pairs, key=lambda x: x[0]):
            if ie in used or is_ in used:
                continue
            ctrl = _corner_ctrl(pe, de, ps, ds)
            arc = [add(add(mul(pe, (1 - t) ** 2), mul(ctrl, 2 * t * (1 - t))), mul(ps, t * t)) for t in (k / 8 for k in range(9))]
            if any(covered(p, -1) for p in arc[2:-2] if length(sub(p, jp)) >= j["r"]):
                continue
            used.update((ie, is_))
            corners.append({"pts": arc, "major": False, "corner": True})
    return [{**c, "pts": [r2(p) for p in c["pts"]]} for c in curbs + corners]


def _corner_ctrl(pe, de, ps, ds):
    """兩條路緣切線的交點當曲線控制點；平行或交點不合理時用中點。"""
    den = de[0] * ds[1] - de[1] * ds[0]
    if abs(den) > 0.1:
        w = sub(ps, pe)
        t = (w[0] * ds[1] - w[1] * ds[0]) / den
        if 0 < t < 40:
            return add(pe, mul(de, t))
    return mul(add(pe, ps), 0.5)


def d_at_end(path):
    return norm(sub(path[-1], path[-2]))


def _paint(center, w, l, d, rot90=False):
    """地面塗裝矩形：w 為橫向寬、l 為沿行進方向長；rot90 時長邊橫跨道路。"""
    yaw = math.atan2(d[0], d[1])
    if rot90:
        w, l = l, w
    return {"center": r2(center), "size": [round(w, 2), round(l, 2)], "yaw": round(yaw, 4)}


def pick_spawn(lanes, road, heading):
    """在指定幹道、往指定方向、前方 60m 是直路的車道中，挑離原點（大安森林公園）最近、最外側的一條。"""
    best, bd = None, 1e18
    for l in lanes:
        c = l["center"]
        if len(c) < 2 or not l["road"].startswith(road):
            continue
        d = norm(sub(c[1], c[0]))
        if d[0] * heading[0] + d[1] * heading[1] < 0.9 or length(sub(c[1], c[0])) < 60 or l["hw"] not in MAJOR:
            continue
        dist = length(c[0]) - int(l["id"].rsplit("_l", 1)[1]) * 0.5
        if dist < bd:
            best, bd = l, dist
    c = best["center"]
    d = norm(sub(c[1], c[0]))
    return {"pos": r2(c[0]), "yaw": round(math.atan2(-d[0], -d[1]), 4), "lane": best["id"]}


# ---------- 號誌時制 ----------

def load_sites() -> dict:
    raw = (RAW / "timing_sites.csv").read_bytes()
    text = raw.decode("utf-8-sig", errors="replace") if raw[:3] == b"\xef\xbb\xbf" else raw.decode("big5", errors="replace")
    sites = {}
    for row in csv.reader(io.StringIO(text)):
        if len(row) < 6 or not row[0].startswith("I"):
            continue
        try:
            sites[row[0]] = project(float(row[5]), float(row[4]))
        except ValueError:
            continue
    return {k: p for k, p in sites.items() if abs(p[0]) < 5000 and abs(p[1]) < 5000}


def load_timing() -> dict:
    """icid -> 平日 GAME_HOUR 時段的計畫。"""
    plans = {}
    for p in json.loads((RAW / "timing_plan.json").read_text(encoding="utf-8-sig")):
        plans[(p["icid"], str(p["planid（SeqNo）"]))] = p
    chosen = {}
    for t in json.loads((RAW / "timing_table.json").read_text(encoding="utf-8-sig")):
        if t.get("segmenttype") != 1:
            continue
        pid = None
        for s in sorted(t["subsegment"], key=lambda s: s["time"]):
            if s["time"] <= GAME_HOUR:
                pid = str(s["planid（SeqNo）"])
        plan = plans.get((t["icid"], pid))
        if plan:
            chosen[t["icid"]] = plan
    return chosen


def signal_cycle(plan):
    """轉成 [{t, A, B}]：時相前半給 A、後半給 B；同組相鄰時相合併為持續綠燈。"""
    if not plan:
        return ([{"t": 40, "A": "G", "B": "R"}, {"t": 3, "A": "Y", "B": "R"}, {"t": 2, "A": "R", "B": "R"},
                 {"t": 30, "A": "R", "B": "G"}, {"t": 3, "A": "R", "B": "Y"}, {"t": 2, "A": "R", "B": "R"}], 0)
    subs = plan["subplan"]
    split = math.ceil(len(subs) / 2)
    out = []
    for gi, group in enumerate(("A", "B")):
        part = subs[:split] if gi == 0 else subs[split:]
        if not part:
            continue
        other = "B" if group == "A" else "A"
        green = sum(s["green"] for s in part) + sum(s["yellow"] + s["allred"] for s in part[:-1])
        out.append({"t": max(5, green), group: "G", other: "R"})
        out.append({"t": max(3, part[-1]["yellow"]), group: "Y", other: "R"})
        out.append({"t": max(1, part[-1]["allred"]), "A": "R", "B": "R"})
    return out, int(plan.get("offset", 0))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--refresh", action="store_true")
    m = build(ap.parse_args().refresh)
    OUT.write_text(json.dumps(m, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    timed = sum(1 for s in m["signals"] if s["icid"])
    print(f"wrote {OUT} ({OUT.stat().st_size // 1024} KB): roads={len(m['roads'])} lanes={len(m['lanes'])} "
          f"lines={len(m['lines'])} stops={len(m['stop_lines'])} signals={len(m['signals'])} (時制 {timed}) "
          f"curbs={len(m['curbs'])} buildings={len(m['buildings'])} spawn={m['spawn']}")


if __name__ == "__main__":
    sys.exit(main())
