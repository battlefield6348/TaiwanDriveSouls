class_name VehicleVisuals
## 車輛外觀與車燈。玩家車與結算重播的「幽靈車」共用，燈號由 snapshot 驅動。
## 前方為 -z；汽車駕駛座在左（台灣左駕）。

const Profile := preload("res://scripts/core/profile_mesh.gd")
const AMBER := Color(1, 0.55, 0.05)
const RED := Color(1, 0.08, 0.05)
const WHITE := Color(1, 0.97, 0.9)
const BLUE_WHITE := Color(0.85, 0.92, 1)

const SEDAN := preload("res://assets/vehicles/sedan.glb")
## 車內儀表板、前座、方向盤、踏板取自 CC0 模型（assets/vehicles/interior/LICENSE-red-suv.txt），
## 模型車頭朝 +z、尺寸偏小，轉 180° 放大後對齊自己的車艙
const SUV_INTERIOR := preload("res://assets/vehicles/interior/suv_interior.glb")
static var suv_xf := Transform3D(Basis(Vector3.UP, PI) * Basis.from_scale(Vector3.ONE * 1.25), Vector3(0, -0.17, -0.18))
const SEATS_BACK := 0.32   # 模型前座離儀表板太近（眼睛會在椅背裡），座椅另外往後移（模型座標）
const WHEEL_BACK := 0.1    # 方向盤往駕駛拉近（模型座標）
const BODY_SCALE := Vector3(1.2, 1.115, 1.765)
const WHEEL_R := 0.34
const SCOOTER_WHEEL_R := 0.22
const SCOOTER_AXLES := [[Vector3(0, 0.22, -0.62), true], [Vector3(0, 0.22, 0.6), false]]   # [輪軸位置, 前輪]
const PAINT := Color(0.88, 0.37, 0.27)   # 對照 Kenney 色票的車身紅
const SKIRT := Color(0.42, 0.43, 0.51)
const LINER := Color(0.6, 0.58, 0.55)
const CARPET := Color(0.13, 0.13, 0.14)
const TRIM := Color(0.2, 0.2, 0.21)
const DOOR := Color(0.27, 0.27, 0.28)
const SEAT := Color(0.3, 0.29, 0.28)

static var _lower_body: ArrayMesh
static var _cabin_parts := {}   # "dash"/"seats" -> ArrayMesh
const CUT_TOP := 0.95
const CUT_SEATS := 0.2   # 模型 z 大於此為儀表板區，小於為前座區
static var _interior_mats := {}

var lamps := {}   # 名稱 -> [StandardMaterial3D]
var _wheels: Array = []   # {node, front}
var _wheel: Node3D        # 方向盤
var _needle: Node3D
var _speed_label: Label3D
var _last_t := 0.0
var _spin := 0.0
var _helmet: MeshInstance3D


## interior：玩家自己的車才做車內空間與儀表；重播用的幽靈車只要外觀
static func build(parent: Node3D, kind: String, interior := false) -> VehicleVisuals:
	var v := VehicleVisuals.new()
	if kind == "car":
		v._car(parent, interior)
	else:
		v._scooter(parent, interior)
	return v


func _lamp(parent: Node3D, name: String, size: Vector3, pos: Vector3, color: Color) -> void:
	var m := MeshUtil.lamp_mat(color)
	MeshUtil.box(parent, size, pos, color, m)
	if not lamps.has(name):
		lamps[name] = []
	lamps[name].append(m)


