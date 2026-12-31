## 依車道推算標誌位置，不代表現場調查資料。局部座標 -Z 朝行車方向。
extends RefCounted

const FONT := preload("res://fonts/default_font.tres")
const STEEL := Color("77868e")
const GREEN := Color("006448")
const RED := Color("dc2527")
const INK := Color("162435")
const LANE := 3.3
const SEP := 2.2   # 快慢車道之間分隔島的寬度（gen_city.py 有相同的值）
const YELLOW := Color(1.0, 0.78, 0.1)
const GLYPH := 64 * 0.026   # TextMesh 一個字的邊長（公尺）

var frames := TiledMesh.new()
var arrows := TiledMesh.new()   # 路面白色圖形：指向線、讓路線
var yellows := TiledMesh.new()  # 網狀線
var markings := {}
var root: Node3D
var shared := false   # frames 等由 MapBuilder 給、它負責送出


func build(parent: Node3D, map: LaneMap, progress := Callable()) -> void:
	root = parent
	for stop in map.stop_lines:
		var pose := _pose((stop.a + stop.b) / 2, stop.dir)
		var width: float = stop.a.distance_to(stop.b)
		if stop.kind == "car":
			_scooter_icon((stop.a + stop.b) / 2 + stop.dir * 1.6, stop.dir)
		if stop.kind == "scooter" or map.data.lanes[0].has("j1"):
			continue
		_roadside(pose.translated_local(Vector3(width/2 + 0.85, 0, 16)), true)
		_paint("慢", pose.translated_local(Vector3(0, 0, 18)))
		_overhead(pose.translated_local(Vector3(0, 0, 23)), width, "測試路口")
	var marks := {}   # 方格 -> 路面上的指向線與標字 [位置, 沿車道半長]
	for a in map.data.get("arrows", []):
		var at := Vector2(a.pos[0], a.pos[1])
		marks.get_or_add(Vector2i((at / 10.0).floor()), []).append([at, a.get("size", [1.0, 2.5])[1] / 2 if a.has("text") else 2.5])
	for n in map.data.lanes.size():
		if progress.is_valid() and n % 128 == 0:
			await progress.call("安裝道路標誌", 6, 0.3 * n / map.data.lanes.size())
		var lane: Dictionary = map.data.lanes[n]
		if String(lane.get("hw", "")).begins_with("motorway"):   # 國道的標誌由地圖資料指定
			continue
		if lane.get("no_scooter", false) and lane.i >= 0:   # 左轉車道太短，只畫指向線與「左彎專用」
			_no_scooter(Geom.to_pts(lane.center), marks)
		if not lane.has("i") or lane.i != lane.n - 1:
			continue
		var pts := Geom.to_pts(lane.center)
		var light: bool = lane.group != ""
		if light:
			var last := pts[-2].direction_to(pts[-1])
			if pts[-1].distance_to(pts[-2]) > 13:
				_paint("慢", _pose(pts[-1] - last*9, last))
		if not light and lane.n < 3:
			continue
		var samples := MapBuilder._along(pts, 10000, 20)
		if samples.is_empty():
			continue
		var pose := _pose(samples[0][0], samples[0][1])
		var sep := SEP if lane.has("part") else 0.0
		_roadside(pose.translated_local(Vector3(5.26 if lane.get("twist", false) else 2.26,0,0)), light)   # 扭扭路的外側車道旁有 3m 路肩
		if lane.n >= 3 and not lane.road.is_empty() and pts[0].distance_to(pts[1]) > 56:
			var dir := pts[0].direction_to(pts[1])
			var frame := _pose(pts[0] + dir*39, dir)
			_overhead(frame.translated_local(Vector3(-(LANE*(lane.n-1)+sep)/2,0,0)), LANE*lane.n + sep, lane.road)
			if not light:
				_paint("慢", frame.translated_local(Vector3(0,0,23)))
	if progress.is_valid():
		await progress.call("安裝道路標誌", 6, 0.35)
	for a in map.data.get("arrows", []):
		var pos := Vector2(a.pos[0], a.pos[1])
		var dir := Vector2(a.dir[0], a.dir[1])
		if a.has("text"):
			var size: Array = a.get("size", [1.0, 2.5])
			_paint(a.text, _pose(pos, dir), Vector2(size[0], size[1]), YELLOW if a.has("limit") else Color.WHITE)   # 速限標字為黃色
		else:
			_arrow(pos, dir, a.turns)
	for g in map.data.get("signs", []):
		var pose := _pose(Vector2(g.pos[0], g.pos[1]), Vector2(g.dir[0], g.dir[1]))
		if g.pos.size() > 2:
			pose.origin.y = g.pos[2]
		if g.kind == "gantry":
			_overhead(pose, g.width, g.text)
		else:
			_regulatory(pose, g.kind, g.get("text", ""))
	var officers := {}
	for c in map.speed_cams:
		_regulatory(_cam_pose(c.sign), "speed_cam", str(int(c.limit)))
		if c.kind == "fixed":
			_speed_cam(_cam_pose(c))
		else:
			MapBuilder._put(officers, c.pos, _cam_pose(c))
	MapBuilder._multimesh(root, officers, _officer())
	for b in map.bus_stops:
		_bus_stop(_pose(b.pos, b.dir))
	for y in map.data.get("yield_lines", []):
		_yield_line(Vector2(y.a[0], y.a[1]), Vector2(y.b[0], y.b[1]), Vector2(y.dir[0], y.dir[1]))
	for bx in map.data.get("boxes", []):
		_grid(Geom.to_pts(bx.pts), Vector2(bx.dir[0], bx.dir[1]))
	for h in map.data.get("hatches", []):
		var poly := Geom.to_pts(h.pts)
		_stripes(yellows.at(poly[0]), poly, Vector2(h.dir[0], h.dir[1]).rotated(PI / 4), 0.2, 0.5)
	for n in map.data.get("noses", []):
		_nose(Vector2(n.a[0], n.a[1]), Vector2(n.b[0], n.b[1]), Vector2(n.out[0], n.out[1]))
	if not shared:
		frames.commit(root, MeshUtil.vertex_color_mat(), true)
		arrows.commit(root, MapBuilder._flat_mat(Color(0.95, 0.95, 0.95)))
		yellows.commit(root, MapBuilder._flat_mat(YELLOW))
	_commit_markings()


