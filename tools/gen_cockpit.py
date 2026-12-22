#!/usr/bin/env python3
"""自製轎車座艙模型 → assets/vehicles/cockpit/sedan.glb（需要 Blender 的 Python 模組 bpy 4.5）。

  python3 tools/gen_cockpit.py

座標與遊戲相同：+x 右、+y 上、-z 前，單位公尺，駕駛座在左。虛構車款，沒有車廠標誌。
Wheel、Column、MirrorL/R/In、ClusterScreen、CenterScreen 是獨立物件，原點在各自中心，由 cockpit.gd 依車種參數擺放。
"""
import math
from pathlib import Path

import bpy   # 要先載入 bpy 才找得到 bmesh
import bmesh
from mathutils import Euler, Matrix, Vector

OUT = Path(__file__).resolve().parent.parent / "assets/vehicles/cockpit/sedan.glb"
CX = 0.05          # 中控（螢幕、出風口、空調）中心，略偏駕駛
MATS = {           # 名稱: (顏色（線性）, 粗糙度, 金屬度)
    "Soft": ((0.022, 0.022, 0.024), 0.75, 0), "Panel": ((0.035, 0.035, 0.038), 0.6, 0),
    "Leather": ((0.03, 0.028, 0.027), 0.5, 0), "Gloss": ((0.004, 0.004, 0.005), 0.12, 0),
    "Trim": ((0.16, 0.165, 0.17), 0.35, 0.85), "Metal": ((0.55, 0.56, 0.58), 0.25, 1),
    "Dark": ((0.008, 0.008, 0.009), 0.85, 0), "Stitch": ((0.28, 0.27, 0.25), 0.8, 0),
    "Headliner": ((0.3, 0.29, 0.27), 0.95, 0), "Pillar": ((0.045, 0.045, 0.048), 0.8, 0),
    "Carpet": ((0.012, 0.012, 0.013), 1.0, 0), "Paint": ((0.42, 0.06, 0.032), 0.42, 0.0),
    "Screen": ((0.003, 0.004, 0.006), 0.08, 0),
}
parts = {}         # 物件名 -> [(bmesh, 材質)]
target = "Body"    # 目前加到哪個物件


def T(pos=(0, 0, 0), rot=(0, 0, 0)):
    return Matrix.Translation(pos) @ Euler(rot, "YXZ").to_matrix().to_4x4()


def add(bm, mat, xf=None):
    if xf is not None:
        bm.transform(xf)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    parts.setdefault(target, []).append((bm, mat))


def rbox(size, pos, mat, r=0.005, rot=(0, 0, 0), seg=2, base=Matrix()):
    """圓角方塊"""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bm.transform(Matrix.Diagonal((*size, 1)))
    r = min(r, min(size) * 0.49)
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=r, segments=seg, profile=0.5, affect="EDGES", clamp_overlap=True)
    add(bm, mat, base @ T(pos, rot))


def cyl(r0, r1, depth, pos, mat, axis="z", sides=28, bevel=0.0, base=Matrix(), rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r0, radius2=r1, depth=depth)
    if bevel:
        rims = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-6 and len(e.link_faces) == 2]
        bmesh.ops.bevel(bm, geom=rims, offset=bevel, segments=2, profile=0.5, affect="EDGES")
    turn = {"z": Matrix(), "y": Matrix.Rotation(-math.pi / 2, 4, "X"), "x": Matrix.Rotation(math.pi / 2, 4, "Y")}[axis]
    add(bm, mat, base @ T(pos, rot) @ turn)


def loft(rows, mat, closed=False, caps=False, base=Matrix()):
    """rows：每排同樣多個點，排與排之間補面；closed：每排首尾相接"""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    n = len(rows[0])
    for a, b in zip(vs, vs[1:]):
        for i in range(n if closed else n - 1):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if caps:
        bm.faces.new(vs[0])
        bm.faces.new(vs[-1])
    add(bm, mat, base)


