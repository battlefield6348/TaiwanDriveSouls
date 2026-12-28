class_name SignalSystem
extends Node3D
## 各路口號誌：燈號完全由「時鐘＋路口時制＋偏移」決定，
## 所以證據紀錄只需存時鐘，重播時設定 override_clock 即可還原所有燈號。
## 台灣常見橫式燈頭：綠色燈箱、每顆燈一格、上有遮簷，由左至右紅、黃、綠；左轉不會遇到對向綠燈的方向，綠燈用箭頭。
## 有左轉時相的路口（head.left）：圓形紅燈和箭頭綠燈並亮（§206-2），先直行、右轉，走完才換左轉。

const COLORS := {"R": Color(1, 0.12, 0.1), "Y": Color(1, 0.7, 0.05), "G": Color(0.02, 1, 0.22)}
const POLE := Color(0.62, 0.64, 0.64)
const HOUSING := Color("12784a")      # 燈箱
const CELL := 0.84                    # 一格燈箱的寬
const LAMP_BLACK := Color(0.03, 0.03, 0.03)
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
var _split := {}             # 有左轉時相的燈頭：直行群組 -> {left, R/Y/G/L: material}
var _shown := {}             # 群組 -> 目前顯示的燈號
var _signs: SurfaceTool       # 目前這一塊的標誌牌：燈桿與懸臂上（頂點色）
var _tiles := {}             # Vector2i -> [燈桿, 標誌牌] 的 SurfaceTool；分塊才能剔除看不到的路口
var _counters: Array = []    # 倒數計時顯示器：{label, group, ped}
var _ped := {}               # 行人號誌群組 -> {R: material, G: material, st: {R/G: SurfaceTool}}
var _ped_shown := {}
const SLICES := 6            # 號誌分幾份輪流更新
var _order: Array = []       # [行人群組, 左轉時相群組, 車用群組]
var _slice := 0
var _last_now := -INF
const SIGN_BLUE := Color("12449b")
const SIGN_RANGE := 90.0     # 雜牌的字看得到的距離，比路名牌近，省繪製次數
const PLACES := [["區公所", "District Office"], ["衛生所", "Health Center"], ["火車站", "Railway Station"], ["市立醫院", "City Hospital"],
	["國民小學", "Elementary School"], ["高級中學", "High School"], ["戶政事務所", "Household Office"], ["文化中心", "Cultural Center"],
	["市立圖書館", "City Library"], ["觀光夜市", "Night Market"], ["運動公園", "Sports Park"], ["轉運站", "Bus Terminal"]]
const SHOPS := [["美語", Color("f2c61a"), Color("1b3f91")], ["床的世界", Color("d23a5e"), Color.WHITE], ["當舖", Color("c62222"), Color("ffe14a")],
	["牙醫", Color("f4f4f0"), Color("1c7a4c")], ["補習班", Color("f08a1c"), Color.WHITE], ["房屋", Color("2a7d46"), Color("ffe14a")]]
const POLE_CELL := 10.0
const FALL_SEC := 1.2        # 被撞斷的桿子幾秒倒到地上
const FALL_ANGLE := deg_to_rad(84)
var _arrow_mesh: ArrayMesh   # LED 點排成的箭頭，朝上
var _lane_turns := {}        # 號誌群組 -> [[號誌群組, 第幾車道, 指向, 停止線位置, 同向車道數], ...]
var poles: Array = []        # 每支燈桿：{pos, half, thin, parts: {SurfaceTool: [起始頂點, 頂點數]}, nodes: 燈面與文字, down}
var _pole_grid := {}         # Vector2i -> [poles 的索引]
var _used := {}              # SurfaceTool -> 已放進去的頂點數
var _parts := {}             # 目前這支燈桿用到的頂點範圍
var _first_node := 0
var _mesh_of := {}           # SurfaceTool -> 合併後的 MeshInstance3D
var _fallen: Array = []      # 倒下的桿子：{pivot, axis, t0, lamps: [[MeshInstance3D, 亮的材質]], labels}
var _flash := {}             # 閃光號誌燈色 "Y"／"R" -> material（所有閃光號誌同步閃）


