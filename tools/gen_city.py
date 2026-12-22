#!/usr/bin/env python3
"""隨機生成台灣風格的大地圖 → maps/taiwan.json（固定種子，每次產生結果相同）。

  python3 tools/gen_city.py

中央約 1.2km 見方是市區：不規則棋盤街區、斜向大馬路（六岔路口）、彎曲的舊市區與死巷、成對單行道、
沿河的快速道路。外圍是縣道、鄉間小路與山路（gen_country.py），高架國道東西向貫穿全圖（gen_highway.py）。
座標：+x 東、-z 北（公尺），與遊戲座標相同。
車道與標線依道路等級推算：
  幹道雙向 → 中央雙黃線；其他有劃線道路 → 黃虛線（分向線）
  同向車道間 → 白虛線，號誌路口前 30m 改白實線（禁止變換車道線）
  號誌路口 → 行人穿越道、機慢車停止線，同向 2 車道以上的幹道加機慢車停等區與汽車停止線
號誌：兩條以上不同的主、次要道路交會處設號誌。依進入方向分 A（主軸）／B（垂直）／C（斜向）時相，
  綠燈秒數依道路等級配置。
"""
import json
import math
import random
import sys
from collections import Counter, defaultdict
from pathlib import Path

import gen_country
import gen_highway
from check_map import Paved
from geo import add, cut, length, mul, norm, offset, point_at, poly_len, r2, right_of, seg_dist, smooth, sub

ROOT = Path(__file__).resolve().parent.parent

LANE_W = 3.3
NO_CHANGE = 30.0               # 號誌路口前禁止變換車道線長度
XWALK = 3.0                    # 行人穿越道寬
BOX = 3.3                      # 機慢車停等區縱深
DEAD_END_GAP = 18.0            # 死巷末端與其他道路中心線的最小距離
POLE_CLEAR = 0.8               # 號誌燈桿離路面邊緣的最小距離
MEDIAN_W = 3.6                 # 中央分隔島路段：兩向車道之間的寬度（島＋兩側單黃線），路口前切開放得下偏心式左轉車道
BAY_W = 3.0                    # 偏心式左轉車道寬
BAY_LEN = 30.0                 # 偏心式左轉車道等候段長度（路段不夠長時縮短，至少 BAY_MIN）
BAY_MIN = 12.0
BAY_TAPER = 12.0               # 由內側車道往左偏入的漸變段長度
TWIST = 20.0                   # 扭扭路：直行車道往右偏的漸變段長度（偏移量等於左轉車道寬）
TWIST_P = 0.6                  # 放得下的幹道路段做成扭扭路的比例
NOSE = 6.0                     # 路口端島頭前的槽化線長度
ISLAND_IN = 0.3                # 島緣離兩向車道邊緣（單黃線畫在島外 0.2m）
WAIT_ROOM = 3.0                # 有機車兩段式左轉的路口，範圍往外擴（放待轉區）
WAIT_L = 2.5                   # 待轉區沿機車候轉方向的長度
CURB_STEP = 1.0                # 路緣取樣間距
GRID = 20.0                    # 路緣計算用的空間格大小
HALF = 600.0                   # 地圖半寬

MAJOR = {"motorway", "trunk", "primary", "secondary"}
SIGNAL_HW = MAJOR | {"tertiary"}
DRIVABLE = {"motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link", "secondary", "secondary_link",
            "tertiary", "tertiary_link", "unclassified", "residential", "living_street"}
DEFAULT_SIDE = {"trunk": 3, "primary": 2, "secondary": 2}
DEFAULT_ONEWAY = {"trunk": 3, "primary": 3, "secondary": 2, "tertiary": 2}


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