## 外觀：Kenney Car Kit 轎車（CC0），原模型 1.5×2.55m、車頭朝 +z，
## 車身拉成 1.8×4.5m，輪胎與輪圈依車軸位置重建。
func _car(p: Node3D, interior: bool) -> void:
	var model: Node3D = SEDAN.instantiate()
	model.rotation.y = PI
	p.add_child(model)
	var body: MeshInstance3D = model.get_node("body")
	body.scale = BODY_SCALE
	body.position *= BODY_SCALE
	if interior:   # 自己的車：模型車艙太窄、A 柱擋在駕駛正前方，窗沿以上改用自己做的車艙
		body.mesh = _below_beltline(body.mesh)
	var wheel := Profile.new()
	_wheel_mesh(wheel, Vector3.ZERO, WHEEL_R, 0.113)
	var tire := wheel.finish()
	for n in ["wheel-front-left", "wheel-front-right", "wheel-back-left", "wheel-back-right"]:
		var w: MeshInstance3D = model.get_node(n)
		w.mesh = tire
		w.transform = Transform3D(Basis(), _axle(w.position))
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
	var trim := Profile.new()
	_sedan_trim(trim)
	var detail := MeshInstance3D.new()
	detail.mesh = trim.finish()
	p.add_child(detail)
	_lamp(p, "brake", Vector3(0.4, 0.04, 0.03), Vector3(0, 1.36, 1.03), RED)  # 第三煞車燈
	_lamp(p, "fog_rear", Vector3(0.14, 0.07, 0.03), Vector3(-0.5, 0.38, 2.24), RED)
	if interior:
		_cabin(p)


static func _axle(pos: Vector3) -> Vector3:
	return Vector3(signf(pos.x)*0.742, WHEEL_R, pos.z*BODY_SCALE.z*1.12)


static func _sedan_trim(m: Profile) -> void:
	var chrome := Color("b4bec7")
	for side in [-1,1]:
		m.oval(Color("222933"), Vector3(side*0.95,0.96,-0.849), Vector3(0.119,0.079,0.058))
		m.tube(TRIM, Vector3(side*0.78,0.9,-0.81), Vector3(side*0.949,0.94,-0.841), 0.029, 0.035)
		for z in [-0.12,0.86]:
			m.oval(chrome, Vector3(side*0.91,0.796,z), Vector3(0.026,0.022,0.091), 8)
		m.tube(TRIM, Vector3(side*0.881,0.401,-0.911), Vector3(side*0.881,0.401,0.911), 0.026, 0.026)


## 單一輪胎（軸朝 x），NPC 的輪子用 MultiMesh 另外畫才能轉動
static func wheel(r: float, width: float) -> ArrayMesh:
	var m := Profile.new()
	_wheel_mesh(m, Vector3.ZERO, r, width)
	return m.finish()


## 車型四個輪子的輪軸位置（車頭朝 -z）：[[位置, 前輪], ...]
static func car_axles(scene: PackedScene) -> Array:
	var model: Node3D = scene.instantiate()
	var turn := Basis(Vector3.UP, PI)
	var out := []
	for n in model.get_children():
		if n.name.begins_with("wheel-"):
			out.append([turn * _axle(n.position), n.name.begins_with("wheel-front")])
	model.free()
	return out


## NPC 用：把 Kenney 車型（車身＋四輪）烘成單一網格，比例與玩家車相同，給 MultiMesh 一次畫完；
## with_wheels 為 false 時不含輪子（輪子另外畫）
static func bake_car(scene: PackedScene, with_wheels := true) -> ArrayMesh:
	var model: Node3D = scene.instantiate()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var turn := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)   # 模型車頭朝 +z，轉成 -z
	var mat: Material
	var wheels := Profile.new()
	if scene == SEDAN:
		_sedan_trim(wheels)
	for n in model.get_children():
		if not n is MeshInstance3D:
			continue
		if n.name.begins_with("wheel-"):
			if with_wheels:
				_wheel_mesh(wheels, turn * _axle(n.position), WHEEL_R, 0.113)
			continue
		var xf := Transform3D(Basis.from_scale(BODY_SCALE), Vector3.ZERO) * (n as Node3D).transform
		for i in n.mesh.get_surface_count():
			st.append_from(n.mesh, i, turn * xf)
			mat = n.mesh.surface_get_material(i)
	model.free()
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return wheels.finish(mesh)


