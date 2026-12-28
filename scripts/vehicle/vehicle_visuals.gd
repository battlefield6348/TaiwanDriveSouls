class_name VehicleVisuals
## 車輛外觀與車燈。玩家車與結算重播的「幽靈車」共用，燈號由 snapshot 驅動。
## 前方為 -z；汽車駕駛座在左（台灣左駕）。

const Profile := preload("res://scripts/core/profile_mesh.gd")
const AMBER := Color(1, 0.55, 0.05)
const RED := Color(1, 0.08, 0.05)
const WHITE := Color(1, 0.97, 0.9)
const BLUE_WHITE := Color(0.85, 0.92, 1)

const SEDAN := preload("res://assets/vehicles/sedan.glb")
const BODY_SCALE := Vector3(1.2, 1.115, 1.765)
const WHEEL_R := 0.34
const SCOOTER_WHEEL_R := 0.22
const SCOOTER_AXLES := [[Vector3(0, 0.22, -0.62), true], [Vector3(0, 0.22, 0.6), false]]   # [輪軸位置, 前輪]
const BUS_AXLES := [[Vector3(-1.08, 0.48, -3.0), true], [Vector3(1.08, 0.48, -3.0), true], [Vector3(-1.08, 0.48, 2.7), false], [Vector3(1.08, 0.48, 2.7), false]]
const PAINT := Color(0.88, 0.37, 0.27)   # 對照 Kenney 色票的車身紅
const SKIRT := Color(0.42, 0.43, 0.51)
const RIDER_SHIRT := Color("345275")
const RIDER_HELMET := Color("eeeae1")
const TRIM := Color(0.2, 0.2, 0.21)

static var _lower_body: ArrayMesh

var lamps := {}   # 名稱 -> [StandardMaterial3D]
var _wheels: Array = []   # {node, front}
var _last_t := 0.0
var _spin := 0.0
var _helmet: MeshInstance3D
var _rider: MeshInstance3D   # 重播時騎在車上的人；倒車後人會離開機車


## interior：玩家自己的車，車艙由 Cockpit 另外做；重播用的幽靈車只要外觀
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
	if interior:   # 自己的車：模型車艙太窄、A 柱擋在駕駛正前方，窗沿以上改由 Cockpit 補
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
	if not interior:   # 自己的車由座艙模型做後照鏡與門把
		var trim := Profile.new()
		_sedan_trim(trim)
		var detail := MeshInstance3D.new()
		detail.mesh = trim.finish()
		p.add_child(detail)
	_lamp(p, "brake", Vector3(0.4, 0.04, 0.03), Vector3(0, 1.36, 1.03), RED)  # 第三煞車燈
	_lamp(p, "fog_rear", Vector3(0.14, 0.07, 0.03), Vector3(-0.5, 0.38, 2.24), RED)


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
static func wheel(r: float, width: float, simple := false) -> ArrayMesh:
	var m := Profile.new()
	_wheel_mesh(m, Vector3.ZERO, r, width, simple)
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
## with_wheels 為 false 時不含輪子（輪子另外畫）。烤漆獨立成一面，顏色由 MultiMesh 逐車指定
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
	var mesh := _split_paint(st.commit_to_arrays(), mat)
	if with_wheels or scene == SEDAN:   # 沒有零件還呼叫 finish 會蓋掉車身的材質
		wheels.finish(mesh)
	return mesh


