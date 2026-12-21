class_name VehicleVisuals
## 車輛外觀與車燈。玩家車與結算重播的「幽靈車」共用，燈號由 snapshot 驅動。
## 前方為 -z；汽車駕駛座在左（台灣左駕）。

const AMBER := Color(1, 0.55, 0.05)
const RED := Color(1, 0.08, 0.05)
const WHITE := Color(1, 0.97, 0.9)
const BLUE_WHITE := Color(0.85, 0.92, 1)

const SEDAN := preload("res://assets/vehicles/sedan.glb")
const BODY_SCALE := Vector3(1.2, 1.115, 1.765)
const WHEEL_R := 0.34
const PAINT := Color(0.88, 0.37, 0.27)   # 對照 Kenney 色票的車身紅
const SKIRT := Color(0.42, 0.43, 0.51)
const LINER := Color(0.6, 0.58, 0.55)
const CARPET := Color(0.13, 0.13, 0.14)
const TRIM := Color(0.2, 0.2, 0.21)
const DOOR := Color(0.27, 0.27, 0.28)
const DASH := Color(0.24, 0.23, 0.22)
const DASH_TOP := Color(0.16, 0.16, 0.17)
const SEAT := Color(0.3, 0.29, 0.28)

static var _lower_body: ArrayMesh
static var _interior_mats := {}

var lamps := {}   # 名稱 -> [StandardMaterial3D]
var _wheels: Array = []   # {node, front}
var _wheel: Node3D        # 方向盤
var _needle: Node3D
var _speed_label: Label3D
var _last_t := 0.0
var _spin := 0.0


## interior：玩家自己的車才做車內空間與儀表；重播用的幽靈車只要外觀
static func build(parent: Node3D, kind: String, interior := false) -> VehicleVisuals:
	var v := VehicleVisuals.new()
	if kind == "car":
		v._car(parent, interior)
	else:
		v._scooter(parent)
	return v


func _lamp(parent: Node3D, name: String, size: Vector3, pos: Vector3, color: Color) -> void:
	var m := MeshUtil.lamp_mat(color)
	MeshUtil.box(parent, size, pos, color, m)
	if not lamps.has(name):
		lamps[name] = []
	lamps[name].append(m)


## 外觀：Kenney Car Kit 轎車（CC0），原模型 1.5×2.55m、車頭朝 +z，
## 車身拉成 1.8×4.5m，輪子另外等比縮放保持正圓。
func _car(p: Node3D, interior: bool) -> void:
	var model: Node3D = SEDAN.instantiate()
	model.rotation.y = PI
	p.add_child(model)
	var body: MeshInstance3D = model.get_node("body")
	body.scale = BODY_SCALE
	body.position *= BODY_SCALE
	if interior:   # 自己的車：模型車艙太窄、A 柱擋在駕駛正前方，窗沿以上改用自己做的車艙
		body.mesh = _below_beltline(body.mesh)
	for n in ["wheel-front-left", "wheel-front-right", "wheel-back-left", "wheel-back-right"]:
		var w: Node3D = model.get_node(n)
		w.position = Vector3(w.position.x * BODY_SCALE.x * 1.12, WHEEL_R, w.position.z * BODY_SCALE.z * 1.12)
		w.scale = Vector3.ONE * WHEEL_R / 0.3
		_wheels.append({"node": w, "front": n.begins_with("wheel-front")})
	for sx in [-1, 1]:
		_lamp(p, "head", Vector3(0.32, 0.1, 0.03), Vector3(sx * 0.58, 0.72, -2.06), WHITE)
		_lamp(p, "high", Vector3(0.14, 0.1, 0.03), Vector3(sx * 0.34, 0.72, -2.06), BLUE_WHITE)
		_lamp(p, "fog_front", Vector3(0.18, 0.07, 0.03), Vector3(sx * 0.6, 0.38, -2.24), WHITE)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.1, 0.1, 0.03), Vector3(sx * 0.8, 0.72, -2.06), AMBER)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.1, 0.1, 0.03), Vector3(sx * 0.8, 0.72, 2.06), AMBER)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.03, 0.05, 0.14), Vector3(sx * 0.91, 0.76, -1.45), AMBER)
		_lamp(p, "brake", Vector3(0.28, 0.1, 0.03), Vector3(sx * 0.55, 0.72, 2.06), RED)
		_lamp(p, "reverse", Vector3(0.1, 0.08, 0.03), Vector3(sx * 0.32, 0.72, 2.06), WHITE)
		MeshUtil.box(p, Vector3(0.21, 0.14, 0.05), Vector3(sx * 0.95, 0.96, -0.82), Color(0.1, 0.1, 0.1))  # 後照鏡殼（鏡面在其後方）
	_lamp(p, "brake", Vector3(0.4, 0.04, 0.03), Vector3(0, 1.36, 1.03), RED)  # 第三煞車燈
	_lamp(p, "fog_rear", Vector3(0.14, 0.07, 0.03), Vector3(-0.5, 0.38, 2.24), RED)
	if interior:
		_cabin(p)


