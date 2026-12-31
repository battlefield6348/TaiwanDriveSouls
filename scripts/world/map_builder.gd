class_name MapBuilder
## 依 LaneMap 產生 3D 場景。路面、標線、路緣依材質合併，再按 200m 分塊（TiledMesh），
## 看不到或太遠的塊不畫；行道樹與路燈用 MultiMesh 分區塊。地面物件不投影子。
## 標線外觀依設置規則：車道線白虛線段長 4m、間距 6m；分向限制線雙黃實線。

const WHITE := Color(0.95, 0.95, 0.95)
const YELLOW := Color(1.0, 0.78, 0.1)
const ASPHALT := Color(0.24, 0.24, 0.26)
const SIDEWALK := Color(0.4, 0.38, 0.35)
const CURB := Color(0.55, 0.54, 0.52)
const CURB_W := 0.25
const CURB_H := 0.15
const WALL_H := 1.2       # 水溝、護欄、樹幹、桿子的碰撞高度（低於行車紀錄器的視線 1.4）
const GROUND_CELL := 40.0
const PROP_CHUNK := 200.0
const PROP_RANGE := 220.0
const LINE_W := 0.12
const RED_PAINT := Color(0.8, 0.13, 0.15)
const DASH := 4.0
const GAP := 6.0
const PAIR_GAP := 0.12   # 雙線、虛實線兩線中心距的一半
const Y_ROAD := 0.01
const Y_PAINT := 0.025
const Y_LINE := 0.03
const CONCRETE := Color(0.36, 0.36, 0.35)
const WALK_W := 4.5         # 幹道人行道寬（gen_city.py 的房子離路緣 4.5m）
const ALLEY_SIDE := 1.6     # 巷弄路邊到房子的寬度（gen_city.py 的房子離路邊 1.5m）
const MAX_PIECE := 25.0   # 長線段切短，才不會整段落在遠處的塊裡被剔除
const FLAT := 0          # 地面花樣（UV2.x）：素色
const NOISE := 1         # 瀝青的深淺雜訊
const BRICK := 2         # 人行道地磚
static var _ground_mat: ShaderMaterial