## 路面標字與牌面上的字：同一區塊的字全部合成一個網格（頂點色、地面材質），每區塊一次繪製。
## 一塊做完再做下一塊，全部一起攤開會多佔幾百 MB
func _commit_markings() -> void:
	var glyphs := {}   # 字與顏色 -> [頂點, 法向量, 顏色, 索引]
	var chunks := {}   # Vector2i -> 這一塊有的 key
	for key in markings:
		var parts: PackedStringArray = key.split("|")
		var mesh := TextMesh.new()
		mesh.font = FONT
		mesh.font_size = 64
		mesh.pixel_size = 0.026
		mesh.depth = 0.0
		mesh.curve_step = 2.0   # 路面字不需要很圓，省三角形
		mesh.text = parts[0]
		var st := SurfaceTool.new()
		st.create_from(mesh, 0)
		st.deindex()   # TextMesh 自帶的索引沒有共用頂點，攤開重算才會省
		st.index()
		var arr := st.commit_to_arrays()
		var tint := PackedColorArray()
		tint.resize(arr[Mesh.ARRAY_VERTEX].size())
		tint.fill(Color.from_string(parts[1], Color.WHITE))
		glyphs[key] = [arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_NORMAL], tint, arr[Mesh.ARRAY_INDEX]]
		for chunk in markings[key]:
			chunks.get_or_add(chunk, []).append(key)
	for chunk in chunks:
		var center := Vector3((chunk.x + 0.5) * MapBuilder.PROP_CHUNK, 0, (chunk.y + 0.5) * MapBuilder.PROP_CHUNK)
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var colors := PackedColorArray()
		var index := PackedInt32Array()
		for key in chunks[chunk]:
			var g: Array = glyphs[key]
			for xf: Transform3D in markings[key][chunk]:
				var base := verts.size()
				verts.append_array(xf.translated(-center) * (g[0] as PackedVector3Array))
				normals.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (g[1] as PackedVector3Array))
				colors.append_array(g[2])
				for i in g[3]:
					index.append(base + i)
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = normals
		arr[Mesh.ARRAY_COLOR] = colors
		arr[Mesh.ARRAY_INDEX] = index
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = center
		mi.material_override = MapBuilder.ground_mat()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = MapBuilder.PROP_RANGE
		mi.layers = Vehicle.DETAIL_LAYER
		root.add_child(mi)