def sweep(path, w, h, mat, up=(0, 1, 0), ring=False, sides=12, power=2.0, base=Matrix()):
    """橢圓（power=2）或圓角方形（power 大）截面沿路徑拉長；w、h 為半徑，可為路徑比例 0～1 的函數"""
    path = [Vector(p) for p in path]
    rows = []
    n = len(path)
    for i, p in enumerate(path):
        a = path[(i - 1) % n] if ring else path[max(i - 1, 0)]
        b = path[(i + 1) % n] if ring else path[min(i + 1, n - 1)]
        d = (b - a).normalized()
        side = d.cross(Vector(up)).normalized()
        top = side.cross(d)
        t = i / (n - 1)
        ww, hh = (w(t) if callable(w) else w), (h(t) if callable(h) else h)
        row = []
        for k in range(sides):
            c, s = math.cos(math.tau * k / sides), math.sin(math.tau * k / sides)
            row.append(p + side * ww * math.copysign(abs(c) ** (2 / power), c) + top * hh * math.copysign(abs(s) ** (2 / power), s))
        rows.append(row)
    if ring:
        rows.append(rows[0])
    loft(rows, mat, closed=True, caps=not ring, base=base)


def smooth_path(pts, n=8):
    """通過各點的平滑曲線（Catmull-Rom）"""
    p = [Vector(q) for q in pts]
    p = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    out = []
    for i in range(1, len(p) - 2):
        for k in range(n):
            t = k / n
            a, b, c, d = p[i - 1:i + 3]
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return out + [p[-2]]


def stitches(path, mat="Stitch", step=0.011, size=0.0011):
    """沿路徑的縫線"""
    path = [Vector(p) for p in path]
    left = 0.0
    for a, b in zip(path, path[1:]):
        d = b - a
        s = left
        while s < d.length:
            m = a + d * ((s + step * 0.3) / d.length)
            q = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
            bm = bmesh.new()
            bmesh.ops.create_cube(bm, size=1.0)
            add(bm, mat, Matrix.Translation(m) @ q @ Matrix.Diagonal((size * 1.6, size, step * 0.62, 1)))
            s += step
        left = s - d.length


# ---------- 儀表台 ----------
def dash_z(x):
    """儀表台兩端往前收，接到車門"""
    return -0.06 * abs(x / 0.82) ** 3


def dashboard():
    xs = [-0.83 + 1.66 * i / 56 for i in range(57)]

    def strip(profile, mat):
        loft([[(x, y, z + dash_z(x)) for z, y in profile] for x in xs], mat)
    strip([(-1.04, 0.862), (-0.9, 0.866), (-0.75, 0.869), (-0.62, 0.869), (-0.55, 0.864), (-0.515, 0.856), (-0.495, 0.844),
           (-0.487, 0.83), (-0.49, 0.819), (-0.5, 0.815)], "Soft")
    strip([(-0.5, 0.815), (-0.505, 0.812), (-0.507, 0.768), (-0.502, 0.764)], "Trim")
    strip([(-0.502, 0.764), (-0.492, 0.762), (-0.485, 0.754), (-0.486, 0.735), (-0.5, 0.69), (-0.54, 0.61), (-0.6, 0.54), (-0.72, 0.48),
           (-0.8, 0.47)], "Panel")
    stitches([(x, 0.8665, -0.548 + dash_z(x)) for x in xs])
    for x0, x1 in ((-0.8, -0.58), (0.35, 0.8)):   # 除霧出風口
        rbox((x1 - x0, 0.004, 0.03), ((x0 + x1) / 2, 0.8665, -0.93), "Dark", 0.0015)
    # 出風口
    for x in (CX - 0.077, CX + 0.077, -0.725, 0.725):
        vent(x, 0.79, -0.503 + dash_z(x))
    # 手套箱
    rbox((0.42, 0.15, 0.012), (0.48, 0.665, -0.503), "Panel", 0.012, (-0.33, 0, 0))
    rbox((0.07, 0.012, 0.006), (0.48, 0.715, -0.482), "Metal", 0.003, (-0.33, 0, 0))
    # 空調面板
    b = T((CX, 0.708, -0.478), (-0.28, 0, 0))
    rbox((0.29, 0.068, 0.014), (0, 0, 0), "Gloss", 0.009, base=b)
    for sx in (-1, 1):
        cyl(0.021, 0.021, 0.004, (sx * 0.112, 0, 0.009), "Metal", bevel=0.001, base=b)
        cyl(0.0185, 0.017, 0.022, (sx * 0.112, 0, 0.018), "Dark", bevel=0.002, base=b)
        cyl(0.0145, 0.0145, 0.002, (sx * 0.112, 0, 0.0295), "Metal", bevel=0.0007, base=b)
    for i in range(5):
        rbox((0.028, 0.017, 0.006), ((i - 2) * 0.0315, -0.018, 0.008), "Panel", 0.002, base=b)
        rbox((0.012, 0.0014, 0.001), ((i - 2) * 0.0315, -0.018, 0.0113), "Stitch", 0.0004, base=b, seg=1)
    rbox((0.15, 0.022, 0.002), (0, 0.012, 0.0072), "Screen", 0.001, base=b)
    # 儀表罩
    hood = [(-0.566, 0.2, 0.119), (-0.562, 0.205, 0.124), (-0.568, 0.209, 0.128), (-0.6, 0.21, 0.127), (-0.66, 0.2, 0.108), (-0.74, 0.18, 0.066), (-0.83, 0.15, 0.012)]

    def arch(z, a, h, y0=0.858):
        n = 28
        row = []
        for k in range(n + 1):
            c, s = math.cos(math.pi * k / n), math.sin(math.pi * k / n)
            row.append((-0.35 + a * math.copysign(abs(c) ** 0.5, c), y0 + h * abs(s) ** 0.5, z))
        return row
    loft([arch(*h) for h in hood], "Soft")
    loft([arch(*h) for h in ((-0.566, 0.2, 0.119), (-0.6, 0.194, 0.114), (-0.645, 0.19, 0.11))], "Dark")
    loft([[(-0.35, 0.86, -0.643)] * 29, arch(-0.645, 0.19, 0.11)], "Dark")
    stitches([Vector(p) + Vector((0, 0.0008, 0)) for p in arch(-0.585, 0.2097, 0.1275)[4:-4]])
    rbox((0.4, 0.006, 0.08), (-0.35, 0.863, -0.6), "Dark", 0.002)
    # 中控螢幕支座
    rbox((0.14, 0.05, 0.05), (CX, 0.875, -0.575), "Soft", 0.012)