## 玩家、重播與 NPC 共用車殼。只有 NPC 烘入固定車燈。
static func bake_scooter(paint: Color, shirt: Color, helmet: Color, rider := true, fixed_lights := true, with_wheels := true) -> ArrayMesh:
	var m := Profile.new()
	var dark := Color("202431")
	var metal := Color("98a6b0")
	var rubber := Color("161822")
	if with_wheels:
		for a in SCOOTER_AXLES:
			_wheel_mesh(m, a[0], SCOOTER_WHEEL_R, 0.063)
	m.profile(paint, Vector3.ZERO, [[0.3,0.14,0.29,0.38],[0.51,0.24,0.37,0.44],[0.71,0.277,0.455,0.411],[0.8,0.2,0.37,0.39]], 14)
	m.profile(dark, Vector3.ZERO, [[0.76,0.213,0.392,0.38],[0.82,0.224,0.397,0.38],[0.87,0.19,0.34,0.38]], 14)
	m.profile(paint, Vector3.ZERO, [[0.235,0.188,0.49,-0.115],[0.32,0.246,0.54,-0.1],[0.36,0.224,0.51,-0.1]])
	m.oval(dark, Vector3(0,0.355,-0.15), Vector3(0.22,0.024,0.365))
	m.profile(paint, Vector3.ZERO, [[0.29,0.19,0.09,-0.416],[0.59,0.239,0.135,-0.579],[0.87,0.272,0.116,-0.635],[1.01,0.249,0.11,-0.625],[1.08,0.124,0.08,-0.56]], 14)
	m.oval(paint, Vector3(0,0.437,-0.625), Vector3(0.102,0.063,0.255))
	m.oval(dark, Vector3(0,1.085,-0.555), Vector3(0.16,0.095,0.14))
	m.oval(Color("518297"), Vector3(0,1.132,-0.495), Vector3(0.103,0.048,0.083))
	m.tube(dark, Vector3(0.19,0.265,0.18), Vector3(0.19,0.37,0.813), 0.055, 0.075)
	m.tube(metal, Vector3(0.19,0.31,0.42), Vector3(0.19,0.37,0.77), 0.075, 0.078)
	m.tube(dark, Vector3(-0.11,0.22,0.6), Vector3(-0.11,0.31,0.17), 0.094, 0.081)
	for side in [-1,1]:
		var grip := Vector3(side*0.35,1.08,-0.46)
		m.tube(rubber, Vector3(0,1.09,-0.555), grip, 0.035, 0.026)
		m.tube(metal, Vector3(side*0.087,0.22,-0.62), Vector3(side*0.087,0.67,-0.54), 0.023, 0.033)
		m.tube(dark, Vector3(side*0.177,1.09,-0.52), Vector3(side*0.3,1.34,-0.53), 0.012, 0.009)
		m.oval(dark, Vector3(side*0.30,1.34,-0.533), Vector3(0.078,0.05,0.032))
		if fixed_lights:
			m.oval(AMBER, Vector3(side*0.191,0.94,-0.707), Vector3(0.044,0.039,0.032))
	if fixed_lights:
		m.oval(WHITE, Vector3(0,0.989,-0.734), Vector3(0.129,0.066,0.032))
		m.oval(RED, Vector3(0,0.715,0.845), Vector3(0.156,0.053,0.032))
	if rider:
		var pants := Color("303c59")
		var skin := Color("ce976e")
		m.profile(shirt, Vector3.ZERO, [[0.86,0.182,0.15,0.24],[1.05,0.158,0.115,0.19],[1.34,0.213,0.139,0.122],[1.422,0.109,0.088,0.11]])
		m.tube(skin, Vector3(0,1.38,0.11), Vector3(0,1.51,0.08), 0.075, 0.084)
		if helmet.a > 0:
			_add_helmet(m, helmet)
		else:
			m.oval(skin, Vector3(0,1.565,0.07), Vector3(0.099,0.129,0.108))
			m.oval(Color("32262a"), Vector3(0,1.635,0.082), Vector3(0.109,0.076,0.112))
		for side in [-1,1]:
			var knee := Vector3(side*0.155,0.85,-0.171)
			var elbow := Vector3(side*0.263,1.115,-0.092)
			var hand := Vector3(side*0.284,1.088,-0.469)
			m.tube(pants, Vector3(side*0.092,0.914,0.26), knee, 0.113, 0.088)
			m.tube(pants, knee, Vector3(side*0.141,0.43,-0.155), 0.084, 0.058)
			m.oval(rubber, Vector3(side*0.141,0.418,-0.216), Vector3(0.076,0.062,0.152))
			m.tube(shirt, Vector3(side*0.142,1.355,0.125), elbow, 0.089, 0.063)
			m.tube(shirt, elbow, hand, 0.064, 0.045)
			m.oval(skin, hand, Vector3(0.057,0.052,0.056), 8)
	return m.finish()


