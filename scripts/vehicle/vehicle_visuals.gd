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
const LED_DIGITS := {
	"0": [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
	"3": [0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110],
	"7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
}
const PLATE_WHITE := Vector2(0.03, 0.85)   # Kenney 色票裡的白、深灰
const PLATE_INK := Vector2(0.15, 0.6)
const NEUTRALS := [   # Kenney 色票裡的中性色 [顏色, 貼圖座標]（烤漆那一列除外）
	[Color("000000"), Vector2(0.5, 0.078)], [Color("38383d"), Vector2(0.156, 0.578)], [Color("494957"), Vector2(0.219, 0.578)],
	[Color("4f5260"), Vector2(0.531, 0.578)], [Color("868ba1"), Vector2(0.406, 0.578)], [Color("a0a8c9"), Vector2(0.656, 0.578)],
	[Color("acb4d7"), Vector2(0.719, 0.578)], [Color("e9e9f1"), Vector2(0.844, 0.578)], [Color("ffffff"), Vector2(0.031, 0.828)],
]
const PAINT := Color(0.88, 0.37, 0.27)   # 對照 Kenney 色票的車身紅
const SKIRT := Color(0.42, 0.43, 0.51)
const TRIM := Color(0.2, 0.2, 0.21)

static var _lower_body: ArrayMesh

var lamps := {}   # 名稱 -> [StandardMaterial3D]
var _wheels: Array = []   # {node, front}
var _last_t := 0.0
var _spin := 0.0


## 玩家的汽車。interior：自己開的車，車艙由 Cockpit 另外做；重播用的幽靈車只要外觀
static func build(parent: Node3D, interior := false) -> VehicleVisuals:
	var v := VehicleVisuals.new()
	v._car(parent, interior)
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
## with_wheels 為 false 時不含輪子（輪子另外畫）；plates 前後掛車牌；far 烘入不轉的簡單輪子。
## 烤漆獨立成一面，顏色由 MultiMesh 逐車指定；輪子、車牌與轎車飾條都併進車身貼圖那一面，才不會被烤漆染色
static func bake_car(scene: PackedScene, with_wheels := true, plates := true, far := false) -> ArrayMesh:
	var model: Node3D = scene.instantiate()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var turn := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)   # 模型車頭朝 +z，轉成 -z
	var mat: Material
	var parts := Profile.new()
	var any := scene == SEDAN
	if scene == SEDAN:
		_sedan_trim(parts)
	for n in model.get_children():
		if not n is MeshInstance3D:
			continue
		if n.name.begins_with("wheel-"):
			if with_wheels:
				_wheel_mesh(parts, turn * _axle(n.position), WHEEL_R, 0.113)
			elif far:
				_far_wheel(parts, turn * _axle(n.position), WHEEL_R, 0.113)
			any = any or with_wheels or far
			continue
		var xf := Transform3D(Basis.from_scale(BODY_SCALE), Vector3.ZERO) * (n as Node3D).transform
		for i in n.mesh.get_surface_count():
			st.append_from(n.mesh, i, turn * xf)
			mat = n.mesh.surface_get_material(i)
	model.free()
	var arr := st.commit_to_arrays()
	if plates:
		arr = _car_plates(arr)
	if any:
		arr = _merge(arr, _on_palette(parts))
	return _split_paint(arr, mat)


