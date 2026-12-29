class_name MeshUtil
## M0 用基本形狀拼場景，之後再換模型。材質依顏色共用。

const UNLIT := 0.1   # 熄滅的燈面幾乎是黑的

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
	m.albedo_color = color * UNLIT
	m.emission = color
	m.emission_energy_multiplier = 2.5
	return m


static func set_lamp(m: StandardMaterial3D, on: bool) -> void:
	if m.emission_enabled == on:
		return
	m.emission_enabled = on
	m.albedo_color = m.emission if on else m.emission * UNLIT


static func box(parent: Node, size: Vector3, pos: Vector3, color: Color, m: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m if m else mat(color)
	mi.position = pos
	parent.add_child(mi)
	return mi


## 圓形燈面（號誌鏡面）：半徑 r、厚 depth 的圓柱，軸朝區域 +Z（basis 決定朝向）
static func lens(parent: Node, r: float, depth: float, pos: Vector3, basis: Basis, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = depth
	cm.radial_segments = 24
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	mi.transform = Transform3D(basis * Basis(Vector3.RIGHT, PI / 2), pos)
	parent.add_child(mi)
	return mi


## 合併網格用：把一個方塊的三角形加進 SurfaceTool（需另外設材質）
static func add_box(st: SurfaceTool, size: Vector3, xf: Transform3D) -> void:
	var x := xf.basis.x * size.x / 2
	var y := xf.basis.y * size.y / 2
	var z := xf.basis.z * size.z / 2
	var o := xf.origin
	var a := o - x - y + z   # 前面（+z）左下、右下、右上、左上
	var b := o + x - y + z
	var c := o + x + y + z
	var d := o - x + y + z
	var e := o - x - y - z   # 後面同順序
	var f := o + x - y - z
	var g := o + x + y - z
	var h := o - x + y - z
	add_quad(st, a, b, c, d, xf.basis.z)
	add_quad(st, f, e, h, g, -xf.basis.z)
	add_quad(st, b, f, g, c, xf.basis.x)
	add_quad(st, e, a, d, h, -xf.basis.x)
	add_quad(st, d, c, g, h, xf.basis.y)
	add_quad(st, e, f, b, a, -xf.basis.y)


## 逆時針（從法向量那面看）四邊形 a-b-c-d
static func add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	st.set_normal(n)   # 設一次，後面的頂點沿用
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(b)
	st.add_vertex(a)
	st.add_vertex(d)
	st.add_vertex(c)


## 地面上的平面四邊形（俯視 Vector2 座標、高度 y）；頂點順序不拘，自動朝上
static func add_ground_quad(st: SurfaceTool, a: Vector2, b: Vector2, c: Vector2, d: Vector2, y: float) -> void:
	add_ground_tri(st, a, b, c, y)
	add_ground_tri(st, a, c, d, y)


## 有坡度的路面四邊形：四角各自的高度
static func add_slope_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for t in [[a, b, c], [a, c, d]]:
		var n: Vector3 = (t[1] - t[0]).cross(t[2] - t[0])
		if n.length_squared() < 0.0000001:
			continue
		var order: Array = t if n.y < 0 else [t[0], t[2], t[1]]
		n = n.normalized() if n.y > 0 else -n.normalized()
		for p in order:
			st.set_normal(n)
			st.add_vertex(p)


## 地面三角形：依繞向調整頂點順序，讓正面朝上（Godot 以順時針為正面）
static func add_ground_tri(st: SurfaceTool, a: Vector2, b: Vector2, c: Vector2, y: float) -> void:
	var cross := (b - a).cross(c - a)
	if is_zero_approx(cross):
		return
	var order := [a, b, c] if cross > 0 else [a, c, b]
	for p in order:
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(p.x, y, p.y))


## 遠處用的簡化網格：每一面只留約 keep 比例的三角形（頂點不變、只換索引），材質照舊
static func simplified(mesh: ArrayMesh, keep := 0.35) -> ArrayMesh:
	var im := ImporterMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		if arr[Mesh.ARRAY_INDEX] == null:
			var st := SurfaceTool.new()
			st.create_from_arrays(arr)
			st.index()
			arr = st.commit_to_arrays()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, mesh.surface_get_material(s))
	im.generate_lods(25.0, 60.0, [])
	var out := ArrayMesh.new()
	for s in im.get_surface_count():
		var arr := im.get_surface_arrays(s)
		var full: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var best := full
		for l in im.get_surface_lod_count(s):
			var idx := im.get_surface_lod_indices(s, l)
			if absf(idx.size() - full.size() * keep) < absf(best.size() - full.size() * keep):
				best = idx
		arr[Mesh.ARRAY_INDEX] = best
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(s, im.get_surface_material(s))
	return out


## 大量同款物件（NPC）用：建立 MultiMesh，資料由呼叫端自己維護的 buffer 一次上傳
static func multimesh(parent: Node3D, mesh: Mesh, count: int, colors := false, shadow := true) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.visible = false
	mm.set_meta("mi", mi)
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mm


## 設定要畫幾個；一個都沒有就整個藏起來，連繪製呼叫都省掉（主畫面、影子、後照鏡各一次）
static func mm_count(mm: MultiMesh, n: int) -> void:
	mm.visible_instance_count = n
	(mm.get_meta("mi") as Node3D).visible = n > 0


## 更新一組 {mm, buf} 的數量並上傳。hold：畫面正借給重播用，只記下數量，不動畫面
static func mm_show(k: Dictionary, n: int, hold: bool) -> void:
	k.n = n
	if hold:
		return
	if n > 0:
		k.mm.buffer = k.buf
	mm_count(k.mm, n)


## 把第 i 個物件的變換（與顏色）寫進 MultiMesh buffer；格式見 MultiMesh.buffer 說明
static func mm_put(buf: PackedFloat32Array, i: int, xf: Transform3D, color = null) -> void:
	var k := i * (12 if color == null else 16)
	var b := xf.basis
	buf[k] = b.x.x; buf[k + 1] = b.y.x; buf[k + 2] = b.z.x; buf[k + 3] = xf.origin.x
	buf[k + 4] = b.x.y; buf[k + 5] = b.y.y; buf[k + 6] = b.z.y; buf[k + 7] = xf.origin.y
	buf[k + 8] = b.x.z; buf[k + 9] = b.y.z; buf[k + 10] = b.z.z; buf[k + 11] = xf.origin.z
	if color != null:
		buf[k + 12] = color.r; buf[k + 13] = color.g; buf[k + 14] = color.b; buf[k + 15] = color.a


## 頂點色材質（合併網格各部位不同色、或 MultiMesh 每個物件換色）
static func vertex_color_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.85
	return m