def vent(x, y, z):
    b = T((x, y, z))
    w, h = 0.138, 0.042
    rbox((w, h, 0.01), (0, 0, -0.004), "Dark", 0.004, base=b)
    for sy in (-1, 1):
        rbox((w + 0.006, 0.004, 0.011), (0, sy * h / 2, 0.004), "Metal", 0.0016, base=b)
    for sx in (-1, 1):
        rbox((0.004, h + 0.004, 0.011), (sx * (w / 2 + 0.001), 0, 0.004), "Metal", 0.0016, base=b)
    for i in range(3):
        rbox((w - 0.008, 0.0035, 0.012), (0, (i - 1) * 0.0105, 0.003), "Panel", 0.0012, (0.35, 0, 0), base=b)
    rbox((0.012, 0.012, 0.01), (0, 0, 0.008), "Metal", 0.003, base=b)


def screens():
    global target
    target = "ClusterScreen"
    rbox((0.372, 0.108, 0.008), (0, 0, -0.004), "Gloss", 0.012)
    target = "CenterScreen"
    rbox((0.3, 0.138, 0.014), (0, 0, -0.008), "Trim", 0.0068)
    rbox((0.294, 0.132, 0.004), (0, 0, -0.0005), "Gloss", 0.0019)
    target = "Body"