static func _pose(pos: Vector2, dir: Vector2) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.y)), Vector3(pos.x,0,pos.y))


## size：字寬、字長（公尺），不給就用預設比例
func _paint(word: String, pose: Transform3D, size := Vector2.ZERO, color := Color.WHITE) -> void:
	var key := "%s|%s" % [word, color.to_html(false)]
	if not markings.has(key):
		markings[key] = {}
	pose.origin.y = 0.035
	var scale := Vector3(1, 2.4 if word == "慢" else 1.15, 1) if size == Vector2.ZERO else Vector3(size.x / GLYPH, size.y / GLYPH, 1)
	pose.basis *= Basis(Vector3.RIGHT, -PI/2) * Basis.from_scale(scale)
	MapBuilder._put(markings[key], Geom.v2(pose.origin), pose)


## 「禁行機車」標字（設置規則 §178）：黃色變體字，每字寬 1.0m、長 2.5m、字距 1.0m，繪於路段起點，
## 路段過長時於路段中加繪。縱寫由遠而近（§150）：沿行車方向最先經過「車」，最遠是「禁」。
## 和指向線、其他標字重疊時往前挪；整條都放不下就不畫。
func _no_scooter(pts: PackedVector2Array, marks: Dictionary) -> void:
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	var starts := [6.0]
	if total > 200.0:
		starts.append(total / 2)
	for s0 in starts:
		var s: float = s0
		while s + 13.0 <= total - 4.0 and range(4).any(func(k): return _marked(_at(pts, s + 1.25 + k * 3.5), marks)):
			s += 1.0
		if s + 13.0 > total - 4.0:
			continue
		for k in 4:
			var hit := _at(pts, s + 1.25 + k * 3.5)
			_paint("車機行禁"[k], _pose(hit[0], hit[1]), Vector2(1.0, 2.5), YELLOW)


## at（[位置, 方向]）的一個標字會不會壓到同車道已有的標線
func _marked(at: Array, marks: Dictionary) -> bool:
	var cell := Vector2i((at[0] / 10.0).floor())
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for m in marks.get(cell + Vector2i(x, y), []):
				var rel: Vector2 = m[0] - at[0]
				if absf(rel.dot(at[1])) < 1.25 + m[1] + 0.8 and absf(rel.cross(at[1])) < 1.6:
					return true
	return false


## 多段線上距起點 s 公尺處：[位置, 方向]
static func _at(pts: PackedVector2Array, s: float) -> Array:
	for i in pts.size() - 1:
		var seg := pts[i].distance_to(pts[i + 1])
		if seg < 0.01:   # 車道中心線偶有重合點，方向會變成零
			continue
		if s <= seg or i == pts.size() - 2:
			var d := pts[i].direction_to(pts[i + 1])
			return [pts[i] + d * minf(s, seg), d]
		s -= seg
	return [pts[-1], Vector2.UP]


func _box(pose: Transform3D, pos: Vector3, size: Vector3, color: Color) -> void:
	var st := frames.at(Geom.v2(pose.origin))
	st.set_color(color)
	MeshUtil.add_box(st, size, pose.translated_local(pos))


## 正面朝向駕駛的正多邊形牌面（三角警告牌、圓形禁制牌、八角形停車再開）；rot 為第一個頂點離正上方的角度
func _face(pose: Transform3D, color: Color, radius: float, sides: int, rot := 0.0) -> void:
	var st := frames.at(Geom.v2(pose.origin))
	st.set_color(color)
	st.set_normal(pose.basis.z)
	for i in sides:
		st.add_vertex(pose.origin)
		for j in [i, i+1]:
			var a: float = TAU*j/sides + rot
			st.add_vertex(pose * Vector3(sin(a)*radius, cos(a)*radius, 0))