static func _add_helmet(m: Profile, helmet: Color) -> void:
	m.oval(helmet, Vector3(0,1.574,0.07), Vector3(0.154,0.176,0.179), 12)
	m.oval(Color("22384b"), Vector3(0,1.578,-0.036), Vector3(0.148,0.091,0.113), 12)


static func _wheel_mesh(m: Profile, pos: Vector3, r: float, width: float) -> void:
	var metal := Color("bec9d1")
	var axis := Basis(Vector3.FORWARD, PI/2)
	m.profile(Color("171920"), pos, [[-width,r*0.8,r*0.8,0],[-width*0.72,r,r,0],[width*0.72,r,r,0],[width,r*0.8,r*0.8,0]], 20, axis)
	m.tube(metal, pos-Vector3.RIGHT*width*1.02, pos+Vector3.RIGHT*width*1.02, r*0.7, r*0.7, 16)
	m.tube(Color("344053"), pos-Vector3.RIGHT*width*1.04, pos+Vector3.RIGHT*width*1.04, r*0.585, r*0.585, 16)
	for side in [-1,1]:
		var hub: Vector3 = pos + Vector3.RIGHT*side*width*1.055
		for i in 5:
			var end: Vector3 = hub + Vector3.UP.rotated(Vector3.RIGHT, i*TAU/5)*r*0.6
			m.tube(metal, hub, end, r*0.122, r*0.075, 5)
		m.tube(metal, hub, hub+Vector3.RIGHT*side*0.012, r*0.21, r*0.165)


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
	_suv_interior(p)
	_cluster(p)
	_ibox(p, Vector3(1.4, 0.18, 0.5), Vector3(0, 0.5, 1.0), SEAT)                       # 後座
	_ibox(p, Vector3(1.4, 0.45, 0.12), Vector3(0, 0.8, 1.2), SEAT)


## 兩點之間的長條（柱子用）
func _beam(p: Node3D, a: Vector3, b: Vector3, thick: float, color: Color) -> void:
	var m := _ibox(p, Vector3(thick, thick, a.distance_to(b)), (a + b) / 2, color)
	m.look_at_from_position((a + b) / 2, b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.FORWARD)


## 模型的儀表板、前座、中央通道、方向盤與踏板；車頂、門板、柱子用自己的車艙
func _suv_interior(p: Node3D) -> void:
	var src: Node3D = SUV_INTERIOR.instantiate()
	var root := Node3D.new()
	root.transform = suv_xf
	p.add_child(root)
	var cabin: Mesh = (src.get_node("Interior") as MeshInstance3D).mesh
	_suv_part(root, _cut_cabin(cabin, "dash"), Transform3D())
	_suv_part(root, _cut_cabin(cabin, "seats"), Transform3D(Basis(), Vector3(0, 0, -SEATS_BACK)))
	for n in ["Brake", "Throttle", "Shifter"]:
		var part: MeshInstance3D = src.get_node(n)
		_suv_part(root, part.mesh, part.transform)
	var sw: MeshInstance3D = src.get_node("SteeringWheel")
	var pivot := Node3D.new()   # 方向盤盤面在模型的 xy 平面，繞自身 z 軸轉
	pivot.transform = sw.transform.translated(Vector3(0, 0, -WHEEL_BACK))
	root.add_child(pivot)
	_wheel = Node3D.new()
	pivot.add_child(_wheel)
	_suv_part(_wheel, sw.mesh, Transform3D())
	src.free()


