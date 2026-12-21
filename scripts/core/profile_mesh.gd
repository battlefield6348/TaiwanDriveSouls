## 將橢圓截面串成曲面，合併為一個頂點色網格供 MultiMesh 使用。
extends RefCounted

var st := SurfaceTool.new()


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


## 每層由下往上 [高度, 左右半徑, 前後半徑, 前後偏移]
func profile(color: Color, center: Vector3, layers: Array, sides := 10, basis := Basis()) -> void:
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


func finish(mesh := ArrayMesh.new()) -> ArrayMesh:
	st.generate_normals()
	st.index()
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count()-1, MeshUtil.vertex_color_mat())
	return mesh