func _roadside(pose: Transform3D, light: bool) -> void:
	_box(pose, Vector3(0,1.32,0), Vector3(0.081,2.64,0.081), STEEL)
	var face := pose.translated_local(Vector3(0,2.63,0.055))
	if light:
		_face(face, RED, 0.72, 3)
		_face(face.translated_local(Vector3(0,0,0.012)), Color.WHITE, 0.55, 3)
		_box(face, Vector3(0,0,0.025), Vector3(0.19,0.47,0.02), INK)
		for i in 3:
			_face(face.translated_local(Vector3(0,0.15-i*0.15,0.042)), [RED,Color.GOLD,Color("00a55b")][i], 0.061, 10)
	else:
		_face(face, RED, 0.45, 24)
		_face(face.translated_local(Vector3(0,0,0.012)), Color("12449b"), 0.376, 24)
		_box(face.rotated_local(Vector3.BACK, PI/4), Vector3(0,0,0.025), Vector3(0.078,0.84,0.016), RED)


func _overhead(pose: Transform3D, width: float, road: String) -> void:
	var edge := width/2 + 0.85
	# 由人行道懸臂跨越同向車道，避免把立柱放在中央分向線上。
	_box(pose, Vector3(edge,3.85,0), Vector3(0.32,7.7,0.32), STEEL)
	for y in [6.24,7.4]:
		_box(pose, Vector3(0.45,y,0), Vector3(width+1,0.17,0.2), STEEL)
	for i in range(1, int(width/2)):
		_box(pose, Vector3(edge-i*2,6.82,0), Vector3(0.095,1.14,0.1), STEEL)
	var panel := pose.translated_local(Vector3(width*0.12,6.82,0.22))
	_box(panel, Vector3.ZERO, Vector3(7.4,2.04,0.18), Color.WHITE)
	_box(panel, Vector3(0,0,0.098), Vector3(7.24,1.88,0.022), GREEN)
	_box(panel, Vector3(-2.93,0,0.13), Vector3(0.12,1.1,0.025), Color.WHITE)
	for side in [-1, 1]:
		var tip := panel.translated_local(Vector3(-2.93 + side*0.16,0.34,0.13))
		_box(tip.rotated_local(Vector3.BACK, side*PI/4), Vector3.ZERO, Vector3(0.12,0.55,0.025), Color.WHITE)
	var label := Label3D.new()
	label.font = FONT
	label.font_size = 84
	label.pixel_size = minf(0.011, 5.6 / maxf(1.0, FONT.get_string_size(road, HORIZONTAL_ALIGNMENT_LEFT, -1, 84).x))
	label.outline_size = 0
	label.text = road
	label.double_sided = false
	label.transform = panel.translated_local(Vector3(0.47,0,0.14))
	label.visibility_range_end = 175
	label.layers = Vehicle.DETAIL_LAYER
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(label)


## 指向線（設置規則 §188）：長約 5m，turns 為 L／S／R 的組合。箭身沿車道，直行在前端加箭頭，
## 左（右）轉從箭身往該側伸出一段再加箭頭；組合方向疊在一起（尺寸待查，暫用此比例）。
func _arrow(c: Vector2, f: Vector2, turns: String) -> void:
	var st := arrows.at(c)
	var r := Vector2(-f.y, f.x)   # 行進方向右側
	var at := func(along: float, side: float) -> Vector2: return c + f * along + r * side
	var y := 0.032
	var top := 0.8 if "S" in turns else 0.6
	MeshUtil.add_ground_quad(st, at.call(-2.5, -0.1), at.call(-2.5, 0.1), at.call(top, 0.1), at.call(top, -0.1), y)
	if "S" in turns:
		MeshUtil.add_ground_tri(st, at.call(0.8, -0.4), at.call(0.8, 0.4), at.call(2.5, 0.0), y)
	var arm := 0.0 if "S" in turns else 0.4   # 與直行箭頭並存時轉彎臂往後移，才不會疊到箭頭
	for side in [-1.0, 1.0]:
		if not ("L" if side < 0 else "R") in turns:
			continue
		MeshUtil.add_ground_quad(st, at.call(arm - 0.1, 0.0), at.call(arm + 0.1, 0.0), at.call(arm + 0.1, side * 0.7), at.call(arm - 0.1, side * 0.7), y)
		MeshUtil.add_ground_tri(st, at.call(arm - 0.4, side * 0.7), at.call(arm + 0.4, side * 0.7), at.call(arm, side * 1.5), y)


