class_name MiniMap
extends Control
## 右下角小地圖（車頭朝上、顯示附近道路）；按 M 切換成整區全圖（北朝上，可縮放、拖曳）。
## 直接用 2D 畫道路多段線，不另外渲染一次 3D 場景，網頁版較省。

const MINI_SIZE := 200.0          # 放在右後照鏡下方，不能擋到鏡子
const MINI_RANGE := 150.0          # 小地圖中心到邊緣代表的公尺數
const BG := Color(0.1, 0.12, 0.14, 0.82)
const ROAD := Color(0.78, 0.78, 0.78)
const MAJOR_ROAD := Color(1.0, 0.85, 0.45)
const HIGHWAY := Color(0.45, 0.75, 1.0)
const RIVER := Color(0.2, 0.4, 0.55)
const CAR := Color(1.0, 0.25, 0.2)
const SEA := Color(0.07, 0.13, 0.19)
const LAND := Color(0.16, 0.2, 0.18)
const COAST := Color(0.75, 0.88, 0.9)
const MAX_SCALE := 2.0             # 全圖最多放大到每公尺幾像素
const DETAIL_SCALE := 0.4          # 放大到這裡以上改畫實際路寬、標幹道路名
const CAR_SCALE := 0.7             # 「我的位置」的縮放

var full := false
const TILE := 400.0                # 小地圖路網分塊，只畫車子附近的塊（整島的路網合成一塊太大）
var _tiles := {}                   # Vector2i -> ArrayMesh
var _tile := Vector2i(1 << 30, 0)  # 目前畫的是哪一塊附近
var _net := Node2D.new()     # 路網；只在切換全圖時重畫，平常只改變換
var _arrow := Polygon2D.new()
var _title := Label.new()
var _drawn_scale := 1.0      # 路網上次重畫時的縮放，線寬照它換算
var _k := 0.0                # 全圖縮放（每公尺幾像素）；0 是還沒決定，用整區
var _center := Vector2.ZERO  # 全圖畫面中心的世界座標
var _shown := []             # 上次畫地名時的 [縮放, 中心, 大小]
var _touches := {}           # 全圖上的手指編號 -> 位置
var _buttons := VBoxContainer.new()
var _names := Node2D.new()
var _coast := PackedVector2Array()
var _places: Array = []      # [{name, at}] 城市
var _streets: Array = []     # [[路名, 位置]] 幹道，放大才標
var _full_major := PackedVector2Array()   # 全圖用：所有線段兩兩一組，一次畫完
var _full_minor := PackedVector2Array()
var _full_highway := PackedVector2Array()
var _rivers: Array = []
var _bounds := Rect2()
var _vehicle: Node3D


## roads：平面道路接著高架橋面，前 flat_count 筆是平面道路
func setup(roads: Array, vehicle: Node3D, flat_count: int, river: Array = [], coast: Array = [], places: Array = []) -> void:
	_vehicle = vehicle
	_coast = Geom.to_pts(coast)
	_places = places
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
		if w > 12.0 and r.get("name", "") != "":
			_streets.append([r.name, pts[pts.size() / 2]])
		_bounds = box if _bounds.size == Vector2.ZERO else _bounds.merge(box)
	for p in _coast:
		_bounds = _bounds.expand(p)
	_tiles = _build_tiles(list)
	_net.draw.connect(_draw_net)
	add_child(_net)
	_arrow.polygon = PackedVector2Array([Vector2(12, 0), Vector2(-7.2, 8.4), Vector2(-7.2, -8.4)])
	_arrow.color = CAR
	_names.draw.connect(_draw_names)
	add_child(_names)
	add_child(_arrow)
	_title.text = "全圖（北朝上）　滾輪或雙指縮放、拖曳移動　M 或「地圖」關閉"
	_title.position = Vector2(20, 12)
	_title.add_theme_font_size_override("font_size", 24)
	add_child(_title)
	_buttons.position = Vector2(20, 60)
	for b in [["＋", func(): _zoom(1.5, size / 2)], ["－", func(): _zoom(1 / 1.5, size / 2)], ["我的位置", _to_car]]:
		var button := Button.new()
		button.text = b[0]
		button.custom_minimum_size = Vector2(120, 60)
		button.focus_mode = Control.FOCUS_NONE   # 空白鍵是手煞車，不能按到按鈕
		button.add_theme_font_size_override("font_size", 24)
		button.pressed.connect(b[1])
		_buttons.add_child(button)
	add_child(_buttons)
	var border := ReferenceRect.new()
	border.set_anchors_preset(Control.PRESET_FULL_RECT)
	border.border_color = Color(1, 1, 1, 0.6)
	border.border_width = 2.0
	border.editor_only = false
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(border)
	clip_contents = true
	_layout()


var top_left := false   # 觸控版面：小地圖放左上，右下是油門煞車


func relayout() -> void:
	_layout()


