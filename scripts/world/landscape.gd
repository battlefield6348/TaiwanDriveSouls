class_name Landscape
## 大地圖市區以外的場景：高架橋（橋面、護欄、橋墩）、山區地形與樹、農田、鄉間與山路的路旁設施。

const CONCRETE := Color(0.66, 0.66, 0.64)
const GRASS := Color(0.36, 0.47, 0.25)
const ROCK := Color(0.42, 0.37, 0.31)
const STEEL := Color(0.72, 0.75, 0.78)
const WATER := Color(0.25, 0.33, 0.33)
const FIELDS := [Color(0.38, 0.56, 0.22), Color(0.68, 0.62, 0.28), Color(0.29, 0.48, 0.26), Color(0.45, 0.36, 0.24), Color(0.36, 0.47, 0.44)]
const RIVER := Color(0.2, 0.36, 0.38)
const BANK := 6.0          # 平地河道護岸的水平寬度（與 gen_river.py 相同）
const DECK_T := 1.2        # 橋面（含箱梁）厚度
const RAIL_H := 0.95       # 國道水泥護欄高度
const SOLID_BELOW := 6.0   # 橋面低於這個高度時下方是實心擋土牆（與 gen_highway.py 的 SIDE_OPEN 相同）


## shared：畫進呼叫端的網格（由它送出）；不給就自己建、自己送出
static func build(root: Node3D, data: Dictionary, progress: Callable, shared: TiledMesh = null) -> void:
	var tiles := shared if shared else TiledMesh.new()   # 全部用頂點色，合成同一種材質
	var walls := PackedVector3Array()
	for b in data.get("barriers", []):
		_barrier(tiles, walls, b.pts)
	for d in data.get("decks", []):
		_deck(tiles, d)
	for p in data.get("piers", []):
		_pier(tiles, walls, p)
	await progress.call("建置房屋與地景", 6, 0.6)
	for c in data.curbs:
		match c.get("kind", ""):
			"ditch": _ditch(tiles, Geom.to_pts(c.pts))
			"rail": _guardrail(tiles, c.pts)
			"rock": _rock(tiles, c.pts, c.up)
			"parapet": _extrude(tiles, _line3(c.pts), [[0.1, -0.02], [0.1, RAIL_H], [0.4, RAIL_H], [0.4, -DECK_T]], CONCRETE)
	await progress.call("建置房屋與地景", 6, 0.7)
	for b in data.get("bridges", []):
		_bridge(tiles, b)
	var water := TiledMesh.new()
	for r in data.get("river", []):
		_river(tiles, water, r, data.river.filter(func(o): return not is_same(o, r)))
	await progress.call("建置房屋與地景", 6, 0.75)
	for f in data.get("fields", []):
		_field(tiles, f)
	await progress.call("建置房屋與地景", 6, 0.8)
	for t in data.get("terrains", [data.terrain] if data.has("terrain") else []):   # 每個山區一張地形網格
		_terrain(tiles, walls, t)
	await progress.call("建置房屋與地景", 6, 0.85)
	if not shared:
		var mat := MeshUtil.vertex_color_mat()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		tiles.commit(root, mat, true)
	var wet := StandardMaterial3D.new()
	wet.albedo_color = RIVER
	wet.roughness = 0.12
	wet.cull_mode = BaseMaterial3D.CULL_DISABLED
	water.commit(root, wet)
	await progress.call("建置房屋與地景", 6, 0.95)
	var trees := {}
	for t in data.get("trees", []):
		var h := absf(sin(t[0] * 12.9898 + t[1] * 78.233))
		MapBuilder._put(trees, Vector2(t[0], t[1]), Transform3D(Basis(Vector3.UP, h * TAU).scaled(Vector3.ONE * (1.1 + h * 0.9)), Vector3(t[0], t[2], t[1])))
		if t[2] == 0.0:   # 山坡上的樹開不到
			MapBuilder._post(walls, Vector2(t[0], t[1]))
	add_walls(root, walls)
	MapBuilder._multimesh(root, trees, MapBuilder._tree_mesh())


static func add_walls(root: Node3D, faces: PackedVector3Array) -> void:
	if faces.is_empty():
		return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	var body := StaticBody3D.new()
	body.add_child(cs)
	root.add_child(body)


static func _v3(p: Array, up := 0.0) -> Vector3:
	return Vector3(p[0], (p[2] if p.size() > 2 else 0.0) + up, p[1])