## crosswalks：行人穿越道 {a, b, walk}，兩端各立一支行人號誌；flashers：無號誌路口的閃光號誌 {pole, yaw, color}
## lanes：車道資料，車道指示牌依實際的指向畫
## progress：建到一半讓出畫面用，沒給就一次建完
func setup(signals: Array, crosswalks: Array = [], flashers: Array = [], lanes: Array = [], progress := Callable()) -> void:
	set_process(false)   # 還沒建完就更新燈號會漏掉後面的路口
	for l in lanes:
		if l.get("group", "") != "" and l.get("turns", "") != "":
			var c: Array = l.center[-1]
			_lane_turns.get_or_add(l.group, []).append([l.group, l.i, l.turns, Vector2(c[0], c[1]), l.n])
	for n in signals.size():
		if progress.is_valid():
			await progress.call("設定交通號誌", 7, 0.6 * n / signals.size())
		var s: Dictionary = signals[n]
		var total := 0.0
		for c in s.cycle:
			total += c.t
		_sig[s.id] = {"cycle": s.cycle, "offset": float(s.get("offset", 0)), "total": total}
		# 單行道路口可能只有一組車用燈頭，行人仍需要另一組時相。
		for key in s.cycle[0]:
			if key != "t":
				_groups[s.id + ":" + key] = [s.id, key]
		for h in s.heads:
			_add_head(_tile(h.head[0], h.head[1]), h, s.heads.any(func(o): return o.group == h.group and cos(o.yaw - h.yaw) < -0.3))
	for n in crosswalks.size():
		if progress.is_valid() and n % 16 == 0:
			await progress.call("設定交通號誌", 7, 0.6 + 0.3 * n / crosswalks.size())
		var x: Dictionary = crosswalks[n]
		if _groups.has(x.walk):
			var a := Vector2(x.a[0], x.a[1])
			var b := Vector2(x.b[0], x.b[1])
			_add_ped_head(_tile(a.x, a.y), x.walk, a, b)
			_add_ped_head(_tile(b.x, b.y), x.walk, b, a)
	for f in flashers:
		_add_flasher(_tile(f.pole[0], f.pole[1]), f)
	for group in _ped:
		for c in ["R", "G"]:
			var figure := MeshInstance3D.new()
			figure.mesh = _ped[group].st[c].commit()
			figure.material_override = _ped[group][c]
			figure.visibility_range_end = LABEL_RANGE
			figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(figure)
			_mesh_of[_ped[group].st[c]] = figure
	var pole_mat := MeshUtil.mat(POLE)
	var sign_mat := MeshUtil.vertex_color_mat()
	for pair in _tiles.values():
		if progress.is_valid():
			await progress.call("設定交通號誌", 7, 0.9)
		for k in 2:
			var mi := MeshInstance3D.new()
			mi.mesh = pair[k].commit()
			mi.material_override = [pole_mat, sign_mat][k]
			if k == 1:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			_mesh_of[pair[k]] = mi
	set_process(true)


## 這個位置所在分塊的燈桿 SurfaceTool，並把 _signs 換成同一塊的
func _tile(x: float, z: float) -> SurfaceTool:
	var key := Vector2i((Vector2(x, z) / TiledMesh.TILE).floor())
	if not _tiles.has(key):
		_tiles[key] = [SurfaceTool.new(), SurfaceTool.new()]
		for st in _tiles[key]:
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_signs = _tiles[key][1]
	return _tiles[key][0]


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
	var nodes := range(_first_node, get_child_count()).map(func(k): return get_child(k))
	poles.append({"pos": p, "half": width / 2, "thin": width < 0.2, "parts": _parts, "nodes": nodes, "down": false})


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
	if _order.is_empty():
		_order = [_ped.keys(), _split.keys(), _lamps.keys()]
	# 全城的號誌分成幾份輪流更新，一次算完會讓那一幀掉幀；時鐘跳動（剛開始、重播）時全部重算
	var jump := absf(now() - _last_now) > 0.5
	_last_now = now()
	_slice = (_slice + 1) % SLICES
	for k in SLICES if jump else 1:
		_update((_slice + k) % SLICES)


## 更新第 part 份號誌的燈號與倒數
func _update(part: int) -> void:
	for i in range(part, _order[0].size(), SLICES):
		_update_ped(_order[0][i])
	if part == 0:
		var blink := fposmod(now(), 1.1) < 0.55   # 每分鐘約 55 次（§211-1：50–60 次）
		for c in _flash:
			MeshUtil.set_lamp(_flash[c], blink)
	for i in range(part, _order[1].size(), SLICES):
		var g: String = _order[1][i]
		var on := split_lit(state(g), state(_split[g].left))
		if _shown.get(_split[g].left) != on:
			_shown[_split[g].left] = on
			for c in ["R", "Y", "G", "L"]:
				MeshUtil.set_lamp(_split[g][c], c in on)
	for i in range(part, _order[2].size(), SLICES):
		var g: String = _order[2][i]
		var lit := state(g)
		if _shown.get(g) == lit:
			continue
		_shown[g] = lit
		for c in _lamps[g]:
			MeshUtil.set_lamp(_lamps[g][c], c == lit)
	_update_counters(part)


