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
const LAMP_RANGE := 300.0    # 燈面看得到的距離；每個燈面各是一次繪製，不限距離會佔掉整個畫面一半的繪製次數

var clock := 0.0
var override_clock = null    # 重播時為錄下的時鐘
var _sig := {}               # 路口 id -> {cycle, offset, total}
var _groups := {}            # 群組 "J1:A" -> [路口 id, "A"]
var _lamps := {}             # 群組 -> {R/Y/G: material}
var _shown := {}             # 群組 -> 目前顯示的燈號
var _signs := SurfaceTool.new()   # 燈桿與懸臂上的標誌牌（頂點色）
var _counters: Array = []    # 倒數計時顯示器：{label, group, ped}
var _ped := {}               # 行人號誌群組 -> {R: material, G: material, st: {R/G: SurfaceTool}}
var _ped_shown := {}
var _last_second := -1
var _last_tick := -1
const POLE_CELL := 10.0
const FALL_SEC := 1.2        # 被撞斷的桿子幾秒倒到地上
const FALL_ANGLE := deg_to_rad(84)
var poles: Array = []        # 每支燈桿：{pos, half, thin, parts: {SurfaceTool: [起始頂點, 頂點數]}, nodes: 燈面與文字, down}
var _pole_grid := {}         # Vector2i -> [poles 的索引]
var _used := {}              # SurfaceTool -> 已放進去的頂點數
var _parts := {}             # 目前這支燈桿用到的頂點範圍
var _first_node := 0
var _mesh_of := {}           # SurfaceTool -> 合併後的 MeshInstance3D
var _fallen: Array = []      # 倒下的桿子：{pivot, axis, t0, lamps: [[MeshInstance3D, 亮的材質]], labels}
var _flash := {}             # 閃光號誌燈色 "Y"／"R" -> material（所有閃光號誌同步閃）


## crosswalks：行人穿越道 {a, b, walk}，兩端各立一支行人號誌；flashers：無號誌路口的閃光號誌 {pole, yaw, color}
func setup(signals: Array, crosswalks: Array = [], flashers: Array = []) -> void:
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
	for x in crosswalks:
		if _groups.has(x.walk):
			var a := Vector2(x.a[0], x.a[1])
			var b := Vector2(x.b[0], x.b[1])
			_add_ped_head(st, x.walk, a, b)
			_add_ped_head(st, x.walk, b, a)
	for f in flashers:
		_add_flasher(st, f)
	for group in _ped:
		for c in ["R", "G"]:
			var figure := MeshInstance3D.new()
			figure.mesh = _ped[group].st[c].commit()
			figure.material_override = _ped[group][c]
			figure.visibility_range_end = LABEL_RANGE
			figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(figure)
			_mesh_of[_ped[group].st[c]] = figure
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = MeshUtil.mat(POLE)
	add_child(mi)
	_mesh_of[st] = mi
	var signs := MeshInstance3D.new()
	signs.mesh = _signs.commit()
	signs.material_override = MeshUtil.vertex_color_mat()
	signs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(signs)
	_mesh_of[_signs] = signs


func _box(st: SurfaceTool, size: Vector3, xf: Transform3D) -> void:
	_use(st, 36)
	MeshUtil.add_box(st, size, xf)


## 記下目前這支燈桿在合併網格裡用了哪些頂點，撞斷時才能單獨拿出來
func _use(st: SurfaceTool, n: int) -> void:
	var at: int = _used.get(st, 0)
	if not _parts.has(st):
		_parts[st] = [at, 0]
	_parts[st][1] += n
	_used[st] = at + n


func _begin_pole() -> void:
	_parts = {}
	_first_node = get_child_count()


func _end_pole(pos: Vector3, width: float) -> void:
	var p := Vector2(pos.x, pos.z)
	var cell := Vector2i((p / POLE_CELL).floor())
	if not _pole_grid.has(cell):
		_pole_grid[cell] = []
	_pole_grid[cell].append(poles.size())
	poles.append({"pos": p, "half": width / 2, "thin": width < 0.2, "parts": _parts, "nodes": get_children().slice(_first_node), "down": false})


