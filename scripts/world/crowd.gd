class_name Crowd
extends Node3D
## 行人：人行道上來回散步；號誌路口的行人等行人綠燈才過斑馬線，走到一半變燈會走完。
## 只在玩家附近。身體各部位（頭、頭髮、軀幹、手、腳）各用一個 MultiMesh，每人換色、擺手擺腳。

const RANGE := 180.0
const SPAWN_MIN := 40.0
const WALKERS := 40
const CROSSERS := 20
const SIDEWALK := 2.6      # 離路緣多遠走（行道樹在 1.4m、路燈在 0.6m）
const SKIN := [Color(0.96, 0.8, 0.66), Color(0.87, 0.68, 0.52), Color(0.7, 0.52, 0.38)]
const HAIR := [Color(0.08, 0.07, 0.07), Color(0.2, 0.14, 0.1), Color(0.75, 0.75, 0.75)]
const SHIRTS := [Color(0.9, 0.9, 0.88), Color(0.2, 0.3, 0.55), Color(0.75, 0.25, 0.22), Color(0.3, 0.55, 0.4),
	Color(0.95, 0.75, 0.3), Color(0.15, 0.15, 0.16), Color(0.6, 0.45, 0.7)]
const PANTS := [Color(0.15, 0.18, 0.28), Color(0.12, 0.12, 0.13), Color(0.55, 0.5, 0.42), Color(0.35, 0.35, 0.38)]

var peds: Array = []
var _signals: SignalSystem
var _map: LaneMap
var _curbs: Array = []     # {pts, mid, path: 人行道走的線（檢查過不在車道上才有）}
var _xwalks: Array = []    # {a, b, walk}
var _near_curbs: Array = []
var _near_xwalks: Array = []
var _refresh := 0.0
var _parts := {}           # 部位 -> {mm, buf}


func setup(m: LaneMap, signals: SignalSystem) -> void:
	var data := m.data
	_map = m
	_signals = signals
	for c in data.curbs:
		if c.get("corner", false):
			continue
		var pts := Geom.to_pts(c.pts)
		if pts.size() >= 2 and pts[0].distance_to(pts[-1]) > 20.0:
			_curbs.append({"pts": pts, "mid": pts[pts.size() / 2]})
	for x in data.get("crosswalks", []):
		var a := Vector2(x.a[0], x.a[1])
		var b := Vector2(x.b[0], x.b[1])
		_xwalks.append({"a": a, "b": b, "walk": x.walk, "mid": (a + b) / 2})
	var head := SphereMesh.new()
	head.radius = 0.11
	head.height = 0.23
	head.radial_segments = 8
	head.rings = 4
	var hair := SphereMesh.new()
	hair.radius = 0.12
	hair.height = 0.13
	hair.is_hemisphere = true
	hair.radial_segments = 8
	hair.rings = 3
	var total := WALKERS + CROSSERS
	_part("head", head, total)
	_part("hair", hair, total)
	_part("torso", _box(Vector3(0.36, 0.52, 0.2)), total)
	_part("arm", _box(Vector3(0.09, 0.55, 0.1)), total * 2)
	_part("leg", _box(Vector3(0.13, 0.85, 0.15)), total * 2)


static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _part(name: String, mesh: PrimitiveMesh, count: int) -> void:
	mesh.material = MeshUtil.vertex_color_mat()
	var buf := PackedFloat32Array()
	buf.resize(count * 16)
	_parts[name] = {"mm": MeshUtil.multimesh(self, mesh, count, true), "buf": buf}


func fill(p: Vector2) -> void:
	_refresh_near(p)
	_spawn_some(p, 10.0, 400)


func _refresh_near(p: Vector2) -> void:
	_near_curbs = _curbs.filter(func(c): return c.mid.distance_to(p) < RANGE - 30)
	_near_xwalks = _xwalks.filter(func(x): return x.mid.distance_to(p) < RANGE - 30)


func _spawn_some(p: Vector2, min_dist: float, attempts: int) -> void:
	var walkers := peds.filter(func(x): return x.xw == null).size()
	var crossers := peds.size() - walkers
	for a in attempts:
		if walkers < WALKERS and not _near_curbs.is_empty():
			var c: Dictionary = _near_curbs.pick_random()
			if c.mid.distance_to(p) >= min_dist and _walkable(c):
				_spawn_walker(c)
				walkers += 1
		if crossers < CROSSERS and not _near_xwalks.is_empty():
			var x: Dictionary = _near_xwalks.pick_random()
			if x.mid.distance_to(p) >= min_dist and peds.filter(func(o): return o.xw == x).size() < 2:
				_spawn_crosser(x)
				crossers += 1
		if walkers >= WALKERS and crossers >= CROSSERS:
			return


## 分隔島很窄，往外偏移後會落在對向車道上：人行道路線離所有車道中心至少 3m 才用
func _walkable(c: Dictionary) -> bool:
	if not c.has("path"):
		var pts := MapBuilder._offset(c.pts, SIDEWALK)
		c.path = pts
		for q in pts:
			for l in _map.near("lanes", q, q):
				if Geom.dist_to_polyline(l.center, q) < 3.0:
					c.path = null
					return false
	return c.path != null


