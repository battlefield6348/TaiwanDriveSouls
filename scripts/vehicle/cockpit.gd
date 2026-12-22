class_name Cockpit
extends Node3D
## 汽車座艙：車頂、柱子、門板、儀表台、方向盤、中控與後照鏡外殼。只讀車輛 snapshot，不影響駕駛與判定。
## 前方為 -z、駕駛座在左。目前是灰模（只有簡單形狀），用來決定視野與比例。

## 每種車一組參數，鏡頭位置、視野、方向盤大小可各自調整。
## mirrors：鏡面位置、鏡面大小、鏡面轉向駕駛的角度、取景相機位置、取景朝向（PI＝正後方）
const SEDAN := {
	"eye": Vector3(-0.35, 1.27, 0.25), "fov": 62.0, "pitch": deg_to_rad(2),
	"wheel_pos": Vector3(-0.35, 0.85, -0.3), "wheel_radius": 0.17,
	"mirrors": [
		{"quad": Vector3(-0.99, 0.99, -0.72), "size": Vector2(0.2, 0.12), "turn": 0.45, "cam": Vector3(-1.0, 1.0, -0.9), "yaw": PI - 0.12},
		{"quad": Vector3(0.95, 0.99, -1.15), "size": Vector2(0.2, 0.12), "turn": -0.6, "cam": Vector3(1.0, 1.0, -0.9), "yaw": PI + 0.2},
		{"quad": Vector3(0, 1.45, -0.2), "size": Vector2(0.17, 0.045), "turn": -0.3, "cam": Vector3(0, 1.3, 1.45), "yaw": PI},
	],
}

const AMBER := VehicleVisuals.AMBER
const PAINT := VehicleVisuals.PAINT
const SKIRT := VehicleVisuals.SKIRT
const DARK := Color(0.09, 0.09, 0.1)
const PANEL := Color(0.17, 0.17, 0.18)
const SOFT := Color(0.24, 0.24, 0.25)
const LINER := Color(0.45, 0.44, 0.42)
const SEAT := Color(0.2, 0.2, 0.21)
const SCREEN := Color(0.02, 0.03, 0.04)

static var _mats := {}

var cfg: Dictionary
var _wheel: Node3D
var _needle: Node3D
var _speed_label: Label3D
var _lamps := {}   # 名稱 -> StandardMaterial3D


static func build(parent: Node3D, config: Dictionary) -> Cockpit:
	var c := Cockpit.new()
	c.cfg = config
	parent.add_child(c)
	c._outer_shell()
	c._cabin()
	c._dashboard()
	c._steering_wheel()
	c._cluster()
	c._mirror_shells()
	return c


## 車內材質不接收陰影：車頂影子會讓整個車內一片漆黑
static func _mat(color: Color) -> StandardMaterial3D:
	if not _mats.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.disable_receive_shadows = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[color] = m
	return _mats[color]