## 車身（中心、車頭方向、半寬半長）碰到的燈桿索引，沒有回傳 -1；倒下的不算
func pole_hit(c: Vector2, f: Vector2, h: Vector2) -> int:
	var cell := Vector2i((c / POLE_CELL).floor())
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for i in _pole_grid.get(cell + Vector2i(x, y), []):
				var p: Dictionary = poles[i]
				if not p.down and Geom.obb_overlap(c, f, h, p.pos, Vector2.UP, Vector2.ONE * p.half):
					return i
	return -1


## 撞斷燈桿：從合併網格抽出來，往 dir 倒下，燈熄滅。倒下的進度由號誌時鐘決定，重播時會從直立開始重演
func break_pole(i: int, dir: Vector2) -> void:
	var p: Dictionary = poles[i]
	p.down = true
	var pivot := Node3D.new()
	pivot.position = Vector3(p.pos.x, 0, p.pos.y)
	add_child(pivot)
	var lamps := []
	var labels := []
	for st in p.parts:
		var from: int = p.parts[st][0]
		var to: int = from + p.parts[st][1]
		var src: MeshInstance3D = _mesh_of[st]
		var arr := src.mesh.surface_get_arrays(0)
		var part := []
		part.resize(Mesh.ARRAY_MAX)
		for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR]:
			if arr[k] != null:
				part[k] = arr[k].slice(from, to)
		for v in to - from:
			part[Mesh.ARRAY_VERTEX][v] -= pivot.position
			arr[Mesh.ARRAY_VERTEX][from + v] = pivot.position   # 原處縮成一點，看不見
		var rest := ArrayMesh.new()
		rest.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		src.mesh = rest
		var mi := MeshInstance3D.new()
		mi.mesh = ArrayMesh.new()
		mi.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part)
		mi.material_override = src.material_override
		pivot.add_child(mi)
		if _ped.values().any(func(g): return st in g.st.values()):
			lamps.append([mi, mi.material_override])
	for n in p.nodes:
		n.reparent(pivot)
		if n is MeshInstance3D:
			lamps.append([n, n.material_override])
		elif _counters.any(func(c): return c.label == n):
			labels.append(n)
	_fallen.append({"pivot": pivot, "axis": Vector3(dir.y, 0, -dir.x).normalized(), "t0": now(), "lamps": lamps, "labels": labels})


func _pose_fallen() -> void:
	for f in _fallen:
		var t: float = now() - f.t0
		f.pivot.basis = Basis(f.axis, FALL_ANGLE * minf(1.0, pow(maxf(t, 0.0) / FALL_SEC, 2.0)))
		for l in f.lamps:
			l[0].material_override = l[1] if t < 0.0 else MeshUtil.mat(Color(0.08, 0.08, 0.08))
		for l in f.labels:
			l.visible = t < 0.0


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


## 目前這個時相還剩幾秒
func phase_left(group: String) -> float:
	var g = _groups.get(group)
	if g == null:
		return INF
	var s: Dictionary = _sig[g[0]]
	var t := fposmod(now() + s.offset, s.total)
	for c in s.cycle:
		if t < c.t:
			return c.t - t
		t -= c.t
	return 0.0


## 目前燈號與「離下一次改變顏色還有幾秒」（紅燈算到綠燈亮、綠燈算到綠燈結束），給倒數計時顯示器用
func countdown(group: String) -> Array:
	var g = _groups.get(group)
	if g == null:
		return ["G", 0.0]
	var s: Dictionary = _sig[g[0]]
	var t := fposmod(now() + s.offset, s.total)
	var n: int = s.cycle.size()
	var i := 0
	while t >= s.cycle[i].t:
		t -= s.cycle[i].t
		i += 1
	var cur: String = s.cycle[i][g[1]]
	var left: float = s.cycle[i].t - t
	var want_green := cur != "G"
	for k in range(1, n):
		var c: Dictionary = s.cycle[(i + k) % n]
		if (c[g[1]] == "G") == want_green:
			break
		left += c.t
	return [cur, left]