func _new_ped(pos: Vector2) -> Dictionary:
	var elder := randf() < 0.12   # 長輩走得慢
	return {"pos": pos, "dir": Vector2.UP, "speed": randf_range(0.6, 0.8) if elder else randf_range(1.1, 1.5),
		"phase": randf() * TAU, "scale": randf_range(0.9, 1.05), "xw": null, "moving": true,
		"skin": SKIN.pick_random(), "hair": HAIR[2] if elder else HAIR[randi() % 2],
		"shirt": SHIRTS.pick_random(), "pants": PANTS.pick_random()}


func _spawn_walker(c: Dictionary) -> void:
	var path := Curve2D.new()
	path.bake_interval = 1.0
	for q in c.path:
		path.add_point(q)
	var n := _new_ped(Vector2.ZERO)
	n.path = path
	n.len = path.get_baked_length()
	n.s = randf() * n.len
	n.sign = 1.0 if randf() < 0.5 else -1.0
	n.pos = path.sample_baked(n.s)
	peds.append(n)


func _spawn_crosser(x: Dictionary) -> void:
	var at_a := randf() < 0.5
	var n := _new_ped(x.a if at_a else x.b)
	n.xw = x
	n.target = x.b if at_a else x.a
	n.moving = false
	n.dir = (n.target - n.pos).normalized()
	peds.append(n)


func step(dt: float, player_pos: Vector2) -> void:
	_refresh -= dt
	if _refresh <= 0.0:
		_refresh = 2.0
		_refresh_near(player_pos)
	_spawn_some(player_pos, SPAWN_MIN, 2)
	for i in range(peds.size() - 1, -1, -1):
		var n: Dictionary = peds[i]
		if n.pos.distance_to(player_pos) > RANGE:
			peds.remove_at(i)
			continue
		if n.xw == null:
			n.s += n.sign * n.speed * dt
			if n.s < 0.0 or n.s > n.len:   # 走到底就回頭
				n.sign = -n.sign
				n.s = clampf(n.s, 0.0, n.len)
			var p: Vector2 = n.path.sample_baked(n.s)
			var ahead: Vector2 = n.path.sample_baked(clampf(n.s + n.sign, 0.0, n.len)) - p
			if ahead.length() > 0.01:
				n.dir = ahead.normalized()
			n.pos = p
		elif not n.moving:
			n.moving = _signals.state(n.xw.walk) == "G"
		else:
			var to: Vector2 = n.target - n.pos
			if to.length() < 0.3:   # 到對面了，等下一個綠燈再走回去
				n.moving = false
				n.target = n.xw.a if n.target == n.xw.b else n.xw.b
			else:
				n.dir = to.normalized()
				n.pos += n.dir * minf(n.speed * dt, to.length())
		if n.moving:
			n.phase += n.speed * dt * 5.0
	_draw()


func _draw() -> void:
	for i in peds.size():
		var n: Dictionary = peds[i]
		var yaw := atan2(-n.dir.x, -n.dir.y)
		var body := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * n.scale), Vector3(n.pos.x, 0, n.pos.y))
		var swing: float = sin(n.phase) * 0.45 if n.moving else 0.0
		_put("head", i, body * Transform3D(Basis(), Vector3(0, 1.58, 0)), n.skin)
		_put("hair", i, body * Transform3D(Basis(), Vector3(0, 1.61, 0.01)), n.hair)
		_put("torso", i, body * Transform3D(Basis(), Vector3(0, 1.17, 0)), n.shirt)
		for k in 2:
			var side := -1.0 if k == 0 else 1.0
			var hip := Transform3D(Basis(Vector3.RIGHT, side * swing), Vector3(side * 0.09, 0.9, 0))
			_put("leg", i * 2 + k, body * hip * Transform3D(Basis(), Vector3(0, -0.425, 0)), n.pants)
			var shoulder := Transform3D(Basis(Vector3.RIGHT, -side * swing), Vector3(side * 0.235, 1.4, 0))
			_put("arm", i * 2 + k, body * shoulder * Transform3D(Basis(), Vector3(0, -0.26, 0)), n.shirt)
	for name in _parts:
		var p: Dictionary = _parts[name]
		p.mm.buffer = p.buf
		p.mm.visible_instance_count = peds.size() * (2 if name in ["arm", "leg"] else 1)


func _put(part: String, i: int, xf: Transform3D, color: Color) -> void:
	MeshUtil.mm_put(_parts[part].buf, i, xf, color)


func positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	for n in peds:
		out.append(n.pos)
	return out


## 玩家車身是否撞到行人
func hit(c: Vector2, f: Vector2, h: Vector2) -> bool:
	return peds.any(func(n): return Geom.obb_overlap(c, f, h, n.pos, n.dir, Vector2(0.25, 0.2)))


func snapshot() -> Array:
	var out := []
	for name in _parts:
		out.append([_parts[name].mm.visible_instance_count, _parts[name].buf.duplicate()])
	return out


func show_snapshot(snap: Array) -> void:
	var i := 0
	for name in _parts:
		_parts[name].mm.buffer = snap[i][1]
		_parts[name].mm.visible_instance_count = snap[i][0]
		i += 1
