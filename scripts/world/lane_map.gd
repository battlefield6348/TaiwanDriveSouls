class_name LaneMap
## 車道圖：標線（含線型）、車道中心線、停止線。判定與繪製共用同一份資料。
## 以 40m 方格建空間索引，判定時只查車輛附近的資料。

const CELL := 40.0
const LEVEL := 3.0          # 高度差超過這個就是不同層（高架橋上、橋下），互不影響
const SPAWN_S := 12.0       # 出生點離車道起點多遠
const SPAWN_CLEAR := 40.0   # 出生點前方要有這麼長的直路
const STOP_ROOM := 100.0    # 這麼長的路段才設公車站，停車時不會堵到路口
const STEP_UP := 2.5        # 找路面時，與目前高度最多差多少

var data: Dictionary
var lines: Array = []       # {id, pts: PackedVector2Array, style, dashed_side}
var lanes: Array = []       # {id, type, center: PackedVector2Array}
var stop_lines: Array = []  # {id, kind, group, ctrl, a, b, dir: Vector2}；ctrl：無號誌路口的 stop／yield／flash_red
var boxes: Array = []       # 網狀線範圍（PackedVector2Array）
var hatches: Array = []     # 槽化線範圍（PackedVector2Array）
var waits: Array = []       # 機慢車待轉區範圍（PackedVector2Array）
var curbs: Array = []       # 人行道與分隔島的路緣 {pts, island}，人行道（島）在行進方向右側
var bus_stops: Array = []   # 市區幹道最外側車道的公車站牌 {lane: 車道索引, s: 停車位置, pos: 站牌, dir}
var _islands: Array = []    # 分隔島：[外接方框, 外緣]
var _grid := {}             # Vector2i -> {lines: [], lanes: [], stops: [], curbs: []}，各項為 [索引, 最低, 最高]（那一格內的高度範圍）
var _surfaces := {}         # Vector2i -> [[a, b, 高度 a, 高度 b, 左半寬, 右半寬]]，只收有高度的路面（橋面、山路）


static func load_json(path: String) -> LaneMap:
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	assert(parsed is Dictionary, "地圖檔讀取失敗：%s" % path)
	var m := LaneMap.new()
	m.data = parsed
	for l in parsed.lines:
		m.lines.append({"id": l.id, "pts": Geom.to_pts(l.pts), "ys": Geom.to_ys(l.pts), "style": l.style,
			"dashed_side": l.get("dashed_side", "")})
		m._index("lines", m.lines.size() - 1, m.lines[-1].pts, m.lines[-1].ys)
	var town := Geom.to_pts(parsed.get("paving", []))   # 市區範圍；沒有這項資料的地圖整張算市區
	for l in parsed.lanes:
		var mid: Array = l.center[l.center.size() / 2]
		m.lanes.append({"city": town.is_empty() or Geometry2D.is_point_in_polygon(Vector2(mid[0], mid[1]), town),
			"id": l.id, "type": l.type, "center": Geom.to_pts(l.center), "ys": Geom.to_ys(l.center),
			"hw": String(l.get("hw", "")), "oneway": bool(l.get("oneway", false)),
			"no_scooter": bool(l.get("no_scooter", false)),
			"limit": float(l.get("limit", 0)),   # 0＝沒有速限資料
			"j0": String(l.get("j0", "")), "j1": String(l.get("j1", "")), "n": int(l.get("n", 1)), "part": String(l.get("part", "")), "turns": String(l.get("turns", ""))})
		m._index("lanes", m.lanes.size() - 1, m.lanes[-1].center, m.lanes[-1].ys)
		if is_bus_lane(m.lanes[-1], int(l.get("i", 0))) and m.lanes[-1].ys.is_empty() and not l.get("twist", false):
			var c := m._curve(m.lanes[-1])
			if c.get_baked_length() >= STOP_ROOM:
				var s := c.get_baked_length() / 2.0
				var p := c.sample_baked(s + 6.0)   # 站牌立在車頭旁
				var d := c.sample_baked(s + 5.0).direction_to(p)
				m.bus_stops.append({"lane": m.lanes.size() - 1, "s": s, "pos": p + Vector2(-d.y, d.x) * 2.26, "dir": d})
	for s in parsed.stop_lines:
		var a := Vector2(s.a[0], s.a[1])
		var b := Vector2(s.b[0], s.b[1])
		m.stop_lines.append({"id": s.id, "kind": s.kind, "group": s.group, "ctrl": String(s.get("ctrl", "")),
			"two_stage": bool(s.get("two_stage", false)),
			"a": a, "b": b, "dir": Vector2(s.dir[0], s.dir[1])})
		m._index("stops", m.stop_lines.size() - 1, PackedVector2Array([a, b]))
	for bx in parsed.get("boxes", []):
		m.boxes.append(Geom.to_pts(bx.pts))
	for h in parsed.get("hatches", []):
		m.hatches.append(Geom.to_pts(h.pts))
	for w in parsed.get("waits", []):
		m.waits.append(Geom.to_pts(w.pts))
	for c in parsed.curbs:
		if c.has("kind") or c.has("alley"):   # 水溝、護欄、山壁擋車，壓不過去；巷弄沒有路緣與人行道
			continue
		var pts := Geom.to_pts(c.pts)
		m.curbs.append({"pts": pts, "island": c.get("island", false)})
		m._index("curbs", m.curbs.size() - 1, pts)
		if c.get("island", false):
			var box := Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				box = box.expand(p)
			m._islands.append([box, pts])
	for r in parsed.roads + parsed.get("decks", []):
		m._add_surface(r)
	return m