# ---------- 中央鞍座 ----------
def console():
    top = smooth_path([(0, 0.685, -0.52), (0, 0.65, -0.44), (0, 0.61, -0.33), (0, 0.6, -0.2), (0, 0.6, 0.1), (0, 0.6, 0.5)], 6)
    rows = []
    for p in top:
        rows.append([(sx * w, p.y + dy, p.z) for sx, w, dy in ((-1, 0.135, -0.3), (-1, 0.13, -0.05), (-1, 0.125, -0.014), (-1, 0.114, -0.002), (-1, 0.1, 0),
                     (1, 0.1, 0), (1, 0.114, -0.002), (1, 0.125, -0.014), (1, 0.13, -0.05), (1, 0.135, -0.3))])
    loft(rows, "Panel")
    for sx in (-1, 1):
        sweep([Vector((sx * 0.115, p.y + 0.0005, p.z)) for p in top], 0.003, 0.003, "Metal", sides=8)
    rbox((0.19, 0.008, 0.36), (0, 0.601, -0.06), "Gloss", 0.0035)
    # 排檔
    cyl(0.034, 0.034, 0.006, (-0.03, 0.607, -0.15), "Metal", "y", bevel=0.002)
    cyl(0.028, 0.012, 0.05, (-0.03, 0.632, -0.15), "Leather", "y")
    cyl(0.007, 0.007, 0.05, (-0.03, 0.665, -0.152), "Metal", "y", 16)
    sweep([(-0.03, 0.675 + 0.062 * t / 8, -0.155 - 0.006 * t / 8) for t in range(9)],
          lambda t: 0.012 + 0.011 * math.sin(math.pi * min(t * 1.05, 1)) ** 0.6, lambda t: 0.014 + 0.014 * math.sin(math.pi * min(t * 1.05, 1)) ** 0.6,
          "Leather", up=(0, 0, 1), sides=20)
    rbox((0.022, 0.005, 0.028), (-0.03, 0.735, -0.161), "Metal", 0.002)
    for i in range(4):
        rbox((0.034, 0.006, 0.017), (0.045, 0.607, -0.2 + i * 0.026), "Panel", 0.002)
    # 杯架
    for sx in (-1, 1):
        cyl(0.04, 0.04, 0.003, (sx * 0.045, 0.6062, 0.045), "Metal", "y", 32, 0.001)
        cyl(0.036, 0.036, 0.003, (sx * 0.045, 0.6068, 0.045), "Dark", "y", 32)
    # 扶手
    rbox((0.2, 0.075, 0.3), (0, 0.645, 0.3), "Leather", 0.026, seg=5)
    for sx in (-1, 1):
        stitches([(sx * 0.07, 0.6828, 0.18), (sx * 0.07, 0.6828, 0.42)])


# ---------- 車門、柱子、車頂 ----------
def door(sx):
    zs = [-1.0 + 2.35 * i / 30 for i in range(31)]

    def strip(profile, mat):
        loft([[(sx * x, y, z) for x, y in profile] for z in zs], mat)
    strip([(0.91, 0.874), (0.89, 0.886), (0.86, 0.89), (0.83, 0.886), (0.812, 0.872), (0.806, 0.85), (0.812, 0.815), (0.822, 0.798)], "Soft")
    strip([(0.822, 0.798), (0.827, 0.795), (0.828, 0.772), (0.822, 0.768)], "Trim")
    strip([(0.822, 0.768), (0.815, 0.76), (0.818, 0.7), (0.835, 0.62), (0.838, 0.45), (0.82, 0.34)], "Panel")
    stitches([(sx * 0.8135, 0.8745, z) for z in zs[1:-6]])
    # 扶手與皮革飾板
    sweep(smooth_path([(sx * 0.815, 0.72, -0.5), (sx * 0.79, 0.7, -0.36), (sx * 0.78, 0.688, -0.1), (sx * 0.78, 0.688, 0.22), (sx * 0.81, 0.69, 0.36)]),
          lambda t: 0.018 + 0.03 * math.sin(math.pi * t) ** 0.5, 0.026, "Leather", sides=16, power=3.2)
    rbox((0.014, 0.075, 0.62), (sx * 0.818, 0.738, -0.06), "Leather", 0.006)
    for i in range(2):   # 電動窗開關
        rbox((0.018, 0.008, 0.026), (sx * 0.772, 0.716, -0.27 + i * 0.036), "Gloss", 0.003, (0.15, 0, 0))
        rbox((0.018, 0.008, 0.026), (sx * 0.797, 0.716, -0.27 + i * 0.036), "Gloss", 0.003, (0.15, 0, 0))
    sweep(smooth_path([(sx * 0.82, 0.783, -0.43), (sx * 0.8, 0.783, -0.41), (sx * 0.797, 0.783, -0.35), (sx * 0.8, 0.783, -0.3), (sx * 0.82, 0.783, -0.28)], 5),
          0.005, 0.008, "Metal", sides=10)   # 門把
    cyl(0.085, 0.085, 0.006, (sx * 0.834, 0.5, -0.5), "Trim", "x", 36, 0.002)   # 喇叭
    cyl(0.077, 0.077, 0.008, (sx * 0.833, 0.5, -0.5), "Dark", "x", 36, 0.002)


