## 依車道推算標誌位置，不代表現場調查資料。局部座標 -Z 朝行車方向。
extends RefCounted

const FONT := preload("res://fonts/default_font.tres")
const STEEL := Color("77868e")
const GREEN := Color("006448")
const RED := Color("dc2527")
const INK := Color("162435")
const LANE := 3.3

var frames := TiledMesh.new()
var markings := {}
var root: Node3D


func build(parent: Node3D, map: LaneMap) -> void:
	root = parent
	for stop in map.stop_lines:
		var pose := _pose((stop.a + stop.b) / 2, stop.dir)
		var width: float = stop.a.distance_to(stop.b)
		if stop.kind == "car":
			_paint("機車", pose.translated_local(Vector3(0, 0, -1.6)))
		if stop.kind == "scooter" or map.data.lanes[0].has("j1"):
			continue
		_roadside(pose.translated_local(Vector3(width/2 + 0.85, 0, 16)), true)
		_paint("慢", pose.translated_local(Vector3(0, 0, 18)))
		_overhead(pose.translated_local(Vector3(0, 0, 23)), width, "測試路口")
	for lane in map.data.lanes:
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
		_roadside(pose.translated_local(Vector3(2.26,0,0)), light)
		if lane.n >= 3 and not lane.road.is_empty() and pts[0].distance_to(pts[1]) > 56:
			var dir := pts[0].direction_to(pts[1])
			var frame := _pose(pts[0] + dir*39, dir)
			_overhead(frame.translated_local(Vector3(-LANE*(lane.n-1)/2,0,0)), LANE*lane.n, lane.road)
			if not light:
				_paint("慢", frame.translated_local(Vector3(0,0,23)))
	frames.commit(root, MeshUtil.vertex_color_mat(), true)
	for word in markings:
		var mesh := TextMesh.new()
		mesh.font = FONT
		mesh.font_size = 64
		mesh.pixel_size = 0.026
		mesh.depth = 0.0
		mesh.text = word
		mesh.material = MeshUtil.mat(Color.WHITE)
		MapBuilder._multimesh(root, markings[word], mesh)


static func _pose(pos: Vector2, dir: Vector2) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.y)), Vector3(pos.x,0,pos.y))


func _paint(word: String, pose: Transform3D) -> void:
	if not markings.has(word):
		markings[word] = {}
	pose.origin.y = 0.035
	pose.basis *= Basis(Vector3.RIGHT, -PI/2) * Basis.from_scale(Vector3(1, 2.4 if word == "慢" else 1.15, 1))
	MapBuilder._put(markings[word], Geom.v2(pose.origin), pose)


func _box(pose: Transform3D, pos: Vector3, size: Vector3, color: Color) -> void:
	var st := frames.at(Geom.v2(pose.origin))
	st.set_color(color)
	MeshUtil.add_box(st, size, pose.translated_local(pos))


## 正面朝向駕駛的三角警告牌與圓形禁制牌
func _face(pose: Transform3D, color: Color, radius: float, sides: int) -> void:
	var st := frames.at(Geom.v2(pose.origin))
	st.set_color(color)
	st.set_normal(pose.basis.z)
	for i in sides:
		st.add_vertex(pose.origin)
		for j in [i, i+1]:
			var a: float = TAU*j/sides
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
	root.add_child(label)
