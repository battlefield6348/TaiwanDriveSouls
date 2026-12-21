class_name SignalSystem
extends Node3D
## 各路口號誌：燈號完全由「時鐘＋路口時制＋偏移」決定，
## 所以證據紀錄只需存時鐘，重播時設定 override_clock 即可還原所有燈號。
## 台灣常見橫式燈頭，由左至右紅、黃、綠。

const COLORS := {"R": Color(1, 0.12, 0.1), "Y": Color(1, 0.7, 0.05), "G": Color(0.1, 1, 0.45)}
const POLE := Color(0.3, 0.3, 0.32)
const FONT := preload("res://fonts/default_font.tres")
const SIGN_GREEN := Color("006448")
const SIGN_RED := Color("dc2527")
const LABEL_RANGE := 150.0

var clock := 0.0
var override_clock = null    # 重播時為錄下的時鐘
var _sig := {}               # 路口 id -> {cycle, offset, total}
var _groups := {}            # 群組 "J1:A" -> [路口 id, "A"]
var _lamps := {}             # 群組 -> {R/Y/G: material}
var _shown := {}             # 群組 -> 目前顯示的燈號
var _signs := SurfaceTool.new()   # 燈桿與懸臂上的標誌牌（頂點色）


func setup(signals: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_signs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in signals:
		var total := 0.0
		for c in s.cycle:
			total += c.t
		_sig[s.id] = {"cycle": s.cycle, "offset": float(s.get("offset", 0)), "total": total}
		# 單行道路口可能只有一組車用燈頭，行人仍需要另一組時相。
		for key in s.cycle[0]:
			if key != "t":
				_groups[s.id + ":" + key] = [s.id, key]
		for h in s.heads:
			_add_head(st, h)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = MeshUtil.mat(POLE)
	add_child(mi)
	var signs := MeshInstance3D.new()
	signs.mesh = _signs.commit()
	signs.material_override = MeshUtil.vertex_color_mat()
	signs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(signs)


func now() -> float:
	return clock if override_clock == null else override_clock


func can_cross(group: String, seconds := 0.0) -> bool:
	return _groups.has(group) and _phase(group, seconds) == "G"


func state(group: String) -> String:
	return _phase(group, 0.0)


func _phase(group: String, crossing_time: float) -> String:
	var g = _groups.get(group)
	if g == null:
		return "G"
	var s: Dictionary = _sig[g[0]]
	var t := fposmod(now() + s.offset, s.total)
	for c in s.cycle:
		if t < c.t:
			# 長路口或慢行者若一個時相走不完，只在綠燈剛亮時起步。
			if crossing_time > c.t - t and t >= 0.5:
				return "R"
			return c[g[1]]
		t -= c.t
	return "R"


func _process(delta: float) -> void:
	if override_clock == null:
		clock += delta
	for g in _lamps:
		var lit := state(g)
		if _shown.get(g) == lit:
			continue
		_shown[g] = lit
		for c in _lamps[g]:
			MeshUtil.set_lamp(_lamps[g][c], c == lit)


func _add_head(st: SurfaceTool, h: Dictionary) -> void:
	var group: String = h.group
	if not _lamps.has(group):
		_lamps[group] = {}
		for c in COLORS:
			_lamps[group][c] = MeshUtil.lamp_mat(COLORS[c])
	var basis := Basis(Vector3.UP, h.yaw)
	var pole := Vector3(h.pole[0], 0, h.pole[1])
	var head := Vector3(h.head[0], 0, h.head[1])
	MeshUtil.add_box(st, Vector3(0.3, 6.6, 0.3), Transform3D(basis, pole + Vector3(0, 3.3, 0)))
	var arm := pole - head
	var arm_len := arm.length() + 1.6
	var arm_basis := Basis(Vector3.UP, atan2(arm.x, arm.z))
	MeshUtil.add_box(st, Vector3(0.18, 0.18, arm_len), Transform3D(arm_basis, (pole + head) / 2 + Vector3(0, 6.3, 0) - arm.normalized() * 0.8))
	MeshUtil.add_box(st, Vector3(3.3, 1.1, 0.5), Transform3D(basis, head + Vector3(0, 5.6, 0)))
	_add_signs(h, basis, pole, head)
	var x := -1.0
	for c in ["R", "Y", "G"]:
		var lamp := MeshUtil.box(self, Vector3(0.6, 0.6, 0.1), head + basis * Vector3(x, 5.6, 0.28), COLORS[c], _lamps[group][c])
		lamp.basis = basis
		x += 1.0


## 共桿標誌（設置規則 §18：同向至多三面，禁制在上）：燈桿上掛最高速限（限5，§85 號誌路口遠端），
## 懸臂上掛橫向道路的路名牌（指25，綠底白字白邊，§99）。標誌正面朝向來車（區域 +Z）。
func _add_signs(h: Dictionary, basis: Basis, pole: Vector3, head: Vector3) -> void:
	var face := basis.z
	if int(h.get("limit", 0)) > 0:
		var c := pole + Vector3(0, 3.2, 0) + face * 0.2
		_disc(c, basis, 0.42, SIGN_RED)
		_disc(c + face * 0.01, basis, 0.34, Color.WHITE)
		_label(str(h.limit), Transform3D(basis, c + face * 0.02), 0.42, Color.BLACK)
	var name: String = h.get("cross", "")
	if name.is_empty():
		return
	var arm := head - pole
	var w := 0.9 + 0.62 * name.length()
	# 懸臂夠長就掛在燈頭與燈桿之間，否則掛在燈桿上燈頭下方
	var center: Vector3
	if arm.length() > w + 2.4:
		center = pole + arm.normalized() * (0.5 + w / 2) + Vector3(0, 5.55, 0)
	else:
		center = pole + Vector3(0, 4.75, 0) + face * 0.2
	MeshUtil.add_box(_with(Color.WHITE), Vector3(w, 0.78, 0.05), Transform3D(basis, center))
	MeshUtil.add_box(_with(SIGN_GREEN), Vector3(w - 0.08, 0.7, 0.05), Transform3D(basis, center + face * 0.01))
	_label(name, Transform3D(basis, center + face * 0.04), 0.5, Color.WHITE)


func _with(color: Color) -> SurfaceTool:
	_signs.set_color(color)
	return _signs


func _disc(c: Vector3, basis: Basis, r: float, color: Color) -> void:
	_signs.set_color(color)
	_signs.set_normal(basis.z)
	var n := 20
	for i in n:
		_signs.add_vertex(c)
		for j in [i, i + 1]:
			var a: float = TAU * j / n
			_signs.add_vertex(c + basis * Vector3(sin(a) * r, cos(a) * r, 0))


## 字高約 height 公尺
func _label(text: String, xf: Transform3D, height: float, color: Color) -> void:
	var label := Label3D.new()
	label.font = FONT
	label.font_size = 64
	label.pixel_size = height / 64.0
	label.outline_size = 0
	label.modulate = color
	label.text = text
	label.double_sided = false
	label.transform = xf
	label.visibility_range_end = LABEL_RANGE
	add_child(label)