static func _quad(tiles: TiledMesh, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	var st := tiles.at(Vector2(a.x, a.z))
	var n := (b - a).cross(c - a)
	if n.length_squared() < 0.000001:
		n = (c - a).cross(d - a)
	st.set_color(color)
	MeshUtil.add_quad(st, a, b, c, d, n.normalized())   # 材質畫雙面，法向量要跟頂點繞向一致，背面才會自動翻對


## 沿多段線擠出斷面 [[往右距離, 高度], ...]
static func _extrude(tiles: TiledMesh, line: PackedVector3Array, section: Array, color: Color) -> void:
	var flat := PackedVector2Array()
	for p in line:
		flat.append(Vector2(p.x, p.z))
	var sides := []
	for s in section:
		var off := MapBuilder._offset(flat, s[0])
		var row := PackedVector3Array()
		for i in line.size():
			row.append(Vector3(off[i].x, line[i].y + s[1], off[i].y))
		sides.append(row)
	for k in section.size() - 1:
		for i in line.size() - 1:
			_quad(tiles, sides[k][i], sides[k][i + 1], sides[k + 1][i + 1], sides[k + 1][i], color)


static func _line3(pts: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in pts:
		out.append(_v3(p))
	return out


static func _wall(walls: PackedVector3Array, a: Vector3, b: Vector3, down: float, up: float) -> void:
	var lo := Vector3.UP * down
	var hi := Vector3.UP * up
	walls.append_array([a + lo, b + lo, b + hi, a + lo, b + hi, a + hi])


## 國道水泥護欄；碰撞牆在低處一路到地面，平面道路的車才不會開進匝道下方
static func _barrier(tiles: TiledMesh, walls: PackedVector3Array, pts: Array) -> void:
	var line := _line3(pts)
	_extrude(tiles, line, [[-0.25, 0.0], [-0.1, RAIL_H], [0.1, RAIL_H], [0.25, 0.0]], CONCRETE)
	for i in line.size() - 1:
		var low := minf(line[i].y, line[i + 1].y)
		_wall(walls, line[i], line[i + 1], -low if low < SOLID_BELOW else -0.5, MapBuilder.WALL_H)


## 橋身：兩側面與底面（路面由 MapBuilder 鋪柏油）；低處改成落地的擋土牆
static func _deck(tiles: TiledMesh, d: Dictionary) -> void:
	var line := _line3(d.pts)
	var flat := Geom.to_pts(d.pts)
	var l := MapBuilder._offset(flat, -d.wl)
	var r := MapBuilder._offset(flat, d.wr)
	for i in line.size() - 1:
		var y0 := line[i].y - 0.02
		var y1 := line[i + 1].y - 0.02
		var solid := minf(y0, y1) < SOLID_BELOW
		var b0 := 0.0 if solid else y0 - DECK_T
		var b1 := 0.0 if solid else y1 - DECK_T
		for e in [l, r]:
			_quad(tiles, Vector3(e[i].x, b0, e[i].y), Vector3(e[i + 1].x, b1, e[i + 1].y),
				Vector3(e[i + 1].x, y1, e[i + 1].y), Vector3(e[i].x, y0, e[i].y), CONCRETE.darkened(0.12))
		if not solid:
			_quad(tiles, Vector3(l[i].x, b0, l[i].y), Vector3(r[i].x, b0, r[i].y),
				Vector3(r[i + 1].x, b1, r[i + 1].y), Vector3(l[i + 1].x, b1, l[i + 1].y), CONCRETE.darkened(0.4))


## 跨河的橋：橋面板（人行道、路面下方）、兩側面與底面。路面由 MapBuilder 鋪柏油
static func _bridge(tiles: TiledMesh, b: Dictionary) -> void:
	var line := _line3(b.pts)
	var flat := Geom.to_pts(b.pts)
	var l := MapBuilder._offset(flat, -b.wl)
	var r := MapBuilder._offset(flat, b.wr)
	for i in line.size() - 1:
		var q := []
		for y in [-0.02, -DECK_T]:
			for e in [[l, i], [r, i], [r, i + 1], [l, i + 1]]:
				q.append(Vector3(e[0][e[1]].x, line[e[1]].y + y, e[0][e[1]].y))
		_quad(tiles, q[0], q[1], q[2], q[3], CONCRETE.darkened(0.25))
		_quad(tiles, q[4], q[5], q[6], q[7], CONCRETE.darkened(0.4))
		_quad(tiles, q[0], q[3], q[7], q[4], CONCRETE.darkened(0.12))
		_quad(tiles, q[1], q[2], q[6], q[5], CONCRETE.darkened(0.12))


## 河面；平地河段另外畫兩側的護岸。山區的溪谷由地形切出來，水面稍寬才不會與谷底留縫
## others：其他河；護岸落在它們水面上的那幾段不畫（匯流口）。第一點是上游，立一面牆收尾
static func _river(tiles: TiledMesh, water: TiledMesh, r: Dictionary, others: Array) -> void:
	var mouths := others.map(func(o): return [Geom.to_pts(o.pts), float(o.w[0])])
	var line := _line3(r.pts)
	var flat := Geom.to_pts(r.pts)
	var unit := MapBuilder._offset(flat, 1.0)
	for i in line.size() - 1:
		var n0 := unit[i] - flat[i]
		var n1 := unit[i + 1] - flat[i + 1]
		var at := func(k: int, off: float, y: float) -> Vector3:
			var p: Vector2 = flat[i + k] + (n1 if k else n0) * off
			return Vector3(p.x, y, p.y)
		var w0: float = r.w[i] + 2.0
		var w1: float = r.w[i + 1] + 2.0
		MeshUtil.add_slope_quad(water.at(flat[i]), at.call(0, -w0, line[i].y), at.call(0, w0, line[i].y), at.call(1, w1, line[i + 1].y), at.call(1, -w1, line[i + 1].y))
		if i == 0:
			var half: float = r.w[0] + BANK
			_quad(tiles, at.call(0, -half, 0.0), at.call(0, half, 0.0), at.call(0, half, line[0].y - 0.8), at.call(0, -half, line[0].y - 0.8), CONCRETE.darkened(0.2))
		for side in [-1.0, 1.0]:
			var mid: Vector2 = (flat[i] + n0 * side * (r.w[i] + BANK / 2) + flat[i + 1] + n1 * side * (r.w[i + 1] + BANK / 2)) / 2
			if mouths.any(func(o): return Geom.dist_to_polyline(o[0], mid) < o[1]):
				continue
			_quad(tiles, at.call(0, side * (r.w[i] + BANK), 0.0), at.call(1, side * (r.w[i + 1] + BANK), 0.0),
				at.call(1, side * r.w[i + 1], line[i + 1].y - 0.8), at.call(0, side * r.w[i], line[i].y - 0.8), CONCRETE.darkened(0.2))


static func _pier(tiles: TiledMesh, walls: PackedVector3Array, p: Dictionary) -> void:
	var pos := Vector2(p.pos[0], p.pos[1])
	var top: float = p.pos[2] - DECK_T
	var base: float = p.get("base", 0.0)   # 立在河裡的橋墩往下延伸到河床
	var basis := Basis(Vector3.UP, atan2(-p.dir[0], -p.dir[1]))
	var st := tiles.at(pos)
	st.set_color(CONCRETE.darkened(0.08))
	MeshUtil.add_box(st, Vector3(2.0, top - base, 1.6), Transform3D(basis, Vector3(pos.x, (top + base) / 2, pos.y)))
	if p.w > 4.0:   # 主線的 T 形帽梁
		MeshUtil.add_box(st, Vector3(p.w, 1.0, 1.8), Transform3D(basis, Vector3(pos.x, top - 0.5, pos.y)))
	var c := [Vector3(-1, 0, -0.8), Vector3(1, 0, -0.8), Vector3(1, 0, 0.8), Vector3(-1, 0, 0.8)]
	for i in 4:
		_wall(walls, basis * c[i] + Vector3(pos.x, 0, pos.y), basis * c[(i + 1) % 4] + Vector3(pos.x, 0, pos.y), 0.0, 3.0)


## 鄉間小路旁的水溝：矮溝壁夾著一條水面
static func _ditch(tiles: TiledMesh, pts: PackedVector2Array) -> void:
	var line := PackedVector3Array()
	for p in MapBuilder._densify(pts):
		line.append(Vector3(p.x, 0, p.y))
	_extrude(tiles, line, [[0.0, 0.0], [0.0, 0.1], [0.18, 0.1], [0.18, 0.03]], CONCRETE)
	_extrude(tiles, line, [[0.18, 0.035], [0.75, 0.035]], WATER)
	_extrude(tiles, line, [[0.75, 0.03], [0.75, 0.1], [0.93, 0.1], [0.93, 0.0]], CONCRETE)


## 山路外側的鋼板護欄
static func _guardrail(tiles: TiledMesh, pts: Array) -> void:
	var line := _line3(pts)
	_extrude(tiles, line, [[0.15, 0.42], [0.08, 0.5], [0.15, 0.58], [0.08, 0.66], [0.15, 0.74]], STEEL)
	_extrude(tiles, line, [[0.0, -0.02], [2.5, -0.3]], GRASS.darkened(0.1))   # 路肩，遮住路面與地形的落差
	for i in range(0, line.size() - 1):
		var d := (line[i + 1] - line[i]).normalized()
		var post := (line[i] + line[i + 1]) / 2 + Vector3(-d.z, 0, d.x) * 0.22
		var st := tiles.at(Vector2(post.x, post.z))
		st.set_color(STEEL.darkened(0.3))
		MeshUtil.add_box(st, Vector3(0.12, 0.9, 0.12), Transform3D(Basis(), post + Vector3.UP * 0.3))


## 山路內側的山壁：高低起伏的岩面，不高過旁邊的山（up：山比路面高多少），背面落到地形裡
static func _rock(tiles: TiledMesh, pts: Array, up: Array) -> void:
	var line := _line3(pts)
	var flat := Geom.to_pts(pts)
	var foot := MapBuilder._offset(flat, 0.35)
	var mid := MapBuilder._offset(flat, 0.9)
	var top := MapBuilder._offset(flat, 2.2)
	var back := MapBuilder._offset(flat, 9.0)
	var heel := MapBuilder._offset(flat, 14.0)
	var n := line.size()
	for i in n - 1:
		var rows := []
		for k in [i, i + 1]:
			# 兩端降到地面，與護欄段銜接；位置決定的亂數，每次載入一樣
			var rough := absf(sin(flat[k].x * 0.71 + flat[k].y * 1.13))
			var h := 0.3 if k == 0 or k == n - 1 else minf(3.0 + rough * 2.2, up[k])
			var y := line[k].y
			rows.append([Vector3(foot[k].x, y - 0.3, foot[k].y), Vector3(mid[k].x, y + h * 0.55, mid[k].y),
				Vector3(top[k].x, y + h, top[k].y), Vector3(back[k].x, y + h * 0.7, back[k].y), Vector3(heel[k].x, y - 2.0, heel[k].y)])
		for j in 4:
			var shade := ROCK if j < 2 else GRASS.darkened(0.1)
			_quad(tiles, rows[0][j], rows[1][j], rows[1][j + 1], rows[0][j + 1], shade.darkened(0.1 * absf(sin(flat[i].x * 3.1 + j))))


static func _field(tiles: TiledMesh, f: Dictionary) -> void:
	var p := Geom.to_pts(f.pts)
	var st := tiles.at((p[0] + p[2]) / 2)
	st.set_color(FIELDS[int(f.c)])
	MeshUtil.add_ground_quad(st, p[0], p[1], p[2], p[3], 0.0)


## 山腳（高度跨過 0.6m 的坡面）有碰撞，車子不會從田裡開進山的底下
static func _terrain(tiles: TiledMesh, walls: PackedVector3Array, t: Dictionary) -> void:
	var nx := int(t.nx)
	var cell: float = t.cell
	var at := func(i: int, j: int) -> Vector3:
		var y: float = t.ys[j * (nx + 1) + i]
		return Vector3(t.x + i * cell, y if absf(y) > 0.3 or y > 0.05 else -0.3, t.z + j * cell)
	for j in t.ys.size() / (nx + 1) - 1:
		for i in nx:
			var v := [at.call(i, j), at.call(i + 1, j), at.call(i + 1, j + 1), at.call(i, j + 1)]
			if v.all(func(p): return is_equal_approx(p.y, -0.3)):   # 整格都是平地
				continue
			for tri in [[0, 1, 2], [0, 2, 3]]:
				var n: Vector3 = (v[tri[2]] - v[tri[0]]).cross(v[tri[1]] - v[tri[0]]).normalized()
				var st := tiles.at(Vector2(v[0].x, v[0].z))
				var ys := [v[tri[0]].y, v[tri[1]].y, v[tri[2]].y]
				if ys.min() < 0.6 and ys.max() > 0.6:
					walls.append_array([v[tri[0]], v[tri[1]], v[tri[2]]])
				for k in tri:
					# 陡的地方露出岩石；草地依位置連續變化深淺
					var shade := 0.5 + 0.25 * sin(v[k].x * 0.031) + 0.25 * sin(v[k].z * 0.043 + v[k].x * 0.017)
					st.set_color(ROCK if n.y < 0.72 else GRASS.lerp(GRASS.darkened(0.3), shade))
					st.set_normal(n)
					st.add_vertex(v[k])
