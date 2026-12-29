class_name MiniMap
extends Control
## 右下角小地圖（車頭朝上、顯示附近道路）；按 M 切換成整區全圖（北朝上）。
## 直接用 2D 畫道路多段線，不另外渲染一次 3D 場景，網頁版較省。

const MINI_SIZE := 200.0          # 放在右後照鏡下方，不能擋到鏡子
const MINI_RANGE := 150.0          # 小地圖中心到邊緣代表的公尺數
const BG := Color(0.1, 0.12, 0.14, 0.82)
const ROAD := Color(0.78, 0.78, 0.78)
const MAJOR_ROAD := Color(1.0, 0.85, 0.45)
const HIGHWAY := Color(0.45, 0.75, 1.0)
const RIVER := Color(0.2, 0.4, 0.55)
const CAR := Color(1.0, 0.25, 0.2)

var full := false
const TILE := 400.0                # 小地圖路網分塊，只畫車子附近的塊（整島的路網合成一塊太大）
var _tiles := {}                   # Vector2i -> ArrayMesh
var _tile := Vector2i(1 << 30, 0)  # 目前畫的是哪一塊附近
var _net := Node2D.new()     # 路網；只在切換全圖時重畫，平常只改變換
var _arrow := Polygon2D.new()
var _title := Label.new()
var _full_scale := 1.0
var _full_major := PackedVector2Array()   # 全圖用：所有線段兩兩一組，一次畫完
var _full_minor := PackedVector2Array()
var _full_highway := PackedVector2Array()
var _rivers: Array = []
var _bounds := Rect2()
var _vehicle: Node3D


## roads：平面道路接著高架橋面，前 flat_count 筆是平面道路
func setup(roads: Array, vehicle: Node3D, flat_count: int, river: Array = []) -> void:
	_vehicle = vehicle
	var list := []   # {pts, w, color}
	for r in river:
		var pts := Geom.to_pts(r.pts)
		list.append({"pts": pts, "w": r.w[-1] * 2.0, "color": RIVER})
		_rivers.append([pts, r.w[-1] * 2.0])
	for k in roads.size():
		var r: Dictionary = roads[k]
		var pts := Geom.to_pts(r.pts)
		var box := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			box = box.expand(p)
		var w: float = r.wl + r.wr
		var elevated := k >= flat_count
		list.append({"pts": pts, "w": w, "color": HIGHWAY if elevated else (MAJOR_ROAD if w > 12.0 else ROAD)})
		var segs := _full_highway if elevated else (_full_major if w > 12.0 else _full_minor)
		for i in pts.size() - 1:
			segs.append_array([pts[i], pts[i + 1]])
		_bounds = box if _bounds.size == Vector2.ZERO else _bounds.merge(box)
	_tiles = _build_tiles(list)
	_net.draw.connect(_draw_net)
	add_child(_net)
	_arrow.polygon = PackedVector2Array([Vector2(12, 0), Vector2(-7.2, 8.4), Vector2(-7.2, -8.4)])
	_arrow.color = CAR
	add_child(_arrow)
	_title.text = "全圖（北朝上）　M 或「地圖」關閉"
	_title.position = Vector2(20, 12)
	_title.add_theme_font_size_override("font_size", 24)
	add_child(_title)
	var border := ReferenceRect.new()
	border.set_anchors_preset(Control.PRESET_FULL_RECT)
	border.border_color = Color(1, 1, 1, 0.6)
	border.border_width = 2.0
	border.editor_only = false
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(border)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout()


var top_left := false   # 觸控版面：小地圖放左上，右下是油門煞車


func relayout() -> void:
	_layout()


func toggle_full() -> void:
	full = not full
	_layout()


func _layout() -> void:
	_title.visible = full
	_net.queue_redraw()
	queue_redraw()
	if full:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 40)
	elif top_left:   # 狀態列下方
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		offset_left = 20
		offset_top = 196
		offset_right = 20 + MINI_SIZE
		offset_bottom = 196 + MINI_SIZE
	else:
		set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		offset_left = -MINI_SIZE - 12
		offset_top = -MINI_SIZE - 12
		offset_right = -12
		offset_bottom = -12