## 公車走的車道：市區每個方向兩線道以上的幹道，最外側那一道
static func is_bus_lane(l: Dictionary, i: int) -> bool:
	return l.city and l.hw in ["primary", "secondary"] and l.n >= 2 and i == l.n - 1


## 出生點 {pos: Vector3, yaw}。地圖固定了出生點（測試路口）就用它，否則每次隨機挑一條前方夠直的一般車道。
## want 指定地點："x,z" 座標（取最近的車道）或路名的一部分（含國道）；找不到就照平常隨機。
func pick_spawn(want := "") -> Dictionary:
	var at := want.split_floats(",")
	if want.count(",") == 1 and want.split(",")[0].strip_edges().is_valid_float() and want.split(",")[1].strip_edges().is_valid_float():
		var p := Vector2(at[0], at[1])
		var best := 0
		for i in lanes.size():
			if Geom.dist_to_polyline(lanes[i].center, p) < Geom.dist_to_polyline(lanes[best].center, p):
				best = i
		return _spawn_on(lanes[best], _curve(lanes[best]).get_closest_offset(p))
	if want == "" and data.has("spawn"):
		return {"pos": Vector3(data.spawn.pos[0], 0, data.spawn.pos[1]), "yaw": data.spawn.yaw}
	var pool: Array = []
	for i in lanes.size():
		var l: Dictionary = lanes[i]
		var named: bool = want != "" and String(data.lanes[i].get("road", "")).contains(want)
		if data.lanes[i].get("i", 0) < 0 or l.no_scooter and not (named and l.hw.begins_with("motorway")) or (want != "" and not named):
			continue
		var c := _curve(l)
		if c.get_baked_length() < SPAWN_S + SPAWN_CLEAR:
			continue
		var a := c.sample_baked(SPAWN_S)
		if a.direction_to(c.sample_baked(SPAWN_S + 3.0)).dot(a.direction_to(c.sample_baked(SPAWN_S + SPAWN_CLEAR))) > 0.98:
			pool.append(l)
	if pool.is_empty():
		push_warning("找不到符合「%s」的出生點，改用隨機" % want)
		return pick_spawn()
	return _spawn_on(pool.pick_random(), SPAWN_S)


func _curve(l: Dictionary) -> Curve2D:
	var c := Curve2D.new()
	for p in l.center:
		c.add_point(p)
	return c


func _spawn_on(l: Dictionary, s: float) -> Dictionary:
	var c := _curve(l)
	s = minf(s, c.get_baked_length() - 1.0)
	var p := c.sample_baked(s)
	var d := p.direction_to(c.sample_baked(s + 1.0))
	return {"pos": Vector3(p.x, y_on(l.center, l.ys, p), p.y), "yaw": atan2(-d.x, -d.y)}


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _index(kind: String, i: int, pts: PackedVector2Array, ys := PackedFloat32Array()) -> void:
	for k in pts.size() - 1:
		var y0 := minf(ys[k], ys[k + 1]) if not ys.is_empty() else 0.0
		var y1 := maxf(ys[k], ys[k + 1]) if not ys.is_empty() else 0.0
		var lo := _cell(Vector2(minf(pts[k].x, pts[k + 1].x), minf(pts[k].y, pts[k + 1].y)) - Vector2.ONE * 2)
		var hi := _cell(Vector2(maxf(pts[k].x, pts[k + 1].x), maxf(pts[k].y, pts[k + 1].y)) + Vector2.ONE * 2)
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				var c := Vector2i(x, y)
				if not _grid.has(c):
					_grid[c] = {"lines": [], "lanes": [], "stops": [], "curbs": []}
				var bucket: Array = _grid[c][kind]
				if bucket.is_empty() or bucket[-1][0] != i:
					bucket.append([i, y0, y1])
				else:
					bucket[-1][1] = minf(bucket[-1][1], y0)
					bucket[-1][2] = maxf(bucket[-1][2], y1)