## NPC 用：把 Kenney 車型（車身＋四輪）烘成單一網格，比例與玩家車相同，給 MultiMesh 一次畫完
static func bake_car(scene: PackedScene) -> ArrayMesh:
	var model: Node3D = scene.instantiate()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var turn := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)   # 模型車頭朝 +z，轉成 -z
	var mat: Material
	for n in model.get_children():
		if not n is MeshInstance3D:
			continue
		var xf: Transform3D
		if n.name in ["wheel-front-left", "wheel-front-right", "wheel-back-left", "wheel-back-right"]:
			var pos := Vector3(n.position.x * BODY_SCALE.x * 1.12, WHEEL_R, n.position.z * BODY_SCALE.z * 1.12)
			xf = Transform3D(n.basis.scaled(Vector3.ONE * WHEEL_R / 0.3), pos)
		else:
			xf = Transform3D(Basis.from_scale(BODY_SCALE), Vector3.ZERO) * n.transform
		for i in n.mesh.get_surface_count():
			st.append_from(n.mesh, i, turn * xf)
			mat = n.mesh.surface_get_material(i)
	model.free()
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


## NPC 機車連騎士（戴安全帽），合併成單一頂點色網格
static func bake_scooter(paint: Color, shirt: Color, helmet: Color) -> ArrayMesh:
	var dark := Color(0.08, 0.08, 0.09)
	var pants := Color(0.18, 0.2, 0.28)
	var parts := [
		[Vector3(0.12, 0.42, 0.42), Vector3(0, 0.21, -0.62), dark],    # 前輪
		[Vector3(0.12, 0.42, 0.42), Vector3(0, 0.21, 0.6), dark],      # 後輪
		[Vector3(0.55, 0.42, 1.45), Vector3(0, 0.5, 0.05), paint],     # 車身
		[Vector3(0.42, 0.1, 0.7), Vector3(0, 0.76, 0.32), dark],       # 座墊
		[Vector3(0.5, 0.6, 0.12), Vector3(0, 0.82, -0.62), paint],     # 前擋
		[Vector3(0.66, 0.05, 0.05), Vector3(0, 1.08, -0.55), dark],    # 把手
		[Vector3(0.36, 0.16, 0.5), Vector3(0, 0.9, 0.12), pants],      # 大腿
		[Vector3(0.34, 0.4, 0.14), Vector3(0, 0.65, -0.18), pants],    # 小腿
		[Vector3(0.38, 0.55, 0.24), Vector3(0, 1.25, 0.3), shirt],     # 軀幹
		[Vector3(0.09, 0.09, 0.6), Vector3(-0.22, 1.25, -0.1), shirt], # 左手
		[Vector3(0.09, 0.09, 0.6), Vector3(0.22, 1.25, -0.1), shirt],  # 右手
		[Vector3(0.28, 0.28, 0.3), Vector3(0, 1.68, 0.28), helmet],    # 安全帽
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.set_color(p[2])
		MeshUtil.add_box(st, p[0], Transform3D(Basis(), p[1]))
	var mesh := st.commit()
	mesh.surface_set_material(0, MeshUtil.vertex_color_mat())
	return mesh


## 只留窗沿以下的車身（模型座標 y 0.66 ≈ 實際高度 0.9m）
static func _below_beltline(mesh: Mesh) -> ArrayMesh:
	if _lower_body:
		return _lower_body
	var arr := mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for i in range(0, idx.size(), 3):
		if (vs[idx[i]].y + vs[idx[i + 1]].y + vs[idx[i + 2]].y) / 3.0 < 0.66:
			keep.append_array([idx[i], idx[i + 1], idx[i + 2]])
	arr[Mesh.ARRAY_INDEX] = keep
	_lower_body = ArrayMesh.new()
	_lower_body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_lower_body.surface_set_material(0, mesh.surface_get_material(0))
	return _lower_body


## 車內材質不接收陰影：車頂影子會讓整個車內一片漆黑
static func _imat(color: Color) -> StandardMaterial3D:
	if not _interior_mats.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.disable_receive_shadows = true
		_interior_mats[color] = m
	return _interior_mats[color]


func _ibox(p: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	return MeshUtil.box(p, size, pos, color, _imat(color))


## 車艙與車內（駕駛座在左，眼睛約在 (-0.37, 1.2, 0.25)）。窗沿高 0.88、車頂 1.43，
## 四門轎車：前窗 z -0.95~0.3、B 柱 0.3~0.42、後窗到 C 柱 1.0
func _cabin(p: Node3D) -> void:
	_ibox(p, Vector3(1.46, 0.04, 1.36), Vector3(0, 1.45, 0.34), PAINT)                 # 車頂外板
	_ibox(p, Vector3(1.42, 0.03, 1.3), Vector3(0, 1.415, 0.34), LINER)                # 車頂內襯
	for sx in [-1, 1]:
		_beam(p, Vector3(sx * 0.8, 0.88, -0.98), Vector3(sx * 0.71, 1.44, -0.32), 0.09, PAINT)  # A 柱
		_beam(p, Vector3(sx * 0.79, 0.88, 0.36), Vector3(sx * 0.72, 1.44, 0.36), 0.12, PAINT)   # B 柱
		_beam(p, Vector3(sx * 0.72, 1.44, 1.0), Vector3(sx * 0.8, 0.88, 1.36), 0.12, PAINT)    # C 柱
	for sx in [-1, 1]:   # 車門外板：模型側面是一片連到車頂的大三角形，切掉車艙後要補
		_ibox(p, Vector3(0.03, 0.4, 2.02), Vector3(sx * 0.9, 0.7, -0.15), PAINT)
		_ibox(p, Vector3(0.03, 0.19, 2.02), Vector3(sx * 0.9, 0.405, -0.15), SKIRT)
		for z in [-0.98, 0.36]:
			_ibox(p, Vector3(0.035, 0.56, 0.015), Vector3(sx * 0.9, 0.62, z), Color(0.25, 0.1, 0.08))  # 門縫
		for z in [-0.12, 0.86]:
			_ibox(p, Vector3(0.04, 0.03, 0.14), Vector3(sx * 0.91, 0.8, z), SKIRT)                     # 門把
	_beam(p, Vector3(-0.71, 1.44, -0.32), Vector3(0.71, 1.44, -0.32), 0.07, PAINT)    # 擋風玻璃上緣
	_beam(p, Vector3(-0.72, 1.44, 1.0), Vector3(0.72, 1.44, 1.0), 0.07, PAINT)        # 後擋風玻璃上緣
	_ibox(p, Vector3(1.6, 0.03, 2.2), Vector3(0, 0.32, 0.0), CARPET)                  # 地毯
	for sx in [-1, 1]:
		_ibox(p, Vector3(0.06, 0.56, 1.95), Vector3(sx * 0.84, 0.6, 0.0), DOOR)          # 門板
		_ibox(p, Vector3(0.1, 0.05, 0.6), Vector3(sx * 0.79, 0.74, 0.1), TRIM)           # 扶手
		_ibox(p, Vector3(0.08, 0.03, 1.95), Vector3(sx * 0.82, 0.885, 0.0), TRIM)        # 窗沿
	_ibox(p, Vector3(1.5, 0.3, 0.12), Vector3(0, 0.82, 1.3), CARPET)                   # 後擋風玻璃下方置物板
	# 儀表板
	_ibox(p, Vector3(1.64, 0.3, 0.46), Vector3(0, 0.72, -0.82), DASH)
	_ibox(p, Vector3(1.78, 0.05, 0.34), Vector3(0, 0.88, -0.88), DASH_TOP)                  # 儀表板上緣蓋到兩側翼子板
	_ibox(p, Vector3(0.48, 0.03, 0.2), Vector3(-0.37, 0.95, -0.72), DASH_TOP)           # 儀表遮光罩
	_ibox(p, Vector3(0.2, 0.36, 0.5), Vector3(0, 0.5, -0.45), DASH)                    # 中央控制台
	_ibox(p, Vector3(0.18, 0.1, 0.7), Vector3(0, 0.6, 0.25), TRIM)                     # 中央扶手
	_ibox(p, Vector3(0.3, 0.16, 0.02), Vector3(0.05, 0.74, -0.59), Color(0.05, 0.06, 0.08))  # 中控螢幕
	_cluster(p)
	_steering(p)
	# 座椅：副駕看得到，駕駛座在視線後方只做椅背邊
	_seat(p, Vector3(0.4, 0, 0.35))
	_seat(p, Vector3(-0.37, 0, 0.35))
	_ibox(p, Vector3(1.4, 0.18, 0.5), Vector3(0, 0.5, 1.0), SEAT)                       # 後座
	_ibox(p, Vector3(1.4, 0.45, 0.12), Vector3(0, 0.8, 1.2), SEAT)


## 兩點之間的長條（柱子用）
func _beam(p: Node3D, a: Vector3, b: Vector3, thick: float, color: Color) -> void:
	var m := _ibox(p, Vector3(thick, thick, a.distance_to(b)), (a + b) / 2, color)
	m.look_at_from_position((a + b) / 2, b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.FORWARD)


func _seat(p: Node3D, at: Vector3) -> void:
	_ibox(p, Vector3(0.5, 0.14, 0.5), at + Vector3(0, 0.5, 0), SEAT)
	var back := _ibox(p, Vector3(0.5, 0.62, 0.12), at + Vector3(0, 0.86, 0.3), SEAT)
	back.rotation.x = 0.2
	_ibox(p, Vector3(0.26, 0.16, 0.1), at + Vector3(0, 1.28, 0.38), SEAT)              # 頭枕


## 儀表：時速錶指針、時速數字與指示燈，面向駕駛
func _cluster(p: Node3D) -> void:
	var face := Node3D.new()
	face.position = Vector3(-0.37, 0.87, -0.64)
	face.rotation.x = -0.35
	p.add_child(face)
	_ibox(face, Vector3(0.42, 0.13, 0.01), Vector3.ZERO, Color(0.03, 0.03, 0.04))
	var dial := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.055
	disc.bottom_radius = 0.055
	disc.height = 0.005
	disc.radial_segments = 24
	dial.mesh = disc
	dial.material_override = MeshUtil.mat(Color(0.15, 0.17, 0.2))
	dial.rotation.x = PI / 2
	dial.position = Vector3(-0.08, 0, 0.008)
	face.add_child(dial)
	_needle = Node3D.new()
	_needle.position = Vector3(-0.08, 0, 0.013)
	face.add_child(_needle)
	var needle := _ibox(_needle, Vector3(0.006, 0.05, 0.003), Vector3(0, 0.025, 0), Color(1, 0.35, 0.1))
	needle.material_override = MeshUtil.lamp_mat(Color(1, 0.35, 0.1))
	MeshUtil.set_lamp(needle.material_override, true)
	_speed_label = Label3D.new()
	_speed_label.font_size = 64
	_speed_label.pixel_size = 0.0006
	_speed_label.position = Vector3(0.08, 0.01, 0.01)
	_speed_label.modulate = Color(0.9, 0.95, 1)
	_speed_label.outline_size = 0
	face.add_child(_speed_label)
	var unit := Label3D.new()
	unit.text = "km/h"
	unit.font_size = 32
	unit.pixel_size = 0.0006
	unit.position = Vector3(0.08, -0.035, 0.01)
	unit.modulate = Color(0.6, 0.65, 0.7)
	unit.outline_size = 0
	face.add_child(unit)
	var green := Color(0.2, 1, 0.3)
	var red := Color(1, 0.15, 0.1)
	var indicators := [   # 名稱、顏色、儀表上的 x 位置
		["ind_turn_l", green, -0.17], ["ind_high", Color(0.3, 0.6, 1), -0.09], ["ind_fog", green, -0.06],
		["ind_belt", red, -0.03], ["ind_park", red, 0.0], ["ind_engine", Color(1, 0.6, 0.05), 0.03], ["ind_turn_r", green, 0.17],
	]
	for ind in indicators:
		_lamp(face, ind[0], Vector3(0.018, 0.012, 0.004), Vector3(ind[2], -0.052, 0.01), ind[1])


## 方向盤：傾斜底座 + 隨 A/D 轉動的盤面
func _steering(p: Node3D) -> void:
	var tilt := Node3D.new()
	tilt.position = Vector3(-0.37, 0.82, -0.42)
	tilt.rotation.x = deg_to_rad(62)
	p.add_child(tilt)
	MeshUtil.box(tilt, Vector3(0.06, 0.3, 0.06), Vector3(0, -0.15, 0), DASH)                  # 轉向柱
	_wheel = Node3D.new()
	tilt.add_child(_wheel)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.16
	tm.outer_radius = 0.19
	tm.rings = 24
	rim.mesh = tm
	rim.material_override = MeshUtil.mat(Color(0.07, 0.07, 0.07))
	_wheel.add_child(rim)
	MeshUtil.box(_wheel, Vector3(0.34, 0.025, 0.04), Vector3.ZERO, Color(0.1, 0.1, 0.1))       # 左右輪輻
	MeshUtil.box(_wheel, Vector3(0.04, 0.025, 0.17), Vector3(0, 0, 0.085), Color(0.1, 0.1, 0.1))  # 下輪輻
	MeshUtil.box(_wheel, Vector3(0.1, 0.05, 0.1), Vector3.ZERO, Color(0.13, 0.13, 0.14))      # 中央氣囊蓋


func _scooter(p: Node3D) -> void:
	var paint := Color(0.85, 0.2, 0.2)
	MeshUtil.box(p, Vector3(0.55, 0.45, 1.6), Vector3(0, 0.5, 0.05), paint)                 # 車身
	MeshUtil.box(p, Vector3(0.42, 0.12, 0.75), Vector3(0, 0.85, 0.35), Color(0.1, 0.1, 0.1))  # 座墊
	MeshUtil.box(p, Vector3(0.5, 0.6, 0.12), Vector3(0, 0.85, -0.65), paint)                  # 前擋
	MeshUtil.box(p, Vector3(0.1, 0.25, 0.1), Vector3(0, 0.92, -0.62), Color(0.2, 0.2, 0.2))  # 龍頭柱
	MeshUtil.box(p, Vector3(0.7, 0.05, 0.05), Vector3(0, 1.08, -0.55), Color(0.15, 0.15, 0.15))  # 把手
	MeshUtil.box(p, Vector3(0.22, 0.1, 0.06), Vector3(0, 1.12, -0.58), Color(0.05, 0.05, 0.05))  # 儀表
	for sx in [-1, 1]:
		MeshUtil.box(p, Vector3(0.02, 0.25, 0.02), Vector3(sx * 0.3, 1.2, -0.52), Color(0.15, 0.15, 0.15))  # 後照鏡桿
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.08, 0.06, 0.05), Vector3(sx * 0.2, 0.95, -0.73), AMBER)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.08, 0.06, 0.05), Vector3(sx * 0.18, 0.72, 0.86), AMBER)
	_lamp(p, "head", Vector3(0.22, 0.1, 0.05), Vector3(0, 1.0, -0.73), WHITE)
	_lamp(p, "high", Vector3(0.1, 0.06, 0.05), Vector3(0, 0.92, -0.73), BLUE_WHITE)
	_lamp(p, "brake", Vector3(0.18, 0.08, 0.05), Vector3(0, 0.75, 0.86), RED)