def build(nodes: dict, ways: list, name: str, rng: random.Random) -> tuple:
    """nodes：節點 id -> (x, z)；ways：[{nodes: [id...], tags: {highway, name, lanes, oneway, kind, lw}}]。
    回傳 (地圖, 路段, 路面範圍)。"""
    roads = [w for w in ways if w.get("tags", {}).get("highway") in DRIVABLE]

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
                                  "marked": marked, "name": t.get("name", ""),
                                  # kind：路旁設施（空字串＝人行道，其他見 make_curbs）；lw：車道寬
                                  "kind": t.get("kind", ""), "lw": t.get("lw", LANE_W)})
                start = i

    # 中央分隔島：雙向各 2 車道以上的主、次要幹道；mid 為中線到最內側車道邊緣的距離
    for e in edges:
        e["median"] = e["b_lanes"] >= 2 and e["f"] >= 2 and e["hw"].replace("_link", "") in MAJOR
        e["mid"] = MEDIAN_W / 2 if e["median"] else (0.15 if e["b_lanes"] else 0.0)
    degree = Counter()
    for i, e in enumerate(edges):
        e["idx"] = i
        degree[e["a"]] += 1
        degree[e["b"]] += 1
    half_w = defaultdict(float)
    for e in edges:
        w = (e["f"] + e["b_lanes"]) * e["lw"] / 2 + e["mid"]
        for n in (e["a"], e["b"]):
            half_w[n] = max(half_w[n], w)
    # 路口：三條路以上交會，或兩條路以銳角相接（轉角也要有路口面與轉彎曲線）
    away = defaultdict(list)
    for e in edges:
        away[e["a"]].append(norm(sub(e["pts"][1], e["pts"][0])))
        away[e["b"]].append(norm(sub(e["pts"][-2], e["pts"][-1])))
    junction = {n for n, d in degree.items()
                if d >= 3 or (d == 2 and away[n][0][0] * away[n][1][0] + away[n][0][1] * away[n][1][1] > -0.82)}

    # 號誌路口：兩條以上不同的主、次要道路交會
    sig_roads = defaultdict(set)
    for i, e in enumerate(edges):
        if e["hw"].replace("_link", "") in SIGNAL_HW:
            for n in (e["a"], e["b"]):
                sig_roads[n].add(e["name"] or i)
    signal_of = {n: None for n in junction if len(sig_roads[n]) >= 2 and degree[n] >= 3}
    unsig = plan_unsignalized(edges, junction, signal_of, degree, rng)
    radius = {n: (half_w[n] + 1.0 if n in junction else 0.0) for n in degree}
    # 機車兩段式左轉（安全規則 §99-1-2：同向三車道以上）：號誌路口有這種進入方向時擴大路口範圍，
    # 待轉區放在進入車道右前方、橫向道路的車道上，不擋到直行車
    two_stage = {n for e in edges if e["hw"] != "motorway" for n, k in ((e["b"], e["f"]), (e["a"], e["b_lanes"])) if k >= 3 and n in signal_of}
    for n in two_stage:
        radius[n] += WAIT_ROOM
    back = crosswalk_setback(edges, radius, signal_of)
    # 路口端到路段本體的距離：號誌路口含（往外退過的）行人穿越道與 0.5m 間隔
    def clear(idx, n):
        return radius.get(n, 0) + (back[(idx, n)] + XWALK + 0.5 if n in signal_of else 0)

    out = {"name": name,
           "lines": [], "lanes": [], "stop_lines": [], "paints": [], "roads": [], "junctions": [],
           "buildings": [], "areas": [], "signals": []}
    touching = defaultdict(list)   # 節點 -> [(離開路口的方向, 路段)]
    for e in edges:
        touching[e["a"]].append((norm(sub(e["pts"][1], e["pts"][0])), e))
        touching[e["b"]].append((norm(sub(e["pts"][-2], e["pts"][-1])), e))
    out["arrows"] = []
    out["yield_lines"] = []
    out["hatches"] = []              # 槽化線範圍
    out["noses"] = []                # 島頭（黃黑相間）
    islands = []                     # 分隔島外緣，路緣產生後再加進 curbs
    pending_signs = []               # 遵1／遵2 的位置要等路面範圍建好才找得到人行道（路邊）
    flash_apps = defaultdict(list)   # 閃光號誌路口 -> 各進入方向
    approaches = defaultdict(list)   # 號誌路口 -> [(進入方向, 道路等級權重, 群組設定用)]
    twist_rng = random.Random(7)     # 獨立亂數，調整扭扭路不影響地圖其他部分
    crosswalks = []                  # 行人穿越道兩端，號誌分組後再決定行人跟哪一組走

    for idx, e in enumerate(edges):
        pts, lw = e["pts"], e["lw"]
        motorway = e["hw"].startswith("motorway")
        L = poly_len(pts)
        out["roads"].append({"pts": [r2(p) for p in pts],
                             "wl": round(edge_widths(e)[0], 2), "wr": round(edge_widths(e)[1], 2)})
        two_way = e["b_lanes"] > 0
        bay_ends = [n for n, path in ((e["a"], pts[::-1]), (e["b"], pts)) if e["median"] and not motorway and n in signal_of
                    and {"L", "S"} <= exits(touching[n], e, n, d_at_end(path))]
        bay_len = min(BAY_LEN, (L - clear(idx, e["a"]) - clear(idx, e["b"]) - 2.0) / max(1, len(bay_ends)) - BAY_TAPER)
        bays = {n: bay_len for n in bay_ends if bay_len >= BAY_MIN}
        twist = plan_twist(L - clear(idx, e["a"]) - clear(idx, e["b"]), bay_ends, twist_rng) if e["hw"] != "trunk" else None
        if twist:
            bays = twist
        twist_end = next(iter(twist)) if twist else None
        for direction, n_lanes, end, begin in ((1, e["f"], e["b"], e["a"]), (-1, e["b_lanes"], e["a"], e["b"])):
            if n_lanes == 0:
                continue
            path = pts if direction == 1 else list(reversed(pts))
            sig_end = end in signal_of
            # 單向 3 車道以上的幹道：最外側以外的車道禁行機車（設置規則 §178），這些車道不劃停等區（§174-2）
            # 國道與匝道整條禁行機車
            k0 = n_lanes if motorway else n_lanes - 1 if n_lanes >= 3 and e["hw"].replace("_link", "") in MAJOR else 0
            # 內側禁行機車就必須兩段式左轉（安全規則 §99）；左側有路、右側沒有路的丁字路口放不下待轉區，
            # 不劃禁行機車，讓機車從左轉車道直接左轉
            if k0 and not motorway and sig_end and no_wait_room(touching[end], e, end, d_at_end(path)):
                k0 = 0
            box = sig_end and n_lanes >= 2 and e["hw"] in MAJOR and not motorway and speed_limit(e) <= 60   # §174-2
            stop_s = clear(idx, end)
            car_s = stop_s + BOX if box else stop_s
            s0, s1 = clear(idx, begin), L - car_s
            if s1 - s0 < 4.0:
                continue
            front_s = L - stop_s   # 禁行機車車道沒有停等區，停在前面那條停止線
            gap = e["mid"] if two_way else -n_lanes * lw / 2
            twisty = twist is not None and end == twist_end
            if twisty:
                # 直行車道內側邊緣離中線的距離：對向有左轉車道的那一端先靠右，再往左偏；路口前讓出左轉車道往右偏
                near = clear(idx, begin) + bays.get(begin, 0.0)
                inner = lambda s: gap - BAY_W * (smooth((s - near) / BAY_TAPER) if begin in bays else 1.0) \
                    + BAY_W * smooth((s - (L - stop_s - bays[end] - TWIST)) / TWIST)
            along = lambda s_to, off: weave(path, s0, s_to, lambda s: inner(s) + off) if twisty else offset(cut(path, s0, s_to), gap + off)
            eid = f"e{idx}{'f' if direction == 1 else 'b'}"
            group_lanes = []
            # 路口端每條車道可走的方向（L 左、S 直、R 右）；非路口端（死巷、直線接續）不限
            turns = assign_turns(n_lanes, exits(touching[end], e, end, d_at_end(path)), rng) if end in junction else None
            if end in bays:   # 左轉車都進偏心式左轉車道，內側車道改為直行
                turns[0] = "S"
            # 無號誌路口的管制：支線道 stop／yield／flash_red，閃光號誌路口的幹線道 flash_yellow
            plan = unsig.get(end)
            ctrl = ""
            if plan:
                ctrl = ("flash_yellow" if plan["kind"] == "flash" else "") if idx in plan["major"] else \
                    {"flash": "flash_red", "stop": "stop", "yield": "yield"}[plan["kind"]]
            minor = ctrl in ("stop", "flash_red", "yield")
            for i in range(n_lanes):
                # j0/j1：起訖節點，NPC 依此接到下一條車道；i 由左（靠中線）往右數；group：終點的號誌群組
                # limit：最高速限 km/h；no_scooter：禁行機車車道
                lane = {"id": f"{eid}_l{i}", "type": "through", "road": e["name"], "hw": e["hw"],
                        "center": [r2(p) for p in along(s1 if i >= k0 else front_s, (i + 0.5) * lw)],
                        "j0": str(begin), "j1": str(end), "i": i, "n": n_lanes, "group": "",
                        "limit": speed_limit(e), "no_scooter": i < k0}
                if not two_way:
                    lane["oneway"] = True
                if twisty:
                    lane["twist"] = True
                if ctrl:
                    lane["ctrl"] = ctrl
                if turns:
                    lane["turns"] = turns[i]
                    lane["type"] = "left_only" if turns[i] == "L" else ("right_only" if turns[i] == "R" else "through")
                    if n_lanes >= 2:
                        add_arrows(out, lane, turns[i], 9.0 if minor else 5.0)   # 支線道停止線前留給「停」字
                out["lanes"].append(lane)
                group_lanes.append(lane)
            bay = left_bay(out, eid, path, L - stop_s, bays[end], gap, group_lanes[0], twist and ("ahead" if twisty else "plain")) if end in bays else None
            if not two_way:
                # 單行道：起點右側立遵行方向標誌，終點立「禁止進入」給逆向的人看
                right = gap + n_lanes * lw
                for s, sign, kind in ((s0 + 3.0, 1, "oneway"), (L - stop_s - 2.0, -1, "no_entry")):
                    p, d = point_at(path, s)
                    if kind == "oneway" and e["hw"] == "motorway_link":
                        kind = "motorway"
                    pending_signs.append({"kind": kind, "p": p, "d": mul(d, sign), "right": right})
            if e["marked"]:
                for k in range(1, n_lanes):
                    line = off_road(along(s1 if k >= k0 else front_s, k * lw), touching[begin], e)
                    if not sig_end:
                        line = off_road(line[::-1], touching[end], e)[::-1]
                    blen = poly_len(line)
                    solid = min(NO_CHANGE, bays[end]) if twisty else NO_CHANGE   # 扭扭路的漸變段是可變換車道的白虛線
                    if sig_end and blen > solid + 2:
                        out["lines"].append({"id": f"{eid}_d{k}", "pts": [r2(p) for p in cut(line, 0, blen - solid)], "style": "dashed"})
                        out["lines"].append({"id": f"{eid}_s{k}", "pts": [r2(p) for p in cut(line, blen - solid, blen)], "style": "solid"})
                    else:
                        out["lines"].append({"id": f"{eid}_d{k}", "pts": [r2(p) for p in line], "style": "solid" if sig_end else "dashed"})
            if twisty:
                # 分向限制線貼著直行車道左側，到路口前不跟著往右偏；路面邊線在最外側車道右側
                twist_s = front_s - bays[end] - TWIST
                out["lines"].append({"id": f"{eid}_ty", "pts": [r2(p) for p in weave(path, s0, front_s, lambda s: inner(min(s, twist_s)) - 0.3)],
                                     "style": "double_yellow"})
                out["lines"].append({"id": f"{eid}_te", "pts": [r2(p) for p in weave(path, near + (BAY_TAPER / 2 if begin in bays else 0.0),
                                     twist_s + TWIST / 2, lambda s: inner(s) + n_lanes * lw)], "style": "edge"})
            if minor:
                # 停止線（§170）在車道終點；停車再開與閃紅燈加「停」字（§177），讓路改劃讓路線（§172）
                w = n_lanes * lw
                p, d = point_at(path, L - stop_s)
                rt = right_of(d)
                a, b2 = add(p, mul(rt, gap + 0.1)), add(p, mul(rt, gap + w))
                dd = [round(d[0], 4), round(d[1], 4)]
                out["stop_lines"].append({"id": f"{eid}_{ctrl}", "kind": "all", "group": "", "ctrl": ctrl,
                                          "a": r2(a), "b": r2(b2), "dir": dd})
                if ctrl == "yield":
                    out["yield_lines"].append({"a": r2(a), "b": r2(b2), "dir": dd})
                else:
                    out["paints"].append(_paint(mul(add(a, b2), 0.5), w - 0.1, 0.4, d))
                    for ln in group_lanes:
                        lp = [tuple(q) for q in ln["center"]]
                        if poly_len(lp) > 6.0:
                            q, qd = point_at(lp, poly_len(lp) - 2.75)
                            out["arrows"].append({"pos": r2(q), "dir": [round(qd[0], 4), round(qd[1], 4)], "text": "停"})
                if ctrl != "flash_red":
                    pending_signs.append({"kind": ctrl, "p": p, "d": d, "right": gap + w})
            if plan and plan["kind"] == "flash":
                flash_apps[end].append({"dir": d_at_end(path), "right": gap + n_lanes * lw, "color": "R" if minor else "Y"})
            if sig_end:
                w = n_lanes * lw
                stops = []
                # 每段停止線：(種類, 沿路位置, 左緣, 右緣)，左右緣是從 gap 量起的橫向距離；
                # 停等區只劃在機車可行駛的車道，禁行機車車道的停止線在前緣
                x0 = k0 * lw
                left = -BAY_W if bay else 0.0
                spans = [("scooter", L - stop_s, x0, w), ("car", L - car_s, x0, w)] if box else [("all", L - stop_s, left, w)]
                if box and x0 > left:
                    spans.append(("all", L - stop_s, left, x0))
                for kind, s, lo, hi in spans:
                    p, d = point_at(path, s)
                    rt = right_of(d)
                    a, b2 = add(p, mul(rt, gap + lo + 0.1)), add(p, mul(rt, gap + hi))
                    stops.append({"id": f"{eid}_{kind}{'_ns' if kind == 'all' and box else ''}", "kind": kind, "group": "",
                                  "a": r2(a), "b": r2(b2), "dir": [round(d[0], 4), round(d[1], 4)]})
                    out["paints"].append(_paint(mul(add(a, b2), 0.5), hi - lo - 0.1, 0.2 if kind == "car" else 0.4, d))   # 停等區後緣線寬 20cm
                if box:
                    for side in (gap + x0 + 0.15, gap + w - 0.1):
                        p, d = point_at(path, L - stop_s - BOX / 2)
                        out["paints"].append(_paint(add(p, mul(right_of(d), side)), 0.15, BOX, d))
                approaches[end].append({"dir": d_at_end(path), "weight": n_lanes + (3 if e["hw"] in MAJOR else 0),
                                        "gap": gap, "w": n_lanes * lw, "stops": stops, "lanes": group_lanes, "bay": bay, "edge": idx})
                out["stop_lines"] += stops
        # 中央分向線
        if two_way and e["marked"]:
            s0 = clear(idx, e["a"])
            s1 = L - clear(idx, e["b"])
            if twist:
                pass   # 分向限制線在上面隨車道劃
            elif s1 - s0 > 4.0 and e["median"]:
                islands += median_island(out, idx, pts, e["mid"], s0, s1, e["a"] in junction, e["b"] in junction,
                                         bays.get(e["a"], 0.0), bays.get(e["b"], 0.0))
            elif s1 - s0 > 4.0:
                out["lines"].append({"id": f"e{idx}_c", "pts": [r2(p) for p in cut(pts, s0, s1)],
                                     "style": "double_yellow" if e["hw"].replace("_link", "") in MAJOR or e["kind"] == "mountain" else "yellow_dashed"})
        # 行人穿越道（號誌路口端）
        for end, s, d_sign in ((e["a"], 0.0, 1), (e["b"], L, -1)):
            if end not in signal_of or L < clear(idx, end) + 1.5:
                continue
            s_mid = radius[end] + back[(idx, end)] + XWALK / 2 + 0.25
            p, d = point_at(pts, s_mid if d_sign == 1 else L - s_mid)
            rt = right_of(d)
            wl, wr = edge_widths(e)
            stripes = []
            x = -wl + 0.5
            while x < wr - 0.3:
                stripes.append(_paint(add(p, mul(rt, x)), 0.5, XWALK - 0.5, d))
                x += 1.0
            crosswalks.append({"node": end, "edge": idx, "d": d, "a": add(p, mul(rt, -wl - 1.2)), "b": add(p, mul(rt, wr + 1.2)),
                               "stripes": stripes})

    jr = {n: radius[n] + (XWALK + 0.5 if n in signal_of else 0.5) for n in degree if radius.get(n, 0) > 0}
    for n, r in jr.items():
        # r：路口範圍（切路緣、擺設施用）；pave：路口中央實際鋪柏油的圓盤半徑。路緣切在停止線位置、
        # 轉角做圓角之後，r 的圓盤會蓋到轉角人行道，所以中央只鋪到最寬道路的半寬，其餘由路面與轉角圓角補齊
        out["junctions"].append({"pos": r2(nodes[n]), "r": round(r, 2), "pave": round(half_w[n], 2)})
    trims = [(max(jr.get(e["a"], 0.0), clear(i, e["a"])), max(jr.get(e["b"], 0.0), clear(i, e["b"]))) for i, e in enumerate(edges)]
    out["curbs"] = make_curbs(edges, out["roads"], out["junctions"], trims) + islands
    out["lines"] += red_curb_lines(edges, out["roads"], trims, degree)

    # 號誌：依進入方向與主軸的夾角分 A（30° 內）、B（60° 以上）、C（斜向）時相
    main_axis = {}
    edge_group = {}   # (路口, 路段) -> 該路段進入路口車流的群組
    paved = Paved(out)
    unsignalized_furniture(out, paved, nodes, edges, touching, unsig, jr, pending_signs, flash_apps)
    jr_of = {n: radius[n] + (XWALK + 0.5 if n in signal_of else 0.5) for n in signal_of}
    for n, apps in approaches.items():
        jid = f"J{n}"
        main = max(apps, key=lambda a: a["weight"])["dir"]
        axes = [main, right_of(main)]
        heads = []
        for a in apps:
            d = a["dir"]
            a["phase"] = phase_of(d, axes)
            group = f"{jid}:{a['phase']}"
            for st in a["stops"]:
                st["group"] = group
            for ln in a["lanes"] + ([a["bay"]] if a["bay"] else []):
                ln["group"] = group
            edge_group[(n, a["edge"])] = group
            pole, base = place_pole(paved, nodes[n], d, jr_of[n], a["gap"] + a["w"])
            # 燈桿立在路口對面：速限牌標示直行駛出那條路的速限（設置規則 §85：號誌路口遠端），
            # 懸臂上的路名牌標示橫向道路（§99）
            ahead = max(touching[n], key=lambda t: t[0][0] * d[0] + t[0][1] * d[1])
            side = [t for t in touching[n] if abs(t[0][0] * d[0] + t[0][1] * d[1]) < 0.7 and t[1]["name"]
                    and t[1]["name"] != edges[a["edge"]]["name"]]
            cross = min(side, key=lambda t: abs(t[0][0] * d[0] + t[0][1] * d[1]))[1]["name"] if side else ""
            heads.append({"group": group, "yaw": round(math.atan2(-d[0], -d[1]), 4),
                          "limit": speed_limit(ahead[1]) if ahead[0][0] * d[0] + ahead[0][1] * d[1] > 0.7 else 0,
                          "cross": cross,
                          "pole": r2(pole),
                          "head": r2(add(base, mul(right_of(d), a["gap"] + a["w"] / 2)))})
        cycle = make_cycle(apps, rng)
        off = rng.randrange(int(sum(c["t"] for c in cycle)))
        out["signals"].append({"id": jid, "cycle": cycle, "offset": off, "heads": heads})
        main_axis[n] = axes
    out["waits"] = []
    for n in sorted(two_stage & set(approaches), key=str):
        wait_boxes(out, paved, n, nodes[n], approaches[n], radius[n], back)
    # 穿越某條路的行人，跟「與這條路垂直」的車流同時通行
    out["crosswalks"] = []
    for c in crosswalks:
        if c["node"] not in main_axis:
            continue
        # 兩端（行人等候處、行人號誌）要在人行道上；六岔路口或地圖邊緣的穿越道一端可能落在別條路上，這種就不劃
        ends = [(c["a"], c["b"]), (c["b"], c["a"])]
        if any(paved.dist_in(sub(at, mul(norm(sub(to, at)), k))) > 0 for at, to in ends for k in (0.0, 0.4, 0.8)):
            continue
        out["paints"] += c["stripes"]
        g = edge_group.get((c["node"], c["edge"]))
        road = g[-1] if g else phase_of(c["d"], main_axis[c["node"]])   # 單行道駛離路口：依角度判斷
        out["crosswalks"].append({"a": r2(c["a"]), "b": r2(c["b"]), "walk": f"J{c['node']}:{'B' if road == 'A' else 'A'}"})

    xs = [p[0] for p in nodes.values()]
    zs = [p[1] for p in nodes.values()]
    out["ground"] = [min(xs) - 50, min(zs) - 50, max(xs) + 50, max(zs) + 50]
    out["spawn"] = pick_spawn(out["lanes"])
    return out, edges, paved