func _process(_delta: float) -> void:
	var car := Geom.v2(_vehicle.global_position)
	var xf: Transform2D
	if full:   # 北朝上，整區縮放到畫面內
		var k := minf(size.x / _bounds.size.x, size.y / _bounds.size.y) * 0.95
		xf = Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
		xf.origin = size / 2 - xf.basis_xform(_bounds.get_center())
		if not is_equal_approx(k, _full_scale):   # 線寬固定像素，縮放變了才重畫
			_full_scale = k
			_net.queue_redraw()
	else:      # 車頭朝上：旋轉角等於車輛 yaw
		var k := size.x / 2 / MINI_RANGE
		xf = Transform2D(_vehicle.rotation.y, Vector2(k, k), 0.0, Vector2.ZERO)
		xf.origin = size / 2 - xf.basis_xform(car)
	_net.transform = xf
	var tile := Vector2i((car / TILE).floor())
	if tile != _tile and not full:
		_tile = tile
		_net.queue_redraw()
	_arrow.position = xf * car
	_arrow.rotation = xf.basis_xform(Geom.forward_of(_vehicle.rotation.y)).angle()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(BG, 0.95) if full else BG)


func _draw_net() -> void:
	if full:   # 整區 2000 多條路畫成固定像素寬的線段
		var px := 1.0 / _full_scale
		for r in _rivers:
			_net.draw_polyline(r[0], RIVER, r[1])
		_net.draw_multiline(_full_minor, ROAD, 1.5 * px)
		_net.draw_multiline(_full_major, MAJOR_ROAD, 3.0 * px)
		if not _full_highway.is_empty():
			_net.draw_multiline(_full_highway, HIGHWAY, 4.0 * px)
	else:
		for x in range(_tile.x - 1, _tile.x + 2):
			for y in range(_tile.y - 1, _tile.y + 2):
				if _tiles.has(Vector2i(x, y)):
					_net.draw_mesh(_tiles[Vector2i(x, y)], null)


## 小地圖的路網依 TILE 分塊合成網格（依道路順序疊放），逐條重畫在網頁版會吃掉一半幀數。
## 線段依中點分塊；端點補圓只在路的兩端與彎道處，直線上的點不必補
static func _build_tiles(roads: Array) -> Dictionary:
	var parts := {}   # Vector2i -> [verts, colors]
	for r in roads:
		var h: float = r.w / 2
		var n: int = r.pts.size()
		for i in n:
			var p: Vector2 = r.pts[i]
			var tri := PackedVector2Array()
			if i == 0 or i == n - 1 or (p - r.pts[i - 1]).normalized().dot((r.pts[i + 1] - p).normalized()) < 0.995:
				for k in 8:   # 端點補圓，接縫才不會有缺口
					tri.append_array([p, p + Vector2.from_angle(TAU * k / 8) * h, p + Vector2.from_angle(TAU * (k + 1) / 8) * h])
				_add(parts, p, tri, r.color)
			if i > 0:
				var a: Vector2 = r.pts[i - 1]
				var side := (p - a).normalized().orthogonal() * h
				_add(parts, (a + p) / 2, PackedVector2Array([a - side, a + side, p + side, a - side, p + side, p - side]), r.color)
	var out := {}
	for key in parts:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = parts[key][0]
		arrays[Mesh.ARRAY_COLOR] = parts[key][1]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out[key] = mesh
	return out


static func _add(parts: Dictionary, at: Vector2, tri: PackedVector2Array, color: Color) -> void:
	var key := Vector2i((at / TILE).floor())
	if not parts.has(key):
		parts[key] = [PackedVector2Array(), PackedColorArray()]
	parts[key][0].append_array(tri)
	var c := PackedColorArray()
	c.resize(tri.size())
	c.fill(color)
	parts[key][1].append_array(c)
