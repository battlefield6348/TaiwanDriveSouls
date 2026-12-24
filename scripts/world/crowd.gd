class_name Crowd
extends Node3D
## 行人：人行道上來回散步，巷弄沒有人行道就走在路面上；號誌路口的行人等行人綠燈才過斑馬線，走到一半變燈會走完。
## 只在玩家附近。身體各部位（頭、頭髮、軀幹、手、腳）各用一個 MultiMesh，每人換色、擺手擺腳。

const YIELD_DIST := 3.0     # 警政署取締認定基準：與行人距離一個車道寬（約 3 公尺）
const Profile := preload("res://scripts/core/profile_mesh.gd")
const RANGE := 180.0
const SPAWN_MIN := 40.0
const WALKERS := 40
const CROSSERS := 20
const SIDEWALK := 2.6      # 離路緣多遠走（行道樹在 1.4m、路燈在 0.6m）
const THROWN := 24          # 另外留給摔車騎士的名額
const DODGE := 1.5         # 巷弄裡有車靠近時往房子那側讓多少
const SKIN := [Color(0.96, 0.8, 0.66), Color(0.87, 0.68, 0.52), Color(0.7, 0.52, 0.38)]
const HAIR := [Color(0.08, 0.07, 0.07), Color(0.2, 0.14, 0.1), Color(0.75, 0.75, 0.75)]
const SHIRTS := [Color(0.9, 0.9, 0.88), Color(0.2, 0.3, 0.55), Color(0.75, 0.25, 0.22), Color(0.3, 0.55, 0.4),
	Color(0.95, 0.75, 0.3), Color(0.15, 0.15, 0.16), Color(0.6, 0.45, 0.7)]
const PANTS := [Color(0.15, 0.18, 0.28), Color(0.12, 0.12, 0.13), Color(0.55, 0.5, 0.42), Color(0.35, 0.35, 0.38)]

var _dirty := false
var density := 1.0   # 行人比例（自動畫質調整）
var peds: Array = []
var traffic: Traffic   # 有給就會避開車身，不走進車子裡
var _signals: SignalSystem
var _map: LaneMap
var _curbs: Array = []     # {pts, mid, path: 人行道走的線（檢查過不在車道上才有）}
var _xwalks: Array = []    # {a, b, walk}
var _near_curbs: Array = []
var _near_xwalks: Array = []
var _refresh := 0.0
var _parts := {}           # 部位 -> {mm, buf}


func setup(m: LaneMap, signals: SignalSystem) -> void:
	var data := m.data
	_map = m
	_signals = signals
	for c in data.curbs:
		if c.get("corner", false) or c.get("island", false) or c.has("kind"):   # 分隔島、鄉間與山路沒有人行道
			continue
		var pts := Geom.to_pts(c.pts)
		if pts.size() >= 2 and pts[0].distance_to(pts[-1]) > 20.0:
			_curbs.append({"pts": pts, "mid": pts[pts.size() / 2]})
			if c.has("alley"):   # 巷弄沒有人行道，走在路面上；窄的單行巷貼著路邊
				_curbs[-1].path = MapBuilder._offset(pts, -0.9 if c.alley > 2.0 else -0.1)
				_curbs[-1].sway = 0.5 if c.alley > 2.0 else 0.2
	for x in data.get("crosswalks", []):
		var a := Vector2(x.a[0], x.a[1])
		var b := Vector2(x.b[0], x.b[1])
		_xwalks.append({"a": a, "b": b, "walk": x.walk, "mid": (a + b) / 2})
	var total := WALKERS + CROSSERS + THROWN
	var head := Profile.new()
	head.oval(Color.WHITE, Vector3.ZERO, Vector3(0.097, 0.127, 0.108))
	head.tube(Color.WHITE, Vector3(0,-0.18,0), Vector3.ZERO, 0.062, 0.055)
	head.oval(Color.WHITE, Vector3(0,-0.015,-0.104), Vector3(0.017,0.023,0.021), 6)
	for side in [-1, 1]:
		head.oval(Color("32262a"), Vector3(side*0.038,0.01,-0.1), Vector3(0.01,0.009,0.006), 6)
		head.oval(Color.WHITE, Vector3(side*0.096,-0.01,0), Vector3(0.016,0.026,0.022), 6)
	_part("head", head.finish(), total)
	var hair := Profile.new()
	hair.profile(Color.WHITE, Vector3.ZERO, [[-0.08,0.095,0.06,0.048],[0,0.11,0.11,0],[0.06,0.102,0.117,-0.012],[0.11,0.06,0.065,0]])
	_part("hair", hair.finish(), total)
	var torso := Profile.new()
	torso.profile(Color.WHITE, Vector3.ZERO, [[-0.29,0.18,0.125,0],[-0.15,0.156,0.106,0],[0.12,0.19,0.126,-0.012],[0.21,0.205,0.103,0],[0.27,0.08,0.077,0]])
	torso.tube(Color("949ba9"), Vector3(0,0.26,0), Vector3(0,0.285,0), 0.09, 0.078)
	_part("torso", torso.finish(), total)
	var arm := Profile.new()
	arm.profile(Color.WHITE, Vector3.ZERO, [[-0.27,0.042,0.047,-0.034],[-0.04,0.055,0.055,0.032],[0.19,0.067,0.074,0],[0.245,0.048,0.051,0]], 8)
	_part("arm", arm.finish(), total*2)
	var hand := Profile.new()
	hand.oval(Color.WHITE, Vector3(0,-0.318,-0.049), Vector3(0.04,0.07,0.05), 6)
	_part("hand", hand.finish(), total*2)
	var leg := Profile.new()
	leg.profile(Color.WHITE, Vector3.ZERO, [[-0.35,0.066,0.072,0],[-0.16,0.076,0.083,0],[0.02,0.068,0.082,-0.025],[0.33,0.094,0.11,0],[0.45,0.09,0.105,0]])
	leg.profile(Color("383a44"), Vector3.ZERO, [[-0.425,0.072,0.138,-0.055],[-0.38,0.078,0.14,-0.055],[-0.325,0.064,0.081,0]])
	_part("leg", leg.finish(), total*2)


