class_name MeshUtil
## M0 用基本形狀拼場景，之後再換模型。材質依顏色共用。

static var _mats := {}


static func mat(color: Color) -> StandardMaterial3D:
	if not _mats.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		_mats[color] = m
	return _mats[color]


## 每顆燈各自一份材質，才能單獨開關
static func lamp_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color * 0.25
	m.emission = color
	m.emission_energy_multiplier = 2.5
	return m


static func set_lamp(m: StandardMaterial3D, on: bool) -> void:
	if m.emission_enabled == on:
		return
	m.emission_enabled = on
	m.albedo_color = m.emission if on else m.emission * 0.25


static func box(parent: Node, size: Vector3, pos: Vector3, color: Color, m: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m if m else mat(color)
	mi.position = pos
	parent.add_child(mi)
	return mi


## 合併網格用：把一個方塊的三角形加進 SurfaceTool（需另外設材質）
static func add_box(st: SurfaceTool, size: Vector3, xf: Transform3D) -> void:
	var h := size / 2
	var faces := [
		[Vector3(0, 0, 1), [Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]],
		[Vector3(0, 0, -1), [Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)]],
		[Vector3(1, 0, 0), [Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)]],
		[Vector3(-1, 0, 0), [Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)]],
		[Vector3(0, 1, 0), [Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)]],
		[Vector3(0, -1, 0), [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)]],
	]
	for f in faces:
		var n: Vector3 = xf.basis * f[0]
		var q: Array = f[1].map(func(v): return xf * v)
		add_quad(st, q[0], q[1], q[2], q[3], n)


## 逆時針（從法向量那面看）四邊形 a-b-c-d
static func add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	for v in [a, c, b, a, d, c]:
		st.set_normal(n)
		st.add_vertex(v)


## 地面上的平面四邊形（俯視 Vector2 座標、高度 y）；頂點順序不拘，自動朝上
static func add_ground_quad(st: SurfaceTool, a: Vector2, b: Vector2, c: Vector2, d: Vector2, y: float) -> void:
	add_ground_tri(st, a, b, c, y)
	add_ground_tri(st, a, c, d, y)


## 地面三角形：依繞向調整頂點順序，讓正面朝上（Godot 以順時針為正面）
static func add_ground_tri(st: SurfaceTool, a: Vector2, b: Vector2, c: Vector2, y: float) -> void:
	var cross := (b - a).cross(c - a)
	if is_zero_approx(cross):
		return
	var order := [a, b, c] if cross > 0 else [a, c, b]
	for p in order:
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(p.x, y, p.y))


static func solid_box(parent: Node, size: Vector3, pos: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	parent.add_child(body)
	box(body, size, Vector3.ZERO, color)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	return body