## 機慢車停等區的機車圖案（設置規則 §174-2 附圖）：正面的機車騎士，寬 0.8m、長 2.5m，中心在 c，頭朝行車方向 f
func _scooter_icon(c: Vector2, f: Vector2) -> void:
	var st := arrows.at(c)
	var r := Vector2(-f.y, f.x)
	var fill := func(pts: Array) -> void:   # 座標：x 往右、y 往前（公尺）
		var poly := PackedVector2Array(pts)
		var tri := Geometry2D.triangulate_polygon(poly)
		for i in range(0, tri.size(), 3):
			var v := [0, 1, 2].map(func(k): return c + r * poly[tri[i + k]].x + f * poly[tri[i + k]].y)
			MeshUtil.add_ground_tri(st, v[0], v[1], v[2], 0.032)
	var ellipse := func(y: float, rx: float, ry: float, i: int) -> Vector2:
		return Vector2(rx * cos(TAU * i / 16), y + ry * sin(TAU * i / 16))
	for i in 16:   # 安全帽：中間留出擋風鏡
		fill.call([ellipse.call(1.04, 0.2, 0.2, i), ellipse.call(1.04, 0.2, 0.2, i + 1), ellipse.call(1.04, 0.14, 0.055, i + 1), ellipse.call(1.04, 0.14, 0.055, i)])
	fill.call([Vector2(-0.2, 0.84), Vector2(0.2, 0.84), Vector2(0.15, 0.22), Vector2(-0.15, 0.22)])   # 身體
	fill.call([Vector2(-0.4, 0.22), Vector2(0.4, 0.22), Vector2(0.4, 0.06), Vector2(-0.4, 0.06)])      # 把手
	fill.call(range(16).map(func(i): return ellipse.call(-0.11, 0.15, 0.15, i)))                       # 車頭燈
	fill.call([Vector2(-0.08, -0.36), Vector2(0.08, -0.36), Vector2(0.08, -1.25), Vector2(-0.08, -1.25)])   # 前輪
	for s in [-1.0, 1.0]:
		fill.call([Vector2(s * 0.22, 0.83), Vector2(s * 0.4, 0.52), Vector2(s * 0.3, 0.22), Vector2(s * 0.2, 0.22), Vector2(s * 0.28, 0.52), Vector2(s * 0.19, 0.64)])   # 手臂
		fill.call([Vector2(s * 0.19, -0.05), Vector2(s * 0.4, -0.55), Vector2(s * 0.25, -0.94), Vector2(s * 0.17, -0.94), Vector2(s * 0.17, -0.73), Vector2(s * 0.28, -0.55), Vector2(s * 0.12, -0.27)])   # 腿


## 立在牌面上的字（正面朝區域 +Z），height 為字高（公尺）
func _glyph(word: String, pose: Transform3D, height: float, color: Color) -> void:
	var key := "%s|%s" % [word, color.to_html(false)]
	if not markings.has(key):
		markings[key] = {}
	pose.basis *= Basis.from_scale(Vector3.ONE * height / GLYPH)
	MapBuilder._put(markings[key], Geom.v2(pose.origin), pose)


