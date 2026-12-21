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