def exits(touch, e_in, node, d_in):
    """從 e_in 駛入 node 後可以去的方向集合（L／S／R）；只算有車道駛離路口的路，超過 120° 的髮夾彎不算。"""
    out = set()
    for away, e2 in touch:
        if e2 is e_in:
            continue
        if not ((e2["a"] == node and e2["f"] > 0) or (e2["b"] == node and e2["b_lanes"] > 0)):
            continue
        ang = math.atan2(d_in[0] * away[1] - d_in[1] * away[0], d_in[0] * away[0] + d_in[1] * away[1])
        if abs(ang) > math.radians(120):
            continue
        out.add("S" if abs(ang) < 0.6 else ("R" if ang > 0 else "L"))
    return out


def assign_turns(n, moves, rng):
    """路口端各車道（由內往外）可走的方向。3 車道以上：最內側左轉專用、中間直行、最外側直右；
    2 車道：內側直左（一半機率改為左轉專用）、外側直右；沒有直行出口（T 字路口）時內側左、外側右。
    每個存在的方向都至少有一條車道可走。"""
    if not moves:
        return None
    if n == 1:
        return ["".join(m for m in "LSR" if m in moves)]
    if "S" not in moves:
        half = n // 2
        lanes = ["L" if i < half or "R" not in moves else "R" for i in range(n)]
        if "L" not in moves:
            lanes = ["R"] * n
        return lanes
    lanes = ["S"] * n
    if "L" in moves:
        lanes[0] = "L" if n >= 3 or rng.random() < 0.5 else "LS"
    if "R" in moves:
        lanes[-1] = "SR"
    return lanes


RANK = {"trunk": 5, "primary": 4, "secondary": 3, "tertiary": 2, "unclassified": 1, "residential": 1}


def road_rank(e):
    """道路等級，同級再比車道數（安全規則 §102-1-2：支線道讓幹線道、少線道讓多線道）。"""
    return (RANK.get(e["hw"].replace("_link", ""), 0), e["f"] + e["b_lanes"])