## snap：車輛 snapshot（見 Vehicle.snapshot）
func apply(snap: Dictionary) -> void:
	var blink := fmod(snap.t, VehicleControls.BLINK_PERIOD) < VehicleControls.BLINK_PERIOD / 2
	var hz: bool = snap.hazard
	_lamps_on("turn_l", blink and (hz or snap.turn == -1))
	_lamps_on("turn_r", blink and (hz or snap.turn == 1))
	_lamps_on("head", snap.engine)   # 第一版：發動即自動近光
	_lamps_on("high", snap.high)
	_lamps_on("fog_front", snap.fog_front)
	_lamps_on("fog_rear", snap.fog_rear)
	_lamps_on("brake", snap.brake)
	_lamps_on("reverse", snap.reverse)
	_lamps_on("ind_turn_l", blink and (hz or snap.turn == -1))
	_lamps_on("ind_turn_r", blink and (hz or snap.turn == 1))
	_lamps_on("ind_high", snap.high)
	_lamps_on("ind_fog", snap.fog_front)
	_lamps_on("ind_belt", snap.engine and not snap.belt)
	_lamps_on("ind_park", snap.engine and snap.get("parked", false))
	_lamps_on("ind_engine", not snap.engine)
	var dt := clampf(snap.t - _last_t, 0.0, 0.1)
	_last_t = snap.t
	var sp: Dictionary = Vehicle.SPECS[snap.kind]
	var s: float = snap.get("steer", 0.0)
	_spin += snap.speed / WHEEL_R * dt
	for w in _wheels:
		w.node.rotation = Vector3(-_spin, s * sp.lock if w.front else 0.0, 0)
	if _wheel:
		_wheel.rotation.y = s * sp.wheel_turns
		_needle.rotation.z = deg_to_rad(120) - absf(snap.speed) * 3.6 / 140.0 * deg_to_rad(240)
		_speed_label.text = "%d" % roundi(absf(snap.speed) * 3.6)


func _lamps_on(name: String, on: bool) -> void:
	for m in lamps.get(name, []):
		MeshUtil.set_lamp(m, on)