func _process(delta: float) -> void:
	if override_clock == null:
		clock += delta
	_pose_fallen()
	var tick := int(now() * 10.0)   # 燈號每秒檢查 10 次就夠，不必每幀算完全市的路口
	if tick == _last_tick:
		return
	_last_tick = tick
	_update_peds()
	var blink := fposmod(now(), 1.1) < 0.55   # 每分鐘約 55 次（§211-1：50–60 次）
	for c in _flash:
		MeshUtil.set_lamp(_flash[c], blink)
	var sec := int(now() * 4.0)   # 每 0.25 秒更新一次顯示
	if sec != _last_second:
		_last_second = sec
		_update_counters()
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
	_begin_pole()
	var basis := Basis(Vector3.UP, h.yaw)
	var pole := Vector3(h.pole[0], 0, h.pole[1])
	var head := Vector3(h.head[0], 0, h.head[1])
	_box(st, Vector3(0.3, 6.6, 0.3), Transform3D(basis, pole + Vector3(0, 3.3, 0)))
	var arm := pole - head
	var arm_len := arm.length() + 1.6
	var arm_basis := Basis(Vector3.UP, atan2(arm.x, arm.z))
	_box(st, Vector3(0.18, 0.18, arm_len), Transform3D(arm_basis, (pole + head) / 2 + Vector3(0, 6.3, 0) - arm.normalized() * 0.8))
	_box(st, Vector3(3.3, 1.1, 0.5), Transform3D(basis, head + Vector3(0, 5.6, 0)))
	_add_signs(h, basis, pole, head)
	_add_counter(st, h.group, Transform3D(basis, head + Vector3(0, 5.6, 0)).translated_local(Vector3(-2.35, 0, 0)), 0.8, false)
	var x := -1.0
	for c in ["R", "Y", "G"]:
		MeshUtil.lens(self, 0.3, 0.1, head + basis * Vector3(x, 5.6, 0.28), basis, _lamps[group][c]).visibility_range_end = LAMP_RANGE
		x += 1.0
	_end_pole(pole, 0.3)


## 特種閃光號誌（§211-1 閃黃、§211-2 閃紅）：單一圓形燈頭，立在路口對面右側，正面朝來車
func _add_flasher(st: SurfaceTool, f: Dictionary) -> void:
	var c: String = f.color
	if not _flash.has(c):
		_flash[c] = MeshUtil.lamp_mat(COLORS[c])
	_begin_pole()
	var basis := Basis(Vector3.UP, f.yaw)
	var pole := Vector3(f.pole[0], 0, f.pole[1])
	_box(st, Vector3(0.2, 4.6, 0.2), Transform3D(basis, pole + Vector3(0, 2.3, 0)))
	_box(st, Vector3(0.6, 0.6, 0.35), Transform3D(basis, pole + basis * Vector3(0, 4.3, 0.28)))
	MeshUtil.lens(self, 0.21, 0.06, pole + basis * Vector3(0, 4.3, 0.48), basis, _flash[c]).visibility_range_end = LAMP_RANGE
	_end_pole(pole, 0.2)


## 共桿標誌（設置規則 §18：同向至多三面，禁制在上）：燈桿上掛最高速限（限5，§85 號誌路口遠端），
## 懸臂上掛橫向道路的路名牌（指25，綠底白字白邊，§99）。標誌正面朝向來車（區域 +Z）。
func _add_signs(h: Dictionary, basis: Basis, pole: Vector3, head: Vector3) -> void:
	var face := basis.z
	if int(h.get("limit", 0)) > 0:
		var c := pole + Vector3(0, 3.2, 0) + face * 0.2
		_disc(c, basis, 0.42, SIGN_RED)
		_disc(c + face * 0.01, basis, 0.34, Color.WHITE)
		_label(str(int(h.limit)), Transform3D(basis, c + face * 0.02), 0.42, Color.BLACK)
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
	_box(_with(Color.WHITE), Vector3(w, 0.78, 0.05), Transform3D(basis, center))
	_box(_with(SIGN_GREEN), Vector3(w - 0.08, 0.7, 0.05), Transform3D(basis, center + face * 0.01))
	_label(name, Transform3D(basis, center + face * 0.04), 0.5, Color.WHITE)


func _with(color: Color) -> SurfaceTool:
	_signs.set_color(color)
	return _signs


func _disc(c: Vector3, basis: Basis, r: float, color: Color) -> void:
	_signs.set_color(color)
	_signs.set_normal(basis.z)
	var n := 20
	_use(_signs, n * 3)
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