## 有左轉時相的燈頭亮哪些燈（L：左轉箭頭，G：其他箭頭）。直行箭頭亮時不亮紅圓燈，紅圓燈只搭配左轉箭頭
static func split_lit(ahead: String, left: String) -> String:
	if "Y" in [ahead, left]:
		return "Y"
	return ("G" if ahead == "G" else "R") + ("L" if left == "G" else "")


## opposed：對向同時綠燈，左轉要讓直行，不能給左轉箭頭
func _add_head(st: SurfaceTool, h: Dictionary, opposed: bool) -> void:
	var group: String = h.group
	if not _lamps.has(group):
		_lamps[group] = {}
		for c in COLORS:
			_lamps[group][c] = MeshUtil.lamp_mat(COLORS[c])
	var mats: Dictionary = _lamps[group]
	if h.has("left"):
		if not _split.has(group):
			_split[group] = {"left": h.left, "L": MeshUtil.lamp_mat(COLORS.G)}
			for c in COLORS:
				_split[group][c] = MeshUtil.lamp_mat(COLORS[c])
		mats = _split[group]
	_begin_pole()
	var basis := Basis(Vector3.UP, h.yaw)
	var pole := Vector3(h.pole[0], 0, h.pole[1])
	var head := Vector3(h.head[0], 0, h.head[1])
	_box(st, Vector3(0.3, 6.6, 0.3), Transform3D(basis, pole + Vector3(0, 3.3, 0)))
	var arm := pole - head
	var arm_len := arm.length() + 1.6
	var arm_basis := Basis(Vector3.UP, atan2(arm.x, arm.z))
	_box(st, Vector3(0.18, 0.18, arm_len), Transform3D(arm_basis, (pole + head) / 2 + Vector3(0, 6.3, 0) - arm.normalized() * 0.8))
	_add_signs(h, basis, pole, head)
	_add_clutter(h, basis, pole, head)
	var lamps := ["R", "Y"]
	var turns := _arrows_of(h, opposed)
	lamps.append_array(Array(turns.to_lower().split("")) if turns != "" else ["G"])
	var left := 1.5 * CELL - lamps.size() * CELL   # 右端固定，燈多往路中央加
	for i in lamps.size():
		var at := Transform3D(basis, head + basis * Vector3(left + (i + 0.5) * CELL, 5.6, 0))
		_lamp_cell(at)
		var turn := "lsr".find(lamps[i])
		if turn >= 0:
			_led_arrow(at, turn, mats.L if turn == 0 and h.has("left") else mats.G)
		else:
			MeshUtil.lens(self, 0.3, 0.04, at * Vector3(0, 0, 0.23), basis, mats[lamps[i]]).visibility_range_end = LAMP_RANGE
	_add_counter(h.group, Transform3D(basis, head + basis * Vector3(left - 0.72, 5.6, 0)), 0.8, false)
	_end_pole(pole, 0.3)


## 這個方向的綠燈要畫哪些箭頭（L、S、R），用圓形綠燈就回傳空字串
func _arrows_of(h: Dictionary, opposed: bool) -> String:
	var all := "".join(_turns_of(h).map(func(l): return l[2]))
	var turns := "".join(["L", "S", "R"].filter(func(t): return t in all))
	return "" if opposed and "L" in turns and turns != "L" and not h.has("left") else turns