## 遵1 停車再開（§58：八角形紅底白字白邊）、遵2 讓路（§59：倒三角形白底紅邊黑字），立在停止線右側路邊；
## 遵20 機慢車兩段左轉立在停止線前 20m；單行道遵行方向與禁止進入立在單行道兩端；
## 國道入口、最高速限（text 為數字）、彎道警告（§彎路標誌，圖案簡化為白底紅邊的「彎」字）
func _regulatory(pose: Transform3D, kind: String, text := "") -> void:
	_box(pose, Vector3(0,1.2,0), Vector3(0.081,2.4,0.081), STEEL)
	var face := pose.translated_local(Vector3(0,2.3,0.055))
	if kind == "two_stage":   # 遵20 機慢車兩段左轉（§65）：藍底圓形；圖案簡化為白字
		_face(face, Color.WHITE, 0.45, 24)
		_face(face.translated_local(Vector3(0,0,0.012)), Color("12449b"), 0.41, 24)
		_glyph("兩段", face.translated_local(Vector3(0,0.1,0.03)), 0.2, Color.WHITE)
		_glyph("左轉", face.translated_local(Vector3(0,-0.13,0.03)), 0.2, Color.WHITE)
	elif kind == "oneway":   # 藍底白色箭頭
		_box(face, Vector3.ZERO, Vector3(0.62, 0.92, 0.02), Color.WHITE)
		_box(face, Vector3(0, 0, 0.012), Vector3(0.56, 0.86, 0.02), Color("12449b"))
		_box(face, Vector3(0, -0.12, 0.026), Vector3(0.12, 0.4, 0.01), Color.WHITE)
		_face(face.translated_local(Vector3(0, 0.14, 0.032)), Color.WHITE, 0.2, 3)
	elif kind == "no_entry":   # 紅底圓形、白色橫槓
		_face(face, Color.WHITE, 0.45, 24)
		_face(face.translated_local(Vector3(0,0,0.012)), RED, 0.42, 24)
		_box(face, Vector3(0, 0, 0.026), Vector3(0.6, 0.15, 0.01), Color.WHITE)
	elif kind == "to_slow":   # 快慢車道分隔島的島頭：藍底白字
		_box(face, Vector3.ZERO, Vector3(1.5, 0.92, 0.02), Color.WHITE)
		_box(face, Vector3(0, 0, 0.012), Vector3(1.44, 0.86, 0.02), Color("12449b"))
		_glyph("右轉車", face.translated_local(Vector3(0,0.2,0.03)), 0.3, Color.WHITE)
		_glyph("走慢車道", face.translated_local(Vector3(0,-0.2,0.03)), 0.3, Color.WHITE)
	elif kind == "limit":
		_face(face, RED, 0.45, 24)
		_face(face.translated_local(Vector3(0,0,0.012)), Color.WHITE, 0.36, 24)
		_glyph(text, face.translated_local(Vector3(0,0,0.03)), 0.34 if text.length() < 3 else 0.26, INK)
	elif kind == "speed_cam":   # 警52 測速取締標誌：三角警告牌內畫照相機，下掛速限與文字
		_face(face.translated_local(Vector3(0,0.35,0)), RED, 0.72, 3)
		_face(face.translated_local(Vector3(0,0.35,0.012)), Color.WHITE, 0.54, 3)
		_box(face, Vector3(0, 0.28, 0.025), Vector3(0.42, 0.24, 0.02), INK)
		_box(face, Vector3(-0.08, 0.43, 0.025), Vector3(0.14, 0.07, 0.02), INK)
		_face(face.translated_local(Vector3(0,0.28,0.04)), Color.WHITE, 0.09, 16)
		_face(face.translated_local(Vector3(0,0.28,0.045)), INK, 0.055, 16)
		_box(face, Vector3(0, -0.34, 0), Vector3(1.3, 0.5, 0.02), INK)
		_box(face, Vector3(0, -0.34, 0.012), Vector3(1.24, 0.44, 0.02), Color.WHITE)
		_glyph("測速照相", face.translated_local(Vector3(0,-0.24,0.03)), 0.23, RED)
		_glyph("速限" + text, face.translated_local(Vector3(0,-0.45,0.03)), 0.19, INK)
	elif kind == "curve":
		_face(face, RED, 0.6, 3)
		_face(face.translated_local(Vector3(0,0,0.012)), Color.WHITE, 0.44, 3)
		_glyph("彎", face.translated_local(Vector3(0,-0.04,0.03)), 0.28, INK)
	elif kind == "motorway":   # 國道入口：綠底白字，下方禁行機車
		_box(face, Vector3(0, 0.35, 0), Vector3(1.5, 0.62, 0.02), Color.WHITE)
		_box(face, Vector3(0, 0.35, 0.012), Vector3(1.42, 0.54, 0.02), GREEN)
		_glyph("國道入口", face.translated_local(Vector3(0, 0.35, 0.03)), 0.3, Color.WHITE)
		var ban := face.translated_local(Vector3(0, -0.42, 0))
		_face(ban, RED, 0.42, 24)
		_face(ban.translated_local(Vector3(0,0,0.012)), Color.WHITE, 0.34, 24)
		_glyph("禁行", ban.translated_local(Vector3(0,0.1,0.03)), 0.19, INK)
		_glyph("機車", ban.translated_local(Vector3(0,-0.11,0.03)), 0.19, INK)
	elif kind == "stop":
		_face(face, Color.WHITE, 0.45, 8, PI/8)
		_face(face.translated_local(Vector3(0,0,0.012)), RED, 0.41, 8, PI/8)
		_glyph("停", face.translated_local(Vector3(0,0,0.03)), 0.42, Color.WHITE)
	else:
		_face(face, RED, 0.6, 3, PI)
		_face(face.translated_local(Vector3(0,0,0.012)), Color.WHITE, 0.4, 3, PI)
		_glyph("讓", face.translated_local(Vector3(0,0.06,0.03)), 0.26, INK)