def frame():
    for sx in (-1, 1):
        door(sx)
        # A 柱接車頂側梁：比真車細，不擋行人與機車
        path = smooth_path([(sx * 0.875, 0.87, -1.03), (sx * 0.8, 1.17, -0.73), (sx * 0.735, 1.44, -0.29), (sx * 0.705, 1.53, -0.06), (sx * 0.7, 1.545, 0.3), (sx * 0.71, 1.53, 1.0)], 8)
        sweep(path, 0.019, 0.032, "Pillar", sides=14, power=2.6)
        sweep([(sx * 0.845, 0.87, 0.52), (sx * 0.8, 1.15, 0.52), (sx * 0.72, 1.53, 0.54)], 0.055, 0.025, "Pillar", up=(sx, 0, 0), power=3)
        sweep([(sx * 0.71, 1.53, 1.0), (sx * 0.78, 1.2, 1.2), (sx * 0.84, 0.87, 1.42)], 0.05, 0.03, "Pillar", power=3)
        # 遮陽板
        rbox((0.34, 0.014, 0.13), (sx * 0.35, 1.523, 0.0), "Headliner", 0.006, (0.1, 0, 0))
        # 頂篷把手
        sweep(smooth_path([(sx * 0.68, 1.525, 0.2), (sx * 0.655, 1.495, 0.23), (sx * 0.655, 1.495, 0.37), (sx * 0.68, 1.525, 0.4)], 5), 0.008, 0.008, "Headliner")
    sweep(smooth_path([(-0.72, 1.515, -0.1), (-0.4, 1.532, -0.145), (0, 1.538, -0.158), (0.4, 1.532, -0.145), (0.72, 1.515, -0.1)], 6), 0.02, 0.014, "Pillar", power=3)
    loft([[(x, 1.548 - 0.03 * (x / 0.7) ** 2 + 0.012 * math.sin(math.pi * k / 10), -0.16 + 1.2 * k / 10) for x in [-0.7 + 1.4 * i / 16 for i in range(17)]]
          for k in range(11)], "Headliner")
    rbox((1.42, 0.05, 0.05), (0, 1.52, 1.0), "Pillar", 0.015)
    rbox((0.12, 0.022, 0.1), (0, 1.532, -0.04), "Headliner", 0.009)      # 車頂燈座
    rbox((0.06, 0.006, 0.03), (0, 1.52, -0.04), "Gloss", 0.002)
    rbox((1.62, 0.02, 2.3), (0, 0.33, 0.15), "Carpet", 0.005)
    rbox((1.62, 0.5, 0.02), (0, 0.6, -0.82), "Carpet", 0.005)
    rbox((1.5, 0.03, 0.3), (0, 0.88, 1.38), "Soft", 0.01)                # 後置物板
    # 擋風玻璃下緣的黑色飾板與雨刷
    rbox((1.62, 0.012, 0.16), (0, 0.858, -1.09), "Dark", 0.005)
    for x in (-0.62, 0.05):
        sweep([(x, 0.872, -1.1), (x + 0.3, 0.874, -1.075), (x + 0.58, 0.874, -1.07)], 0.007, 0.005, "Dark", sides=8)


def hood():
    """引擎蓋與葉子板：從駕駛座看得到的車頭"""
    height = lambda t: 0.862 - 0.03 * t - 0.17 * t ** 5
    rows = []
    for i in range(25):
        t = i / 24
        z = -1.12 - 1.05 * t
        h = height(t)
        w = 0.9 - 0.12 * t ** 4
        row = []
        for k in range(-24, 25):
            u = abs(k) / 24
            y = h + 0.012 * math.exp(-((u - 0.74) / 0.09) ** 2) - 0.008 * u ** 2 - 0.13 * max(0, (u - 0.86) / 0.14) ** 2.4
            row.append((math.copysign(u, k) * w, y, z))
        rows.append(row)
    loft(rows, "Paint")
    for sx in (-1, 1):   # 引擎蓋與葉子板的接縫
        sweep([(sx * (0.52 - 0.05 * i / 18), height(0.75 * i / 18) - 0.0025, -1.12 - 1.05 * 0.75 * i / 18) for i in range(19)], 0.002, 0.0012, "Dark", sides=6)