func _add_surface(r: Dictionary) -> void:
	var ys := Geom.to_ys(r.pts)
	if ys.is_empty():
		return
	var pts := Geom.to_pts(r.pts)
	var pad: Vector2 = Vector2.ONE * (maxf(r.wl, r.wr) + 1.0)
	for k in pts.size() - 1:
		var lo := _cell(pts[k].min(pts[k + 1]) - pad)
		var hi := _cell(pts[k].max(pts[k + 1]) + pad)
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				var c := Vector2i(x, y)
				if not _surfaces.has(c):
					_surfaces[c] = []
				_surfaces[c].append([pts[k], pts[k + 1], ys[k], ys[k + 1], float(r.wl), float(r.wr)])


## p 處、離 near_y 最近的路面高度。附近沒有有高度的路面時：在地面附近就是 0，
## 在高處（接縫、護欄邊）則維持原高度，車子不會突然掉到橋下
func height_at(p: Vector2, near_y: float) -> float:
	var best := 0.0 if near_y < STEP_UP else near_y
	var best_d := INF
	for s in _surfaces.get(_cell(p), []):
		var ab: Vector2 = s[1] - s[0]
		var t := clampf((p - s[0]).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var off: Vector2 = p - (s[0] + ab * t)
		if off.length() > (s[5] if ab.cross(off) > 0 else s[4]) + 1.0:
			continue
		var y := lerpf(s[2], s[3], t)
		# 高度相近的路面（主線與匝道、同一條路的相鄰線段）取離中心線最近的
		if absf(y - near_y) < STEP_UP and off.length() < best_d:
			best = y
			best_d = off.length()
	if best == 0.0:   # 分隔島的島面比路面高
		for i in _islands:
			if i[0].has_point(p) and Geometry2D.is_point_in_polygon(p, i[1]):
				return MapBuilder.CURB_H
	return best


## a→b 有沒有壓過人行道或分隔島的路緣
func crosses_curb(a: Vector2, b: Vector2) -> bool:
	return near("curbs", a, b).any(func(c): return Geom.polyline_crossing(c.pts, a, b) >= 0)


## 多段線上離 p 最近處的高度
static func y_on(pts: PackedVector2Array, ys: PackedFloat32Array, p: Vector2) -> float:
	var best := 0.0
	var best_d := INF
	for i in ys.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
		if q.distance_to(p) < best_d:
			best_d = q.distance_to(p)
			best = lerpf(ys[i], ys[i + 1], pts[i].distance_to(q) / maxf(pts[i].distance_to(pts[i + 1]), 0.001))
	return best


## 與 a、b 外接方框重疊的方格內的項目（kind：lines / lanes / stops / curbs）；給了 y 就只找同一層的
func near(kind: String, a: Vector2, b: Vector2, y := NAN) -> Array:
	var src: Array = {"lines": lines, "lanes": lanes, "stops": stop_lines, "curbs": curbs}[kind]
	var lo := _cell(Vector2(minf(a.x, b.x), minf(a.y, b.y)))
	var hi := _cell(Vector2(maxf(a.x, b.x), maxf(a.y, b.y)))
	var seen := {}
	var out: Array = []
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			var cell = _grid.get(Vector2i(x, z))
			if cell == null:
				continue
			for e in cell[kind]:
				if not seen.has(e[0]) and (is_nan(y) or (y > e[1] - LEVEL and y < e[2] + LEVEL)):
					seen[e[0]] = true
					out.append(src[e[0]])
	return out


## 點所在的車道（離中心線 1.65m 內最近者），不在任何車道回傳 {}
func lane_at(p: Vector2, y := 0.0) -> Dictionary:
	var best := {}
	var best_d := 1.65
	for l in near("lanes", p, p, y):
		var d := Geom.dist_to_polyline(l.center, p)
		if d < best_d:
			best_d = d
			best = l
	return best
