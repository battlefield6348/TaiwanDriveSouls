class_name VehicleVisuals
## 車輛外觀與車燈。玩家車與結算重播的「幽靈車」共用，燈號由 snapshot 驅動。
## 前方為 -z；汽車駕駛座在左（台灣左駕）。

const AMBER := Color(1, 0.55, 0.05)
const RED := Color(1, 0.08, 0.05)
const WHITE := Color(1, 0.97, 0.9)
const BLUE_WHITE := Color(0.85, 0.92, 1)

var lamps := {}   # 名稱 -> [StandardMaterial3D]


static func build(parent: Node3D, kind: String) -> VehicleVisuals:
	var v := VehicleVisuals.new()
	if kind == "car":
		v._car(parent)
	else:
		v._scooter(parent)
	return v


func _lamp(parent: Node3D, name: String, size: Vector3, pos: Vector3, color: Color) -> void:
	var m := MeshUtil.lamp_mat(color)
	MeshUtil.box(parent, size, pos, color, m)
	if not lamps.has(name):
		lamps[name] = []
	lamps[name].append(m)


func _car(p: Node3D) -> void:
	var paint := Color(0.75, 0.78, 0.82)
	MeshUtil.box(p, Vector3(1.8, 0.75, 4.5), Vector3(0, 0.6, 0), paint)            # 車身
	MeshUtil.box(p, Vector3(1.6, 0.6, 2.3), Vector3(0, 1.27, 0.2), Color(0.25, 0.3, 0.36))  # 車艙（內側看不到）
	MeshUtil.box(p, Vector3(1.6, 0.04, 1.9), Vector3(0, 1.55, 0.3), Color(0.15, 0.15, 0.15))  # 車頂內襯
	MeshUtil.box(p, Vector3(1.6, 0.14, 0.5), Vector3(0, 0.94, -0.78), Color(0.12, 0.12, 0.13))  # 儀表板
	for sx in [-1, 1]:
		var pillar := MeshUtil.box(p, Vector3(0.08, 0.72, 0.08), Vector3(sx * 0.77, 1.28, -0.82), Color(0.15, 0.15, 0.15))
		pillar.rotation.x = -0.45
		MeshUtil.box(p, Vector3(0.22, 0.15, 0.1), Vector3(sx * 1.0, 1.05, -0.9), Color(0.1, 0.1, 0.1))  # 後照鏡殼
	var wheel := MeshInstance3D.new()   # 方向盤
	var tm := TorusMesh.new()
	tm.inner_radius = 0.15
	tm.outer_radius = 0.19
	wheel.mesh = tm
	wheel.material_override = MeshUtil.mat(Color(0.08, 0.08, 0.08))
	wheel.position = Vector3(-0.37, 0.98, -0.5)
	wheel.rotation.x = deg_to_rad(65)
	p.add_child(wheel)
	for sx in [-1, 1]:
		_lamp(p, "head", Vector3(0.34, 0.14, 0.04), Vector3(sx * 0.62, 0.78, -2.26), WHITE)
		_lamp(p, "high", Vector3(0.16, 0.14, 0.04), Vector3(sx * 0.38, 0.78, -2.26), BLUE_WHITE)
		_lamp(p, "fog_front", Vector3(0.2, 0.08, 0.04), Vector3(sx * 0.6, 0.38, -2.26), WHITE)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.12, 0.12, 0.04), Vector3(sx * 0.84, 0.78, -2.26), AMBER)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.12, 0.12, 0.04), Vector3(sx * 0.82, 0.86, 2.26), AMBER)
		_lamp(p, "turn_l" if sx < 0 else "turn_r", Vector3(0.04, 0.06, 0.16), Vector3(sx * 0.91, 0.82, -1.4), AMBER)
		_lamp(p, "brake", Vector3(0.3, 0.12, 0.04), Vector3(sx * 0.58, 0.86, 2.26), RED)
		_lamp(p, "reverse", Vector3(0.12, 0.1, 0.04), Vector3(sx * 0.34, 0.86, 2.26), WHITE)
	_lamp(p, "brake", Vector3(0.5, 0.05, 0.04), Vector3(0, 1.5, 1.36), RED)  # 第三煞車燈
	_lamp(p, "fog_rear", Vector3(0.16, 0.08, 0.04), Vector3(-0.5, 0.42, 2.26), RED)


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


func _lamps_on(name: String, on: bool) -> void:
	for m in lamps.get(name, []):
		MeshUtil.set_lamp(m, on)
