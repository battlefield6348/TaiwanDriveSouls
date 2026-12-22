"""高架國道：東西向貫穿全圖，雙向各三車道加路肩、中央護欄。

兩端落到平面接縣道（西端農村、東端山腳）；市區東西兩側外圍道路各有一進一出的匝道。
東行、西行對稱，用行進方向座標 t 描述（t = 行進方向 × x）：先遇到出口匝道，穿過市區後是入口匝道。
橋面 decks 與路面 roads 分開存：同一個位置可能橋上橋下各有一層路。
"""
import math

from geo import add, ease, length, mul, norm, right_of, smooth, sub

H = 10.0             # 橋面高度：橋下淨高要讓 8m 路燈與跨路牌通過
END = 1220.0         # 國道兩端（接平面路段）的 |x|
TERMINAL = 1290.0    # 兩端平面路口的 |x|
CLIMB = 250.0        # 兩端爬升段長度
MID = 1.0            # 中線到內側車道
LANE_W = 3.3
SHOULDER = 13.4      # 外側護欄（路肩外緣）離中線
AUX = 12.55          # 加減速車道中心離中線
RAMP_W = 2.5         # 匝道半寬
RAMP_OFF = 24.0      # 匝道落地時離中線
G = 645.0            # 匝道落地處（接平面匝道）的 |x|
SPLIT, DROP = 80.0, 180.0   # 匝道與主線分開的長度、下降的長度
AUX_L = 130.0        # 加減速車道長（含漸變段）
GAP = 35.0           # 車道分段之間留給 NPC 變換車道的長度
S0 = -G - SPLIT - DROP      # 出口匝道開始離開主線的 t
SIDE_OPEN = 6.0      # 橋面低於這個高度時兩側做實心擋土牆
BEND = -25.0         # 市區外往北偏移的量


def hw_z(zc, x):
    u = (min(abs(x), END) - 700) / (END - 700)
    return zc + (BEND * (1 - math.cos(math.pi * u)) / 2 if u > 0 else 0.0)


def main_y(t):
    return H * ease((END - abs(t)) / CLIMB)


def ramp_off(t):
    """出口匝道中心離中線多遠；入口匝道是 ramp_off(-t)。"""
    if t < S0 + SPLIT:
        return AUX + (17.5 - AUX) * smooth((t - S0) / SPLIT)
    return 17.5 + (RAMP_OFF - 17.5) * smooth((t - S0 - SPLIT) / DROP)


def ramp_y(t):
    return main_y(t) if t < S0 + SPLIT else H * (1 - ease((t - S0 - SPLIT) / DROP))


def stubs(node, way, ramp_nodes, zc):
    """平面路段：兩端的六線道與四條匝道的落地段。回傳國道在兩端的 z。節點記在 ramp_nodes。"""
    hz = hw_z(zc, END)
    for k in (-1, 1):
        a, b = node((k * TERMINAL, hz)), node((k * END, hz))
        ramp_nodes["end", k], ramp_nodes["terminal", k] = b, a
        way([a, b], "motorway", "國道一號", 6, kind="barrier")
    for east in (False, True):
        x = G if east else -G
        for side in (-1, 1):
            city, foot = ramp_nodes[east, side], node((x, zc + side * RAMP_OFF))
            ramp_nodes["foot", east, side] = foot
            # 往東走南側（side=1）：西邊是出口、東邊是入口；往西相反
            off = (side == 1) != east
            way([foot, city] if off else [city, foot], "motorway_link", "國道匝道", 1, True, kind="barrier", lw=2 * RAMP_W)
    return hz


