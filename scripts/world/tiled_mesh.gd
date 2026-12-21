class_name TiledMesh
## 依位置分塊合併的網格：每 200m 一塊、各自一個 MeshInstance，
## 鏡頭看不到的塊會被剔除，太遠的塊不畫（遠景本來就在霧裡）。

const TILE := 200.0
const RANGE := 650.0   # 霧在 500m 全白，再加上半個對角線

var _tools := {}   # Vector2i -> SurfaceTool


## 位置 p 所在那一塊的 SurfaceTool
func at(p: Vector2) -> SurfaceTool:
	var key := Vector2i(floori(p.x / TILE), floori(p.y / TILE))
	if not _tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[key] = st
	return _tools[key]


## 頂點改成以塊中心為原點，可視距離才會以塊中心計算
func commit(root: Node3D, mat: Material, cast_shadow := false) -> void:
	for key in _tools:
		var center := Vector3((key.x + 0.5) * TILE, 0, (key.y + 0.5) * TILE)
		var arr: Array = _tools[key].commit_to_arrays()
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i] -= center
		arr[Mesh.ARRAY_VERTEX] = verts
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = center
		mi.material_override = mat
		mi.visibility_range_end = RANGE
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