## 一格燈箱：切角的綠色方盒、黑色鏡面座、上半圈遮簷
func _lamp_cell(xf: Transform3D) -> void:
	var w := CELL / 2
	var h := 0.45
	var k := 0.06   # 切角
	var d := 0.2
	var rim := [Vector2(-w + k, -h), Vector2(w - k, -h), Vector2(w, -h + k), Vector2(w, h - k), Vector2(w - k, h), Vector2(-w + k, h), Vector2(-w, h - k), Vector2(-w, -h + k)]
	_signs.set_color(HOUSING)
	_use(_signs, 6 * 3 * 2 + 8 * 6)
	for z: float in [d, -d]:
		_signs.set_normal(xf.basis.z * signf(z))
		for i in range(1, 7):
			for p: Vector2 in ([rim[0], rim[i + 1], rim[i]] if z > 0.0 else [rim[0], rim[i], rim[i + 1]]):
				_signs.add_vertex(xf * Vector3(p.x, p.y, z))
	for i in 8:
		var a: Vector2 = rim[i]
		var b: Vector2 = rim[(i + 1) % 8]
		var n := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
		MeshUtil.add_quad(_signs, xf * Vector3(a.x, a.y, d), xf * Vector3(a.x, a.y, -d), xf * Vector3(b.x, b.y, -d), xf * Vector3(b.x, b.y, d), xf.basis * n)
	_disc(xf * Vector3(0, 0, d + 0.005), xf.basis, 0.36, LAMP_BLACK)
	var steps := 10
	_use(_signs, steps * 12)
	for i in steps:
		var a := deg_to_rad(-20.0 + 220.0 * i / steps)
		var b := deg_to_rad(-20.0 + 220.0 * (i + 1) / steps)
		var p := Vector3(cos(a), sin(a), 0) * 0.37
		var q := Vector3(cos(b), sin(b), 0) * 0.37
		var out := Vector3(0, 0, 0.26)
		var base := Vector3(0, 0, d)
		var n := xf.basis * (p + q).normalized()
		_signs.set_color(HOUSING)
		MeshUtil.add_quad(_signs, xf * (p + base + out), xf * (p + base), xf * (q + base), xf * (q + base + out), n)
		_signs.set_color(LAMP_BLACK)
		MeshUtil.add_quad(_signs, xf * (p + base), xf * (p + base + out), xf * (q + base + out), xf * (q + base), -n)


## LED 箭頭燈：turn 0 左、1 直、2 右
func _led_arrow(xf: Transform3D, turn: int, m: Material) -> void:
	if _arrow_mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var dots := []
		for row in 7:
			for x in [-0.024, 0.024]:
				dots.append(Vector2(x, -0.22 + row * 0.048))
		for i in 6:
			for side in [-1, 1]:
				for y in [0.0, -0.06]:
					dots.append(Vector2(side * i * 0.038, 0.23 + y - i * 0.038))
		for p: Vector2 in dots:
			MeshUtil.add_box(st, Vector3(0.044, 0.044, 0.01), Transform3D(Basis(), Vector3(p.x, p.y, 0)))
		_arrow_mesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = _arrow_mesh
	mi.material_override = m
	mi.transform = xf.translated_local(Vector3(0, 0, 0.23)) * Transform3D(Basis(Vector3.BACK, [PI / 2, 0.0, -PI / 2][turn]), Vector3.ZERO)
	mi.visibility_range_end = LAMP_RANGE
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## 特種閃光號誌（§211-1 閃黃、§211-2 閃紅）：單一圓形燈頭，立在路口對面右側，正面朝來車
func _add_flasher(st: SurfaceTool, f: Dictionary) -> void:
	var c: String = f.color
	if not _flash.has(c):
		_flash[c] = MeshUtil.lamp_mat(COLORS[c])
	_begin_pole()
	var basis := Basis(Vector3.UP, f.yaw)
	var pole := Vector3(f.pole[0], 0, f.pole[1])
	_box(st, Vector3(0.2, 4.6, 0.2), Transform3D(basis, pole + Vector3(0, 2.3, 0)))
	_lamp_cell(Transform3D(basis, pole + basis * Vector3(0, 4.3, 0.28)))
	MeshUtil.lens(self, 0.3, 0.04, pole + basis * Vector3(0, 4.3, 0.51), basis, _flash[c]).visibility_range_end = LAMP_RANGE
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