## 模型貼圖很暗、像素很粗：調亮、改線性過濾，車內不接收陰影
func _suv_part(parent: Node3D, mesh: Mesh, xf: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	for i in mesh.get_surface_count():
		var m: StandardMaterial3D = mesh.surface_get_material(i).duplicate()
		m.albedo_color = m.albedo_color * Color(1.3, 1.3, 1.3, 1.0)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		m.disable_receive_shadows = true
		mi.set_surface_override_material(i, m)
	parent.add_child(mi)


## 模型車艙只取窗沿以下、兩側門板之間：dash 為儀表板區，seats 為前座區（模型座標）
static func _cut_cabin(mesh: Mesh, part: String) -> ArrayMesh:
	if _cabin_parts.has(part):
		return _cabin_parts[part]
	var z0 := CUT_SEATS if part == "dash" else -0.45
	var z1 := INF if part == "dash" else CUT_SEATS
	var arr := mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for i in range(0, idx.size(), 3):
		var tri := [vs[idx[i]], vs[idx[i + 1]], vs[idx[i + 2]]]   # 三點都要在範圍內，才不會留下柱子的長三角形
		if tri.all(func(v): return v.y < CUT_TOP and absf(v.x) < 0.58 and v.z > z0 and v.z <= z1):
			keep.append_array([idx[i], idx[i + 1], idx[i + 2]])
	arr[Mesh.ARRAY_INDEX] = keep
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.surface_set_material(0, mesh.surface_get_material(0))
	_cabin_parts[part] = out
	return out


## 儀表：時速錶指針、時速數字與指示燈，面向駕駛
func _cluster(p: Node3D) -> void:
	var face := Node3D.new()
	face.position = Vector3(-0.41, 0.83, -0.64)   # 蓋在模型儀表板的錶面上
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
		_lamp(face, ind[0], Vector3(0.018, 0.012, 0.004), Vector3(ind[2], -0.032, 0.01), ind[1])


func _scooter(p: Node3D, interior: bool) -> void:
	var shell := MeshInstance3D.new()
	shell.mesh = bake_scooter(PAINT, Color("345275"), Color.TRANSPARENT, not interior, false, false)
	p.add_child(shell)
	var tire := wheel(SCOOTER_WHEEL_R, 0.063)
	for a in SCOOTER_AXLES:   # 輪子獨立節點，才能滾動、前輪轉向
		var w := MeshInstance3D.new()
		w.mesh = tire
		w.position = a[0]
		p.add_child(w)
		_wheels.append({"node": w, "front": a[1]})
	if not interior:
		var gear := Profile.new()
		_add_helmet(gear, Color("eeeae1"))
		_helmet = MeshInstance3D.new()
		_helmet.mesh = gear.finish()
		p.add_child(_helmet)
	for sx in [-1, 1]:
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.08, 0.06, 0.05), Vector3(sx * 0.2, 0.95, -0.73), AMBER)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.08, 0.06, 0.05), Vector3(sx * 0.18, 0.72, 0.86), AMBER)
	_lamp(p, "head", Vector3(0.22, 0.1, 0.05), Vector3(0, 1.0, -0.73), WHITE)
	_lamp(p, "high", Vector3(0.1, 0.06, 0.05), Vector3(0, 0.92, -0.73), BLUE_WHITE)
	_lamp(p, "brake", Vector3(0.18, 0.08, 0.05), Vector3(0, 0.75, 0.86), RED)


## snap：車輛 snapshot（見 Vehicle.snapshot）
func apply(snap: Dictionary) -> void:
	if _helmet:
		_helmet.visible = snap.belt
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
	_spin += snap.speed / (WHEEL_R if snap.kind == "car" else SCOOTER_WHEEL_R) * dt
	for w in _wheels:
		w.node.rotation = Vector3(-_spin, s * sp.lock if w.front else 0.0, 0)
	if _wheel:
		_wheel.rotation.z = -s * sp.wheel_turns   # 模型方向盤的 z 軸朝車頭，左轉（s>0）從駕駛看是逆時針
		_needle.rotation.z = deg_to_rad(120) - absf(snap.speed) * 3.6 / 140.0 * deg_to_rad(240)
		_speed_label.text = "%d" % roundi(absf(snap.speed) * 3.6)


func _lamps_on(name: String, on: bool) -> void:
	for m in lamps.get(name, []):
		MeshUtil.set_lamp(m, on)