static func build(root: Node3D, m: LaneMap, progress: Callable) -> void:
	await progress.call("鋪設道路", 2)
	var g: Array = m.data.ground
	# 相容渲染器的霧是逐頂點計算，一整塊大地面會全被霧蓋白，所以用細分過的平面
	if m.data.has("paving"):   # 市區（外環路以內）是水泥地，以外是草地；河道的地方挖空。地磚只鋪在幹道旁（_curbs）
		var holes := _river_holes(m.data)
		var towns := [Geom.to_pts(m.data.paving)]
		for t in m.data.get("towns", []):
			towns.append(Geom.to_pts(t))
		_ground(root, g, -0.015, CONCRETE, NOISE, holes, towns)
		var land := [Geom.to_pts(m.data.coast)] if m.data.has("coast") else []
		_ground(root, g, -0.03, Landscape.GRASS, FLAT, holes, land)
		if m.data.has("coast"):
			_sea(root, g, land[0])
	else:
		_plane(root, g, 0.0, _paving_mat())
	var ground := TiledMesh.new()   # 路面、標線、路緣、人行道：每塊一個網格、一次繪製
	var solid := TiledMesh.new()    # 立體的頂點色物件：標誌桿架、橋、護欄、山坡
	var asphalt := ground.layer(ASPHALT, NOISE)
	for index in m.data.roads.size():
		if index > 0 and index % 128 == 0:
			await progress.call("鋪設道路", 2, float(index) / m.data.roads.size())
		var r: Dictionary = m.data.roads[index]
		var pts := Geom.to_pts(r.pts)
		_strip(asphalt, _offset(pts, -r.wl), _offset(pts, r.wr), Y_ROAD, Geom.to_ys(r.pts))
	for d in m.data.get("decks", []):
		var pts := Geom.to_pts(d.pts)
		_strip(asphalt, _offset(pts, -d.wl), _offset(pts, d.wr), Y_ROAD, Geom.to_ys(d.pts))
	for j in m.data.junctions:
		_disc(asphalt, Vector2(j.pos[0], j.pos[1]), j.get("pave", j.r), Y_ROAD + 0.002 + j.get("y", 0.0))
	# 轉角圓角內側（路緣弧線與兩路邊緣交點之間）也是路面，路口圓盤蓋不到的部分補鋪
	for c in m.data.curbs:
		if c.has("ctrl"):
			var tip := Vector2(c.ctrl[0], c.ctrl[1])
			var arc := Geom.to_pts(c.pts)
			for i in arc.size() - 1:
				MeshUtil.add_ground_tri(asphalt.at(tip), tip, arc[i], arc[i + 1], Y_ROAD + 0.001 + (c.pts[4][2] if c.pts[4].size() > 2 else 0.0))

	await progress.call("繪製路面標線", 3)
	var white := ground.layer(WHITE)
	var yellow := ground.layer(YELLOW)
	var red := ground.layer(RED_PAINT)
	for index in m.data.paints.size():
		if index > 0 and index % 256 == 0:
			await progress.call("繪製路面標線", 3, float(index) / m.data.paints.size() * 0.6)
		var p: Dictionary = m.data.paints[index]
		var c := Vector2(p.center[0], p.center[1])
		var along := Vector2(sin(p.yaw), cos(p.yaw))   # 區域 z 軸
		var across := Vector2(along.y, -along.x)
		var hw: Vector2 = across * p.size[0] / 2
		var hl: Vector2 = along * p.size[1] / 2
		MeshUtil.add_ground_quad(white.at(c), c - hw - hl, c + hw - hl, c + hw + hl, c - hw + hl, Y_PAINT)
	m.data.erase("paints")   # 原始資料畫完就不再用；JSON 的陣列很佔記憶體
	m.data.erase("lines")   # LaneMap.lines 已有一份
	for index in m.lines.size():
		if index % 128 == 0:
			await progress.call("繪製路面標線", 3, 0.6 + 0.4 * index / m.lines.size())
		_line(white, yellow, m.lines[index], red)

	await progress.call("建置人行道", 4)
	await _curbs(root, m.data.curbs, progress, m.data.has("paving"), ground)
	await progress.call("配置行道樹與路燈", 5)
	_props(root, m.data)
	await progress.call("安裝道路標誌", 6)
	var signs := preload("res://scripts/world/road_signs.gd").new()   # 建到一半會讓出畫面，要留著參照才不會被釋放
	signs.frames = solid
	signs.arrows = ground.layer(Color(0.95, 0.95, 0.95))
	signs.yellows = ground.layer(YELLOW)
	signs.shared = true
	await signs.build(root, m, progress)
	ground.commit(root, ground_mat())   # 後面用不到了，先送出放掉記憶體
	m.data.erase("arrows")
	await progress.call("建置房屋與地景", 6, 0.5)
	_buildings(root, m.data.buildings)
	m.data.erase("buildings")
	await Landscape.build(root, m.data, progress, solid)
	var mat := MeshUtil.vertex_color_mat()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	solid.commit(root, mat, true)


static func _plane(root: Node3D, area: Array, y: float, mat: Material) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(area[2] - area[0], area[3] - area[1])
	plane.subdivide_width = int(plane.size.x / 40.0)
	plane.subdivide_depth = int(plane.size.y / 40.0)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.position = Vector3((area[0] + area[2]) / 2, y, (area[1] + area[3]) / 2)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


## 平地河道（含護岸）的四邊形，依 GROUND_CELL 方格分組
static func _river_holes(data: Dictionary) -> Dictionary:
	var out := {}
	for r in data.get("river", []):
		var pts := Geom.to_pts(r.pts)
		var sides := []
		for side in [-1.0, 1.0]:
			var row := PackedVector2Array()
			var far := _offset(pts, side)
			for i in pts.size():
				row.append(pts[i] + (far[i] - pts[i]) * (float(r.w[i]) + Landscape.BANK))
			sides.append(row)
		for i in pts.size() - 1:
			var quad := PackedVector2Array([sides[0][i], sides[1][i], sides[1][i + 1], sides[0][i + 1]])
			var lo := (quad[0].min(quad[1]).min(quad[2]).min(quad[3]) / GROUND_CELL).floor()
			var hi := (quad[0].max(quad[1]).max(quad[2]).max(quad[3]) / GROUND_CELL).floor()
			for x in range(int(lo.x), int(hi.x) + 1):
				for y in range(int(lo.y), int(hi.y) + 1):
					out.get_or_add(Vector2i(x, y), []).append(quad)
	return out