def build(m, paved, ids, zc):
    """ids：stubs 記下的節點。"""
    m["decks"], m["barriers"], m["piers"] = [], [], []

    def at(sgn, t, off, y):
        x = sgn * t
        d = norm((sgn * 2.0, sgn * (hw_z(zc, x + 1) - hw_z(zc, x - 1))))
        p = add((x, hw_z(zc, x)), mul(right_of(d), off))
        return [round(p[0], 2), round(p[1], 2), round(y, 2)]

    def path(sgn, t0, t1, off, y=main_y, step=10.0):
        n = max(1, math.ceil(abs(t1 - t0) / step))
        ts = [t0 + (t1 - t0) * k / n for k in range(n + 1)]
        return [at(sgn, t, off(t) if callable(off) else off, y(t)) for t in ts]

    def direction(sgn, t):
        a, b = at(sgn, t - 1, 0, 0), at(sgn, t + 1, 0, 0)
        return norm(sub(b, a))

    # 匝道內側護欄離開主線護欄的位置
    sep = S0
    while ramp_off(sep) - RAMP_W < SHOULDER + 0.4:
        sep += 1.0
    m["decks"].append({"pts": path(1, -END, END, 0.0), "wl": SHOULDER, "wr": SHOULDER})
    m["barriers"].append({"pts": path(1, -END, END, 0.0)})
    a, c = S0 - AUX_L, -S0 + AUX_L
    for sgn, tag in ((1, "e"), (-1, "w")):
        def lanes(key, t0, t1, offs, j0, j1, nexts, limit, y=main_y, step=10.0):
            for i, off in enumerate(offs):
                ln = {"id": f"h{tag}{key}f_l{i}", "type": "through", "road": "國道一號", "hw": "motorway",
                      "center": path(sgn, t0, t1, off, y, step), "j0": j0, "j1": j1, "i": i, "n": len(offs), "group": "",
                      "limit": limit, "no_scooter": True, "oneway": True}
                if nexts:   # NPC 只能接這些車道（其他車道在 traffic.gd 依路口角度推算）
                    ln["next"] = [f"h{tag}{k}f_l{n}" for k, n in nexts[i]]
                m["lanes"].append(ln)

        def line(key, t0, t1, off, style, y=main_y):
            m["lines"].append({"id": f"h{tag}_{key}", "pts": path(sgn, t0, t1, off, y), "style": style})

        three = [MID + (i + 0.5) * LANE_W for i in range(3)]
        end = lambda k: str(ids["end", k * sgn])
        # 主線分段：出口前、市區段（每 200m 一段，NPC 才會平均分布）、入口後
        cuts = [a + GAP]
        while cuts[-1] + 300 < c:
            cuts.append(cuts[-1] + 200)
        cuts.append(c)
        mids = [f"m{k}" for k in range(len(cuts) - 1)]
        lanes("a", -END, a, three, end(-1), f"h{tag}a", [[("m0", 0)], [("m0", 1)], [("m0", 2), ("x", 0)]], 100)
        for k, key in enumerate(mids):
            nxt = mids[k + 1] if k + 1 < len(mids) else "z"
            lanes(key, cuts[k], cuts[k + 1], three, f"h{tag}{key}0", f"h{tag}{key}1", [[(nxt, i)] for i in range(3)], 100)
        lanes("z", c + GAP, END, three, f"h{tag}z", end(1), None, 100)
        # 出口：減速車道 → 匝道 → 平面段；入口相反
        foot_off, foot_on = (str(ids["foot", (g > 0), sgn]) for g in (-sgn, sgn))
        lanes("x", a + GAP, S0, [AUX], f"h{tag}x0", f"h{tag}x1", [[("xr", 0)]], 80)
        lanes("xr", S0, -G, [ramp_off], f"h{tag}x1", foot_off, None, 40, ramp_y, 8.0)
        on_off, on_y = (lambda t: ramp_off(-t)), (lambda t: ramp_y(-t))
        lanes("nr", G, -S0, [on_off], foot_on, f"h{tag}n0", [[("n", 0)]], 60, on_y, 8.0)
        lanes("n", -S0, c, [AUX], f"h{tag}n0", f"h{tag}n1", [[("z", 2)]], 90)

        for k in (1, 2):
            line(f"d{k}", -END, END, MID + k * LANE_W, "dashed")
        line("in", -END, END, MID - 0.15, "yellow_solid")
        # 外側邊線；加減速車道旁是可變換車道的虛線，匝道分岔處是實線
        edge = MID + 3 * LANE_W + 0.05
        for key, t0, t1, style in (("s0", -END, a, "shoulder"), ("x", a, S0, "dashed"), ("xg", S0, sep, "solid"),
                                   ("s1", sep, -sep, "shoulder"), ("ng", -sep, -S0, "solid"), ("n", -S0, c, "dashed"),
                                   ("s2", c, END, "shoulder")):
            line(key, t0, t1, edge, style)
        for f, y, name in ((lambda t: t, ramp_y, "x"), (lambda t: -t, on_y, "n")):
            o = lambda t, f=f: ramp_off(f(t))
            lo, hi = sorted((f(S0), f(-G)))
            line(name + "r", lo, hi, lambda t: o(t) + 1.75, "edge", y)
            lo, hi = sorted((f(sep), f(-G)))
            line(name + "l", lo, hi, lambda t: o(t) - 1.75, "edge", y)
            lo, hi = sorted((f(a + GAP), f(S0)))
            line(name + "a", lo, hi, AUX + 1.75, "edge")
            # 橋面與護欄
            lo, hi = sorted((f(a), f(S0)))
            m["decks"].append({"pts": path(sgn, lo, hi, 14.1), "wl": 1.0, "wr": 0.95})
            lo, hi = sorted((f(S0), f(-G)))
            m["decks"].append({"pts": path(sgn, lo, hi, o, y, 8.0), "wl": RAMP_W, "wr": RAMP_W})
            # 終點平面段較窄，外側護欄從路肩漸變過去；加減速車道處往外讓
            outer = lambda t, f=f: 10.9 + 2.5 * smooth((f(t) + END) / 40) + (AUX + RAMP_W - SHOULDER) * smooth((f(t) - a) / 30)
            right = path(sgn, f(-END), f(S0), outer) + path(sgn, f(S0), f(-G), lambda t: o(t) + RAMP_W, y, 8.0)[1:]
            nose = [at(sgn, f(sep), SHOULDER, y(f(sep)))] + path(sgn, f(sep), f(-G), lambda t: o(t) - RAMP_W, y, 8.0)
            m["barriers"] += [{"pts": right}, {"pts": nose}]
        m["barriers"].append({"pts": path(sgn, sep, -sep, SHOULDER)})

        # 標誌：跨路牌的立柱在護欄外（road_signs.gd：立柱在寬度一半再往外 0.85m）
        def gantry(t, post, text):
            m["signs"].append({"kind": "gantry", "pos": at(sgn, t, post - 6.35, main_y(t)), "dir": list(direction(sgn, t)),
                               "width": 11.0, "text": text})
        gantry(-END + 40, SHOULDER + 0.6, "市區出口 200m")
        gantry(a + 60, AUX + RAMP_W + 0.6, "市區出口")
        gantry(sep + 60, SHOULDER + 0.6, "山區" if sgn == 1 else "農村")
        gantry(c + 60, SHOULDER + 0.6, "國道終點")
        for t in (-END + 80, 0.0, c + 90):
            m["signs"].append({"kind": "limit", "text": "100" if t < c else "60", "pos": at(sgn, t, SHOULDER + 0.35, main_y(t)),
                               "dir": list(direction(sgn, t))})

    # 橋墩：找離路面夠遠的位置，放不下就跳過（跨越馬路時跨距較長）
    ring = [(math.cos(k * math.pi / 8), math.sin(k * math.pi / 8)) for k in range(16)]
    free = lambda p: all(paved.dist_in(add(p, mul(o, r))) == 0 for o in ring for r in (0.1, 2.2, 4.5))

    def piers(y, pos, t0, t1, w, d):
        t = t0
        last = t0 - 99
        while t <= t1:
            if y(t) > SIDE_OPEN and t - last >= 28 and free(pos(t)[:2]):
                m["piers"].append({"pos": pos(t), "dir": list(d(t)), "w": w})
                last = t
            t += 4.0

    piers(main_y, lambda t: at(1, t, 0.0, main_y(t)), -END, END, 2 * SHOULDER - 4, lambda t: direction(1, t))
    for sgn in (1, -1):
        for k in (1, -1):   # 出口、入口匝道
            lo, hi = sorted((k * (S0 + SPLIT), k * -G))
            y = lambda t, k=k: ramp_y(k * t)
            piers(y, lambda t, k=k: at(sgn, t, ramp_off(k * t), y(t)), lo, hi, 3.0, lambda t: direction(sgn, t))
    for s in m["signs"]:
        s["dir"] = [round(v, 4) for v in s["dir"]]