func toggle_full() -> void:
	full = not full
	_k = 0.0
	_touches.clear()
	if not TouchControls.active:   # 開車時滑鼠鎖住用來轉頭，看全圖要放開才能拖曳
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if full else Input.MOUSE_MODE_CAPTURED
	_layout()


## 看行車紀錄器或結算時收起全圖
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and full and is_inside_tree() and not is_visible_in_tree():
		toggle_full()


func _gui_input(e: InputEvent) -> void:
	if not full or e.device == InputEvent.DEVICE_ID_EMULATION:   # 觸控在 _input 處理
		return
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(1.2, e.position)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1 / 1.2, e.position)
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_pan(e.relative)


## 觸控：單指拖曳、雙指縮放。按在觸控鍵上的手指 TouchControls 會先收走
func _input(e: InputEvent) -> void:
	if not full:
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position - global_position
		else:
			_touches.erase(e.index)
	elif e is InputEventScreenDrag and _touches.has(e.index):
		var to: Vector2 = e.position - global_position
		if _touches.size() == 1:
			_pan(to - _touches[e.index])
		else:
			for i in _touches:
				if i != e.index:
					var other: Vector2 = _touches[i]
					_zoom(to.distance_to(other) / maxf(20.0, _touches[e.index].distance_to(other)), other)
					break
		_touches[e.index] = to


func _fit() -> float:
	return minf(size.x / _bounds.size.x, size.y / _bounds.size.y) * 0.95


## 以畫面上的 at 為定點縮放
func _zoom(factor: float, at: Vector2) -> void:
	var k := clampf(_k * factor, minf(_fit(), MAX_SCALE), MAX_SCALE)
	_center += (at - size / 2) * (1.0 / _k - 1.0 / k)
	_k = k
	_pan(Vector2.ZERO)


func _pan(by: Vector2) -> void:
	_center = (_center - by / _k).clamp(_bounds.position, _bounds.end)


func _to_car() -> void:
	_k = CAR_SCALE
	_center = Geom.v2(_vehicle.global_position)


func _layout() -> void:
	_title.visible = full
	_buttons.visible = full
	_names.visible = full
	_shown = []
	mouse_filter = Control.MOUSE_FILTER_STOP if full else Control.MOUSE_FILTER_IGNORE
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
	if full:   # 北朝上，打開時整區縮放到畫面內
		if _k == 0.0:
			_k = _fit()
			_center = _bounds.get_center()
		xf = Transform2D(0.0, Vector2(_k, _k), 0.0, Vector2.ZERO)
		xf.origin = size / 2 - xf.basis_xform(_center)
		if _shown != [_k, _center, size]:
			_shown = [_k, _center, size]
			_names.queue_redraw()
			# 線寬固定像素，縮放差一成以上才重畫；放大後只畫看得到的分塊，移動也要重畫
			if _k >= DETAIL_SCALE or absf(_k / _drawn_scale - 1.0) > 0.1:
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
	draw_rect(Rect2(Vector2.ZERO, size), (SEA if _coast else Color(BG, 0.95)) if full else BG)


func _draw_net() -> void:
	if full:   # 整區 2000 多條路畫成固定像素寬的線段；放大後畫實際路寬
		_drawn_scale = _k if _k > 0.0 else _fit()
		var px := 1.0 / _drawn_scale
		if _coast:
			_net.draw_colored_polygon(_coast, LAND)
			_net.draw_polyline(_coast + PackedVector2Array([_coast[0]]), COAST, 2.0 * px)
		if _drawn_scale >= DETAIL_SCALE:
			var half := size / 2 * px
			var a := Vector2i(((_center - half) / TILE).floor())
			var b := Vector2i(((_center + half) / TILE).floor())
			for x in range(a.x - 1, b.x + 2):
				for y in range(a.y - 1, b.y + 2):
					if _tiles.has(Vector2i(x, y)):
						_net.draw_mesh(_tiles[Vector2i(x, y)], null)
			return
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


## 全圖的城市名；放大後加上幹道路名，太擠的不標
func _draw_names() -> void:
	if _k == 0.0:
		return
	var used := [["", _title.get_rect()], ["", _buttons.get_rect()]]
	for p in _places:
		_name(p.name, Vector2(p.at[0], p.at[1]), 28, Color.WHITE, used)
	if _k >= DETAIL_SCALE:
		for s in _streets:
			_name(s[0], s[1], 18, MAJOR_ROAD, used)


func _name(text: String, at: Vector2, px: int, color: Color, used: Array) -> void:
	var font := get_theme_default_font()
	var box := Rect2((at - _center) * _k + size / 2, Vector2.ZERO)
	if not Rect2(Vector2.ZERO, size).has_point(box.position):
		return
	box = Rect2(box.position - Vector2(px * text.length(), px) / 2, Vector2(px * text.length(), px))
	if used.any(func(u): return u[1].grow(200 if u[0] == text else 20).intersects(box)):   # 同一條路隔遠一點才再標
		return
	used.append([text, box])
	var base := box.position + Vector2(0, px * 0.85)
	_names.draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 6, Color.BLACK)
	_names.draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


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