## 細分成方格的地面（霧是逐頂點計算，不能用一整塊大平面），扣掉 holes；給了 within（多邊形陣列）就只鋪在這些範圍內。
## 依 TiledMesh 分塊，太遠的塊不畫；整格都在範圍內的格子不必裁切
static func _ground(root: Node3D, area: Array, y: float, color: Color, pattern: int, holes: Dictionary, within: Array = []) -> void:
	var tiles := TiledMesh.new()
	var paint := tiles.layer(color, pattern)
	var areas := within if not within.is_empty() else [PackedVector2Array([Vector2(area[0], area[1]), Vector2(area[2], area[1]), Vector2(area[2], area[3]), Vector2(area[0], area[3])])]
	for poly: PackedVector2Array in areas:
		var box := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			box = box.expand(p)
		box = box.intersection(Rect2(area[0], area[1], area[2] - area[0], area[3] - area[1]))
		for i in range(floori(box.position.x / GROUND_CELL), ceili(box.end.x / GROUND_CELL)):
			for j in range(floori(box.position.y / GROUND_CELL), ceili(box.end.y / GROUND_CELL)):
				var o := Vector2(i, j) * GROUND_CELL
				var cell := PackedVector2Array([o, o + Vector2(GROUND_CELL, 0), o + Vector2.ONE * GROUND_CELL, o + Vector2(0, GROUND_CELL)])
				var pieces: Array = [cell] if within.is_empty() or _cell_inside(cell, poly) else Array(Geometry2D.intersect_polygons(cell, poly))
				for quad in holes.get(Vector2i(i, j), []):
					var left := []
					for p in pieces:
						left.append_array(Geometry2D.clip_polygons(p, quad))
					pieces = left
				for p in pieces:
					_polygon(paint.at(o + Vector2.ONE * GROUND_CELL / 2), p, y)
	tiles.commit(root, ground_mat())


## 方格整個在多邊形內：四角都在裡面、多邊形也沒有頂點落在格子裡（凹進來的海岸）
static func _cell_inside(cell: PackedVector2Array, poly: PackedVector2Array) -> bool:
	for c in cell:
		if not Geometry2D.is_point_in_polygon(c, poly):
			return false
	var box := Rect2(cell[0], cell[2] - cell[0])
	for p in poly:
		if box.has_point(p):
			return false
	return true


const SEA := Color(0.16, 0.3, 0.36)
const SEA_CELL := 200.0
const SEA_PAD := 3000.0   # 海面往地圖外延伸，遠處的霧裡看起來是海平線


## 海岸線外的海面：方格（霧逐頂點計算）扣掉陸地，比地面低一點
static func _sea(root: Node3D, area: Array, coast: PackedVector2Array) -> void:
	var st := _tool()
	st.set_color(SEA)
	for i in range(floori((area[0] - SEA_PAD) / SEA_CELL), ceili((area[2] + SEA_PAD) / SEA_CELL)):
		for j in range(floori((area[1] - SEA_PAD) / SEA_CELL), ceili((area[3] + SEA_PAD) / SEA_CELL)):
			var o := Vector2(i, j) * SEA_CELL
			var cell := PackedVector2Array([o, o + Vector2(SEA_CELL, 0), o + Vector2.ONE * SEA_CELL, o + Vector2(0, SEA_CELL)])
			for p in Geometry2D.clip_polygons(cell, coast):
				if not Geometry2D.is_polygon_clockwise(p):   # 順時針的是挖空的洞（整塊陸地在格子內，不會發生）
					_polygon(st, p, -0.25)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.2
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


## 地面共用的材質：頂點色＋花樣（UV2.x：FLAT、NOISE、BRICK），花樣用世界座標算，接縫看不出來
static func ground_mat() -> ShaderMaterial:
	if _ground_mat:
		return _ground_mat
	var noise := FastNoiseLite.new()
	noise.frequency = 0.05
	var img := noise.get_seamless_image(128, 128)
	img.convert(Image.FORMAT_L8)
	img.generate_mipmaps()
	var shader := Shader.new()
	shader.code = GROUND
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = shader
	_ground_mat.set_shader_parameter("noise", ImageTexture.create_from_image(img))
	return _ground_mat