static func _cam_pose(c: Dictionary) -> Transform3D:
	var pose := _pose(c.pos, c.dir)
	pose.origin.y = c.y
	return pose


## 固定式測速照相：灰桿上的方形機箱，鏡頭朝行車方向拍車尾（樣式待查）
func _speed_cam(pose: Transform3D) -> void:
	_box(pose, Vector3(0,1.25,0), Vector3(0.16,2.5,0.16), STEEL)
	_box(pose, Vector3(0,2.8,0), Vector3(0.5,0.7,0.5), Color("d8dbd8"))
	_box(pose, Vector3(0,2.5,0), Vector3(0.51,0.08,0.51), YELLOW)
	_box(pose, Vector3(0,2.9,-0.26), Vector3(0.36,0.22,0.02), INK)
	_box(pose, Vector3(0,2.65,-0.26), Vector3(0.36,0.14,0.02), Color("f4f1dc"))


## 路邊取締的警察：站在三腳架測速儀後面，螢光背心與警帽
static func _officer() -> ArrayMesh:
	var p := preload("res://scripts/core/profile_mesh.gd").new()
	var navy := Color("1d2a4d")
	for x in [-0.09, 0.09]:
		p.tube(navy, Vector3(x,0.04,0.75), Vector3(x,0.88,0.75), 0.075, 0.09)
	p.profile(Color("d6e02a"), Vector3(0,1.15,0.75), [[-0.3,0.18,0.12,0],[0.1,0.2,0.13,0],[0.24,0.2,0.1,0],[0.3,0.08,0.08,0]])
	p.tube(Color("e8ebe6"), Vector3(0,1.08,0.75), Vector3(0,1.14,0.75), 0.2, 0.2, 12)
	for x in [-1, 1]:
		p.tube(navy, Vector3(x*0.2,1.36,0.75), Vector3(x*0.08,1.2,0.25), 0.055, 0.045)
	p.oval(Color("dead85"), Vector3(0,1.6,0.75), Vector3(0.1,0.13,0.11))
	p.tube(navy, Vector3(0,1.66,0.75), Vector3(0,1.75,0.75), 0.12, 0.15, 12)
	for a in [0.5, 2.6, 4.7]:
		p.tube(Color("2b2d31"), Vector3(cos(a)*0.4,0,sin(a)*0.4), Vector3(0,1.15,0), 0.018, 0.018, 5)
	p.oval(Color("2b2d31"), Vector3(0,1.25,0), Vector3(0.13,0.12,0.2), 8)
	p.tube(Color("55606c"), Vector3(0,1.25,-0.15), Vector3(0,1.25,-0.32), 0.07, 0.08)
	return p.finish()


