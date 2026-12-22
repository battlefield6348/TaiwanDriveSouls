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
const CAR := Color(1.0, 0.25, 0.2)

var full := false
var _roads: Array = []   # {pts, w, box, color}
var _full_major := PackedVector2Array()   # 全圖用：所有線段兩兩一組，一次畫完
var _full_minor := PackedVector2Array()
var _full_highway := PackedVector2Array()
var _bounds := Rect2()
var _vehicle: Node3D


## roads：平面道路接著高架橋面，前 flat_count 筆是平面道路
func setup(roads: Array, vehicle: Node3D, flat_count: int) -> void:
	_vehicle = vehicle
	for k in roads.size():
		var r: Dictionary = roads[k]
		var pts := Geom.to_pts(r.pts)
		var box := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			box = box.expand(p)
		var w: float = r.wl + r.wr
		var elevated := k >= flat_count
		_roads.append({"pts": pts, "w": w, "box": box, "color": HIGHWAY if elevated else (MAJOR_ROAD if w > 12.0 else ROAD)})
		var segs := _full_highway if elevated else (_full_major if w > 12.0 else _full_minor)
		for i in pts.size() - 1:
			segs.append_array([pts[i], pts[i + 1]])
		_bounds = box if _bounds.size == Vector2.ZERO else _bounds.merge(box)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout()


func toggle_full() -> void:
	full = not full
	_layout()


func _layout() -> void:
	if full:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 40)
	else:
		set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		offset_left = -MINI_SIZE - 12
		offset_top = -MINI_SIZE - 12
		offset_right = -12
		offset_bottom = -12


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(BG, 0.95) if full else BG)
	var car := Geom.v2(_vehicle.global_position)
	var xf: Transform2D
	var view: Rect2
	if full:   # 北朝上，整區縮放到畫面內
		var k := minf(size.x / _bounds.size.x, size.y / _bounds.size.y) * 0.95
		xf = Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
		xf.origin = size / 2 - xf.basis_xform(_bounds.get_center())
		view = _bounds
	else:      # 車頭朝上：旋轉角等於車輛 yaw
		var k := size.x / 2 / MINI_RANGE
		xf = Transform2D(_vehicle.rotation.y, Vector2(k, k), 0.0, Vector2.ZERO)
		xf.origin = size / 2 - xf.basis_xform(car)
		view = Rect2(car - Vector2.ONE * MINI_RANGE * 1.5, Vector2.ONE * MINI_RANGE * 3)
	draw_set_transform_matrix(xf)
	if full:   # 整區 2000 多條路逐條畫太慢，改成兩批固定像素寬的線段
		var px := 1.0 / xf.get_scale().x
		draw_multiline(_full_minor, ROAD, 1.5 * px)
		draw_multiline(_full_major, MAJOR_ROAD, 3.0 * px)
		if not _full_highway.is_empty():
			draw_multiline(_full_highway, HIGHWAY, 4.0 * px)
	else:
		for r in _roads:
			if view.intersects(r.box):
				draw_polyline(r.pts, r.color, r.w)
				draw_circle(r.pts[0], r.w / 2, r.color)   # 補路口接縫
				draw_circle(r.pts[-1], r.w / 2, r.color)
	draw_set_transform_matrix(Transform2D())
	var pos := xf * car
	var fwd := xf.basis_xform(Geom.forward_of(_vehicle.rotation.y)).normalized()
	var side := Vector2(-fwd.y, fwd.x)
	var s := 12.0
	draw_colored_polygon(PackedVector2Array([pos + fwd * s, pos - fwd * s * 0.6 + side * s * 0.7, pos - fwd * s * 0.6 - side * s * 0.7]), CAR)
	if full:
		draw_string(get_theme_default_font(), Vector2(20, 40), "全圖（北朝上）　M 關閉", HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.6), false, 2.0)
