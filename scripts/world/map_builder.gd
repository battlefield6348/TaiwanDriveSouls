class_name MapBuilder
## 依 LaneMap 產生 3D 場景。同材質的東西合併成一個網格（路面、白標線、黃標線、建物），
## 大安區上萬個物件也只需少量繪製呼叫。
## 標線外觀依設置規則：車道線白虛線段長 4m、間距 6m；分向限制線雙黃實線。

const WHITE := Color(0.95, 0.95, 0.95)
const YELLOW := Color(1.0, 0.78, 0.1)
const ASPHALT := Color(0.17, 0.17, 0.18)
const LINE_W := 0.12
const DASH := 4.0
const GAP := 6.0
const PAIR_GAP := 0.12   # 雙線、虛實線兩線中心距的一半
const Y_ROAD := 0.01
const Y_PAINT := 0.025
const Y_LINE := 0.03


static func build(root: Node3D, m: LaneMap) -> void:
	var g: Array = m.data.ground
	MeshUtil.solid_box(root, Vector3(g[2] - g[0], 1, g[3] - g[1]), Vector3((g[0] + g[2]) / 2, -0.5, (g[1] + g[3]) / 2), Color(0.42, 0.42, 0.4))
	var asphalt := _tool()
	for r in m.data.roads:
		var pts := Geom.to_pts(r.pts)
		_strip(asphalt, _offset(pts, -r.wl), _offset(pts, r.wr), Y_ROAD)
	for j in m.data.junctions:
		_disc(asphalt, Vector2(j.pos[0], j.pos[1]), j.r, Y_ROAD + 0.002)
	_commit(root, asphalt, ASPHALT)

	var white := _tool()
	var yellow := _tool()
	for p in m.data.paints:
		var c := Vector2(p.center[0], p.center[1])
		var along := Vector2(sin(p.yaw), cos(p.yaw))   # 區域 z 軸
		var across := Vector2(along.y, -along.x)
		var hw: Vector2 = across * p.size[0] / 2
		var hl: Vector2 = along * p.size[1] / 2
		MeshUtil.add_ground_quad(white, c - hw - hl, c + hw - hl, c + hw + hl, c - hw + hl, Y_PAINT)
	for l in m.lines:
		_line(white, yellow, l)
	_commit(root, white, WHITE)
	_commit(root, yellow, YELLOW)

	for a in m.data.get("areas", []):
		var area := _tool()
		_polygon(area, Geom.to_pts(a.pts), a.get("h", 0.15))
		_commit(root, area, Color(a.color))
	_buildings(root, m.data.buildings)


static func _tool() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _commit(root: Node3D, st: SurfaceTool, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # 平面不用在意繞向
	mi.material_override = mat
	root.add_child(mi)
	return mi


## 多段線往行進方向右側偏移 d（負值往左），頂點用相鄰法向量平均
static func _offset(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		var n := Vector2.ZERO
		if i > 0:
			var a := (pts[i] - pts[i - 1]).normalized()
			n += Vector2(-a.y, a.x)
		if i < pts.size() - 1:
			var b := (pts[i + 1] - pts[i]).normalized()
			n += Vector2(-b.y, b.x)
		out.append(pts[i] + n.normalized() * d)
	return out


static func _strip(st: SurfaceTool, left: PackedVector2Array, right: PackedVector2Array, y: float) -> void:
	for i in left.size() - 1:
		MeshUtil.add_ground_quad(st, left[i], right[i], right[i + 1], left[i + 1], y)


static func _disc(st: SurfaceTool, c: Vector2, r: float, y: float) -> void:
	var n := 16
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		var p1 := c + Vector2(cos(a), sin(a)) * r
		var p2 := c + Vector2(cos(b), sin(b)) * r
		MeshUtil.add_ground_tri(st, c, p1, p2, y)


static func _polygon(st: SurfaceTool, pts: PackedVector2Array, y: float) -> void:
	var idx := Geometry2D.triangulate_polygon(pts)
	for i in range(0, idx.size(), 3):
		MeshUtil.add_ground_tri(st, pts[idx[i]], pts[idx[i + 1]], pts[idx[i + 2]], y)


static func _line(white: SurfaceTool, yellow: SurfaceTool, l: Dictionary) -> void:
	var pts: PackedVector2Array = l.pts
	match l.style:
		"dashed":
			_stroke(white, pts, 0.0, true)
		"solid", "edge":
			_stroke(white, pts, 0.0, false)
		"double_white":
			_stroke(white, pts, PAIR_GAP, false)
			_stroke(white, pts, -PAIR_GAP, false)
		"double_yellow":
			_stroke(yellow, pts, PAIR_GAP, false)
			_stroke(yellow, pts, -PAIR_GAP, false)
		"yellow_dashed":
			_stroke(yellow, pts, 0.0, true)
		"single_side":
			var left_dashed: bool = l.dashed_side == "left"
			_stroke(white, pts, PAIR_GAP, left_dashed)
			_stroke(white, pts, -PAIR_GAP, not left_dashed)


## offset > 0 往行進方向左側偏移；虛線節奏跨線段連續
static func _stroke(st: SurfaceTool, pts: PackedVector2Array, offset: float, dashed: bool) -> void:
	var run := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.001:
			continue
		var d := (b - a) / seg
		var left := Vector2(d.y, -d.x)
		if not dashed:
			_piece(st, a + left * offset, b + left * offset)
		else:
			var k := floorf(run / (DASH + GAP)) * (DASH + GAP)
			while k < run + seg:
				var s := maxf(k, run) - run
				var e := minf(k + DASH, run + seg) - run
				if e > s:
					_piece(st, a + d * s + left * offset, a + d * e + left * offset)
				k += DASH + GAP
		run += seg


static func _piece(st: SurfaceTool, a: Vector2, b: Vector2) -> void:
	var side := (b - a).normalized()
	side = Vector2(side.y, -side.x) * LINE_W / 2
	MeshUtil.add_ground_quad(st, a + side, a - side, b - side, b + side, Y_LINE)


## 建物：牆面＋屋頂合併成一個網格，牆面同時做成一個碰撞形狀
static func _buildings(root: Node3D, list: Array) -> void:
	var st := _tool()
	var faces := PackedVector3Array()
	for b in list:
		var pts := Geom.to_pts(b.pts)
		var h: float = b.h
		var shade := 0.55 + fmod(h, 7.0) * 0.04
		st.set_color(Color(shade, shade, shade * 0.96))
		var center := Vector2.ZERO
		for p in pts:
			center += p / pts.size()
		for i in pts.size():
			var p := pts[i]
			var q := pts[(i + 1) % pts.size()]
			var n := Vector3(q.y - p.y, 0, -(q.x - p.x)).normalized()
			if Vector2(n.x, n.z).dot((p + q) / 2 - center) < 0:   # 法向量朝外
				n = -n
			var v := [Vector3(p.x, 0, p.y), Vector3(q.x, 0, q.y), Vector3(q.x, h, q.y), Vector3(p.x, h, p.y)]
			MeshUtil.add_quad(st, v[0], v[1], v[2], v[3], n)
			faces.append_array([v[0], v[1], v[2], v[0], v[2], v[3]])
		_polygon(st, pts, h)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # OSM 建物輪廓繞向不一
	mi.material_override = mat
	root.add_child(mi)
	var body := StaticBody3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