## 低底盤公車，2.5×11m，車頭朝 -z，車門在右側。輪子另外畫
static func bake_bus() -> ArrayMesh:
	var white := Color(0.88, 0.89, 0.87)
	var green := Color(0.05, 0.42, 0.3)
	var glass := Color(0.08, 0.11, 0.14)
	var dark := Color(0.1, 0.1, 0.11)
	var parts := [   # [顏色, 中心, 大小]
		[green, Vector3(0, 0.8, 0), Vector3(2.5, 0.9, 11.0)],
		[white, Vector3(0, 1.32, 0), Vector3(2.5, 0.14, 11.0)],
		[glass, Vector3(0, 1.88, 0), Vector3(2.44, 0.98, 10.94)],
		[white, Vector3(0, 2.62, 0), Vector3(2.5, 0.5, 11.0)],
		[white, Vector3(0, 2.96, 1.5), Vector3(1.9, 0.2, 3.2)],   # 冷氣
		[glass, Vector3(0, 1.72, -5.5), Vector3(2.3, 1.3, 0.04)],   # 擋風玻璃
		[dark, Vector3(0, 2.62, -5.51), Vector3(1.9, 0.34, 0.04)],   # 路線顯示器
		[AMBER, Vector3(0.12, 2.62, -5.54), Vector3(1.2, 0.14, 0.02)],
		[AMBER, Vector3(-0.72, 2.62, -5.54), Vector3(0.24, 0.2, 0.02)],
		[dark, Vector3(0, 0.42, 0), Vector3(2.52, 0.2, 11.04)],   # 保桿與側裙
	]
	for x: float in [-1.24, 1.24]:
		for z: float in [-4.0, -2.2, -0.9, 0.7, 2.2, 3.8, 5.44]:   # 窗柱
			parts.append([white, Vector3(x, 1.88, z), Vector3(0.03, 0.98, 0.12)])
		for a in [-3.0, 2.7]:   # 輪拱
			parts.append([dark, Vector3(x, 0.62, a), Vector3(0.04, 0.8, 1.15)])
		parts.append([WHITE, Vector3(x * 0.75, 0.72, -5.51), Vector3(0.36, 0.18, 0.04)])
		parts.append([RED, Vector3(x * 0.85, 0.95, 5.51), Vector3(0.2, 0.5, 0.04)])
		parts.append([dark, Vector3(x * 1.08, 2.1, -5.6), Vector3(0.16, 0.42, 0.1)])   # 後照鏡
	for z: float in [-4.75, -0.1]:   # 前門、中門
		parts.append([dark, Vector3(1.25, 1.34, z), Vector3(0.04, 2.0, 1.3)])
		for dz: float in [-0.31, 0.31]:
			parts.append([Color(0.3, 0.38, 0.43), Vector3(1.275, 1.36, z + dz), Vector3(0.02, 1.8, 0.52)])
	return boxes(parts)


## 用一堆方塊拼成一個網格：[[顏色, 中心, 大小, 旋轉（可省略）], ...]；給了 mesh 就加在它上面
static func boxes(parts: Array, mesh := ArrayMesh.new()) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in parts:
		st.set_color(p[0])
		MeshUtil.add_box(st, p[2], Transform3D(p[3] if p.size() > 3 else Basis(), p[1]))
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, MeshUtil.vertex_color_mat())
	return mesh


## 把烤漆的三角形分到另一面。Kenney 色票由上往下分四列，車身烤漆都在第二列
static func _split_paint(arr: Array, mat: Material) -> ArrayMesh:
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var rest := PackedInt32Array()
	var paint := PackedInt32Array()
	for i in range(0, idx.size(), 3):
		var tri := idx.slice(i, i + 3)
		if int((uv[tri[0]].y + uv[tri[1]].y + uv[tri[2]].y) / 3.0 * 4.0) == 1:
			paint.append_array(tri)
		else:
			rest.append_array(tri)
	var mesh := ArrayMesh.new()
	for part in [[rest, mat], [paint, MeshUtil.vertex_color_mat()]]:
		arr[Mesh.ARRAY_INDEX] = part[0]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, part[1])
	return mesh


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
		_add_rider(m, shirt, helmet)
	return m.finish()


## 騎在車上的人；helmet 透明表示沒戴
static func _add_rider(m: Profile, shirt: Color, helmet: Color) -> void:
	var rubber := Color("161822")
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


static func _add_helmet(m: Profile, helmet: Color) -> void:
	m.oval(helmet, Vector3(0,1.574,0.07), Vector3(0.154,0.176,0.179), 12)
	m.oval(Color("22384b"), Vector3(0,1.578,-0.036), Vector3(0.148,0.091,0.113), 12)