## 公車站牌（樣式待查）：綠底白字，正反面都看得到
func _bus_stop(pose: Transform3D) -> void:
	_box(pose, Vector3(0,1.3,0), Vector3(0.081,2.6,0.081), STEEL)
	_box(pose, Vector3(0,2.25,0), Vector3(0.62,0.8,0.05), Color.WHITE)
	_box(pose, Vector3(0,2.25,0), Vector3(0.56,0.74,0.07), GREEN)
	for turn: float in [0.0, PI]:
		var face := pose.rotated_local(Vector3.UP, turn)
		_glyph("公車", face.translated_local(Vector3(0,2.36,0.045)), 0.24, Color.WHITE)
		_glyph("站牌", face.translated_local(Vector3(0,2.1,0.045)), 0.24, Color.WHITE)


## 讓路線（§172）：白色倒三角形，路口沒有行人穿越道時線前加兩條平行白虛線
## （線寬 30cm、線段 60cm、間距 40cm、兩線相隔 30cm）。三角形尺寸待查，暫用底 0.9m、長 1.8m。
func _yield_line(a: Vector2, b: Vector2, f: Vector2) -> void:
	var st := arrows.at((a + b) / 2)
	var u := a.direction_to(b)
	var w := a.distance_to(b)
	var y := 0.032
	for back: float in [0.0, 0.6]:
		var x := 0.0
		while x < w:
			var x2 := minf(x + 0.6, w)
			var p0 := a + u * x - f * back
			var p1 := a + u * x2 - f * back
			MeshUtil.add_ground_quad(st, p0, p1, p1 - f * 0.3, p0 - f * 0.3, y)
			x += 1.0
	var n := maxi(1, int(w / 1.5))
	for k in n:
		var c := a + u * (w * (k + 0.5) / n) - f * 1.5
		MeshUtil.add_ground_tri(st, c - u * 0.45, c + u * 0.45, c - f * 1.8, y)


## 網狀線（§173）：黃色，外框線寬 20cm，內部斜線與行車方向夾 45°、線寬 10cm、間隔 1.5m（規定 1–5m），兩向交叉
func _grid(poly: PackedVector2Array, main: Vector2) -> void:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	c /= poly.size()
	var st := yellows.at(c)
	var y := 0.031
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		var inward := (c - (p + q) / 2).normalized() * 0.2
		MeshUtil.add_ground_quad(st, p, q, q + inward, p + inward, y)
	for d: Vector2 in [main.rotated(PI / 4), main.rotated(-PI / 4)]:
		_stripes(st, poly, d, 0.1, 1.5)


## 多邊形內沿 d 方向的平行斜紋：線寬 width，每 pitch 公尺一條
static func _stripes(st: SurfaceTool, poly: PackedVector2Array, d: Vector2, width: float, pitch: float) -> void:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	c /= poly.size()
	var n := d.orthogonal()
	var lo := INF
	var hi := -INF
	for p in poly:
		lo = minf(lo, (p - c).dot(n))
		hi = maxf(hi, (p - c).dot(n))
	var t := lo + pitch / 2
	while t < hi:
		var mid: Vector2 = c + n * t
		for piece in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([mid - d * 60.0, mid + d * 60.0]), poly):
			var p0: Vector2 = piece[0]
			var p1: Vector2 = piece[piece.size() - 1]
			MeshUtil.add_ground_quad(st, p0 - n * width / 2, p1 - n * width / 2, p1 + n * width / 2, p0 + n * width / 2, 0.031)
		t += pitch


## 島頭立面漆黃黑相間（條文待查）：a→b 為島頭那一邊，out 朝外（朝路口）
func _nose(a: Vector2, b: Vector2, out: Vector2) -> void:
	var w := a.distance_to(b)
	var n := 6
	var pose := Transform3D(Basis(Vector3.UP, atan2(out.x, out.y)), Vector3(a.x, 0, a.y))
	var u := a.direction_to(b)
	for k in n:
		var p := a + u * w * (k + 0.5) / n + out * 0.02
		var xf := Transform3D(pose.basis, Vector3(p.x, 0, p.y))
		_box(xf, Vector3(0, MapBuilder.CURB_H / 2 + 0.01, 0), Vector3(w / n, MapBuilder.CURB_H + 0.02, 0.03), Color.GOLD if k % 2 == 0 else INK)