static func _paving_mat() -> StandardMaterial3D:
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	img.fill(Color("524f4a"))
	for row in 8:
		for col in 5:
			var x := col * 32 - (row % 2) * 16
			var tile := Rect2i(x, row * 16, 31, 15).intersection(Rect2i(0, 0, 128, 128))
			if tile.has_area():
				var tint := sin(row * 17 + (col % 4) * 11) * 0.045
				img.fill_rect(tile, SIDEWALK.lightened(tint))
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.uv1_world_triplanar = true
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE / 2.4
	mat.roughness = 1.0
	return mat


## 路緣：人行道在行進方向右側，路緣石往右側蓋。人行道與分隔島不擋車，壓過去只會顛一下（main.gd）
static func _curbs(root: Node3D, curbs: Array, progress: Callable, pave: bool, ground: TiledMesh) -> void:
	var tiles := ground.layer(CURB)
	var walls := PackedVector3Array()
	var asphalt := ground.layer(ASPHALT, NOISE)
	var bricks := ground.layer(Color.WHITE, BRICK)
	for index in curbs.size():
		if index > 0 and index % 128 == 0:
			await progress.call("建置人行道", 4, float(index) / curbs.size())
		var c: Dictionary = curbs[index]
		var kind: String = c.get("kind", "")
		if kind != "" and kind != "barrier":   # 水溝、護欄、山壁由 Landscape 畫，這裡只做擋車的牆
			for i in c.pts.size() - 1:
				var a := Landscape._v3(c.pts[i])
				Landscape._wall(walls, a, Landscape._v3(c.pts[i + 1]), 0.0, WALL_H)
			continue
		var inner := _densify(Geom.to_pts(c.pts))
		if c.has("alley"):   # 巷弄沒有人行道，柏油一路鋪到房子前
			_strip(asphalt, _offset(inner, -0.1), _offset(inner, ALLEY_SIDE), Y_ROAD)   # 疊 0.1m 才沒有接縫
			continue
		var outer := _offset(inner, CURB_W)
		_strip(tiles, inner, outer, CURB_H)
		if pave and not c.get("island", false) and not c.get("bridge", false):
			_strip(bricks, outer, _offset(inner, WALK_W), 0.0)
		if c.get("island", false):   # 中央分隔島：封閉外緣，島面與路緣同高
			var ring := Geom.to_pts(c.pts)
			ring.remove_at(ring.size() - 1)
			var tri := Geometry2D.triangulate_polygon(ring)
			for t in range(0, tri.size(), 3):
				MeshUtil.add_ground_tri(tiles.at(ring[tri[t]]), ring[tri[t]], ring[tri[t + 1]], ring[tri[t + 2]], CURB_H)
		for i in inner.size() - 1:
			var a := Vector3(inner[i].x, 0, inner[i].y)
			var b := Vector3(inner[i + 1].x, 0, inner[i + 1].y)
			var n := Vector3(outer[i].x - inner[i].x, 0, outer[i].y - inner[i].y).normalized() * -1
			MeshUtil.add_quad(tiles.at(inner[i]), a, b, b + Vector3.UP * CURB_H, a + Vector3.UP * CURB_H, n)
	Landscape.add_walls(root, walls)


## 樹幹、桿子的碰撞：兩片交叉的牆
static func _post(walls: PackedVector3Array, p: Vector2, r := 0.12) -> void:
	for d: Vector3 in [Vector3(r, 0, r), Vector3(r, 0, -r)]:
		var c := Vector3(p.x, 0, p.y)
		Landscape._wall(walls, c - d, c + d, 0.0, WALL_H)