# ---------- 座椅、踏板 ----------
def seats():
    for sx in (-1, 1):
        x = sx * 0.36
        rbox((0.34, 0.13, 0.5), (x, 0.5, 0.33), "Leather", 0.045, seg=5)
        for s in (-1, 1):
            rbox((0.1, 0.17, 0.48), (x + s * 0.2, 0.515, 0.34), "Leather", 0.045, (0, 0, s * 0.18), seg=5)
            rbox((0.1, 0.5, 0.13), (x + s * 0.19, 0.84, 0.64), "Leather", 0.045, (0.2, 0, 0), seg=5)
            cyl(0.006, 0.006, 0.12, (x + s * 0.05, 1.14, 0.735), "Metal", "y", 10)
            stitches([(x + s * 0.13, 0.567, 0.12), (x + s * 0.13, 0.567, 0.52)])
        rbox((0.33, 0.58, 0.12), (x, 0.84, 0.67), "Leather", 0.045, (0.2, 0, 0), seg=5)
        rbox((0.26, 0.17, 0.09), (x, 1.22, 0.74), "Leather", 0.04, (0.12, 0, 0), seg=5)
        rbox((0.6, 0.15, 0.5), (x, 0.5, 1.1), "Leather", 0.05, seg=4)
        rbox((0.6, 0.5, 0.12), (x, 0.76, 1.36), "Leather", 0.05, (0.25, 0, 0), seg=4)
    for x, w, h in ((-0.42, 0.07, 0.055), (-0.28, 0.045, 0.1)):
        rbox((w, h, 0.012), (x, 0.43, -0.66), "Metal", 0.005, (-0.6, 0, 0))
        for i in range(4):
            rbox((w * 0.8, 0.004, 0.004), (x, 0.415 + i * h * 0.2, -0.65 - i * h * 0.13), "Dark", 0.0015, (-0.6, 0, 0))
        cyl(0.007, 0.007, 0.2, (x, 0.52, -0.71), "Dark", "y", 10, rot=(-0.3, 0, 0))


# ---------- 方向盤（盤面在 xy 平面，朝 +z）----------
def steering():
    global target
    target = "Wheel"
    n = 72
    R = 0.1555

    def rim(a, r=R):
        x, y = r * math.cos(a), r * math.sin(a)
        flat = -0.138 * r / R
        return Vector((x, y if y > flat else flat + (y - flat) * 0.25, 0))   # 底部略平
    grip = lambda t: 1 + 0.16 * sum(math.exp(-((((t * 360 - c + 180) % 360 - 180) / 17) ** 2)) for c in (28, 152))
    sweep([rim(math.tau * i / n) for i in range(n)], lambda t: 0.0135 * grip(t), lambda t: 0.0155 * grip(t), "Leather", up=(0, 0, 1), ring=True, sides=18)
    stitches([rim(math.tau * i / n, R - 0.0137) + Vector((0, 0, 0.002)) for i in range(n + 1)], step=0.007)
    # 中央氣囊蓋：略微鼓起的圓角方形
    rows = []
    for s, z in ((1.0, -0.03), (1.0, -0.004), (0.97, 0.004), (0.88, 0.0095), (0.6, 0.014), (0.3, 0.0155), (0.02, 0.016)):
        row = []
        for k in range(40):
            c, q = math.cos(math.tau * k / 40), math.sin(math.tau * k / 40)
            y = 0.049 * math.copysign(abs(q) ** 0.62, q)
            row.append((0.062 * math.copysign(abs(c) ** 0.62, c) * s * (1 + 1.6 * y), y * s, z))
        rows.append(row)
    loft(rows, "Soft", closed=True, caps=True)
    sweep([(p[0] * 1.02, p[1] * 1.02, 0.001) for p in rows[0]], 0.0018, 0.0018, "Metal", up=(0, 0, 1), ring=True, sides=8)
    cyl(0.013, 0.013, 0.003, (0, 0, 0.0165), "Metal", bevel=0.001)           # 沒有車廠標誌，只放素面圓牌
    cyl(0.0112, 0.0112, 0.003, (0, 0, 0.0172), "Gloss", bevel=0.0008)
    for sx in (-1, 1):
        sweep([(sx * 0.055, 0.004, -0.006), (sx * 0.1, 0.008, -0.004), (sx * 0.146, 0.012, -0.002)], 0.01,
              lambda t: 0.026 - 0.007 * t, "Panel", up=(0, 1, 0), power=4, sides=20)
        sweep([(sx * 0.066, -0.027, 0.004), (sx * 0.1, -0.017, 0.006), (sx * 0.143, -0.008, 0.007)], 0.002, 0.003, "Metal", sides=8)
        rbox((0.044, 0.033, 0.006), (sx * 0.095, 0.008, 0.006), "Gloss", 0.0028, (0, 0, sx * 0.08))
        for i, (dx, dy) in enumerate(((-0.013, 0.008), (0.013, 0.008), (-0.013, -0.008), (0.013, -0.008))):
            rbox((0.017, 0.0105, 0.004), (sx * 0.095 + dx, 0.008 + dy, 0.0095), "Panel", 0.0016)
            rbox((0.006, 0.0012, 0.001), (sx * 0.095 + dx, 0.008 + dy, 0.0118), "Stitch", 0.0004, seg=1)
        rbox((0.022, 0.062, 0.004), (sx * 0.117, 0.03, -0.03), "Metal", 0.0018, (0, 0, -sx * 0.25))   # 換檔撥片
        sweep([(sx * 0.02, -0.045, -0.006), (sx * 0.026, -0.09, -0.004), (sx * 0.03, -0.138, -0.002)], 0.006, 0.006, "Trim", up=(0, 0, 1), sides=12)
    target = "Column"
    sweep([(0, 0, -0.03), (0, -0.002, -0.08), (0, -0.01, -0.2), (0, -0.015, -0.32)], lambda t: 0.052 + 0.012 * t, 0.048, "Panel", power=3.4, sides=24)
    for sx in (-1, 1):
        sweep(smooth_path([(sx * 0.045, 0.01, -0.07), (sx * 0.1, 0.018, -0.066), (sx * 0.165, 0.03, -0.055)], 5), lambda t: 0.006 + 0.003 * t, lambda t: 0.005 + 0.004 * t, "Panel", sides=12)
        sweep([(sx * 0.15, 0.0275, -0.058), (sx * 0.156, 0.0285, -0.057)], 0.0095, 0.0098, "Metal", sides=14)
    target = "Body"