func _part(name: String, mesh: Mesh, count: int) -> void:
	var buf := PackedFloat32Array()
	buf.resize(count * 16)
	_parts[name] = {"mm": MeshUtil.multimesh(self, mesh, count, true), "buf": buf}


func fill(p: Vector2) -> void:
	_refresh_near(p)
	_spawn_some(p, 10.0, 400)
	_draw()


func _refresh_near(p: Vector2) -> void:
	_near_curbs = _curbs.filter(func(c): return c.mid.distance_to(p) < RANGE - 30)
	_near_xwalks = _xwalks.filter(func(x): return x.mid.distance_to(p) < RANGE - 30)


func _spawn_some(p: Vector2, min_dist: float, attempts: int) -> void:
	var walkers := peds.filter(func(x): return x.xw == null).size()
	var crossers := peds.size() - walkers
	for a in attempts:
		if walkers < WALKERS * density and not _near_curbs.is_empty():
			var c: Dictionary = _near_curbs.pick_random()
			if c.mid.distance_to(p) >= min_dist and _walkable(c):
				_spawn_walker(c)
				walkers += 1
		if crossers < CROSSERS * density and not _near_xwalks.is_empty():
			var x: Dictionary = _near_xwalks.pick_random()
			if x.mid.distance_to(p) >= min_dist and peds.filter(func(o): return o.xw == x).size() < 2:
				if _spawn_crosser(x):
					crossers += 1
		if walkers >= WALKERS * density and crossers >= CROSSERS * density:
			return


## 分隔島很窄，往外偏移後會落在對向車道上：人行道路線離所有車道中心至少 3m 才用
func _walkable(c: Dictionary) -> bool:
	if not c.has("path"):
		var pts := MapBuilder._offset(c.pts, SIDEWALK)
		c.path = pts
		for q in pts:
			for l in _map.near("lanes", q, q, 0.0):
				if Geom.dist_to_polyline(l.center, q) < 3.0:
					c.path = null
					return false
	return c.path != null


func _new_ped(pos: Vector2) -> Dictionary:
	var elder := randf() < 0.12   # 長輩走得慢
	return {"pos": pos, "dir": Vector2.UP, "speed": randf_range(0.6, 0.8) if elder else randf_range(1.1, 1.5),
		"phase": randf() * TAU, "scale": randf_range(0.9, 1.05), "xw": null, "moving": true,
		"skin": SKIN.pick_random(), "hair": HAIR[2] if elder else HAIR[randi() % 2],
		"shirt": SHIRTS.pick_random(), "pants": PANTS.pick_random()}


func _spawn_walker(c: Dictionary) -> void:
	var path := Curve2D.new()
	path.bake_interval = 1.0
	for q in c.path:
		path.add_point(q)
	var n := _new_ped(Vector2.ZERO)
	n.path = path
	n.len = path.get_baked_length()
	n.s = randf() * n.len
	n.sign = 1.0 if randf() < 0.5 else -1.0
	n.sway = c.get("sway", 0.0)   # 在巷子裡走不直
	n.pos = path.sample_baked(n.s)
	peds.append(n)


