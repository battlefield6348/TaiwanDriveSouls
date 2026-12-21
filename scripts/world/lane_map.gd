class_name LaneMap
## 車道圖：標線（含線型）、車道中心線、停止線。判定與繪製共用同一份資料。

var data: Dictionary
var lines: Array = []       # {id, pts: PackedVector2Array, style, dashed_side}
var lanes: Array = []       # {id, type, center: PackedVector2Array}
var stop_lines: Array = []  # {id, kind, group, a, b, dir: Vector2}


static func load_json(path: String) -> LaneMap:
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	assert(parsed is Dictionary, "地圖檔讀取失敗：%s" % path)
	var m := LaneMap.new()
	m.data = parsed
	for l in parsed.lines:
		m.lines.append({"id": l.id, "pts": Geom.to_pts(l.pts), "style": l.style, "dashed_side": l.get("dashed_side", "")})
	for l in parsed.lanes:
		m.lanes.append({"id": l.id, "type": l.type, "center": Geom.to_pts(l.center)})
	for s in parsed.stop_lines:
		m.stop_lines.append({"id": s.id, "kind": s.kind, "group": s.group,
			"a": Vector2(s.a[0], s.a[1]), "b": Vector2(s.b[0], s.b[1]), "dir": Vector2(s.dir[0], s.dir[1])})
	return m


## 點所在的車道（離中心線 1.65m 內最近者），不在任何車道回傳 {}
func lane_at(p: Vector2) -> Dictionary:
	var best := {}
	var best_d := 1.65
	for l in lanes:
		var d := Geom.dist_to_polyline(l.center, p)
		if d < best_d:
			best_d = d
			best = l
	return best