## 台灣路口常見的雜牌：同一支桿子掛滿車道指示、方向指示、直式路名、公車與學校標誌、商家旗幟，有的還多一組燈頭。
## 每支桿子的組合由位置決定，每次都一樣；市區外（路名是縣道、山路）只有零星幾面。公所、學校等地名是裝飾，地圖上沒有
func _add_clutter(h: Dictionary, basis: Basis, pole: Vector3, head: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([h.pole[0], h.pole[1]])
	var cross: String = h.get("cross", "")
	var busy := not (cross.begins_with("縣道") or cross.begins_with("山路") or cross == "")
	var f := basis.z
	var toward := (head - pole).normalized()   # 沿懸臂往路中央
	var span := pole.distance_to(head)
	# 燈頭上方：依實際車道指向畫的藍底車道指示牌
	var turns := _turns_of(h).filter(func(l): return l[1] >= 0 and l[4] >= 2).map(func(l): return l[2])
	if turns.size() >= 2 and rng.randf() < (0.8 if busy else 0.4):
		_lane_board(turns, Transform3D(basis, head + Vector3(0, 7.0, 0) + f * 0.1))   # 燈頭正上方
	# 懸臂上緣疊方向指示牌，燈桿側開始往上堆
	var layers := rng.randi_range(3, 5) if busy else rng.randi_range(0, 1)
	var picks := PLACES.duplicate()
	for k in layers:
		var place: Array = picks.pop_at(rng.randi() % picks.size())
		_guide(place, rng.randi() % 3, SIGN_BLUE if rng.randf() < 0.65 else SIGN_GREEN, Transform3D(basis.rotated(Vector3.UP, rng.randf_range(-0.06, 0.06)),
			pole + toward * minf(2.0, span * 0.5) + Vector3(0, 7.0 + k * 0.72, 0) + f * rng.randf_range(0.12, 0.2)))
	if layers > 0:   # 桿子往上接，撐住懸臂上方的牌子
		_box_on(_signs, POLE, Vector3(0.16, layers * 0.72 + 0.5, 0.16), Transform3D(basis, pole + Vector3(0, 6.6 + layers * 0.36, 0)))
	if not busy:
		return
	# 桿身兩側：直式路名、公車站、當心兒童、商家旗幟，高低角度都不太整齊
	var y := 3.3
	for kind in ["road", "bus", "shop", "school"]:
		if rng.randf() > {"road": 0.85, "bus": 0.6, "shop": 0.8, "school": 0.5}[kind]:
			continue
		var side: float = {"road": 1.0, "bus": -1.0, "shop": -1.0, "school": 1.0}[kind]   # 分兩側才不會疊在一起
		var tilt := basis.rotated(Vector3.UP, rng.randf_range(-0.2, 0.2))
		var at := Transform3D(tilt, pole + basis.x * side * 0.72 + Vector3(0, y + rng.randf_range(-0.2, 0.2), 0) + f * 0.05)
		match kind:
			"road":
				_vertical(cross, SIGN_GREEN, Color.WHITE, at)
			"shop":
				var shop: Array = SHOPS[rng.randi() % SHOPS.size()]
				_vertical(shop[0], shop[1], shop[2], at)
			"bus":
				var b := at.translated(Vector3(0, -1.25, 0))
				_board(SIGN_BLUE, Vector2(0.6, 0.6), b)
				_sign_text("公車", b, 0.24, Color.WHITE)
			"school":
				var c := at.translated(Vector3(0, -1.25, 0))
				_board(Color("d9e021"), Vector2(0.62, 0.62), c)
				_sign_text("學校", c, 0.24, Color.BLACK)


## 停止線在這支號誌的來車側、同一群組的車道（_lane_turns 的項目），由左到右
func _turns_of(h: Dictionary) -> Array:
	var f := Vector2(-sin(h.yaw), -cos(h.yaw))   # 行車方向
	var at := Vector2(h.head[0], h.head[1])
	var all: Array = _lane_turns.get(h.group, []) + _lane_turns.get(h.get("left"), [])
	var found := all.filter(func(l): return (at - l[3]).dot(f) > 0.0 and absf((at - l[3]).cross(f)) < 12.0 and at.distance_to(l[3]) < 70.0)
	found.sort_custom(func(a, b): return a[1] < b[1])
	return found


func _box_on(st: SurfaceTool, color: Color, size: Vector3, xf: Transform3D) -> void:
	st.set_color(color)
	_box(st, size, xf)


## 白邊的牌面
func _board(color: Color, size: Vector2, xf: Transform3D) -> void:
	_box_on(_signs, Color.WHITE, Vector3(size.x, size.y, 0.04), xf)
	_box_on(_signs, color, Vector3(size.x - 0.07, size.y - 0.07, 0.04), xf.translated_local(Vector3(0, 0, 0.01)))


func _sign_text(text: String, xf: Transform3D, height: float, color: Color) -> void:
	_label(text, xf.translated_local(Vector3(0, 0, 0.035)), height, color)
	(get_child(-1) as Label3D).visibility_range_end = SIGN_RANGE


## 箭頭：turn 0 左、1 直、2 右；用細長方塊與三角形拼
func _arrow(turn: int, xf: Transform3D, size: float) -> void:
	var a := xf.translated_local(Vector3(0, 0, 0.035)) * Transform3D(Basis(Vector3.BACK, [PI / 2, 0.0, -PI / 2][turn]), Vector3.ZERO)
	_box_on(_signs, Color.WHITE, Vector3(size * 0.2, size * 0.6, 0.01), a.translated_local(Vector3(0, -size * 0.2, 0)))
	_use(_signs, 3)
	_signs.set_normal(a.basis.z)
	for p in [Vector3(0, size * 0.5, 0.005), Vector3(size * 0.32, size * 0.05, 0.005), Vector3(-size * 0.32, size * 0.05, 0.005)]:
		_signs.add_vertex(a * p)


## 方向指示：箭頭＋中英文地名
func _guide(place: Array, turn: int, color: Color, xf: Transform3D) -> void:
	var w := 3.0
	_board(color, Vector2(w, 0.7), xf)
	_arrow(turn, xf.translated_local(Vector3(-w / 2 + 0.38, 0, 0)), 0.5)
	_sign_text(place[0], xf.translated_local(Vector3(0.3, 0.12, 0)), 0.34, Color.WHITE)
	_sign_text(place[1], xf.translated_local(Vector3(0.3, -0.2, 0)), 0.17, Color.WHITE)


## 車道指示：藍底，每條車道一組白箭頭，車道間白線
func _lane_board(turns: Array, xf: Transform3D) -> void:
	var w := turns.size() * 0.7
	_board(SIGN_BLUE, Vector2(w, 1.2), xf)
	for i in turns.size():
		var x := (i + 0.5) * 0.7 - w / 2
		if i > 0:
			_box_on(_signs, Color.WHITE, Vector3(0.03, 0.9, 0.01), xf.translated_local(Vector3(x - 0.35, 0, 0.035)))
		var n: int = turns[i].length()
		for k in n:
			_arrow("LSR".find(turns[i][k]), xf.translated_local(Vector3(x, (k - (n - 1) / 2.0) * -0.5, 0)), 0.5 if n > 1 else 0.7)


## 直式牌：一字一行
func _vertical(text: String, color: Color, ink: Color, xf: Transform3D) -> void:
	_board(color, Vector2(0.5, 0.42 * text.length() + 0.2), xf)
	_sign_text("\n".join(text.split("")), xf, 0.34, ink)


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
func _add_counter(group: String, xf: Transform3D, size: float, ped: bool) -> void:
	_box_on(_signs, HOUSING, Vector3(size * 1.6, size, 0.3), xf)
	_box_on(_signs, LAMP_BLACK, Vector3(size * 1.42, size * 0.82, 0.3), xf.translated_local(Vector3(0, 0, 0.005)))
	var label := Label3D.new()
	label.font = FONT
	label.font_size = 64
	label.pixel_size = size * 0.8 / 64.0
	label.outline_size = 0
	label.double_sided = false
	label.shaded = false
	label.transform = xf.translated_local(Vector3(0, 0, 0.17))
	label.visibility_range_end = LABEL_RANGE
	add_child(label)
	_counters.append({"label": label, "group": group, "ped": ped})


func _update_counters(part: int) -> void:
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else Vector3.ZERO
	var cache := {}
	for i in range(part, _counters.size(), SLICES):
		var c: Dictionary = _counters[i]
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
	_box_on(_signs, HOUSING, Vector3(0.46, 0.89, 0.22), head)
	_box_on(_signs, LAMP_BLACK, Vector3(0.38, 0.81, 0.22), head.translated_local(Vector3(0, 0, 0.005)))
	_figure(_ped[group].st.R, head.translated_local(Vector3(0, 0.2, 0.12)), false)
	_figure(_ped[group].st.G, head.translated_local(Vector3(0, -0.2, 0.12)), true)
	_add_counter(group, head.translated_local(Vector3(0, -0.62, 0)), 0.3, true)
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


func _update_ped(group: String) -> void:
	var cd := countdown(group)
	var lit := "R"
	if cd[0] == "G":
		lit = "G" if cd[1] > 5.0 or fmod(now(), 0.8) < 0.5 else ""
	if _ped_shown.get(group) == lit:
		return
	_ped_shown[group] = lit
	MeshUtil.set_lamp(_ped[group].R, lit == "R")
	MeshUtil.set_lamp(_ped[group].G, lit == "G")