## 只使用能銜接對側人行道的穿越道。離開路口後沿人行道走到街廓末端。
func _exit_path(target: Vector2, across: Vector2) -> Curve2D:
	var best := 6.0
	var path := Curve2D.new()
	for c in _near_curbs:
		for end in [0, -1]:
			if c.pts[end].distance_to(target) > best + SIDEWALK or not _walkable(c):
				continue
			var delta: Vector2 = c.path[end] - target
			if delta.length() >= best or delta.dot(across) < 0:
				continue
			best = delta.length()
			path.clear_points()
			path.add_point(target)
			for i in c.path.size():
				path.add_point(c.path[i if end == 0 else -1-i])
	return path


func _spawn_crosser(x: Dictionary) -> bool:
	var at_a := randf() < 0.5
	var n := _new_ped(x.a if at_a else x.b)
	n.xw = x
	n.target = x.b if at_a else x.a
	n.moving = false
	n.dir = (n.target - n.pos).normalized()
	n.exit_path = _exit_path(n.target, n.dir)
	if n.exit_path.point_count == 0:
		return false
	peds.append(n)
	return true


## cars：附近車輛的位置，巷弄裡的行人會往路邊讓
func step(dt: float, player_pos: Vector2, cars := PackedVector2Array()) -> void:
	_refresh -= dt
	if _refresh <= 0.0:
		_refresh = 2.0
		_refresh_near(player_pos)
	_spawn_some(player_pos, SPAWN_MIN, 2)
	for i in range(peds.size() - 1, -1, -1):
		var n: Dictionary = peds[i]
		if n.pos.distance_to(player_pos) > (80.0 if peds.size() > (WALKERS + CROSSERS) * density + 2.0 else RANGE):
			peds.remove_at(i)
			continue
		if n.has("fall"):   # 被撞：往前倒地並滑出一小段
			n.pos += n.slide * dt
			n.slide = n.slide.move_toward(Vector2.ZERO, 8.0 * dt)
			n.fall = move_toward(n.fall, PI / 2, 4.0 * dt)
			n.down = n.get("down", 0.0) + dt
			if n.down > Traffic.CLEAR.y or n.down > Traffic.CLEAR.x and n.pos.distance_to(player_pos) > 60.0:
				peds.remove_at(i)
			continue
		if traffic and n.moving:
			if (Engine.get_physics_frames() + i) % 5 == 0:   # 分批檢查，每人每秒 12 次
				n.hold = traffic.in_the_way(n.pos, n.dir)
			if n.get("hold", false):
				n.held = n.get("held", 0.0) + dt
				if n.held < 3.0:
					continue
				if n.has("path") and n.xw == null:   # 等太久就回頭走
					n.sign = -n.sign
					n.dir = -n.dir
					n.hold = false
			n.held = 0.0 if not n.get("hold", false) else n.held
		if n.has("path"):
			n.s += n.sign * n.speed * dt
			if n.s < 0.0 or n.s > n.len:
				if n.xw != null:
					peds.remove_at(i)
					continue
				n.sign = -n.sign
				n.s = clampf(n.s, 0.0, n.len)
			var p: Vector2 = n.path.sample_baked(n.s)
			var ahead: Vector2 = n.path.sample_baked(clampf(n.s + n.sign, 0.0, n.len)) - p
			if ahead.length() > 0.01:
				n.dir = ahead.normalized()
			n.pos = p
			if n.get("sway", 0.0) > 0.0:
				var inward: Vector2 = n.dir.orthogonal() * n.sign
				var near := false
				for c in cars:
					var v := c - p
					if v.length_squared() < 100.0 and v.dot(inward) < 4.0:
						near = true
						break
				n.dodge = move_toward(n.get("dodge", 0.0), DODGE if near else 0.0, 1.2 * dt)
				n.pos += inward * (n.sway * sin(n.s * 0.2 + n.scale * 40.0) * (1.0 - n.dodge / DODGE) - n.dodge)
		elif not n.moving:
			n.moving = _signals.can_cross(n.xw.walk, n.pos.distance_to(n.target) / n.speed)
		else:
			n.pos = n.pos.move_toward(n.target, n.speed * dt)
			if n.pos == n.target:
				n.path = n.exit_path
				n.len = n.path.get_baked_length()
				n.s = 0.0
				n.sign = 1.0
		if n.moving:
			n.phase += n.speed * dt * 5.0
	_dirty = true


func _process(_dt: float) -> void:   # 與 Traffic 相同，每幀只上傳一次
	if _dirty:
		_dirty = false
		_draw()