## 車輛號誌倒數計時顯示器（設置規則 §203-1）：掛在燈頭左側，紅燈顯示紅色秒數、綠燈顯示綠色秒數，黃燈不顯示
func _add_counter(st: SurfaceTool, group: String, xf: Transform3D, size: float, ped: bool) -> void:
	_box(st, Vector3(size * 1.6, size, 0.3), xf)
	var label := Label3D.new()
	label.font = FONT
	label.font_size = 64
	label.pixel_size = size * 0.8 / 64.0
	label.outline_size = 0
	label.double_sided = false
	label.shaded = false
	label.transform = xf.translated_local(Vector3(0, 0, 0.16))
	label.visibility_range_end = LABEL_RANGE
	add_child(label)
	_counters.append({"label": label, "group": group, "ped": ped})


func _update_counters() -> void:
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else Vector3.ZERO
	var cache := {}
	for c in _counters:
		var label: Label3D = c.label
		if cam and label.global_position.distance_to(eye) > LABEL_RANGE:
			continue
		if not cache.has(c.group):
			cache[c.group] = countdown(c.group)
		var cd: Array = cache[c.group]
		var secs := int(ceil(cd[1]))
		if c.ped:   # 行人倒數只在綠燈時顯示
			label.text = str(secs) if cd[0] == "G" else ""
			label.modulate = COLORS.G
		elif cd[0] == "Y" or secs > 99:
			label.text = ""
		else:
			label.text = str(secs)
			label.modulate = COLORS.G if cd[0] == "G" else COLORS.R


## 行人號誌（§203-1）＋行人倒數（§204-1）：立在穿越道一端 at，面向對岸 to 的行人。
## 上方小紅人（站立）、下方小綠人（行走），綠燈最後 5 秒小綠人閃爍。
func _add_ped_head(st: SurfaceTool, group: String, at: Vector2, to: Vector2) -> void:
	if not _ped.has(group):
		var tools := {}
		for c in ["R", "G"]:
			tools[c] = SurfaceTool.new()
			tools[c].begin(Mesh.PRIMITIVE_TRIANGLES)
		_ped[group] = {"R": MeshUtil.lamp_mat(COLORS.R), "G": MeshUtil.lamp_mat(COLORS.G), "st": tools}
	_begin_pole()
	var dir := at.direction_to(to)
	var base := at - dir * 0.4   # 稍微退到穿越道外
	var pole := Vector3(base.x, 0, base.y)
	var basis := Basis(Vector3.UP, atan2(-dir.x, -dir.y)).rotated(Vector3.UP, PI)   # 正面朝向對岸
	_box(st, Vector3(0.12, 3.0, 0.12), Transform3D(basis, pole + Vector3(0, 1.5, 0)))
	var head := Transform3D(basis, pole + Vector3(0, 2.55, 0) + basis.z * 0.12)
	_box(st, Vector3(0.42, 0.85, 0.22), head)
	_figure(_ped[group].st.R, head.translated_local(Vector3(0, 0.2, 0.12)), false)
	_figure(_ped[group].st.G, head.translated_local(Vector3(0, -0.2, 0.12)), true)
	_add_counter(st, group, head.translated_local(Vector3(0, -0.62, 0)), 0.3, true)
	_end_pole(pole, 0.12)


## 小人圖案（頭、身體、雙腿；行走時雙腿張開）
func _figure(st: SurfaceTool, xf: Transform3D, walking: bool) -> void:
	_box(st, Vector3(0.07, 0.07, 0.02), xf.translated_local(Vector3(0, 0.13, 0)))
	_box(st, Vector3(0.08, 0.13, 0.02), xf.translated_local(Vector3(0, 0.03, 0)))
	for side in [-1, 1]:
		var leg := xf.translated_local(Vector3(side * (0.04 if walking else 0.022), -0.09, 0))
		if walking:
			leg = leg.rotated_local(Vector3.BACK, side * 0.35)
		_box(st, Vector3(0.03, 0.12, 0.02), leg)


func _update_peds() -> void:
	for group in _ped:
		var cd := countdown(group)
		var lit := "R"
		if cd[0] == "G":
			lit = "G" if cd[1] > 5.0 or fmod(now(), 0.8) < 0.5 else ""
		if _ped_shown.get(group) == lit:
			continue
		_ped_shown[group] = lit
		MeshUtil.set_lamp(_ped[group].R, lit == "R")
		MeshUtil.set_lamp(_ped[group].G, lit == "G")

