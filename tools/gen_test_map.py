#!/usr/bin/env python3
"""產生 M0 測試路口地圖 maps/test_intersection.json（格式與 import_daan.py 相同）。

座標：遊戲座標 [x, z]（公尺），+x 東、-z 北，路口中心在原點。
每條路臂先在「南臂」區域座標系（駛入車往 -z 開、駛入車道在 x>0）定義，再旋轉到四個方向。
南臂是測試臂：路口前有 S 型車道偏移與左轉專用道（單邊禁止變換車道線，虛線在左轉道側）。
"""
import json
import math
from pathlib import Path

LANE = 3.3          # 車道寬
HALF = 10.0         # 道路半寬
LEN = 150.0         # 路臂長
XWALK = (10.5, 12.5)  # 行人穿越道 z 範圍
SCOOTER_LINE = 13.0   # 機慢車停止線（＝進入路口線）
CAR_LINE = 16.3       # 汽車停止線（機慢車停等區縱深 3.3m）
NO_CHANGE = 30.0      # 停止線前禁止變換車道線長度
SHIFT = (80.0, 40.0)  # S 型偏移區段 z（由遠到近）
YAW = {"S": 0.0, "N": math.pi, "E": math.pi / 2, "W": -math.pi / 2}
GROUP = {"S": "J0:A", "N": "J0:A", "E": "J0:B", "W": "J0:B"}


def rot(p, yaw):
    """與 Godot 繞 Y 軸旋轉一致：x' = x cos + z sin, z' = -x sin + z cos。"""
    x, z = p
    c, s = math.cos(yaw), math.sin(yaw)
    return [round(x * c + z * s, 3), round(-x * s + z * c, 3)]


def R(pts, yaw):
    return [rot(p, yaw) for p in pts]


def paint(cx, cz, w, l, yaw):
    """地面塗裝矩形：中心、寬（區域 x）、長（區域 z），yaw 為整體旋轉。"""
    return {"center": rot([cx, cz], yaw), "size": [w, l], "yaw": round(yaw, 4)}


def arrow(cx, cz, kind, yaw):
    """車道指向箭頭（往 -z 為前方）。"""
    out = [paint(cx, cz + 1.5, 0.3, 3.0, yaw)]
    if kind == "straight":
        out.append(paint(cx, cz - 0.3, 0.9, 0.6, yaw))
    else:  # left：箭頭往 -x
        out.append(paint(cx - 0.6, cz, 1.2, 0.3, yaw))
        out.append(paint(cx - 1.2, cz, 0.3, 0.9, yaw))
    return out


