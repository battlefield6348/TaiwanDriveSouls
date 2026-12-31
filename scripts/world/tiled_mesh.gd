class_name TiledMesh
## 依位置分塊合併的網格：每 200m 一塊、各自一個 MeshInstance，
## 鏡頭看不到的塊會被剔除，太遠的塊不畫（遠景本來就在霧裡）。

const TILE := 200.0
const RANGE := 650.0   # 霧在 500m 全白，再加上半個對角線

var view_range := RANGE
var _tools := {}   # Vector2i -> SurfaceTool
var _base: TiledMesh   # 圖層：畫進 _base 的同一塊，只是先換顏色與花樣
var _color: Color
var _pattern := 0.0


## 同一塊網格上的一種「顏料」：拿到的 SurfaceTool 已設好頂點色與花樣（UV2.x，見 MapBuilder.GROUND）。
## 路面、標線、路緣、人行道全畫進同一塊、同一種材質，每塊只要一次繪製
func layer(color: Color, pattern := 0) -> TiledMesh:
	var t := TiledMesh.new()
	t._base = self
	t._color = color
	t._pattern = pattern
	return t


## 位置 p 所在那一塊的 SurfaceTool
func at(p: Vector2) -> SurfaceTool:
	if _base:
		var shared := _base.at(p)
		shared.set_color(_color)
		shared.set_uv2(Vector2(_pattern, 0))
		return shared
	var key := Vector2i(floori(p.x / TILE), floori(p.y / TILE))
	if not _tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[key] = st
	return _tools[key]


## 頂點改成以塊中心為原點，可視距離才會以塊中心計算
func commit(root: Node3D, mat: Material, cast_shadow := false) -> void:
	if _base:   # 圖層由 _base 一起送出
		return
	for key in _tools:
		var center := Vector3((key.x + 0.5) * TILE, 0, (key.y + 0.5) * TILE)
		_tools[key].index()
		var arr: Array = _tools[key].commit_to_arrays()
		_tools[key] = null   # 每頂點佔約 200 bytes，送出一塊就放掉一塊
		if arr[Mesh.ARRAY_VERTEX] == null:   # 這塊沒有畫到任何三角形（例如地面格子全被裁掉）
			continue
		arr[Mesh.ARRAY_VERTEX] = Transform3D(Basis(), -center) * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = center
		mi.material_override = mat
		mi.visibility_range_end = view_range
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