func _draw() -> void:
	for i in mini(peds.size(), WALKERS + CROSSERS + THROWN):
		var n: Dictionary = peds[i]
		var yaw := atan2(-n.dir.x, -n.dir.y)
		var fall: float = n.get("fall", 0.0)   # 倒地：繞左右軸往前倒
		var body := Transform3D((Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -fall)).scaled(Vector3.ONE * n.scale),
			Vector3(n.pos.x, n.get("y", 0.0) + 0.15 * sin(fall), n.pos.y))
		var swing: float = sin(n.phase) * 0.45 if n.moving else 0.0
		_put("head", i, body * Transform3D(Basis(), Vector3(0, 1.58, 0)), n.skin)
		_put("hair", i, body * Transform3D(Basis.from_scale(Vector3.ONE * (1.5 if n.has("helmet") else 1.0)), Vector3(0, 1.58 if n.has("helmet") else 1.61, 0.01)), n.hair)   # 安全帽用放大的頭髮代替
		_put("torso", i, body * Transform3D(Basis(), Vector3(0, 1.17, 0)), n.shirt)
		for k in 2:
			var side := -1.0 if k == 0 else 1.0
			var hip := Transform3D(Basis(Vector3.RIGHT, side * swing), Vector3(side * 0.09, 0.9, 0))
			_put("leg", i * 2 + k, body * hip * Transform3D(Basis(), Vector3(0, -0.425, 0)), n.pants)
			var shoulder := Transform3D(Basis(Vector3.RIGHT, -side * swing), Vector3(side * 0.207, 1.37, 0))
			var arm := body * shoulder * Transform3D(Basis(), Vector3(0, -0.22, 0))
			_put("arm", i * 2 + k, arm, n.shirt)
			_put("hand", i * 2 + k, arm, n.skin)
	for name in _parts:
		var p: Dictionary = _parts[name]
		p.mm.buffer = p.buf
		p.mm.visible_instance_count = mini(peds.size(), WALKERS + CROSSERS + THROWN) * (2 if name in ["arm", "hand", "leg"] else 1)


func _put(part: String, i: int, xf: Transform3D, color: Color) -> void:
	MeshUtil.mm_put(_parts[part].buf, i, xf, color)


func positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	for n in peds:
		out.append(n.pos)
	return out


## 車頭 a→b 開進行人穿越道時，有沒有還沒走過車前、離車身不到 YIELD_DIST 的過街行人。
## shortcut: 只在車頭越過穿越道中線的那一刻判定，壓在穿越道上停住再起步不算；要更嚴再改成整段車身
func must_yield(a: Vector2, b: Vector2, half_w: float) -> bool:
	for n in peds:
		if n.xw == null or not n.moving or n.has("path") or n.has("fall") or not Geom.crosses(a, b, n.xw.a, n.xw.b):
			continue
		var ahead: float = (b - n.pos).dot(n.pos.direction_to(n.target))   # 行人沿行進方向離車子中線多遠
		if ahead > -half_w and ahead < half_w + YIELD_DIST:
			return true
	return false


## 玩家車身撞到的行人，沒有回傳空字典
func hit(c: Vector2, f: Vector2, h: Vector2) -> Dictionary:
	for n in peds:
		if not n.has("fall") and Geom.obb_overlap(c, f, h, n.pos, n.dir, Vector2(0.25, 0.2)):
			return n
	return {}


## 被玩家撞：朝撞擊方向倒下
func knock(n: Dictionary, push: Vector2) -> void:
	n.fall = 0.0
	n.moving = false
	n.slide = push * 0.6
	if push.length() > 0.1:
		n.dir = push.normalized()


## 機車往哪一側倒：from（撞過來的那一方）的另一側。1＝往左，-1＝往右
static func tip_side(pos: Vector2, dir: Vector2, from: Vector2) -> float:
	return -1.0 if (from - pos).dot(dir.orthogonal()) > 0.0 else 1.0


## 騎士從機車上摔出去：與機車分開，往倒下那側滑開後趴在地上。helmet 透明表示沒戴安全帽
func throw_rider(pos: Vector2, dir: Vector2, tip: float, push: Vector2, shirt: Color, helmet: Color, y := 0.0) -> Dictionary:
	var side := dir.orthogonal() * tip
	var n := _new_ped(pos + side * 0.5)
	n.moving = false
	n.dir = (dir + side * 0.6).normalized()
	n.slide = push + side * 4.5
	n.fall = 0.6   # 已經離開坐墊往前撲
	n.y = y
	n.scale = 1.0
	n.shirt = shirt
	if helmet.a > 0.0:
		n.helmet = true
		n.hair = helmet
	peds.append(n)
	return n


func snapshot() -> Array:
	var out := []
	for name in _parts:
		out.append([_parts[name].mm.visible_instance_count, _parts[name].buf.duplicate()])
	return out


func show_snapshot(snap: Array) -> void:
	var i := 0
	for name in _parts:
		_parts[name].mm.buffer = snap[i][1]
		_parts[name].mm.visible_instance_count = snap[i][0]
		i += 1
