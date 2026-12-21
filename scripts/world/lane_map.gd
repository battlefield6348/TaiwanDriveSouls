class_name LaneMap
## 車道圖：標線（含線型）、車道中心線、停止線。判定與繪製共用同一份資料。
## 以 40m 方格建空間索引，判定時只查車輛附近的資料。

const CELL := 40.0

var data: Dictionary
var lines: Array = []       # {id, pts: PackedVector2Array, style, dashed_side}
var lanes: Array = []       # {id, type, center: PackedVector2Array}
var stop_lines: Array = []  # {id, kind, group, ctrl, a, b, dir: Vector2}；ctrl：無號誌路口的 stop／yield／flash_red
var boxes: Array = []       # 網狀線範圍（PackedVector2Array）
var hatches: Array = []     # 槽化線範圍（PackedVector2Array）
var waits: Array = []       # 機慢車待轉區範圍（PackedVector2Array）
var _grid := {}             # Vector2i -> {lines: [], lanes: [], stops: []}


static func load_json(path: String) -> LaneMap:
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	assert(parsed is Dictionary, "地圖檔讀取失敗：%s" % path)
	var m := LaneMap.new()
	m.data = parsed
	for l in parsed.lines:
		m.lines.append({"id": l.id, "pts": Geom.to_pts(l.pts), "style": l.style, "dashed_side": l.get("dashed_side", "")})
		m._index("lines", m.lines.size() - 1, m.lines[-1].pts)
	for l in parsed.lanes:
		m.lanes.append({"id": l.id, "type": l.type, "center": Geom.to_pts(l.center)})
		m._index("lanes", m.lanes.size() - 1, m.lanes[-1].center)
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
	return m


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _index(kind: String, i: int, pts: PackedVector2Array) -> void:
	for k in pts.size() - 1:
		var lo := _cell(Vector2(minf(pts[k].x, pts[k + 1].x), minf(pts[k].y, pts[k + 1].y)) - Vector2.ONE * 2)
		var hi := _cell(Vector2(maxf(pts[k].x, pts[k + 1].x), maxf(pts[k].y, pts[k + 1].y)) + Vector2.ONE * 2)
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				var c := Vector2i(x, y)
				if not _grid.has(c):
					_grid[c] = {"lines": [], "lanes": [], "stops": []}
				var bucket: Array = _grid[c][kind]
				if bucket.is_empty() or bucket[-1] != i:
					bucket.append(i)


## 與 a、b 外接方框重疊的方格內的項目（kind：lines / lanes / stops）
func near(kind: String, a: Vector2, b: Vector2) -> Array:
	var src: Array = {"lines": lines, "lanes": lanes, "stops": stop_lines}[kind]
	var lo := _cell(Vector2(minf(a.x, b.x), minf(a.y, b.y)))
	var hi := _cell(Vector2(maxf(a.x, b.x), maxf(a.y, b.y)))
	var seen := {}
	var out: Array = []
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var cell = _grid.get(Vector2i(x, y))
			if cell == null:
				continue
			for i in cell[kind]:
				if not seen.has(i):
					seen[i] = true
					out.append(src[i])
	return out


## 點所在的車道（離中心線 1.65m 內最近者），不在任何車道回傳 {}
func lane_at(p: Vector2) -> Dictionary:
	var best := {}
	var best_d := 1.65
	for l in near("lanes", p, p):
		var d := Geom.dist_to_polyline(l.center, p)
		if d < best_d:
			best_d = d
			best = l
	return best