## 行道樹（所有路緣）與路燈（幹道），沿路緣等距擺放，避開兩端（路口附近）
static func _props(root: Node3D, data: Dictionary) -> void:
	var walls := PackedVector3Array()
	var trees := {}
	var lights := {}
	for c in data.curbs:
		if c.get("corner", false) or c.get("island", false) or c.has("kind") or c.has("alley"):
			continue
		var pts := Geom.to_pts(c.pts)
		for hit in _along(pts, 11.0, 4.0) if not c.get("bridge", false) else []:   # 橋上不種樹
			var p: Vector2 = hit[0] + hit[2] * 1.4
			var h := absf(sin(p.x * 12.9898 + p.y * 78.233))   # 位置決定的亂數，每次載入一樣
			_put(trees, p, Transform3D(Basis(Vector3.UP, h * TAU).scaled(Vector3.ONE * (0.8 + h * 0.4)), Vector3(p.x, 0, p.y)))
			_post(walls, p)
		if c.major:
			for hit in _along(pts, 32.0, 10.0):
				var p: Vector2 = hit[0] + hit[2] * 0.6
				var x := Vector3(-hit[2].x, 0, -hit[2].y)   # 燈臂朝向車道
				_put(lights, p, Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), Vector3(p.x, 0, p.y)))
				_post(walls, p)
	for g in data.get("signs", []):   # 號誌桿撞得斷，碰撞由 SignalSystem.pole_hit 判定
		var at: Array = g.pos
		if at.size() == 2:   # 橋上、山路的標誌在護欄外，撞不到
			_post(walls, Vector2(at[0], at[1]))
	var g: Array = data.ground   # 地圖邊界；有海岸線就沿海岸線擋住，車子不會開進海裡
	var ring := [Vector3(g[0], 0, g[1]), Vector3(g[2], 0, g[1]), Vector3(g[2], 0, g[3]), Vector3(g[0], 0, g[3])]
	if data.has("coast"):
		ring = data.coast.map(func(p): return Vector3(p[0], 0, p[1]))
	for i in ring.size():
		Landscape._wall(walls, ring[i], ring[(i + 1) % ring.size()], 0.0, WALL_H)
	Landscape.add_walls(root, walls)
	_multimesh(root, trees, _tree_mesh())
	_multimesh(root, lights, _light_mesh())


## 沿多段線每 spacing 公尺取一點，兩端各留 margin；回傳 [點, 切線, 右側法向量]
static func _along(pts: PackedVector2Array, spacing: float, margin: float) -> Array:
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	var out := []
	var want := margin
	var run := 0.0
	for i in pts.size() - 1:
		var seg := pts[i].distance_to(pts[i + 1])
		var d := (pts[i + 1] - pts[i]) / maxf(seg, 0.001)
		while want <= run + seg and want <= total - margin:
			out.append([pts[i] + d * (want - run), d, Vector2(-d.y, d.x)])
			want += spacing
		run += seg
	return out


static func _put(chunks: Dictionary, p: Vector2, xf: Transform3D) -> void:
	var key := Vector2i(floori(p.x / PROP_CHUNK), floori(p.y / PROP_CHUNK))
	if not chunks.has(key):
		chunks[key] = []
	chunks[key].append(xf)