## simple：NPC 用，面數約一半（畫面上有兩百顆輪胎）
static func _wheel_mesh(m: Profile, pos: Vector3, r: float, width: float, simple := false) -> void:
	var metal := Color("bec9d1")
	var axis := Basis(Vector3.FORWARD, PI/2)
	m.profile(Color("171920"), pos, [[-width,r*0.8,r*0.8,0],[-width*0.72,r,r,0],[width*0.72,r,r,0],[width,r*0.8,r*0.8,0]], 14 if simple else 20, axis)
	m.tube(metal, pos-Vector3.RIGHT*width*1.02, pos+Vector3.RIGHT*width*1.02, r*0.7, r*0.7, 10 if simple else 16)
	m.tube(Color("344053"), pos-Vector3.RIGHT*width*1.04, pos+Vector3.RIGHT*width*1.04, r*0.585, r*0.585, 10 if simple else 16)
	for side in [-1,1]:
		var hub: Vector3 = pos + Vector3.RIGHT*side*width*1.055
		for i in 5:
			var end: Vector3 = hub + Vector3.UP.rotated(Vector3.RIGHT, i*TAU/5)*r*0.6
			m.tube(metal, hub, end, r*0.122, r*0.075, 3 if simple else 5)
		m.tube(metal, hub, hub+Vector3.RIGHT*side*0.012, r*0.21, r*0.165)


## 玩家自己的車只留車尾與車頭下半（模型座標，車頭朝 +z；y 0.66 ≈ 實際高度 0.9m）
static func _below_beltline(mesh: Mesh) -> ArrayMesh:
	if _lower_body:
		return _lower_body
	var arr := mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for i in range(0, idx.size(), 3):
		var tri := [vs[idx[i]], vs[idx[i + 1]], vs[idx[i + 2]]]
		# 車頭上半、車門與地板由座艙補，只留車尾與車頭下半，才不會有碎片伸進車內
		var c: Vector3 = (tri[0] + tri[1] + tri[2]) / 3.0
		if absf(c.z) > 0.6 and c.y < (0.66 if c.z < 0.0 else 0.5):
			keep.append_array([idx[i], idx[i + 1], idx[i + 2]])
	arr[Mesh.ARRAY_INDEX] = keep
	_lower_body = ArrayMesh.new()
	_lower_body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_lower_body.surface_set_material(0, mesh.surface_get_material(0))
	return _lower_body


func _scooter(p: Node3D, interior: bool) -> void:
	var shell := MeshInstance3D.new()
	shell.mesh = bake_scooter(PAINT, RIDER_SHIRT, Color.TRANSPARENT, false, false, false)
	p.add_child(shell)
	var tire := wheel(SCOOTER_WHEEL_R, 0.063)
	for a in SCOOTER_AXLES:   # 輪子獨立節點，才能滾動、前輪轉向
		var w := MeshInstance3D.new()
		w.mesh = tire
		w.position = a[0]
		p.add_child(w)
		_wheels.append({"node": w, "front": a[1]})
	if not interior:
		var rider := Profile.new()
		_add_rider(rider, RIDER_SHIRT, Color.TRANSPARENT)
		_rider = MeshInstance3D.new()
		_rider.mesh = rider.finish()
		p.add_child(_rider)
		var gear := Profile.new()
		_add_helmet(gear, RIDER_HELMET)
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
		_rider.visible = is_zero_approx(snap.get("roll", 0.0))
		_helmet.visible = snap.belt and _rider.visible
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
	var dt := clampf(snap.t - _last_t, 0.0, 0.1)
	_last_t = snap.t
	var sp: Dictionary = Vehicle.SPECS[snap.kind]
	var s: float = snap.get("steer", 0.0)
	_spin += snap.speed / (WHEEL_R if snap.kind == "car" else SCOOTER_WHEEL_R) * dt
	for w in _wheels:
		w.node.rotation = Vector3(-_spin, s * sp.lock if w.front else 0.0, 0)


func _lamps_on(name: String, on: bool) -> void:
	for m in lamps.get(name, []):
		MeshUtil.set_lamp(m, on)