## 前後保桿中間掛車牌：找車身在車牌高度最前、最後的位置。用色票裡的白與深灰
static func _car_plates(arr: Array) -> Array:
	var y := 0.42
	var zf := 0.0
	var zr := 0.0
	for v: Vector3 in arr[Mesh.ARRAY_VERTEX]:
		if absf(v.x) < 0.2 and absf(v.y - y) < 0.1:
			zf = minf(zf, v.z)
			zr = maxf(zr, v.z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for end in [[zf - 0.008, -1.0, y], [zr + 0.008, 1.0, y + 0.06]]:
		var at := Vector3(0, end[2], end[0])
		st.set_uv(PLATE_WHITE)
		MeshUtil.add_box(st, Vector3(0.32, 0.15, 0.012), Transform3D(Basis(), at))
		st.set_uv(PLATE_INK)
		for i in 6:   # 前三個字、後三個字之間空一格
			var x := (i - 2.5) * 0.045 + (0.012 if i > 2 else -0.012)
			MeshUtil.add_box(st, Vector3(0.026, 0.08, 0.004), Transform3D(Basis(), at + Vector3(x, 0, 0.007 * end[1])))
	st.index()
	st.generate_tangents()
	return _merge(arr, st.commit_to_arrays())


## 頂點色零件改用貼圖座標：每個頂點換成色票裡最接近的中性色（頂點色的面會被逐車的烤漆顏色染色）
static func _on_palette(p: Profile) -> Array:
	p.st.generate_normals()
	var src := p.st.commit_to_arrays()
	var vs: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var cs: PackedColorArray = src[Mesh.ARRAY_COLOR]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var uv_of := {}
	for i in vs.size():
		var c := cs[i]
		if not uv_of.has(c):
			var best := INF
			for sw in NEUTRALS:
				var d := Vector3(c.r - sw[0].r, c.g - sw[0].g, c.b - sw[0].b).length_squared()
				if d < best:
					best = d
					uv_of[c] = sw[1]
		st.set_normal(ns[i])
		st.set_uv(uv_of[c])
		st.add_vertex(vs[i])
	st.index()
	st.generate_tangents()
	return st.commit_to_arrays()


## 把 add 的三角形接到 arr 後面（兩邊要有相同的頂點資料）
static func _merge(arr: Array, add: Array) -> Array:
	var base: int = arr[Mesh.ARRAY_VERTEX].size()
	for k in Mesh.ARRAY_MAX:
		if arr[k] == null or k == Mesh.ARRAY_INDEX:
			continue
		if add[k] == null:
			push_error("合併網格缺少頂點資料 %d" % k)
			continue
		arr[k].append_array(add[k])
	for i: int in add[Mesh.ARRAY_INDEX]:
		arr[Mesh.ARRAY_INDEX].append(base + i)
	return arr


## NPC 遠處用：車身連同不會轉的簡單輪子烘成一個網格，再簡化成約三分之一面數
static func bake_car_far(scene: PackedScene) -> ArrayMesh:
	return MeshUtil.simplified(bake_car(scene, false, true, true))


static func _far_wheel(m: Profile, pos: Vector3, r: float, width: float) -> void:
	m.profile(Color("171920"), pos, [[-width,r*0.8,r*0.8,0],[-width,r,r,0],[width,r,r,0],[width,r*0.8,r*0.8,0]], 8, Basis(Vector3.FORWARD, PI/2))


## 低底盤市區公車，2.5×11m，車頭朝 -z，車門在右側。圓角車身、輪拱、LED 路線牌、雙片車門、長臂後照鏡。
## 輪子另外畫；far：遠處用，烘入不轉的輪子並簡化
static func bake_bus(far := false) -> ArrayMesh:
	var m := Profile.new()
	var white := Color(0.9, 0.91, 0.89)
	var green := Color(0.05, 0.45, 0.32)
	var glass := Color(0.13, 0.18, 0.22)
	var frame := Color(0.05, 0.05, 0.06)
	var dark := Color(0.12, 0.12, 0.13)
	var door_glass := Color(0.3, 0.4, 0.45)
	var front := -5.5
	var rear := 5.5
	var r := 0.62   # 輪拱半徑（輪胎 0.48）
	var wy: float = BUS_AXLES[0][0].y
	var a0: float = BUS_AXLES[0][0].z
	var a1: float = BUS_AXLES[2][0].z
	# 下半車身：在輪拱處斷開，前後兩段的外角是圓的
	for seg in [[front, a0 - r, 0.3, 0.0], [a0 + r, a1 - r, 0.0, 0.0], [a1 + r, rear, 0.0, 0.25]]:
		m.slab(dark, _rrect(1.26, seg[0], seg[1], seg[2], seg[3]), 0.26, 0.42)
		m.slab(green, _rrect(1.25, seg[0], seg[1], seg[2], seg[3]), 0.42, 1.2)
	for a in [a0, a1]:
		var arch := PackedVector2Array([Vector2(a - r, 1.2), Vector2(a + r, 1.2)])
		var rim := PackedVector2Array()
		for i in 13:
			var t := PI * i / 12.0
			arch.append(Vector2(a + cos(t) * r, wy + sin(t) * r))
			rim.append(Vector2(a + cos(t) * (r + 0.07), wy + sin(t) * (r + 0.07)))
		for i in range(12, -1, -1):
			rim.append(Vector2(a + cos(PI * i / 12.0) * r, wy + sin(PI * i / 12.0) * r))
		m.side(green, arch, -1.25, 1.25)
		m.box(frame, Vector3(0, 0.6, a), Vector3(1.9, 1.0, r * 2))   # 輪拱裡面，免得從一側看穿到另一側
		m.side(dark, rim, 1.25, 1.265)
		m.side(dark, rim, -1.265, -1.25)
	# 上半車身：整段圓角，車頂邊緣往內收
	var body := _rrect(1.25, front, rear, 0.3, 0.25)
	m.slab(white, body, 1.2, 1.32)
	m.slab(glass, _rrect(1.235, front + 0.015, rear - 0.015, 0.29, 0.24), 1.32, 2.42)
	m.slab(white, body, 2.42, 2.82)
	m.slab(white, _rrect(1.21, front + 0.03, rear - 0.03, 0.32, 0.28), 2.82, 2.9)
	m.slab(white, _rrect(1.12, front + 0.1, rear - 0.1, 0.36, 0.3), 2.9, 2.95)
	m.slab(Color(0.78, 0.8, 0.8), _rrect(0.85, 0.3, 3.1, 0.25, 0.25), 2.95, 3.16)   # 冷氣
	m.slab(Color(0.7, 0.72, 0.73), _rrect(0.75, 0.45, 2.95, 0.2, 0.2), 3.16, 3.2)
	# 車窗：黑框與窗柱
	for x in [-1.243, 1.243]:
		for y in [1.35, 2.39]:
			m.box(frame, Vector3(x, y, -0.05), Vector3(0.012, 0.06, 10.3))
		for z in [-3.5, -2.2, -0.9, 0.9, 2.2, 3.5, 4.8]:
			if x > 0 and z > -1.0 and z < 0.8:   # 中門那一格
				continue
			m.box(frame, Vector3(x, 1.87, z), Vector3(0.012, 1.06, 0.1))
	# 車頭：擋風玻璃中柱、雨刷、路線牌、頭燈、保桿、車牌
	m.box(frame, Vector3(0, 1.87, front + 0.004), Vector3(0.05, 1.08, 0.01))
	for x in [-0.55, 0.45]:
		m.box(dark, Vector3(x, 1.42, front - 0.005), Vector3(0.8, 0.025, 0.02), Basis(Vector3.FORWARD, 0.25))
	m.box(frame, Vector3(0, 2.6, front - 0.012), Vector3(2.1, 0.3, 0.03))
	_led(m, "307", Vector3(0.98, 2.6, front - 0.03), 0.032)
	_led(m, "台北車站", Vector3(0.12, 2.6, front - 0.03), 0.026)
	for x in [-1.0, 1.0]:
		m.box(frame, Vector3(x * 0.86, 0.66, front - 0.01), Vector3(0.62, 0.24, 0.03))
		m.box(WHITE, Vector3(x * 0.72, 0.66, front - 0.026), Vector3(0.18, 0.14, 0.01))
		m.box(WHITE, Vector3(x * 0.95, 0.66, front - 0.026), Vector3(0.18, 0.14, 0.01))
		m.box(AMBER, Vector3(x * 1.12, 0.66, front - 0.02), Vector3(0.08, 0.14, 0.02))
		# 長臂後照鏡：從車頂前角伸出、往前垂下
		var root := Vector3(x * 1.18, 2.72, front + 0.1)
		var elbow := Vector3(x * 1.42, 2.78, front - 0.25)
		var head := Vector3(x * 1.42, 2.25, front - 0.38)
		m.tube(dark, root, elbow, 0.025, 0.025, 6)
		m.tube(dark, elbow, head, 0.025, 0.025, 6)
		m.box(dark, head + Vector3(0, -0.22, 0), Vector3(0.14, 0.42, 0.07))
		m.box(Color(0.45, 0.55, 0.62), head + Vector3(0, -0.22, 0.04), Vector3(0.11, 0.37, 0.01))
	m.box(dark, Vector3(0, 0.34, front - 0.04), Vector3(2.54, 0.2, 0.12))
	m.box(Color(0.2, 0.22, 0.24), Vector3(0, 1.02, front - 0.008), Vector3(1.1, 0.06, 0.02))
	_plate(m, Vector3(0, 0.56, front - 0.035), true)
	# 右側：前門、中門、側面路線牌
	for d in [[-4.45, 1.0], [-0.1, 1.2]]:
		var z: float = d[0]
		var w: float = d[1]
		m.box(frame, Vector3(1.252, 1.36, z), Vector3(0.02, 2.1, w + 0.08))
		for k in [-1.0, 1.0]:
			m.box(door_glass, Vector3(1.262, 1.4, z + k * w / 4), Vector3(0.012, 1.86, w / 2 - 0.05))
			m.box(dark, Vector3(1.265, 0.85, z + k * w / 4), Vector3(0.012, 0.04, w / 2 - 0.05))
	m.box(frame, Vector3(1.246, 2.2, -3.0), Vector3(0.012, 0.26, 1.45))
	_led(m, "307", Vector3(1.255, 2.2, -2.33), 0.026, Basis(Vector3.UP, -PI / 2))
	_led(m, "台北車站", Vector3(1.255, 2.2, -3.0), 0.016, Basis(Vector3.UP, -PI / 2))
	for x in [-1.0, 1.0]:   # 側面方向燈
		for z in [-4.0, 1.3, 4.6]:
			m.box(AMBER, Vector3(x * 1.258, 0.5, z), Vector3(0.012, 0.06, 0.14))
	# 車尾：後窗下的引擎通風口、直立尾燈、路線、車牌
	m.box(frame, Vector3(0, 2.6, rear + 0.012), Vector3(0.8, 0.26, 0.03))
	_led(m, "307", Vector3(-0.37, 2.6, rear + 0.03), 0.03, Basis(Vector3.UP, PI))
	for i in 6:
		m.box(dark, Vector3(0, 0.62 + i * 0.09, rear + 0.008), Vector3(1.5, 0.035, 0.02))
	for x in [-1.0, 1.0]:
		m.box(RED, Vector3(x * 1.07, 0.92, rear + 0.01), Vector3(0.16, 0.5, 0.03))
		m.box(AMBER, Vector3(x * 1.07, 0.6, rear + 0.01), Vector3(0.16, 0.12, 0.03))
	m.box(dark, Vector3(0, 0.34, rear + 0.04), Vector3(2.54, 0.2, 0.12))
	_plate(m, Vector3(0, 0.52, rear + 0.04), false)
	if far:
		for a in BUS_AXLES:
			_far_wheel(m, a[0], WHEEL_R * 1.41, 0.113 * 1.41)
		return MeshUtil.simplified(m.finish(), 0.5)
	return m.finish()


## 俯視圓角長方形（x, z），前後角各自的半徑
static func _rrect(hw: float, z0: float, z1: float, rf: float, rb: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in [[hw - rb, z1 - rb, 0.0, rb], [-hw + rb, z1 - rb, PI / 2, rb], [-hw + rf, z0 + rf, PI, rf], [hw - rf, z0 + rf, PI * 1.5, rf]]:
		if c[3] <= 0.0:
			out.append(Vector2(c[0], c[1]))
			continue
		for i in 5:
			var t: float = c[2] + PI / 2 * i / 4.0
			out.append(Vector2(c[0] + cos(t) * c[3], c[1] + sin(t) * c[3]))
	return out


## LED 字幕：每個字是點陣中亮的格子（數字 5×7；中文字沒有字形，用固定的亂數 7×7 點陣假裝）。
## at：第一個字左邊、垂直置中；basis：字面朝向（預設朝 -z 也就是車頭前方，讀的方向往 -x）
static func _led(m: Profile, text: String, at: Vector3, dot: float, basis := Basis()) -> void:
	var step := dot * 1.25
	var u := 0.0
	for ch in text:
		var rows: Array = LED_DIGITS.get(ch, [])
		var cols := 5 if not rows.is_empty() else 7
		if rows.is_empty():
			for r in 7:
				rows.append(hash(ch + str(r)) & 0x7f | (0x7f if r == 3 else 0))
		for r in 7:
			for c in cols:
				if rows[r] >> (cols - 1 - c) & 1:
					m.box(AMBER, at + basis * Vector3(-(u + c * step), (3 - r) * step, 0), Vector3(dot, dot, 0.008), basis)
		u += (cols + 1.5) * step


## 車牌：台灣車牌白底黑字（32×15cm 汽車；公車的大一點）
static func _plate(m: Profile, at: Vector3, front: bool, size := Vector2(0.38, 0.17)) -> void:
	var dz := -0.006 if front else 0.006
	m.box(Color(0.93, 0.93, 0.9), at, Vector3(size.x, size.y, 0.012))
	for i in 6:
		m.box(Color(0.08, 0.08, 0.1), at + Vector3((i - 2.5) * size.x * 0.14 + (0.02 if i > 2 else -0.02) * size.x, 0, dz), Vector3(size.x * 0.08, size.y * 0.55, 0.004))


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


## NPC 機車（台灣常見的 125cc 小型機車）。fixed_lights：烘入固定車燈。
## far：遠處用，輪子烘在車上不轉，整體簡化成約三分之一面數；trunk：後面加置物箱
static func bake_scooter(paint: Color, shirt: Color, helmet: Color, rider := true, fixed_lights := true, with_wheels := true, far := false, trunk := false) -> ArrayMesh:
	var m := Profile.new()
	var dark := Color("202431")
	var metal := Color("98a6b0")
	var rubber := Color("161822")
	if with_wheels:
		for a in SCOOTER_AXLES:
			_wheel_mesh(m, a[0], SCOOTER_WHEEL_R, 0.063)
	elif far:
		for a in SCOOTER_AXLES:
			_far_wheel(m, a[0], SCOOTER_WHEEL_R, 0.063)
	m.profile(paint, Vector3.ZERO, [[0.3,0.14,0.29,0.38],[0.4,0.205,0.34,0.42],[0.51,0.24,0.37,0.44],[0.62,0.266,0.42,0.43],[0.71,0.277,0.455,0.411],[0.8,0.2,0.37,0.39]], 18)
	m.profile(dark, Vector3.ZERO, [[0.76,0.213,0.392,0.38],[0.82,0.224,0.397,0.38],[0.86,0.21,0.37,0.38],[0.885,0.17,0.32,0.38]], 18)
	m.profile(metal, Vector3.ZERO, [[0.775,0.218,0.395,0.38],[0.785,0.219,0.396,0.38]], 18)   # 座墊下的飾條
	m.profile(paint, Vector3.ZERO, [[0.235,0.188,0.49,-0.115],[0.32,0.246,0.54,-0.1],[0.36,0.224,0.51,-0.1]])
	m.oval(dark, Vector3(0,0.355,-0.15), Vector3(0.22,0.024,0.365))
	m.profile(paint, Vector3.ZERO, [[0.29,0.19,0.09,-0.416],[0.44,0.218,0.115,-0.5],[0.59,0.239,0.135,-0.579],[0.73,0.258,0.128,-0.615],[0.87,0.272,0.116,-0.635],[1.01,0.249,0.11,-0.625],[1.08,0.124,0.08,-0.56]], 18)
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
		# 後面的把手、放腳處的止滑條
		m.tube(metal, Vector3(side*0.2,0.84,0.42), Vector3(side*0.19,0.87,0.74), 0.016, 0.016, 6)
		m.tube(rubber, Vector3(side*0.1,0.37,-0.4), Vector3(side*0.1,0.37,0.08), 0.008, 0.008, 4)
	m.tube(metal, Vector3(-0.19,0.87,0.74), Vector3(0.19,0.87,0.74), 0.016, 0.016, 6)
	m.oval(dark, Vector3(0,0.62,0.86), Vector3(0.16,0.07,0.035))   # 車牌架
	_plate(m, Vector3(0,0.6,0.9), false, Vector2(0.21,0.11))
	if trunk:   # 置物箱
		m.profile(Color("2b2d33"), Vector3.ZERO, [[0.88,0.15,0.14,0.68],[0.92,0.19,0.18,0.68],[1.1,0.2,0.19,0.68],[1.17,0.17,0.16,0.68],[1.19,0.1,0.09,0.68]], 12)
		m.box(RED, Vector3(0,1.0,0.873), Vector3(0.22,0.04,0.01))
	if fixed_lights:
		m.oval(WHITE, Vector3(0,0.989,-0.734), Vector3(0.129,0.066,0.032))
		m.oval(RED, Vector3(0,0.715,0.845), Vector3(0.156,0.053,0.032))
	if rider:
		_add_rider(m, shirt, helmet)
	return MeshUtil.simplified(m.finish()) if far else m.finish()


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
	var dt := clampf(snap.t - _last_t, 0.0, 0.1)
	_last_t = snap.t
	var sp: Dictionary = Vehicle.SPECS.car
	var s: float = snap.get("steer", 0.0)
	_spin += snap.speed / WHEEL_R * dt
	for w in _wheels:
		w.node.rotation = Vector3(-_spin, s * sp.lock if w.front else 0.0, 0)


func _lamps_on(name: String, on: bool) -> void:
	for m in lamps.get(name, []):
		MeshUtil.set_lamp(m, on)
