class_name MapBuilder
## 依 LaneMap 產生 3D 場景（路面、標線、塗裝、街廓建築）。標線外觀依設置規則：
## 車道線白虛線段長 4m、間距 6m、線寬 10cm 以上；分向限制線雙黃實線。

const WHITE := Color(0.95, 0.95, 0.95)
const YELLOW := Color(1.0, 0.78, 0.1)
const ASPHALT := Color(0.17, 0.17, 0.18)
const LINE_W := 0.12
const DASH := 4.0
const GAP := 6.0
const PAIR_GAP := 0.12   # 雙線、虛實線兩線中心距的一半


static func build(root: Node3D, m: LaneMap) -> void:
	MeshUtil.solid_box(root, Vector3(600, 1, 600), Vector3(0, -0.5, 0), Color(0.33, 0.36, 0.3))
	for r in m.data.roads:
		MeshUtil.box(root, Vector3(r[2] - r[0], 0.02, r[3] - r[1]), Vector3((r[0] + r[2]) / 2, 0.01, (r[1] + r[3]) / 2), ASPHALT)
	for b in m.data.blocks:
		var rc: Array = b.rect
		var size := Vector3(rc[2] - rc[0], b.h, rc[3] - rc[1])
		var pos := Vector3((rc[0] + rc[2]) / 2, b.h / 2, (rc[1] + rc[3]) / 2)
		if b.kind == "building":
			var g := 0.55 + fmod(b.h, 7.0) * 0.04
			MeshUtil.solid_box(root, size, pos, Color(g, g, g * 0.96))
		else:
			MeshUtil.box(root, size, pos, Color(0.62, 0.6, 0.57))
	for p in m.data.paints:
		var mi := MeshUtil.box(root, Vector3(p.size[0], 0.02, p.size[1]), Vector3(p.center[0], 0.025, p.center[1]), WHITE)
		mi.rotation.y = p.yaw
	for l in m.lines:
		_line(root, l)


static func _line(root: Node3D, l: Dictionary) -> void:
	var pts: PackedVector2Array = l.pts
	match l.style:
		"dashed":
			_stroke(root, pts, 0.0, WHITE, true)
		"solid", "edge":
			_stroke(root, pts, 0.0, WHITE, false)
		"double_white":
			_stroke(root, pts, PAIR_GAP, WHITE, false)
			_stroke(root, pts, -PAIR_GAP, WHITE, false)
		"double_yellow":
			_stroke(root, pts, PAIR_GAP, YELLOW, false)
			_stroke(root, pts, -PAIR_GAP, YELLOW, false)
		"single_side":
			var left_dashed: bool = l.dashed_side == "left"
			_stroke(root, pts, PAIR_GAP, WHITE, left_dashed)
			_stroke(root, pts, -PAIR_GAP, WHITE, not left_dashed)


## offset > 0 往行進方向左側偏移；虛線的節奏跨線段連續
static func _stroke(root: Node3D, pts: PackedVector2Array, offset: float, color: Color, dashed: bool) -> void:
	var run := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		var d := (b - a) / seg
		var left := Vector2(d.y, -d.x)
		if not dashed:
			_piece(root, a + left * offset, b + left * offset, color)
		else:
			var k := floorf(run / (DASH + GAP)) * (DASH + GAP)
			while k < run + seg:
				var s := maxf(k, run) - run
				var e := minf(k + DASH, run + seg) - run
				if e > s:
					_piece(root, a + d * s + left * offset, a + d * e + left * offset, color)
				k += DASH + GAP
		run += seg


static func _piece(root: Node3D, a: Vector2, b: Vector2, color: Color) -> void:
	var mid := (a + b) / 2
	var mi := MeshUtil.box(root, Vector3(LINE_W, 0.02, a.distance_to(b)), Vector3(mid.x, 0.03, mid.y), color)
	mi.rotation.y = atan2(b.x - a.x, b.y - a.y)
