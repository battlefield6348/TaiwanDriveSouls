## 將橢圓截面串成曲面，合併為一個頂點色網格供 MultiMesh 使用。
extends RefCounted

const FLAT := 0xFFFFFFFF   # SurfaceTool 的平滑群組：不平滑
const PLAN := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))   # 局部 x→x、y→-z、z→y
const SIDE := Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))   # 局部 x→z、y→y、z→-x

var st := SurfaceTool.new()


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


## 每層由下往上 [高度, 左右半徑, 前後半徑, 前後偏移]
func profile(color: Color, center: Vector3, layers: Array, sides := 10, basis := Basis()) -> void:
	st.set_smooth_group(0)
	st.set_color(color)
	var prev := PackedVector3Array()
	for layer in layers:
		var ring := PackedVector3Array()
		for i in sides:
			var angle := TAU * i / sides
			ring.append(center + basis * Vector3(cos(angle) * layer[1], layer[0], sin(angle) * layer[2] + layer[3]))
		if not prev.is_empty():
			for i in sides:
				for v in [prev[i-1], prev[i], ring[i], prev[i-1], ring[i], ring[i-1]]:
					st.add_vertex(v)
		if prev.is_empty() or layer == layers.back():
			for i in range(2, sides):
				st.add_vertex(ring[0])
				st.add_vertex(ring[i] if prev.is_empty() else ring[i-1])
				st.add_vertex(ring[i-1] if prev.is_empty() else ring[i])
		prev = ring


func oval(color: Color, center: Vector3, radius: Vector3, sides := 10) -> void:
	var layers := []
	for a in [-1.42, -0.72, 0.0, 0.72, 1.42]:
		layers.append([sin(a)*radius.y, cos(a)*radius.x, cos(a)*radius.z, 0])
	profile(color, center, layers, sides)


func tube(color: Color, a: Vector3, b: Vector3, r: float, end_r: float, sides := 8) -> void:
	var axis := Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	profile(color, a, [[0,r,r,0],[a.distance_to(b),end_r,end_r,0]], sides, axis)


## 以下是有角的零件（法線不平滑）。三角形依朝外的方向 n 自動排好頂點順序（正面為順時針）
func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func box(color: Color, center: Vector3, size: Vector3, basis := Basis()) -> void:
	var h := Vector2(size.x, size.y) / 2
	prism(color, PackedVector2Array([Vector2(-h.x, -h.y), Vector2(h.x, -h.y), h, Vector2(-h.x, h.y)]), -size.z / 2, size.z / 2, basis, center)


## 平面多邊形 pts（局部 x、y）沿局部 z 從 z0 擠出到 z1；basis、origin 把局部座標轉到車身座標
func prism(color: Color, pts: PackedVector2Array, z0: float, z1: float, basis := Basis(), origin := Vector3.ZERO) -> void:
	st.set_smooth_group(FLAT)
	st.set_color(color)
	if Geometry2D.is_polygon_clockwise(pts):
		pts.reverse()
	var at := func(p: Vector2, z: float) -> Vector3: return origin + basis * Vector3(p.x, p.y, z)
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var out := basis * Vector3(b.y - a.y, a.x - b.x, 0.0)
		tri(at.call(a, z0), at.call(b, z0), at.call(b, z1), out)
		tri(at.call(a, z0), at.call(b, z1), at.call(a, z1), out)
	var caps := Geometry2D.triangulate_polygon(pts)
	for i in range(0, caps.size(), 3):
		for end in [[z0, -1.0], [z1, 1.0]]:
			tri(at.call(pts[caps[i]], end[0]), at.call(pts[caps[i + 1]], end[0]), at.call(pts[caps[i + 2]], end[0]), basis.z * end[1])


## 俯視的平面形狀（x, z）往上擠出 y0～y1
func slab(color: Color, plan: PackedVector2Array, y0: float, y1: float) -> void:
	var flip := PackedVector2Array()
	for p in plan:
		flip.append(Vector2(p.x, -p.y))
	prism(color, flip, y0, y1, PLAN)


## 側視的平面形狀（z, y）往左右擠出 x0～x1
func side(color: Color, shape: PackedVector2Array, x0: float, x1: float) -> void:
	prism(color, shape, -x1, -x0, SIDE)


func finish(mesh := ArrayMesh.new()) -> ArrayMesh:
	st.generate_normals()
	st.index()
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count()-1, MeshUtil.vertex_color_mat())
	return mesh