func _box(p: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	return MeshUtil.box(p, size, pos, color, _mat(color))


## 兩點之間的長條（柱子用）
func _beam(a: Vector3, b: Vector3, size: Vector2, color: Color) -> void:
	var m := _box(self, Vector3(size.x, size.y, a.distance_to(b)), Vector3.ZERO, color)
	m.transform = Transform3D(Basis.looking_at(b - a), (a + b) / 2)


## 側面輪廓（Vector2(z, y)）沿 x 方向拉長
func _prism(outline: PackedVector2Array, x0: float, x1: float, color: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var at := func(p: Vector2, x: float) -> Vector3: return Vector3(x, p.y, p.x)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		for v in [at.call(a, x0), at.call(b, x0), at.call(b, x1), at.call(a, x0), at.call(b, x1), at.call(a, x1)]:
			st.add_vertex(v)
	var tris := Geometry2D.triangulate_polygon(outline)
	for x in [x0, x1]:
		for t in tris:
			st.add_vertex(at.call(outline[t], x))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat(color)
	add_child(mi)


## 車頂與車門外板：車身模型窗沿以上切掉了，從後照鏡與車外看得到的部分在這裡補上
func _outer_shell() -> void:
	_box(self, Vector3(1.42, 0.03, 1.18), Vector3(0, 1.55, 0.44), PAINT)
	for sx in [-1, 1]:
		_box(self, Vector3(0.03, 0.4, 2.02), Vector3(sx * 0.9, 0.7, -0.15), PAINT)
		_box(self, Vector3(0.03, 0.19, 2.02), Vector3(sx * 0.9, 0.405, -0.15), SKIRT)
		_box(self, Vector3(0.36, 0.03, 0.62), Vector3(sx * 0.72, 0.845, -1.24), PAINT)   # 葉子板後段（模型這裡有缺口）
		for z in [-0.12, 0.86]:
			_box(self, Vector3(0.04, 0.03, 0.14), Vector3(sx * 0.91, 0.8, z), SKIRT)   # 門把


## 車頂內襯、柱子、門板、座椅
func _cabin() -> void:
	_box(self, Vector3(1.42, 0.02, 1.16), Vector3(0, 1.525, 0.44), LINER)
	_beam(Vector3(-0.71, 1.522, -0.14), Vector3(0.71, 1.522, -0.14), Vector2(0.05, 0.03), DARK)   # 擋風玻璃上緣
	_beam(Vector3(-0.72, 1.51, 1.0), Vector3(0.72, 1.51, 1.0), Vector2(0.07, 0.07), DARK)
	for sx in [-1, 1]:
		_beam(Vector3(sx * 0.86, 0.9, -0.98), Vector3(sx * 0.71, 1.52, -0.14), Vector2(0.035, 0.06), DARK)   # A 柱，刻意做細
		_beam(Vector3(sx * 0.71, 1.52, -0.14), Vector3(sx * 0.72, 1.52, 1.0), Vector2(0.05, 0.05), DARK)
		_beam(Vector3(sx * 0.82, 0.88, 0.5), Vector3(sx * 0.72, 1.51, 0.5), Vector2(0.06, 0.12), DARK)      # B 柱
		_beam(Vector3(sx * 0.72, 1.51, 1.0), Vector3(sx * 0.82, 0.88, 1.36), Vector2(0.08, 0.12), DARK)     # C 柱
		_box(self, Vector3(0.06, 0.52, 2.2), Vector3(sx * 0.85, 0.6, 0.1), PANEL)                             # 門板
		_box(self, Vector3(0.09, 0.04, 2.2), Vector3(sx * 0.85, 0.87, 0.1), SOFT)                             # 窗沿
		_box(self, Vector3(0.1, 0.05, 0.55), Vector3(sx * 0.78, 0.68, 0.05), SOFT)                            # 扶手
		_box(self, Vector3(0.5, 0.14, 0.5), Vector3(sx * 0.36, 0.5, 0.35), SEAT)
		_box(self, Vector3(0.48, 0.6, 0.12), Vector3(sx * 0.36, 0.82, 0.66), SEAT)
		_box(self, Vector3(0.24, 0.16, 0.09), Vector3(sx * 0.36, 1.2, 0.7), SEAT)
	_box(self, Vector3(1.6, 0.03, 2.4), Vector3(0, 0.32, 0.1), DARK)          # 地毯
	_box(self, Vector3(1.4, 0.18, 0.5), Vector3(0, 0.5, 1.1), SEAT)           # 後座
	_box(self, Vector3(1.4, 0.45, 0.12), Vector3(0, 0.75, 1.32), SEAT)


## 儀表台（低而平，不擋路面）、出風口、中控螢幕與中央鞍座
func _dashboard() -> void:
	_prism(PackedVector2Array([Vector2(-1.0, 0.86), Vector2(-0.62, 0.87), Vector2(-0.5, 0.855), Vector2(-0.47, 0.83),
		Vector2(-0.52, 0.8), Vector2(-1.0, 0.75)]), -0.82, 0.82, SOFT)
	_prism(PackedVector2Array([Vector2(-1.0, 0.8), Vector2(-0.53, 0.8), Vector2(-0.5, 0.74), Vector2(-0.6, 0.5), Vector2(-1.0, 0.45)]), -0.82, 0.82, PANEL)
	for x in [-0.72, 0.0, 0.16, 0.72]:
		_box(self, Vector3(0.13, 0.05, 0.02), Vector3(x if absf(x) > 0.5 else x + 0.02, 0.815, -0.487), DARK)   # 出風口
	var screen := Node3D.new()   # 中控螢幕，微微轉向駕駛
	screen.position = Vector3(0.09, 0.905, -0.55)
	screen.rotation = Vector3(-0.12, -0.18, 0)
	add_child(screen)
	_box(screen, Vector3(0.29, 0.13, 0.015), Vector3.ZERO, DARK)
	_box(screen, Vector3(0.275, 0.115, 0.004), Vector3(0, 0, 0.008), SCREEN)
	_prism(PackedVector2Array([Vector2(-0.6, 0.74), Vector2(-0.5, 0.74), Vector2(-0.3, 0.58), Vector2(0.45, 0.6), Vector2(0.45, 0.33), Vector2(-0.6, 0.33)]), -0.12, 0.12, PANEL)
	_box(self, Vector3(0.035, 0.09, 0.04), Vector3(0, 0.62, -0.18), DARK)     # 排檔桿
	_box(self, Vector3(0.05, 0.03, 0.07), Vector3(0, 0.67, -0.18), SOFT)
	_box(self, Vector3(0.18, 0.06, 0.32), Vector3(0, 0.64, 0.28), SOFT)       # 中央扶手


func _steering_wheel() -> void:
	var pivot := Node3D.new()
	pivot.position = cfg.wheel_pos
	pivot.rotation.x = -0.42   # 盤面朝向駕駛
	add_child(pivot)
	_wheel = Node3D.new()
	pivot.add_child(_wheel)
	var r: float = cfg.wheel_radius
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = r - 0.026
	torus.outer_radius = r
	torus.rings = 48
	torus.ring_segments = 12
	rim.mesh = torus
	rim.rotation.x = PI / 2
	rim.material_override = _mat(DARK)
	_wheel.add_child(rim)
	_box(_wheel, Vector3(r * 0.72, r * 0.55, 0.035), Vector3(0, 0, -0.012), PANEL)
	for sx in [-1, 1]:
		_box(_wheel, Vector3(r * 0.6, 0.032, 0.018), Vector3(sx * r * 0.62, 0.0, -0.012), PANEL)
	_box(_wheel, Vector3(0.035, r * 0.65, 0.018), Vector3(0, -r * 0.6, -0.012), PANEL)
	var column := _box(pivot, Vector3(0.09, 0.08, 0.3), Vector3(0, -0.01, -0.17), DARK)
	column.name = "Column"
	for sx in [-1, 1]:   # 方向燈撥桿、雨刷撥桿
		_box(pivot, Vector3(0.13, 0.014, 0.014), Vector3(sx * 0.1, 0.02, -0.06), DARK)


## 儀表：從方向盤上緣內側看得到
func _cluster() -> void:
	var x: float = cfg.wheel_pos.x
	_prism(PackedVector2Array([Vector2(-0.72, 0.86), Vector2(-0.68, 0.98), Vector2(-0.58, 0.985), Vector2(-0.59, 0.975), Vector2(-0.65, 0.968), Vector2(-0.63, 0.84)]),
		x - 0.2, x + 0.2, DARK)
	var face := Node3D.new()
	face.position = Vector3(x, 0.915, -0.61)
	face.rotation.x = -0.25
	add_child(face)
	_box(face, Vector3(0.36, 0.115, 0.008), Vector3.ZERO, SCREEN)
	_needle = Node3D.new()
	_needle.position = Vector3(-0.1, 0.0, 0.008)
	face.add_child(_needle)
	var needle := MeshUtil.box(_needle, Vector3(0.005, 0.042, 0.002), Vector3(0, 0.021, 0), AMBER, MeshUtil.lamp_mat(AMBER))
	MeshUtil.set_lamp(needle.material_override, true)
	_speed_label = _text(face, "0", 72, Vector3(0.04, 0.014, 0.007), Color(0.9, 0.95, 1))
	_text(face, "km/h", 28, Vector3(0.1, 0.004, 0.007), Color(0.6, 0.65, 0.7))
	var green := Color(0.2, 1, 0.3)
	var red := Color(1, 0.15, 0.1)
	for ind in [   # 名稱、顏色、儀表上的 x 位置
		["turn_l", green, -0.165], ["high", Color(0.3, 0.6, 1), -0.02], ["fog", green, 0.01],
		["belt", red, 0.04], ["park", red, 0.07], ["engine", AMBER, 0.1], ["turn_r", green, 0.165],
	]:
		_lamps[ind[0]] = MeshUtil.lamp_mat(ind[1])
		MeshUtil.box(face, Vector3(0.016, 0.01, 0.003), Vector3(ind[2], 0.046, 0.006), ind[1], _lamps[ind[0]])


func _text(p: Node3D, text: String, size: int, pos: Vector3, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.0006
	l.position = pos
	l.modulate = color
	l.outline_size = 0
	p.add_child(l)
	return l


## 後照鏡外殼；鏡面由 Vehicle 建立（要輪流更新畫面）
func _mirror_shells() -> void:
	for m in cfg.mirrors:
		var inside: bool = absf(m.quad.x) < 0.5
		var shell := _box(self, Vector3(m.size.x + 0.025, m.size.y + 0.025, 0.03 if inside else 0.07), Vector3.ZERO, DARK)
		var basis := Basis(Vector3.UP, m.turn)
		shell.transform = Transform3D(basis, m.quad - basis.z * (0.017 if inside else 0.037))
		if inside:
			_beam(m.quad + Vector3(0, 0.03, -0.02), Vector3(m.quad.x, 1.52, -0.14), Vector2(0.02, 0.02), DARK)
		else:
			_beam(Vector3(signf(m.quad.x) * 0.86, 0.9, m.quad.z + 0.02), m.quad + Vector3(0, -0.05, -0.03), Vector2(0.05, 0.03), DARK)


func apply(snap: Dictionary) -> void:
	var blink := fmod(snap.t, VehicleControls.BLINK_PERIOD) < VehicleControls.BLINK_PERIOD / 2
	for state in [
		["turn_l", blink and (snap.hazard or snap.turn == -1)], ["turn_r", blink and (snap.hazard or snap.turn == 1)],
		["high", snap.high], ["fog", snap.fog_front], ["belt", snap.engine and not snap.belt],
		["park", snap.engine and snap.parked], ["engine", not snap.engine],
	]:
		MeshUtil.set_lamp(_lamps[state[0]], state[1])
	_wheel.rotation.z = snap.steer * Vehicle.SPECS.car.wheel_turns   # 左轉（steer > 0）從駕駛看是逆時針
	var kmh: float = absf(snap.speed) * 3.6
	_needle.rotation.z = deg_to_rad(120) - kmh / 140.0 * deg_to_rad(240)
	_speed_label.text = "%d" % roundi(kmh)