def off_road(line, touch, own):
    """車道線的起點往前縮，直到離開同一路口其他道路的路面：銳角相接的巷道會有一段與幹道路面重疊，
    線劃在那裡，從巷道開出來會被當成跨越車道線。"""
    others = [(a, b, max(edge_widths(e2))) for _, e2 in touch if e2 is not own for a, b in zip(e2["pts"], e2["pts"][1:])]
    s = 0.0
    while s < min(25.0, poly_len(line) - 5.0) and any(seg_dist(point_at(line, s)[0], a, b) < w for a, b, w in others):
        s += 1.0
    return cut(line, s, poly_len(line)) if s else line


def no_wait_room(touch, e_in, node, d_in):
    """可以左轉，但右方沒有車流駛入路口（待轉區要放在那條橫向車道上）。"""
    if "L" not in exits(touch, e_in, node, d_in):
        return False
    return not any(dot2(away, right_of(d_in)) > 0.85 and ((e2["b"] == node and e2["f"] > 0) or (e2["a"] == node and e2["b_lanes"] > 0))
                   for away, e2 in touch if e2 is not e_in)


def wait_boxes(out, paved, n, center, apps, radius, back):
    """機慢車左轉待轉區（設置規則 §191：白色長方形、線寬 15cm，標字「待轉區」橫寫，面向候轉的機車）。
    同向三車道以上的進入方向 A：機車直行到右前方，在左方來的橫向車流 B 的外側車道上候轉，B 綠燈時再走。
    框的前緣離 A 的車道延長線 0.3m（不超出橫交道路路面邊緣），後緣離 B 的行人穿越道 0.5m 以上；空間不足時框縮短。
    A 的停止線標 two_stage、車道標 wait（待轉區索引），路邊立遵20（§65）。"""
    for a in apps:
        if len(a["lanes"]) < 3 or all(l["no_scooter"] for l in a["lanes"]):
            continue
        dA = a["dir"]
        left = (dA[1], -dA[0])
        bs = [b for b in apps if dot2(b["dir"], left) > 0.85]
        if not bs:
            continue
        b = bs[0]
        dB = b["dir"]
        W = min(len(b["lanes"]), 2) * LANE_W - 0.6
        lb = b["gap"] + b["w"] - W / 2 - 0.3
        den = dA[0] * dB[1] - dA[1] * dB[0]
        if abs(den) < 0.5:
            continue
        for depth in (WAIT_L, 2.2, 2.0):
            # 兩線交點：center + rt(dA)*la + dA*t = center + rt(dB)*lb + dB*u
            p0 = add(center, mul(right_of(dA), a["gap"] + a["w"] + 0.3 + depth / 2))
            v = sub(add(center, mul(right_of(dB), lb)), p0)
            P = add(p0, mul(dA, (v[0] * dB[1] - v[1] * dB[0]) / den))
            along_b = -dot2(sub(P, center), dB)   # P 在 B 進入方向上離路口中心多遠
            if along_b + depth / 2 <= radius + back[(b["edge"], n)]:   # 穿越道從這裡再退 0.5m 開始
                break
        else:
            continue
        rb = right_of(dB)
        corners = [add(add(P, mul(dB, sx * depth / 2)), mul(rb, sy * W / 2)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        if any(paved.dist_in(q) < 0.25 for q in corners):
            continue
        exits = [l for l in out["lanes"] if l["j0"] == str(n) and not l["no_scooter"]
                 and dot2(norm(sub(l["center"][1], l["center"][0])), dB) > 0.9]
        if not exits:
            continue
        ex = max(exits, key=lambda l: l["i"])
        k = len(out["waits"])
        out["waits"].append({"pts": [r2(q) for q in corners], "pos": r2(P), "dir": [round(dB[0], 4), round(dB[1], 4)],
                             "group": b["lanes"][0]["group"], "exit": ex["id"]})
        for ln in a["lanes"]:
            ln["wait"] = k
        for st in a["stops"]:
            st["two_stage"] = True
        for side in (-1, 1):
            out["paints"].append(_paint(add(P, mul(rb, side * (W / 2 - 0.075))), 0.15, depth, dB))
            out["paints"].append(_paint(add(P, mul(dB, side * (depth / 2 - 0.075))), W, 0.15, dB))
        cw = min(1.2, (W - 0.6) / 3)   # 字寬
        for side, ch in ((-1, "待"), (0, "轉"), (1, "區")):
            q = add(P, mul(rb, side * min(cw * 1.25, (W - 0.4 - cw) / 2)))
            out["arrows"].append({"pos": r2(q), "dir": [round(dB[0], 4), round(dB[1], 4)], "text": ch, "size": [round(cw, 2), 1.4]})
        # 遵20 立在 A 停止線前 20m 的右側路邊
        st0 = a["stops"][0]
        mid = mul(add(st0["a"], st0["b"]), 0.5)
        base = add(center, mul(dA, dot2(sub(mid, center), dA) - 20.0))
        q = roadside(paved, base, dA, a["gap"] + a["w"])
        if q:
            out["signs"].append({"kind": "two_stage", "pos": r2(q), "dir": [round(dA[0], 4), round(dA[1], 4)]})


def dot2(a, b):
    return a[0] * b[0] + a[1] * b[1]


def weave(path, s0, s1, off):
    """沿 path 的 s0～s1、往右偏移 off(s) 公尺的線；每 2m 取一點，再去掉共線的點。"""
    n = max(1, math.ceil((s1 - s0) / 2.0))
    pts = []
    for k in range(n + 1):
        s = s0 + (s1 - s0) * k / n
        p, d = point_at(path, s)
        pts.append(add(p, mul(right_of(d), off(s))))
    return _simplify(pts, 0.02)


def plan_twist(room, bay_ends, rng):
    """扭扭路：沒有分隔島，左轉車道占用內側車道的正前方，直行車道在路口前整排往右偏 BAY_W。
    每條路段只有一端是扭的（同一斷面放不下兩個方向都偏）；另一端放得下就保留對向的左轉車道。
    回傳 {路口: 左轉車道等候段長度}，第一個是扭的那一端；放不下或沒抽中回傳 None。"""
    if not bay_ends or rng.random() > TWIST_P:
        return None
    ends = bay_ends[:]
    rng.shuffle(ends)
    room -= TWIST + 12.0   # 至少留一段正常的直路，才看得出偏移
    for keep in (ends, ends[:1]):
        n = min(BAY_LEN, (room - (BAY_TAPER if len(keep) > 1 else 0.0)) / len(keep))
        if n >= BAY_MIN:
            return {end: n for end in keep}
    return None


def left_bay(out, eid, path, stop, n, gap, inner, twist=None):
    """偏心式左轉車道：中央分隔島在路口前切開，左轉車由內側車道往左偏入（漸變段 BAY_TAPER，可跨越的白虛線），
    再進入等候段（長 n，與直行車道間為禁止變換車道線）；直行車不必變換車道。
    起點接在內側車道中心線上，j0 留空：只能從同路段的內側車道進入（traffic.gd）。
    twist：扭扭路（plan_twist）沒有分隔島，分向限制線另外劃；"ahead" 是扭的那一端，左轉車道在內側車道正前方，
    換成直行車道往右讓開，"plain" 是另一端。"""
    ahead = twist == "ahead"
    length_ = TWIST if ahead else BAY_TAPER
    s0, s1 = stop - n - length_, stop - n
    mid = gap + LANE_W / 2 - (BAY_W if ahead else 0.0)
    taper = []
    for k in range(6):
        p, d = point_at(path, s0 + length_ * k / 6)
        taper.append(add(p, mul(right_of(d), mid + (gap - BAY_W / 2 - mid) * smooth(k / 6))))
    straight = [r2(p) for p in offset(cut(path, s1, stop), gap - BAY_W / 2)]
    lane = {**inner, "id": f"{eid}_bay", "type": "left_only", "center": [r2(p) for p in taper] + straight, "j0": "", "i": -1, "turns": "L"}
    out["lanes"].append(lane)
    add_arrows(out, {"center": straight}, "L")
    out["lines"].append({"id": f"{eid}_bd", "style": "dashed", "pts": [r2(p) for p in (
        weave(path, s0, s1, lambda s: gap - BAY_W * (1.0 - smooth((s - s0) / TWIST))) if ahead else offset(cut(path, s0, s1), gap))]})
    out["lines"].append({"id": f"{eid}_bs", "pts": [r2(p) for p in offset(cut(path, s1, stop), gap)], "style": "solid"})
    if twist:
        return lane
    # 與對向車道間為分向限制線；漸變段左側劃槽化線，邊線跟著車道往左偏
    div = -gap + 0.3
    out["lines"].append({"id": f"{eid}_by", "pts": [r2(p) for p in offset(cut(path, s0, stop), div)], "style": "double_yellow"})
    edge = []
    for k in range(7):
        p, d = point_at(path, s0 + BAY_TAPER * k / 6)
        edge.append(add(p, mul(right_of(d), gap - 0.1 - BAY_W * smooth(k / 6))))
    out["lines"].append({"id": f"{eid}_be", "pts": [r2(p) for p in edge], "style": "yellow_solid"})
    d = point_at(path, s0)[1]
    out["hatches"].append({"pts": [r2(p) for p in offset(cut(path, s0, s1), div) + edge[::-1]], "dir": [round(d[0], 4), round(d[1], 4)]})
    return lane


def median_island(out, idx, pts, mid, s0, s1, hatch_a, hatch_b, bay_a, bay_b):
    """中央分隔島（s0～s1 為兩端停止線之間）。島兩側各劃單黃實線（設置規則 §165：距島 ≥ 10cm）；
    路口端島頭前 NOSE 公尺劃黃色槽化線（§171：斜紋線寬 20cm、間隔 30cm、斜 45°），島頭漆黃黑相間（條文待查）。
    bay_a、bay_b：兩端偏心式左轉車道的等候段長度，沒有為 0；有的話島只到漸變段起點，那裡的標線由 left_bay 劃。
    路段太短放不下島時整段劃槽化線。回傳島的外緣（封閉路緣，島在行進方向右側）。"""
    yl = mid - 0.1
    s0 += bay_a + BAY_TAPER if bay_a else 0.0
    s1 -= bay_b + BAY_TAPER if bay_b else 0.0
    for side, tag in ((1, "r"), (-1, "l")):
        out["lines"].append({"id": f"e{idx}_m{tag}", "pts": [r2(p) for p in offset(cut(pts, s0, s1), side * yl)],
                             "style": "yellow_solid"})

    def hatch(a, b):
        pa, da = point_at(pts, a)
        pb, db = point_at(pts, b)
        poly = [add(pa, mul(right_of(da), -yl)), add(pb, mul(right_of(db), -yl)),
                add(pb, mul(right_of(db), yl)), add(pa, mul(right_of(da), yl))]
        out["hatches"].append({"pts": [r2(q) for q in poly], "dir": [round(da[0], 4), round(da[1], 4)]})

    a0 = s0 + (0.0 if bay_a else NOSE if hatch_a else 0.5)
    b1 = s1 - (0.0 if bay_b else NOSE if hatch_b else 0.5)
    if b1 - a0 < 8.0:
        hatch(s0, s1)
        return []
    if hatch_a and not bay_a:
        hatch(s0, a0)
    if hatch_b and not bay_b:
        hatch(b1, s1)
    h = mid - ISLAND_IN
    body = cut(pts, a0, b1)
    left, right = offset(body, -h), offset(body, h)
    for at_end, p, q, d in ((hatch_a, left[0], right[0], norm(sub(body[0], body[1]))),
                            (hatch_b, right[-1], left[-1], norm(sub(body[-1], body[-2])))):
        if at_end:   # 路段之間直接相接處（非路口）島只是斷開，不漆島頭
            out["noses"].append({"a": r2(p), "b": r2(q), "out": [round(d[0], 4), round(d[1], 4)]})
    loop = left + list(reversed(right)) + [left[0]]
    return [{"pts": [r2(p) for p in loop], "major": False, "island": True}]


RED_LEN = 10.0   # 路口紅線長度（安全規則 §111-1-2：交岔路口 10 公尺內不得臨時停車）
RED_IN = 0.3     # 紅線離路面邊緣


def red_curb_lines(edges, roads, trims, degree):
    """禁止臨時停車線（設置規則 §169，紅實線寬 10cm）：交岔路口（三條路以上）每條路兩側，
    從路緣收尾點（停止線、行人穿越道外緣）往外 10m，畫在路面邊緣內 RED_IN。"""
    out = []
    for i, e in enumerate(edges):
        L = poly_len(e["pts"])
        r = roads[i]
        for k, (end, t) in enumerate(((e["a"], trims[i][0]), (e["b"], trims[i][1]))):
            if degree[end] < 3:
                continue
            s0, s1 = (t, min(t + RED_LEN, L / 2)) if k == 0 else (max(L - t - RED_LEN, L / 2), L - t)
            if s1 - s0 < 2.0:
                continue
            seg = cut(e["pts"], s0, s1)
            for side, off in (("r", r["wr"] - RED_IN), ("l", -(r["wl"] - RED_IN))):
                out.append({"id": f"e{i}_red{k}{side}", "pts": [r2(p) for p in offset(seg, off)], "style": "red"})
    return out


def plan_unsignalized(edges, junction, signal_of, degree, rng):
    """無號誌路口（三條路以上）的管制。等級最高（至少兩條，不足再加次高）的為幹線道，其餘為支線道；
    全部同級同線數的路口不設管制（左方車讓右方車）。支線道設停車再開（遵1＋停字）或讓路（遵2＋讓路線）；
    幹線道為三級路以上時，部分路口改閃光號誌（幹線閃黃、支線閃紅，§211），部分繪網狀線（§173）。
    每張圖每種至少一處。回傳 {節點: {major: 幹線道路段索引, kind, box, rank}}。"""
    at = defaultdict(list)
    for i, e in enumerate(edges):
        at[e["a"]].append(i)
        at[e["b"]].append(i)
    plans = {}
    for n in sorted(junction, key=str):
        if n in signal_of or degree[n] < 3:
            continue
        keys = sorted({road_rank(edges[i]) for i in at[n]}, reverse=True)
        if len(keys) < 2:
            continue
        major = {i for i in at[n] if road_rank(edges[i]) == keys[0]}
        if len(major) < 2:
            major |= {i for i in at[n] if road_rank(edges[i]) == keys[1]}
        if len(major) == len(at[n]):
            continue
        plans[n] = {"major": major, "rank": keys[0][0]}
    order = sorted(plans, key=str)
    rng.shuffle(order)
    for n in order:
        p = plans[n]
        r = rng.random()
        p["kind"] = "flash" if p["rank"] >= 2 and r < 0.25 else ("stop" if r < 0.75 else "yield")
        p["box"] = p["rank"] >= 2 and rng.random() < 0.3
    big = [n for n in order if plans[n]["rank"] >= 2]
    used = set()
    for kind, pool in (("flash", big), ("yield", order), ("stop", order)):
        if any(plans[n]["kind"] == kind for n in order):
            continue
        for n in pool:
            if n not in used:
                plans[n]["kind"] = kind
                used.add(n)
                break
    return plans


def roadside(paved, p, d, right, clear=0.35):
    """停止線右側、路面外第一個四周 clear 內都不是路面的點（立柱式標誌）。"""
    rt = right_of(d)
    base = sub(p, mul(d, 0.5))
    ring = [(math.cos(k * math.pi / 4) * clear, math.sin(k * math.pi / 4) * clear) for k in range(8)]
    x = right + 0.4
    while x < right + 6.0:
        q = add(base, mul(rt, x))
        if paved.dist_in(q) == 0 and all(paved.dist_in(add(q, o)) == 0 for o in ring):
            return q
        x += 0.25
    return None


def unsignalized_furniture(out, paved, nodes, edges, touching, plans, jr, pending_signs, flash_apps):
    """無號誌路口的立體設施與網狀線：遵1／遵2 立柱、閃光號誌、網狀線範圍。"""
    out["signs"] = []
    for s in pending_signs:
        q = roadside(paved, s["p"], s["d"], s["right"])
        if q:
            out["signs"].append({"kind": s["kind"], "pos": r2(q), "dir": [round(s["d"][0], 4), round(s["d"][1], 4)]})
    # 閃光號誌（特種閃光號誌 §211-1／§211-2）：單一圓形燈頭，立在路口對面右側（同號誌燈桿位置）
    out["flashers"] = []
    for n, apps in flash_apps.items():
        for a in apps:
            d = a["dir"]
            pole, _ = place_pole(paved, nodes[n], d, jr[n], a["right"])
            out["flashers"].append({"pole": r2(pole), "yaw": round(math.atan2(-d[0], -d[1]), 4), "color": a["color"]})
    # 網狀線：幹線道寬 × 支線道寬的平行四邊形（衝突區），四角都要在路面內
    out["boxes"] = []
    big = [n for n in plans if plans[n]["rank"] >= 2]
    tries = [n for n in big if plans[n]["box"]] + [n for n in big if not plans[n]["box"]]
    for n in tries:
        if out["boxes"] and not plans[n]["box"]:
            break
        major = plans[n]["major"]
        hw = lambda e: (e["f"] + e["b_lanes"]) * e["lw"] / 2 + e["mid"]
        m = next(t[0] for t in touching[n] if t[1]["idx"] in major)
        others = [t for t in touching[n] if t[1]["idx"] not in major]
        c = min(others, key=lambda t: abs(m[0] * t[0][0] + m[1] * t[0][1]))[0]
        sin = abs(m[0] * c[1] - m[1] * c[0])
        if sin < 0.7:
            continue
        hw_m = max(hw(t[1]) for t in touching[n] if t[1]["idx"] in major)
        hw_c = max(hw(t[1]) for t in others)
        corners = [add(add(nodes[n], mul(m, sx * hw_c / sin)), mul(c, sy * hw_m / sin))
                   for sx, sy in ((1, 1), (1, -1), (-1, -1), (-1, 1))]
        if all(paved.dist_in(add(q, mul(norm(sub(nodes[n], q)), 0.3))) > 0 for q in corners):
            out["boxes"].append({"pts": [r2(q) for q in corners], "dir": [round(m[0], 4), round(m[1], 4)]})


def add_arrows(out, lane, turns, first=5.0):
    """指向線（設置規則 §188）：停止線前 first（預設 5m）一組，車道夠長再於 35m 處一組；左轉專用道在兩組之間加
    「左彎專用」標字（§176，由遠而近縱寫）。位置記在 arrows，畫在 road_signs.gd。"""
    pts = [tuple(p) for p in lane["center"]]
    L = poly_len(pts)
    for back in (first, 35.0):
        if L - back < 6.0:
            break
        p, d = point_at(pts, L - back)
        out["arrows"].append({"pos": r2(p), "dir": [round(d[0], 4), round(d[1], 4)], "turns": turns})
    if turns == "L" and L > 24.0:
        for k, ch in enumerate("左彎專用"):
            p, d = point_at(pts, L - 9.25 - k * 3.5)
            out["arrows"].append({"pos": r2(p), "dir": [round(d[0], 4), round(d[1], 4)], "text": ch})


def edge_widths(e):
    """路段左右半寬 (wl, wr)，與輸出的 roads 相同。"""
    lw = e["lw"]
    if e["b_lanes"]:
        return e["b_lanes"] * lw + e["mid"], e["f"] * lw + e["mid"]
    return e["f"] * lw / 2, e["f"] * lw / 2


def crosswalk_setback(edges, radius, signal_of):
    """號誌路口每條路的行人穿越道要往外退多少：兩端（行人等候處、行人號誌）不得落在其他道路的路面上。
    斜角路口（格點抖動、斜路）時，固定距離的穿越道一端常會伸進相鄰道路。回傳 {(路段, 路口): 公尺}。"""
    grid = defaultdict(list)
    for i, e in enumerate(edges):
        wl, wr = edge_widths(e)
        for a, b in zip(e["pts"], e["pts"][1:]):
            for c in _cells(a, b, max(wl, wr)):
                grid[c].append((a, b, wl, wr, i))

    def on_other_road(p, own):
        for a, b, wl, wr, i in grid[_cell(p)]:
            if i == own:
                continue
            ab = sub(b, a)
            l2 = ab[0] * ab[0] + ab[1] * ab[1]
            if l2 == 0:
                continue
            t = ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / l2
            if not 0 <= t <= 1:
                continue
            v = sub(p, add(a, mul(ab, t)))
            if length(v) < (wr if ab[0] * v[1] - ab[1] * v[0] > 0 else wl):
                return True
        return False

    out = defaultdict(float)
    for i, e in enumerate(edges):
        wl, wr = edge_widths(e)
        L = poly_len(e["pts"])
        for n, from_a in ((e["a"], True), (e["b"], False)):
            if n not in signal_of:
                continue
            extra = 0.0
            while extra < 15.0:
                s_mid = radius[n] + extra + XWALK / 2 + 0.25
                if s_mid > L / 2:
                    break
                p, d = point_at(e["pts"], s_mid if from_a else L - s_mid)
                rt = right_of(d)
                ends = [add(p, mul(rt, -wl - 1.2 - k)) for k in (0.0, 0.8)] + [add(p, mul(rt, wr + 1.2 + k)) for k in (0.0, 0.8)]
                if not any(on_other_road(q, i) for q in ends):
                    break
                extra += 0.5
            out[(i, n)] = extra
    return out


def speed_limit(e) -> int:
    """最高速限（km/h）。依安全規則 §93：沒有速限標誌的道路 50，沒劃車道線與分向線的道路 30；
    沿河快速道路設 70、國道兩端平面路段 60、匝道與山路 40 的速限標誌。"""
    base = e["hw"].replace("_link", "")
    if base == "trunk":
        return 70
    if base == "motorway":
        return 60 if e["hw"] == base else 40
    if e["kind"] == "mountain":
        return 40
    return 50 if e["marked"] else 30


def place_pole(paved, center, d, jr, right_edge):
    """號誌燈桿：優先立在路口對面、進入車道的右前方人行道上（從路口範圍外起，沿行進方向往外、
    往右找第一個四周 POLE_CLEAR 內都不是路面的點；對面道路可能比較寬或沒對齊）。
    六岔路口對面右側常是另一條斜路，找不到就改立在停止線前、進入道路右側的人行道上。
    回傳 (燈桿位置, 號誌頭所在橫線的基準點)。"""
    rt = right_of(d)
    ring = [(math.cos(k * math.pi / 4) * POLE_CLEAR, math.sin(k * math.pi / 4) * POLE_CLEAR) for k in range(8)]

    def search(sign, alongs):
        for along in alongs:
            base = add(center, mul(d, sign * along))
            x = right_edge + 1.0
            while x < right_edge + 14.0:
                p = add(base, mul(rt, x))
                if paved.dist_in(p) == 0 and all(paved.dist_in(add(p, o)) == 0 for o in ring):
                    return p, base
                x += 0.25
        return None

    found = search(1, [jr + 1.0 + 2 * k for k in range(8)]) or search(-1, [jr + 0.5 + 2 * k for k in range(6)])
    if found:
        return found
    base = add(center, mul(d, jr + 1.0))
    return add(base, mul(rt, right_edge + 1.5)), base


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


def make_curbs(edges, roads, junctions, trims):
    """沿每條路兩側邊緣產生路緣（人行道一律在行進方向右側），
    蓋在其他道路或路口範圍內的部分切掉，再把路口轉角兩側的路緣用曲線接起來。
    trims：每條路兩端沿路要空出的長度（與停止線同位置）。只用路口圓盤切的話，寬路的路緣
    會一路延伸到轉角，圓角只剩 3m 左右，右轉車道的車一定會擦撞。
    kind：沒有人行道的路旁設施，ditch 水溝、mountain 山路（之後分成山壁與護欄）、barrier 國道的水泥護欄。"""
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

    def covered(p, own, discs=True):
        c = _cell(p)
        for jp, jr in jgrid[c] if discs else ():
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
        kind = {"rural": "ditch"}.get(edges[ri]["kind"], edges[ri]["kind"])
        ta, tb = trims[ri]
        for edge, (t0, t1) in ((offset(pts, r["wr"]), (ta, tb)), (list(reversed(offset(pts, -r["wl"]))), (tb, ta))):
            run = []
            samples = _resample(edge, CURB_STEP)
            L = poly_len(edge)
            for k, p in enumerate(samples + [None]):
                s = L * k / max(1, len(samples) - 1)
                if p is not None and t0 <= s <= L - t1 and not covered(p, ri):
                    run.append(p)
                    continue
                if len(run) >= 2 and poly_len(run) >= 2.0:
                    curbs.append({"pts": _simplify(run), "major": major, **({"kind": kind} if kind else {})})
                run = []

    # 路口轉角：駛入路口的路緣末端，接到右手邊最近的駛出路緣起點
    corners = []
    for j in junctions:
        jp, reach = tuple(j["pos"]), j["r"] * 1.5 + 8.0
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
                    pairs.append((length(v), id(e), id(s), "kind" in e and "kind" in s, pe, de, ps, norm(sub(s["pts"][1], s["pts"][0]))))
        used = set()
        for dist, ie, is_, rural, pe, de, ps, ds in sorted(pairs, key=lambda x: x[0]):
            if ie in used or is_ in used:
                continue
            ctrl = _corner_ctrl(pe, de, ps, ds)
            arc = [add(add(mul(pe, (1 - t) ** 2), mul(ctrl, 2 * t * (1 - t))), mul(ps, t * t)) for t in (k / 8 for k in range(9))]
            # 轉角弧線會伸進路口圓盤，所以只檢查有沒有壓到任何路面（含它連接的兩條路）；
            # 斜向道路的路口若只看圓盤外，弧線會橫越整個路口變成一道牆
            if any(covered(p, -1, discs=False) for p in arc[1:-1]):
                continue
            used.update((ie, is_))
            corners.append({"pts": arc, "major": False, "corner": True, "ctrl": r2(ctrl), **({"kind": "ditch"} if rural else {})})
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


def _paint(center, w, l, d):
    """地面塗裝矩形：w 為橫向寬、l 為沿行進方向長（map_builder.gd：size[0] 橫向、size[1] 沿 yaw 方向）。"""
    yaw = math.atan2(d[0], d[1])
    return {"center": r2(center), "size": [round(w, 2), round(l, 2)], "yaw": round(yaw, 4)}


def pick_spawn(lanes):
    """主幹道上、前方 60m 是直路的車道中，挑離地圖中心最近、偏外側的一條。"""
    best, bd = None, 1e18
    for l in lanes:
        c = l["center"]
        if l["hw"] != "primary" or l["no_scooter"] or len(c) < 2 or length(sub(c[1], c[0])) < 60:
            continue
        dist = length(c[0]) - l["i"] * 0.5
        if dist < bd:
            best, bd = l, dist
    c = best["center"]
    d = norm(sub(c[1], c[0]))
    return {"pos": r2(c[0]), "yaw": round(math.atan2(-d[0], -d[1]), 4), "lane": best["id"]}


# ---------- 號誌時制 ----------

def phase_of(d, axes):
    """方向相差 30° 內（不分正反向）的車流同一時相。axes 一開始是 [主軸, 垂直軸]（A、B），
    斜路（六岔、八岔路口）各自再開新時相 C、D…，axes 會被補上。"""
    for k, a in enumerate(axes):
        if abs(d[0] * a[0] + d[1] * a[1]) > math.cos(math.radians(30)):
            return "ABCDEF"[k]
    axes.append(d)
    return "ABCDEF"[len(axes) - 1]


def make_cycle(apps, rng):
    """每個時相：綠燈（依進入車道數加長）→ 黃燈 3 秒 → 全紅 2 秒。至少有 A、B 兩組，行人跟著走。"""
    lanes = defaultdict(float)
    for a in apps:
        g = a["phase"]
        lanes[g] = max(lanes[g], a["w"] / LANE_W)
    phases = sorted(set(lanes) | {"A", "B"})
    out = []
    for g in phases:
        red = {h: "R" for h in phases}
        # 遊戲節奏：綠燈 8 秒＋每車道 3 秒（上限 25 秒），兩時相路口紅燈約 20～30 秒（實際號誌週期常見 90～150 秒）
        # 紅燈最長約 45 秒：等其他 k-1 個時相（各綠燈＋黃 3＋全紅 2）輪完，每相綠燈至少 8 秒
        cap = max(8, min(25, int(43 / (len(phases) - 1) - 5)))
        out.append({"t": min(cap, int(8 + 3 * lanes.get(g, 0) + rng.randrange(4))), **red, g: "G"})
        out.append({"t": 3, **red, g: "Y"})
        out.append({"t": 2, **red})
    return out


# ---------- 路網生成 ----------

PRIMARY_NAMES = ["中山路", "中正路", "民生路", "民權路", "復興路", "建國路", "和平路", "信義路", "忠孝路", "仁愛路", "光復路", "中華路"]
SECONDARY_NAMES = ["文化街", "成功街", "自由街", "光明街", "長安街", "福德街", "永康街", "青田街", "溫州街", "龍泉街", "泰順街", "麗水街"]
TERTIARY_NAMES = ["新生路", "公園路", "大學路", "市場路", "學府路", "興隆路", "博愛路", "府前路", "站前路", "林森路"]
# old：舊市區佔東西向的比例；diag：斜向大馬路條數。種子挑過：高架橋穿過的街廓要夠寬（約 170m）
CITY = {"seed": 20, "name": "台灣大地圖（隨機生成）", "old": 0.3, "diag": 2}


def gaps(rng, lo, hi):
    """從 -HALF 到 HALF 切成間距約 lo～hi 的格線位置。"""
    n = round(2 * HALF / ((lo + hi) / 2))
    g = [rng.uniform(lo, hi) for _ in range(n)]
    k = 2 * HALF / sum(g)
    out = [-HALF]
    for x in g:
        out.append(out[-1] + x * k)
    out[-1] = HALF
    return out


def line_classes(rng, n):
    """格線（0..n）各自的道路等級：兩條主幹道、兩條次要、兩條三級，其餘巷道；外圈用三級道路圍起來。"""
    cls = ["residential"] * (n + 1)
    cls[0] = cls[n] = "tertiary"
    inner = list(range(1, n))
    for want, k in (("primary", 2), ("secondary", 2), ("tertiary", 2)):
        if want == "primary":   # 主幹道大約在三分之一、三分之二處
            picks = [max(1, min(n - 1, round(n * f) + rng.choice((-1, 0, 1)))) for f in (1 / 3, 2 / 3)]
        else:
            picks = rng.sample([i for i in inner if cls[i] == "residential"], k)
        for i in picks:
            cls[i] = want
    return cls


def generate(cfg: dict) -> tuple:
    rng = random.Random(cfg["seed"])
    nodes, ways = {}, []

    def node(p):
        nid = len(nodes) + 1
        nodes[nid] = p
        return nid

    def way(ids, hw, name="", lanes=None, oneway=False, **extra):
        tags = {"highway": hw, "name": name, **extra}
        if lanes:
            tags["lanes"] = str(lanes)
        if oneway:
            tags["oneway"] = "yes"
        ways.append({"nodes": ids, "tags": tags})

    xs = gaps(rng, 95, 165)
    zs = gaps(rng, 95, 165)
    nx, nz = len(xs) - 1, len(zs) - 1
    old_x = -HALF + cfg["old"] * 2 * HALF
    in_old = lambda x: x < old_x
    vcls, hcls = line_classes(rng, nx), line_classes(rng, nz)
    names = {"primary": PRIMARY_NAMES[:], "secondary": SECONDARY_NAMES[:], "tertiary": TERTIARY_NAMES[:]}
    for v in names.values():
        rng.shuffle(v)
    vname = [names[c].pop() if c in names else "" for c in vcls]
    hname = [names[c].pop() if c in names else "" for c in hcls]

    # 格點：舊市區抖動大、幹道上的點抖動小
    g = {}
    for i, x in enumerate(xs):
        for j, z in enumerate(zs):
            edge = i in (0, nx) or j in (0, nz)
            big = vcls[i] in ("primary", "secondary") or hcls[j] in ("primary", "secondary")
            amp = 0 if edge else (3 if big else (11 if in_old(x) else 2))
            g[i, j] = node((x + rng.uniform(-amp, amp), z + rng.uniform(-amp, amp)))

    # 單行道：舊市區以外的巷道／三級道路挑兩對相鄰格線，方向相反
    oneway_dir = {}
    for axis, cls, n in (("v", vcls, nx), ("h", hcls, nz)):
        cand = [i for i in range(1, n - 1) if cls[i] in ("residential", "tertiary") and cls[i + 1] in ("residential", "tertiary")]
        rng.shuffle(cand)
        used = set()
        for i in cand:
            if len(used) >= 4 or i in used or i + 1 in used:
                continue
            oneway_dir[axis, i], oneway_dir[axis, i + 1] = 1, -1
            used |= {i, i + 1}

    # 格線上的每一段路：(a, b, 等級, 路名, 軸, 線號)
    segs = []
    for j in range(nz + 1):
        for i in range(nx):
            segs.append([g[i, j], g[i + 1, j], hcls[j], hname[j], "h", j])
    for i in range(nx + 1):
        for j in range(nz):
            segs.append([g[i, j], g[i, j + 1], vcls[i], vname[i], "v", i])
    for s in segs:   # 舊市區內的三級道路降為巷道
        if s[2] == "tertiary" and in_old(nodes[s[0]][0]) and in_old(nodes[s[1]][0]) and s[5] not in (0, nx if s[4] == "v" else nz):
            s[2], s[3] = "residential", ""

    # 高架國道從北半部最寬的街廓中間穿過；匝道平面端接在市區東西兩側的外圍道路上
    jz = max((j for j in range(1, nz - 1) if zs[j + 1] < 0), key=lambda j: zs[j + 1] - zs[j])
    zc = (zs[jz] + zs[jz + 1]) / 2
    ramp_nodes = {}
    for i in (0, nx):
        s = next(s for s in segs if s[4] == "v" and s[5] == i and s[0] == g[i, jz])
        north, south = (node((xs[i], zc + k * gen_highway.RAMP_OFF)) for k in (-1, 1))
        ramp_nodes[i > 0, -1], ramp_nodes[i > 0, 1] = north, south
        end, s[1] = s[1], north
        segs += [[north, south, *s[2:]], [south, end, *s[2:]]]

    # 拆掉部分巷道做出 T 字路口：兩端都還要保有三條以上的路
    degree = Counter()
    for s in segs:
        degree[s[0]] += 1
        degree[s[1]] += 1
    keep = []
    for s in segs:
        p = rng.random()
        if s[2] == "residential" and (s[4], s[5]) not in oneway_dir and p < (0.3 if in_old(nodes[s[0]][0]) else 0.12) \
                and degree[s[0]] > 3 and degree[s[1]] > 3:
            degree[s[0]] -= 1
            degree[s[1]] -= 1
            continue
        keep.append(s)

    # 斜向大馬路：沿格點對角線穿過街廓，與格線交會成六岔路口；兩條斜路不在同一個街廓交叉
    diag_cells = set()
    for k in range(cfg["diag"]):
        step = 1 if k % 2 == 0 else -1
        for _ in range(50):
            i, j = rng.randrange(0, 3), (rng.randrange(0, 3) if step == 1 else rng.randrange(nz - 2, nz + 1))
            cells = []
            while 0 <= i < nx and 0 <= j + (0 if step == 1 else -1) < nz and 0 <= j + step <= nz:
                cells.append((i, j, j + step))
                i, j = i + 1, j + step
            if len(cells) >= 5 and not {(c[0], min(c[1], c[2])) for c in cells} & diag_cells:
                break
        name = names["primary"].pop()
        ids = [g[cells[0][0], cells[0][1]]] + [g[c[0] + 1, c[2]] for c in cells]
        for a, b in zip(ids, ids[1:]):
            keep.append([a, b, "secondary", name, "d", k])
        diag_cells |= {(c[0], min(c[1], c[2])) for c in cells}

    # 輸出格線路段：舊市區巷道彎曲，單行道依方向排列節點
    alley_spots = []
    for a, b, hw, name, axis, idx in keep:
        pa, pb = nodes[a], nodes[b]
        ids = [a]
        if hw == "residential" and in_old(pa[0]) and in_old(pb[0]):
            d = norm(sub(pb, pa))
            amp = rng.uniform(-12, 12)
            for t in (0.25, 0.5, 0.75):
                q = add(add(pa, mul(sub(pb, pa), t)), mul(right_of(d), amp * math.sin(math.pi * t)))
                ids.append(node(q))
            alley_spots.append((ids[2], d, axis, idx, a))
        ids.append(b)
        lanes = {"primary": 6, "secondary": 4}.get(hw)
        ow = oneway_dir.get((axis, idx))
        if ow == -1:
            ids.reverse()
        way(ids, hw, name, lanes, ow is not None)

    # 舊市區死巷：從彎曲巷道中點往街廓內伸進去，避開斜路經過的街廓
    road_segs = [(nodes[w["nodes"][k]], nodes[w["nodes"][k + 1]], set(w["nodes"])) for w in ways for k in range(len(w["nodes"]) - 1)]
    for mid, d, axis, idx, a in alley_spots:
        if rng.random() > 0.55:
            continue
        side = rng.choice((-1, 1))
        n = mul(right_of(d), side)
        q = nodes[mid]
        cell_i = sum(1 for x in xs if x < q[0] + n[0] * 20) - 1
        cell_j = sum(1 for z in zs if z < q[1] + n[1] * 20) - 1
        if (cell_i, cell_j) in diag_cells or not (0 <= cell_i < nx and 0 <= cell_j < nz):
            continue
        depth = max(32.0, (zs[1] - zs[0] if axis == "h" else xs[1] - xs[0]) * rng.uniform(0.35, 0.42))
        # 巷道本身彎進街廓、格點又有抖動，死巷可能伸到對面道路旁邊（路面幾乎相接卻被路緣隔開）：
        # 縮短到離其他道路至少 DEAD_END_GAP，太短就不做
        while depth >= 20.0 and any(seg_dist(add(q, mul(n, t)), pa, pb) < DEAD_END_GAP
                                    for t in range(10, int(depth) + 1, 2) for pa, pb, own in road_segs if mid not in own):
            depth -= 2.0
        if depth < 20.0:
            continue
        end = add(q, mul(n, depth))
        tip = node(end)
        way([mid, tip], "living_street")
        road_segs.append((q, end, {mid, tip}))   # 之後的死巷也要避開這條

    # 沿河快速道路：從地圖左下角繞到右下角，與南北向主、次要道路的延伸段相接
    river = [g[0, nz]]
    phase = rng.uniform(0, math.tau)
    joins = {xs[i]: i for i in range(1, nx) if vcls[i] in ("primary", "secondary")}
    xsamp = sorted(set([x for x in range(-560, 561, 30)] + [round(x) for x in joins]))
    river_z = lambda x: HALF + 110 + 30 * math.sin(x / 170 + phase)
    join_nodes = {}
    for x in xsamp:
        nid = node((x, river_z(x)))
        river.append(nid)
        for jx, i in joins.items():
            if round(jx) == x:
                join_nodes[i] = nid
    river.append(g[nx, nz])
    way(river, "trunk", "環河快速道路", 6)
    for i, nid in join_nodes.items():
        way([g[i, nz], nid], vcls[i], vname[i], {"primary": 6, "secondary": 4}[vcls[i]])

    hz = gen_highway.stubs(node, way, ramp_nodes, zc)
    country = gen_country.network(rng, nodes, node, way, g, xs, zs, hz, ramp_nodes)
    # 給蓋房子用：是否在河道（快速道路南側）以北
    return nodes, ways, rng, (lambda p: p[1] < river_z(p[0]) - 20), zc, ramp_nodes, country


# ---------- 房子 ----------

def place_buildings(m: dict, rng: random.Random, city_side) -> list:
    """沿每段路緣在人行道後方蓋白色方塊：離路緣 4.5m 起，寬 8～22m、深 9～18m，多數 3～5 層、少數高樓。
    離所有路面與路口至少 3.5m、彼此不重疊、不蓋在河岸那側。"""
    cell = 40.0
    segs = defaultdict(list)   # 空間格 -> [(a, b, 半寬)]
    for r in m["roads"] + m["decks"]:
        hw = max(r["wl"], r["wr"])
        for a, b in zip(r["pts"], r["pts"][1:]):
            for c in _cells(a, b, hw + 25):
                segs[(c[0] * GRID // cell, c[1] * GRID // cell)].append((a, b, hw))
    discs = [(j["pos"], j["r"]) for j in m["junctions"]]
    disc_grid = defaultdict(list)
    for pos, r in discs:
        disc_grid[(pos[0] // cell, pos[1] // cell)].append((pos, r))
    placed = defaultdict(list)   # 空間格 -> [(中心, 方向, 半寬, 半深)]

    def key(p):
        return (p[0] // cell, p[1] // cell)

    def near(grid, p):
        k = key(p)
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                yield from grid.get((k[0] + dx, k[1] + dz), ())

    def clear(p):
        for a, b, hw in near(segs, p):
            if seg_dist(p, a, b) < hw + 3.5:
                return False
        return all(length(sub(p, pos)) > r + 3.5 for pos, r in near(disc_grid, p))

    def overlaps(c, d, hw, hd):
        for c2, d2, hw2, hd2 in near(placed, c):
            if obb_overlap(c, d, (hw, hd), c2, d2, (hw2, hd2)):
                return True
        return False

    out = []
    for curb in m["curbs"]:
        if curb.get("corner") or curb.get("island") or curb.get("kind", "ditch") != "ditch":
            continue
        farm = "kind" in curb   # 鄉間：零星的一、二樓農舍
        pts = curb["pts"]
        total = poly_len(pts)
        s = rng.uniform(0, 4)
        while s < total - 6:
            if farm and rng.random() > 0.2:
                s += 30
                continue
            w = rng.uniform(8, 14 if farm else 22)
            dep = rng.uniform(9, 12 if farm else 18)
            p, d = point_at(pts, min(s + w / 2, total))
            rt = right_of(d)   # 人行道在路緣右側
            c = add(p, mul(rt, (8.0 if farm else 4.5) + dep / 2))
            hw, hd = w / 2, dep / 2
            corners = [add(add(c, mul(d, sx * hw)), mul(rt, sz * hd)) for sx in (-1, 1) for sz in (-1, 1)]
            probe = corners + [c] + [add(c, mul(d, sx * hw)) for sx in (-1, 1)]
            if city_side(c) and all(clear(q) for q in probe) and not overlaps(c, d, hw + 0.5, hd + 0.5):
                h = rng.uniform(30, 60) if rng.random() < 0.15 else rng.choice((3, 4, 4, 5, 5)) * 3.2 + rng.uniform(0, 1)
                if farm:
                    h = rng.choice((3.4, 6.6))
                order = [corners[0], corners[1], corners[3], corners[2]]
                out.append({"pts": [r2(q) for q in order], "h": round(h, 1)})
                placed[key(c)].append((c, d, hw, hd))
            s += w + rng.uniform(0.5, 3)
    return out


def obb_overlap(c1, f1, h1, c2, f2, h2):
    """兩個有方向的矩形（中心、長邊方向、(半寬, 半深)）是否重疊：分離軸。"""
    d = sub(c2, c1)
    axes = [f1, right_of(f1), f2, right_of(f2)]
    for ax in axes:
        r1 = h1[0] * abs(ax[0] * f1[0] + ax[1] * f1[1]) + h1[1] * abs(ax[0] * right_of(f1)[0] + ax[1] * right_of(f1)[1])
        r2_ = h2[0] * abs(ax[0] * f2[0] + ax[1] * f2[1]) + h2[1] * abs(ax[0] * right_of(f2)[0] + ax[1] * right_of(f2)[1])
        if abs(d[0] * ax[0] + d[1] * ax[1]) > r1 + r2_:
            return False
    return True


def main():
    nodes, ways, rng, city_side, zc, ramp_nodes, country = generate(CITY)
    m, edges, paved = build(nodes, ways, CITY["name"], rng)
    gen_country.lift(m, edges, country)
    gen_highway.build(m, paved, ramp_nodes, zc)
    m["buildings"] = place_buildings(m, rng, city_side)
    gen_country.scenery(m, rng, country)
    # 市區鋪面範圍；其餘地面是草地
    m["paving"] = [-HALF - 8, -HALF - 8, HALF + 8, HALF + 150]
    out = ROOT / "maps" / "taiwan.json"
    out.write_text(json.dumps(m, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"wrote {out.name} ({out.stat().st_size // 1024} KB): roads={len(m['roads'])} lanes={len(m['lanes'])} "
          f"lines={len(m['lines'])} stops={len(m['stop_lines'])} signals={len(m['signals'])} "
          f"多時相={sum(1 for s in m['signals'] if 'C' in s['cycle'][0])} curbs={len(m['curbs'])} "
          f"buildings={len(m['buildings'])} decks={len(m['decks'])} trees={len(m['trees'])} spawn={m['spawn']}")


if __name__ == "__main__":
    sys.exit(main())