static func _multimesh(root: Node3D, chunks: Dictionary, mesh: Mesh) -> void:
	for key in chunks:
		var list: Array = chunks[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.visibility_range_end = PROP_RANGE
		root.add_child(mi)


## 由基本形狀組成一個頂點色網格：[[PrimitiveMesh, 位置, 顏色], ...]；只有一面，每區塊一次繪製
static func _compose(parts: Array, st := _tool()) -> ArrayMesh:
	for part in parts:
		var arr: Array = (part[0] as PrimitiveMesh).get_mesh_arrays()
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		st.set_color(part[2])
		for i in arr[Mesh.ARRAY_INDEX]:
			st.set_normal(normals[i])
			st.add_vertex(verts[i] + part[1])
	var mesh := st.commit()
	mesh.surface_set_material(0, MeshUtil.vertex_color_mat())
	return mesh


static func _tree_mesh() -> ArrayMesh:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.1
	trunk.bottom_radius = 0.16
	trunk.height = 2.6
	trunk.radial_segments = 5
	trunk.rings = 1
	var crown := SphereMesh.new()
	crown.radius = 1.22
	crown.height = 2.1
	crown.radial_segments = 6
	crown.rings = 2
	var parts := [[trunk, Vector3(0, 1.3, 0), Color("594132")]]
	for center in [Vector3(-0.56, 3.32, 0.12), Vector3(0.6, 3.55, -0.24), Vector3(0.05, 4.32, 0.18)]:   # 三簇樹葉
		parts.append([crown, center, Color("417950")])
	return _compose(parts)


## 台灣常見單臂路燈：灰色燈桿、燈臂伸向車道（區域 +x）
static func _light_mesh() -> ArrayMesh:
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07
	pole.bottom_radius = 0.11
	pole.height = 8.0
	pole.radial_segments = 8
	pole.rings = 1
	var arm := BoxMesh.new()
	arm.size = Vector3(2.4, 0.09, 0.09)
	var head := BoxMesh.new()
	head.size = Vector3(0.7, 0.14, 0.32)
	var grey := Color(0.55, 0.57, 0.6)
	return _compose([[pole, Vector3(0, 4.0, 0), grey], [arm, Vector3(1.2, 7.9, 0), grey], [head, Vector3(2.5, 7.85, 0), Color(0.85, 0.86, 0.8)]])


static func _tool() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _flat_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # 平面不用在意繞向
	return mat


## 在長線段中間補點，每段不超過 MAX_PIECE
static func _densify(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size() - 1:
		var n := maxi(1, ceili(pts[i].distance_to(pts[i + 1]) / MAX_PIECE))
		for k in n:
			out.append(pts[i].lerp(pts[i + 1], float(k) / n))
	out.append(pts[pts.size() - 1])
	return out


## 多段線往行進方向右側偏移 d（負值往左），頂點用相鄰法向量平均
static func _offset(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		var n := Vector2.ZERO
		if i > 0:
			var a := (pts[i] - pts[i - 1]).normalized()
			n += Vector2(-a.y, a.x)
		if i < pts.size() - 1:
			var b := (pts[i + 1] - pts[i]).normalized()
			n += Vector2(-b.y, b.x)
		out.append(pts[i] + n.normalized() * d)
	return out


static func _strip(tiles: TiledMesh, left: PackedVector2Array, right: PackedVector2Array, y: float, ys := PackedFloat32Array()) -> void:
	for i in left.size() - 1:
		var n := maxi(1, ceili(left[i].distance_to(left[i + 1]) / MAX_PIECE))
		for k in n:
			var t0 := float(k) / n
			var t1 := float(k + 1) / n
			var l0 := left[i].lerp(left[i + 1], t0)
			var r0 := right[i].lerp(right[i + 1], t0)
			var l1 := left[i].lerp(left[i + 1], t1)
			var r1 := right[i].lerp(right[i + 1], t1)
			if ys.is_empty():
				MeshUtil.add_ground_quad(tiles.at(l0), l0, r0, r1, l1, y)
			else:
				var y0 := y + lerpf(ys[i], ys[i + 1], t0)
				var y1 := y + lerpf(ys[i], ys[i + 1], t1)
				MeshUtil.add_slope_quad(tiles.at(l0), Vector3(l0.x, y0, l0.y), Vector3(r0.x, y0, r0.y), Vector3(r1.x, y1, r1.y), Vector3(l1.x, y1, l1.y))


static func _disc(tiles: TiledMesh, c: Vector2, r: float, y: float) -> void:
	var st := tiles.at(c)
	var n := 16
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		var p1 := c + Vector2(cos(a), sin(a)) * r
		var p2 := c + Vector2(cos(b), sin(b)) * r
		MeshUtil.add_ground_tri(st, c, p1, p2, y)


static func _polygon(st: SurfaceTool, pts: PackedVector2Array, y: float) -> void:
	var idx := Geometry2D.triangulate_polygon(pts)
	for i in range(0, idx.size(), 3):
		MeshUtil.add_ground_tri(st, pts[idx[i]], pts[idx[i + 1]], pts[idx[i + 2]], y)


static func _line(white: TiledMesh, yellow: TiledMesh, l: Dictionary, red: TiledMesh = null) -> void:
	var pts: PackedVector2Array = l.pts
	var ys: PackedFloat32Array = l.ys
	match l.style:
		"dashed":
			_stroke(white, pts, 0.0, true, ys)
		"solid", "edge", "shoulder":
			_stroke(white, pts, 0.0, false, ys)
		"double_white":
			_stroke(white, pts, PAIR_GAP, false, ys)
			_stroke(white, pts, -PAIR_GAP, false, ys)
		"double_yellow":
			_stroke(yellow, pts, PAIR_GAP, false, ys)
			_stroke(yellow, pts, -PAIR_GAP, false, ys)
		"yellow_dashed":
			_stroke(yellow, pts, 0.0, true, ys)
		"yellow_solid":   # 分隔島兩側的單黃實線（§165）
			_stroke(yellow, pts, 0.0, false, ys)
		"red":   # 禁止臨時停車線（§169）
			if red:
				_stroke(red, pts, 0.0, false, ys)
		"single_side":
			var left_dashed: bool = l.dashed_side == "left"
			_stroke(white, pts, PAIR_GAP, left_dashed, ys)
			_stroke(white, pts, -PAIR_GAP, not left_dashed, ys)


## offset > 0 往行進方向左側偏移；虛線節奏跨線段連續
static func _stroke(st: TiledMesh, pts: PackedVector2Array, offset: float, dashed: bool, ys := PackedFloat32Array()) -> void:
	var run := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.001:
			continue
		var d := (b - a) / seg
		var left := Vector2(d.y, -d.x)
		if not dashed:
			var n := maxi(1, ceili(seg / MAX_PIECE))
			for k in n:
				_piece(st, a + d * (seg * k / n) + left * offset, a + d * (seg * (k + 1) / n) + left * offset, _y(ys, i, float(k) / n), _y(ys, i, float(k + 1) / n))
		else:
			var k := floorf(run / (DASH + GAP)) * (DASH + GAP)
			while k < run + seg:
				var s := maxf(k, run) - run
				var e := minf(k + DASH, run + seg) - run
				if e > s:
					_piece(st, a + d * s + left * offset, a + d * e + left * offset, _y(ys, i, s / seg), _y(ys, i, e / seg))
				k += DASH + GAP
		run += seg


static func _y(ys: PackedFloat32Array, i: int, t: float) -> float:
	return 0.0 if ys.is_empty() else lerpf(ys[i], ys[i + 1], t)


static func _piece(tiles: TiledMesh, a: Vector2, b: Vector2, ya := 0.0, yb := 0.0) -> void:
	var side := (b - a).normalized()
	side = Vector2(side.y, -side.x) * LINE_W / 2
	if ya == 0.0 and yb == 0.0:
		MeshUtil.add_ground_quad(tiles.at(a), a + side, a - side, b - side, b + side, Y_LINE)
		return
	var q := [a + side, a - side, b - side, b + side]
	MeshUtil.add_slope_quad(tiles.at(a), Vector3(q[0].x, ya + Y_LINE, q[0].y), Vector3(q[1].x, ya + Y_LINE, q[1].y),
		Vector3(q[2].x, yb + Y_LINE, q[2].y), Vector3(q[3].x, yb + Y_LINE, q[3].y))


## 地面：頂點色就是材質顏色（相容渲染器不換算）。NOISE 照原本瀝青貼圖的深淺（乘 0.85～1.12）；
## BRICK 照原本 128px 貼圖每 2.4m 重複：磚 32×16px、灰縫 1px、隔行錯開半塊，遠處灰縫淡成平均色才不會閃
const GROUND := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
varying vec3 world;
varying flat float pattern;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	pattern = UV2.x;
}

void fragment() {
	vec3 c = COLOR.rgb;
	if (pattern > 1.5) {
		vec2 p = world.xz / 2.4 * 128.0;
		float row = floor(p.y / 16.0);
		float x = p.x + mod(row, 2.0) * 16.0;
		float col = floor(x / 32.0);
		vec2 f = vec2(mod(x, 32.0), mod(p.y, 16.0));
		vec2 px = max(fwidth(p), vec2(0.0001));
		float tint = sin(row * 17.0 + mod(col, 4.0) * 11.0) * 0.045;
		vec3 side = vec3(0.4, 0.38, 0.35);
		vec3 brick = side + (vec3(1.0) - side) * tint;
		vec2 edge = clamp((f - vec2(31.0, 15.0)) / px + 0.5, 0.0, 1.0);
		float mortar = max(edge.x, edge.y);
		vec3 srgb = mix(brick, vec3(0.322, 0.31, 0.29), mortar);
		srgb = mix(srgb, mix(side, vec3(0.322, 0.31, 0.29), 0.09), clamp(max(px.x, px.y) / 3.0 - 0.3, 0.0, 1.0));
		c = srgb;
	} else if (pattern > 0.5) {
		c *= mix(0.85, 1.12, texture(noise, world.xz * 0.12).r);
	}
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
"""


## 建物：牆面＋屋頂合併成一個網格，牆面同時做成一個碰撞形狀
## 街屋的鐵捲門、雨遮與窗戶，畫在牆面上。不能用方塊堆：全城會有近三千萬個頂點，網頁版記憶體不夠、載入會當掉。
## UV：第幾間、離地高度；UV2：每間寬度（0＝不畫）、樓上有幾層窗
const FACADE := """
shader_type spatial;
render_mode cull_disabled;   // 建物輪廓繞向不一
varying flat vec2 info;

void vertex() {
	info = UV2;
}

float box(vec2 p, vec2 size, vec2 px) {   // 邊緣依像素大小淡化，遠看才不會閃
	vec2 a = clamp((size * 0.5 - abs(p)) / px + 0.5, 0.0, 1.0) * min(size / px, vec2(1.0));
	return a.x * a.y;
}

void fragment() {
	vec3 c = COLOR.rgb;
	float bay = info.x;
	if (bay > 0.0) {
		vec2 px = max(fwidth(vec2(UV.x * bay, UV.y)), vec2(0.0001));
		float x = (fract(UV.x) - 0.5) * bay;
		float door = min(bay - 0.4, 3.2);
		c = mix(c, vec3(0.47, 0.51, 0.494), box(vec2(x, UV.y - 1.25), vec2(door, 2.5), px));
		float slat = clamp(floor((UV.y - 0.16) / 0.28), 0.0, 7.0);
		c = mix(c, vec3(0.298, 0.337, 0.329), box(vec2(x, UV.y - 0.3 - slat * 0.28), vec2(door, 0.03), px));
		vec3 awning = mod(floor(UV.x), 2.0) < 0.5 ? vec3(0.384, 0.494, 0.471) : vec3(0.588, 0.439, 0.353);
		c = mix(c, awning, box(vec2(x, UV.y - 2.8), vec2(bay - 0.1, 0.3), px) * step(0.5, info.y));
		float level = floor((UV.y - 2.9) / 3.0);
		if (level >= 0.0 && level < info.y) {
			vec2 w = vec2(x, UV.y - 4.4 - level * 3.0);
			c = mix(c, vec3(0.714, 0.737, 0.71), box(w, vec2(1.9, 1.65), px));
			c = mix(c, vec3(0.208, 0.294, 0.337), box(w, vec2(1.7, 1.45), px));
			c = mix(c, vec3(0.678, 0.71, 0.682), box(w, vec2(0.045, 1.45), px));
		}
	}
	ALBEDO = c;
	ROUGHNESS = 0.9;
}
"""


static func _buildings(root: Node3D, list: Array) -> void:
	if list.is_empty():
		return
	var tiles := TiledMesh.new()   # 分塊才能剔除看不到與太遠的房子
	var faces := PackedVector3Array()
	for b in list:
		var pts := Geom.to_pts(b.pts)
		var h: float = b.h
		var center := Vector2.ZERO
		for p in pts:
			center += p / pts.size()
		var st := tiles.at(center)
		var shade := 0.86 + fmod(h, 5.0) * 0.02   # 白色方塊，依高度略有深淺好分辨相鄰兩棟
		st.set_color(Color(shade, shade, shade * 0.96))
		for i in pts.size():
			var p := pts[i]
			var q := pts[(i + 1) % pts.size()]
			var n := Vector3(q.y - p.y, 0, -(q.x - p.x)).normalized()
			if Vector2(n.x, n.z).dot((p + q) / 2 - center) < 0:   # 法向量朝外
				n = -n
			var v := [Vector3(p.x, 0, p.y), Vector3(q.x, 0, q.y), Vector3(q.x, h, q.y), Vector3(p.x, h, p.y)]
			var width := p.distance_to(q)
			var bays := clampi(int(width / 3.6), 1, 12)
			st.set_uv2(Vector2(width / bays if width >= 3.0 else 0.0, clampi(int((h - 3.5) / 3.0), 0, 5)))
			for k in [0, 2, 1, 0, 3, 2]:
				st.set_normal(n)
				st.set_uv(Vector2(bays if k in [1, 2] else 0, v[k].y))
				st.add_vertex(v[k])
			faces.append_array([v[0], v[1], v[2], v[0], v[2], v[3]])
		st.set_uv2(Vector2.ZERO)   # 屋頂不畫門窗
		_polygon(st, pts, h)
	var shader := Shader.new()
	shader.code = FACADE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	tiles.commit(root, mat, true)
	var body := StaticBody3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