def arm(name):
    yaw = YAW[name]
    lines, lanes, paints = [], [], []
    lid = lambda s: f"{name}_{s}"

    # 分向限制線（雙黃）
    lines.append({"id": lid("center"), "pts": R([[0, LEN], [0, CAR_LINE]], yaw), "style": "double_yellow"})

    if name == "S":
        z0, z1 = SHIFT
        # 左轉槽化起點斜線（虛線）＋ 單邊禁止變換車道線（虛線在左轉道側＝行進方向左側）
        lines.append({"id": lid("bay_taper"), "pts": R([[0.15, z0], [LANE, z1]], yaw), "style": "dashed"})
        lines.append({"id": lid("bay_line"), "pts": R([[LANE, z1], [LANE, CAR_LINE]], yaw),
                      "style": "single_side", "dashed_side": "left"})
        # 內外車道分隔線：上游虛線 → S 型偏移（虛線）→ 路口前禁止變換車道線
        lines.append({"id": lid("lane12_up"), "pts": R([[LANE, LEN], [LANE, z0]], yaw), "style": "dashed"})
        lines.append({"id": lid("lane12_shift"), "pts": R([[LANE, z0], [2 * LANE, z1]], yaw), "style": "dashed"})
        lines.append({"id": lid("lane12_near"), "pts": R([[2 * LANE, z1], [2 * LANE, CAR_LINE]], yaw), "style": "solid"})
        # 路面邊線（上游路肩）往外偏移
        lines.append({"id": lid("edge"), "pts": R([[2 * LANE, LEN], [2 * LANE, z0], [HALF - 0.15, z1]], yaw), "style": "edge"})
        lanes += [
            {"id": lid("L1"), "type": "through", "center": R([[LANE / 2, LEN], [LANE / 2, z0], [LANE * 1.5, z1], [LANE * 1.5, CAR_LINE]], yaw)},
            {"id": lid("L2"), "type": "through", "center": R([[LANE * 1.5, LEN], [LANE * 1.5, z0], [8.3, z1], [8.3, CAR_LINE]], yaw)},
            {"id": lid("LT"), "type": "left_only", "center": R([[LANE / 2, z1], [LANE / 2, CAR_LINE]], yaw)},
        ]
        paints += arrow(LANE / 2, 24, "left", yaw) + arrow(LANE * 1.5, 24, "straight", yaw) + arrow(8.3, 24, "straight", yaw)
    else:
        for i, x in enumerate([LANE, 2 * LANE]):
            lines.append({"id": lid(f"in{i}_dash"), "pts": R([[x, LEN], [x, CAR_LINE + NO_CHANGE]], yaw), "style": "dashed"})
            lines.append({"id": lid(f"in{i}_solid"), "pts": R([[x, CAR_LINE + NO_CHANGE], [x, CAR_LINE]], yaw), "style": "solid"})
        for i, x in enumerate([LANE / 2, LANE * 1.5, 8.3]):
            lanes.append({"id": lid(f"in{i}"), "type": "through", "center": R([[x, LEN], [x, CAR_LINE]], yaw)})
            paints += arrow(x, 24, "straight", yaw)

    # 駛出方向（x<0，往 +z）車道線：線方向＝行進方向
    for i, x in enumerate([-LANE, -2 * LANE]):
        lines.append({"id": lid(f"out{i}"), "pts": R([[x, XWALK[1]], [x, LEN]], yaw), "style": "dashed"})
    for i, x in enumerate([-LANE / 2, -LANE * 1.5, -8.3]):
        lanes.append({"id": lid(f"out{i}"), "type": "through", "center": R([[x, XWALK[1]], [x, LEN]], yaw)})

    stop_lines = [
        {"id": lid("stop_scooter"), "kind": "scooter", "group": GROUP[name],
         "a": rot([0.15, SCOOTER_LINE], yaw), "b": rot([HALF, SCOOTER_LINE], yaw), "dir": rot([0, -1], yaw)},
        {"id": lid("stop_car"), "kind": "car", "group": GROUP[name],
         "a": rot([0.15, CAR_LINE], yaw), "b": rot([HALF, CAR_LINE], yaw), "dir": rot([0, -1], yaw)},
    ]
    # 停止線、機慢車停等區外框、行人穿越道
    for z in (SCOOTER_LINE, CAR_LINE):
        paints.append(paint(HALF / 2 + 0.075, z, HALF - 0.15, 0.4, yaw))
    paints.append(paint(0.3, (SCOOTER_LINE + CAR_LINE) / 2, 0.15, CAR_LINE - SCOOTER_LINE, yaw))
    paints.append(paint(HALF - 0.1, (SCOOTER_LINE + CAR_LINE) / 2, 0.15, CAR_LINE - SCOOTER_LINE, yaw))
    for i in range(10):
        paints.append(paint(-9 + i * 2, sum(XWALK) / 2, 0.9, XWALK[1] - XWALK[0], yaw))

    head = {"group": GROUP[name], "yaw": round(yaw, 4), "pole": rot([11.5, -13.0], yaw), "head": rot([5.0, -13.0], yaw)}
    road = {"pts": R([[0, LEN], [0, 0]], yaw), "wl": HALF, "wr": HALF}
    return lines, lanes, paints, stop_lines, head, road


def rect(x0, z0, x1, z1):
    return [[x0, z0], [x1, z0], [x1, z1], [x0, z1]]


def main():
    m = {"name": "M0 測試路口", "lines": [], "lanes": [], "paints": [], "stop_lines": [], "roads": [],
         "junctions": [{"pos": [0, 0], "r": HALF * 1.42}], "buildings": [], "areas": []}
    heads = []
    for name in YAW:
        lines, lanes, paints, stops, head, road = arm(name)
        m["lines"] += lines
        m["lanes"] += lanes
        m["paints"] += paints
        m["stop_lines"] += stops
        m["roads"].append(road)
        heads.append(head)
    # 號誌時制（速限 50 以下黃燈 3 秒，設置規則）
    m["signals"] = [{"id": "J0", "icid": "", "offset": 0, "heads": heads, "cycle": [
        {"t": 25, "A": "G", "B": "R"}, {"t": 3, "A": "Y", "B": "R"}, {"t": 2, "A": "R", "B": "R"},
        {"t": 25, "A": "R", "B": "G"}, {"t": 3, "A": "R", "B": "Y"}, {"t": 2, "A": "R", "B": "R"}]}]
    for sx in (-1, 1):
        for sz in (-1, 1):
            x0, x1 = sorted((sx * HALF, sx * LEN))
            z0, z1 = sorted((sz * HALF, sz * LEN))
            m["areas"].append({"pts": rect(x0, z0, x1, z1), "h": 0.15, "color": "9e9991"})
            for i in range(4):
                for j in range(4):
                    cx, cz = sx * (26 + i * 30), sz * (26 + j * 30)
                    h = 12 + ((i * 7 + j * 13 + (sx + 2) * 5 + (sz + 2) * 3) % 9) * 5
                    m["buildings"].append({"pts": rect(cx - 10, cz - 10, cx + 10, cz + 10), "h": h})
    m["ground"] = [-300, -300, 300, 300]
    m["spawn"] = {"pos": [LANE * 1.5, 130.0], "yaw": 0.0}
    m["attribution"] = []
    out = Path(__file__).resolve().parent.parent / "maps" / "test_intersection.json"
    out.write_text(json.dumps(m, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"wrote {out} lines={len(m['lines'])} lanes={len(m['lanes'])} paints={len(m['paints'])}")


if __name__ == "__main__":
    main()