# ---------- 後照鏡外殼（鏡面在原點、朝 +z）----------
def mirrors():
    global target
    target = "MirrorIn"
    rbox((0.194, 0.066, 0.026), (0, 0, -0.0145), "Gloss", 0.0125, seg=5)
    cyl(0.011, 0.011, 0.03, (0, 0.012, -0.04), "Dark", bevel=0.003)
    sweep([(0, 0.012, -0.05), (0.0, 0.045, -0.03), (0.0, 0.092, 0.04)], 0.009, 0.007, "Dark")
    for name, sx in (("MirrorL", -1), ("MirrorR", 1)):
        target = name
        rows = []
        for z, s, dx in ((0.004, 0.97, 0), (0.006, 1.0, 0), (0.0, 1.03, 0), (-0.03, 1.03, 0.002), (-0.06, 0.93, 0.006), (-0.085, 0.68, 0.012), (-0.096, 0.3, 0.016), (-0.098, 0.02, 0.016)):
            row = []
            for k in range(36):
                c, q = math.cos(math.tau * k / 36), math.sin(math.tau * k / 36)
                row.append((-sx * dx + 0.116 * s * math.copysign(abs(c) ** 0.45, c), 0.074 * s * math.copysign(abs(q) ** 0.45, q), z))
            rows.append(row)
        loft(rows, "Paint", closed=True)
        rbox((0.222, 0.142, 0.012), (0, 0, -0.0075), "Dark", 0.005)
        sweep([(-sx * 0.06, -0.055, -0.04), (-sx * 0.11, -0.085, -0.045), (-sx * 0.17, -0.1, -0.05)], 0.03, 0.013, "Dark", power=3)
    target = "Body"


def export():
    mats = {}
    for name, (rgb, rough, metal) in MATS.items():
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*rgb, 1)
        b.inputs["Roughness"].default_value = rough
        b.inputs["Metallic"].default_value = metal
        mats[name] = m
    total = 0
    for name, items in parts.items():
        out = bmesh.new()
        used = sorted({m for _, m in items})
        for bm, m in items:
            for f in bm.faces:
                f.material_index = used.index(m)
                f.smooth = True
            tmp = bpy.data.meshes.new("t")
            bm.to_mesh(tmp)
            out.from_mesh(tmp)
            bpy.data.meshes.remove(tmp)
        out.transform(Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))   # 遊戲座標 → Blender，匯出時會轉回來
        mesh = bpy.data.meshes.new(name)
        out.to_mesh(mesh)
        for m in used:
            mesh.materials.append(mats[m])
        mesh.set_sharp_from_angle(angle=math.radians(42))
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        print(f"{name}: {len(mesh.loop_triangles)} 三角形、{len(used)} 種材質")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB", export_yup=True)
    print(f"共 {total} 三角形，{OUT.stat().st_size // 1024} KB")


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    dashboard()
    screens()
    console()
    frame()
    hood()
    seats()
    steering()
    mirrors()
    export()
