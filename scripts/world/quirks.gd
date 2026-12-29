class_name Quirks
extends RefCounted
## 台灣怪狀裡「人開出來」的部分：NPC 的怪習慣、停在路邊的車、特殊車輛，以及繞過路上障礙的開法。
## Traffic 在幾個地方呼叫這裡；沒有設定 Traffic.quirks 時 NPC 照原本的方式開。
## 會衝到玩家面前的行為，都留了反應時間加煞車距離才觸發（_fair）。

const U_SIDE := 0.9          # 迴轉後靠對向車道的哪裡
const LANE := 3.3
const HALF_LANE := 1.65
const SWING_WAIT := 6.0      # 等空檔等這麼久就硬擠出去
const UTURN_ROOM := 5.0      # 汽車迴轉至少要多寬（公尺）
const NORMAL := 0.6          # 沒有怪習慣的比例
## 怪習慣的相對比例（汽車、機車）
const CAR := {"uturn": 2, "bold": 4, "cut_left": 2, "cut_right": 2, "hesitate": 2, "phone": 3, "lamp": 2, "wrong_lamp": 2, "red_right": 2,
	"in_box": 3, "cut_corner": 2, "dash": 2, "rage": 2, "dart": 3}
const BIKE := {"uturn": 3, "phone": 2, "red_right": 3, "cut_left": 1, "lamp": 2, "wrong_lamp": 1, "dash": 3, "cut_corner": 2}
const HIGHWAY := {"exit": 3, "bold": 2, "rage": 1, "lamp": 1}
const DELIVERY_P := 0.12     # 機車裡外送的比例
const CARGO_P := 0.05        # 機車裡載超寬貨物的比例
const GRID_P := 0.3          # 有網狀線的路口，過路口的車塞在裡面的比例
## 特殊車輛：[哪種路, 同時最多幾台, 每秒出現的機率]
const SPECIALS := {
	"garbage": ["street", 1, 0.06], "ebike": ["street", 1, 0.05], "trike": ["street", 1, 0.03], "campaign": ["city", 1, 0.03], "chair": ["street", 1, 0.04],
	"farm": ["rural", 1, 0.06], "gravel": ["major", 1, 0.05], "coach": ["major", 1, 0.04], "procession": ["street", 1, 0.01],
	"rev_bike": ["city", 1, 0.05], "rev_car": ["multi", 1, 0.012], "racer": ["hill", 3, 0.2], "hog": ["inner", 1, 0.08], "lost": ["outer", 1, 0.02],
}
## 特殊車輛的車速（m/s）；沒列的照一般車
const PACE := {"garbage": 5.0, "ebike": 5.5, "trike": 3.0, "campaign": 5.0, "chair": 1.6, "farm": 4.0, "procession": 0.9, "rev_bike": 4.0, "rev_car": 4.0, "lost": 13.0}
const NAMES := {"garbage": "垃圾車", "ebike": "微電車", "trike": "回收三輪車", "campaign": "宣傳車", "chair": "電動代步車", "farm": "農用搬運車", "gravel": "砂石車",
	"procession": "遶境隊伍", "courier": "外送機車", "cargo": "載貨機車"}
const BIG := ["garbage", "gravel", "coach", "procession"]
const FAR := Vector2(60.0, 130.0)   # 特殊車輛生成在玩家多遠處

const LAPSE := Vector2(8.0, 16.0)   # 每隔幾秒讓鏡頭前的一台車違規一次（找得到合適的車才會發生）
var _lapse := LAPSE.x
var t: Traffic
var odd: Oddities
var _kind := {}              # 名稱 -> Traffic._kinds 的索引
var _models: Array = []      # 一般汽車的車型索引
var _rev := {}               # 車道 -> 逆向用的車道
var _open := {}              # 車道 -> [左邊能不能借, 右邊能不能借]
var _seen := {}              # 一局只出現一次的
var _tick := 0.0


func _init(traffic: Traffic, oddities: Oddities) -> void:
	t = traffic
	odd = oddities
	for i in Traffic.CAR_MODELS.size():
		_models.append(i)
		_kind[Traffic.CAR_MODELS.keys()[i]] = i
	_kind.coach = t._bus_kind
	for k in [["garbage", Vector2(1.12, 3.2), 2], ["gravel", Vector2(1.25, 4.6), 2], ["trike", Vector2(0.65, 1.55), 2], ["farm", Vector2(0.78, 1.7), 2], ["campaign", Vector2(0.82, 2.25), 2], ["procession", Vector2(1.05, 7.5), 1]]:
		t._add_kind(OddMeshes.vehicle(k[0]), k[1], k[2], false)
		_name(k[0], [])
		t._kinds[-1].paints = [Color.WHITE]
	var shirt := Color("4a6b52")
	var none := Color.TRANSPARENT
	for k in [["courier", Vector2(0.35, 0.95), 12, Color("d8dbe0"), Color("f2f0e8")], ["cargo", Vector2(0.75, 0.95), 6, Color("4b5a78"), Color("b03030")], ["ebike", Vector2(0.32, 0.9), 3, Color("7fb0c8"), none]]:
		for rider in [true, false]:
			var mesh := VehicleVisuals.bake_scooter(k[3], shirt, k[4], rider, true, false)
			if k[0] != "ebike":
				VehicleVisuals.boxes(OddMeshes.cargo(k[0]), mesh)
			t._add_kind(mesh, k[1], k[2], true)
			if rider:
				_name(k[0], VehicleVisuals.SCOOTER_AXLES)
				t._kinds[-1].merge({"bare": t._kinds.size(), "rider": [shirt, k[4]]})
			else:
				t._kinds[-1].merge({"name": NAMES[k[0]], "axles": VehicleVisuals.SCOOTER_AXLES})
	t._add_kind(OddMeshes.vehicle("chair"), Vector2(0.3, 0.6), 2, true)
	_name("chair", [])
	t._kinds[-1].merge({"bare": t._kinds.size(), "rider": [Color(0.5, 0.4, 0.5), none]})
	t._add_kind(OddMeshes.vehicle("chair_empty"), Vector2(0.3, 0.6), 2, true)
	t._kinds[-1].merge({"name": NAMES.chair, "axles": []})
	t.quirks = self


func _name(kind: String, axles: Array) -> void:
	_kind[kind] = t._kinds.size() - 1
	t._kinds[-1].name = NAMES[kind]
	t._kinds[-1].axles = axles


# ---------- 生成 ----------

## 一般 NPC 生成時抽一個怪習慣
func assign(n: Dictionary) -> void:
	n.mood = randf_range(2.0, 5.0)
	if n.bus or n.extra:
		return
	if n.scooter:
		var r := randf()
		if r < DELIVERY_P + CARGO_P:
			_become(n, "courier" if r < DELIVERY_P else "cargo")
			if n.kind == _kind.courier:   # 趕單：騎得快、愛鑽、搶黃燈
				n.vmax *= 1.3
				n.weave = true
				n.wander = randf_range(3.0, 8.0)
				n.rush = true
			else:
				n.weave = false
	if randf() >= NORMAL:
		n.quirk = Oddities._pick(HIGHWAY if t._lane[n.lane].motorway else (BIKE if n.scooter else CAR))
	if n.kind == _kind.taxi and randf() < 0.5:   # 計程車隨招隨停
		n.quirk = "dart"
	n.tailgate = n.tailgate or n.quirk == "rage"


func _become(n: Dictionary, kind: String) -> void:
	n.kind = _kind[kind]
	n.half = t._kinds[n.kind].half
	n.paint = null if n.scooter else (Color(0.95, 0.75, 0.85) if kind == "coach" else t._kinds[n.kind].paints.pick_random())


## 讓玩家鏡頭前的一台車違規，行車紀錄器才有東西可拍：搶紅燈、在路口前的雙白實線硬切、不打燈轉彎或換道
func misbehave(dt: float) -> void:
	_lapse -= dt
	if _lapse > 0.0:
		return
	_lapse = 1.0   # 這次沒有合適的車，一秒後再找
	var seen := t.npcs.filter(func(n): return not n.link and not n.bus and not n.extra and not n.crashed and n.speed > 3.0 and t.player_sees(n))
	seen.shuffle()
	for n in seen:
		var l: Dictionary = t._lane[n.lane]
		var left: float = n.len - n.s
		if l.group != "" and t._signals.state(l.group) == "R" and left < 30.0:
			n.runs_red = true
		elif l.group != "" and left > 26.0 and left < 40.0:
			if not [-1, 1].any(func(di): return _cut(n, di)):
				continue
		elif left > 45.0 and not l.motorway:
			n.signals = false
			if n.next_turn == 0 and not [-1, 1].any(func(di): return _cut(n, di)):
				continue
		else:
			continue
		_lapse = randf_range(LAPSE.x, LAPSE.y)
		return


func _cut(n: Dictionary, di: int) -> bool:
	var k := t._beside(t._lane[n.lane], di)
	return k >= 0 and not (n.scooter and t._lane[k].no_scooter) and t._shift(n, k, di)


## 每步呼叫一次：把附近的停車點放上車，偶爾生成特殊車輛
func step(dt: float) -> void:
	_tick -= dt
	if _tick > 0.0 or t._player.is_empty():
		return
	_tick = 0.5
	fill()
	var here := {}
	for n in t.npcs:
		if n.mode != "":
			here[n.mode] = here.get(n.mode, 0) + 1
	for kind in SPECIALS:
		var s: Array = SPECIALS[kind]
		if here.get(kind, 0) < s[1] and not _seen.has(kind) and randf() < s[2] * _tick:
			special(kind)


## 停車點附近沒車就把車停上去
func fill() -> void:
	var p: Vector2 = t._player.pos
	var alive := {}
	for n in t.npcs:
		alive[n.id] = true
	var room := Traffic.MAX_PARKED - t.npcs.filter(func(n): return n.parked > 0.0).size()
	for s in odd.spots:
		if room <= 0:
			return
		if s.done or alive.has(s.id) or s.pos.distance_squared_to(p) > 130.0 * 130.0 or absf(t._lane[s.lane].y0 - t._player.get("y", 0.0)) > 40.0:
			continue
		if t.npcs.any(func(o): return o.pos.distance_squared_to(s.pos) < 49.0 and o.parked == 0.0) or t._player.pos.distance_to(s.pos) < 12.0:
			continue
		s.id = park(s).id
		room -= 1


func park(s: Dictionary) -> Dictionary:
	t._spawn(s.lane, s.s, false)
	var n: Dictionary = t.npcs[-1]
	n.extra = true
	n.quirk = ""
	if s.model == "junk":   # 廢棄車：灰撲撲的
		_become(n, "sedan")
		n.paint = Color(0.38, 0.35, 0.3)
	elif s.model != "":
		_become(n, s.model)
	n.merge({"mode": s.mode, "parked": s.secs, "hazard": s.hazard, "side": s.side, "side0": s.side, "speed": 0.0, "want": 0.0, "next_turn": 0, "bay": false, "mood": 0.0, "spot": s}, true)
	t._place(n)
	if s.mode == "argue" and t.crowd:
		for k in 2:
			t.crowd.stand(n.pos + n.dir * (2.5 + k * 0.9) + n.dir.orthogonal() * 1.5, n.dir * (1.0 - 2.0 * k), 60.0)
	return n


## 在玩家附近、適合的路上生成一台特殊車輛；找不到地方就算了
func special(kind: String) -> Dictionary:
	var p: Vector2 = t._player.pos
	for a in 12:
		if t._nearby.is_empty():
			break
		var i: int = t._nearby.pick_random()
		if not fits(i, SPECIALS[kind][0]):
			continue
		var l: Dictionary = t._lane[i]
		var s := randf_range(10.0, l.len - 20.0)
		var at: Vector2 = l.curve.sample_baked(s)
		var gap := 14.0 if kind in BIG else 8.0
		if at.distance_to(p) < FAR.x or at.distance_to(p) > FAR.y or t.npcs.any(func(o): return o.pos.distance_to(at) < gap) or t.blocks.any(func(o): return o[0].distance_to(at) < gap + o[1].y):
			continue
		return launch(kind, i, s)
	return {}


func fits(i: int, where: String) -> bool:
	var l: Dictionary = t._lane[i]
	if l.i < 0 or l.len < 50.0 or l.part == "rev" or l.hw == "motorway_link":
		return false
	if l.motorway:
		return l.n >= 3 and (where == "inner" and l.i == 0 or where == "outer" and l.i == l.n - 1)
	var hill: bool = not l.ys.is_empty()
	match where:
		"hill": return hill
		"rural": return l.rural and not hill and l.i == l.n - 1
		"city": return not l.rural and not hill and l.i == l.n - 1
		"street": return not l.rural and not hill and l.n == 1 and l.pair   # 兩線道與巷弄
		"major": return not hill and l.major and l.n > 1 and l.i == l.n - 1
		"multi": return not l.rural and l.n > 1 and l.i == l.n - 1 and t._beside(l, -1) >= 0
	return false


func launch(kind: String, i: int, s: float) -> Dictionary:
	var bike: bool = kind in ["ebike", "chair", "rev_bike", "racer", "lost"]
	if kind.begins_with("rev"):
		s = t._lane[i].len - s
		i = reverse(i, bike)
	t._spawn(i, s, bike, kind in BIG)
	var n: Dictionary = t.npcs[-1]
	n.extra = true
	n.mode = kind
	n.quirk = ""
	n.stop = -1.0
	n.weave = false
	n.wander = INF
	n.tailgate = false
	if bike and n.kind in [_kind.courier, _kind.cargo]:
		n.kind = t._scooter_kinds[0]
		n.half = t._kinds[n.kind].half
	if _kind.has(kind):
		_become(n, kind)
	n.vmax = pace(n)
	n.speed = n.vmax * 0.7
	n.slow = PACE.has(kind) and not n.rev or kind == "hog"
	match kind:
		"rev_bike", "rev_car":
			n.rev = true
			n.side = t._lane[i].car_side
			n.side0 = n.side
			n.habit = n.side
			n.hazard = kind == "rev_car"
		"garbage":
			n.mood = 0.0
			for k in 2:   # 騎車追垃圾車的人
				if s - 9.0 - k * 4.0 > 2.0:
					t._spawn(i, s - 9.0 - k * 4.0, true)
					var c: Dictionary = t.npcs[-1]
					c.merge({"extra": true, "mode": "chase", "quirk": "", "weave": false, "wander": INF, "after": n, "speed": 3.0}, true)
		"racer":
			n.half = Vector2(0.35, 0.9)
			n.habit = -1.0
		"procession":
			_seen[kind] = true
	t._choose(n)
	t._place(n)
	return n


## 特殊車輛的車速；換車道、過路口後 Traffic 會照速限重算，這裡再蓋回來
func pace(n: Dictionary) -> float:
	if n.mode == "hog":   # 國道內側龜速
		return t._lane[n.lane].limit / 3.6 * 0.62
	if n.mode == "racer":
		return t._lane[n.lane].limit / 3.6 * 1.5
	return PACE.get(n.mode, n.vmax)


## 逆向用的車道：同一條車道反過來，靠路緣騎；走到底不接任何路，到路口前就停在路邊
func reverse(i: int, bike: bool) -> int:
	if _rev.has([i, bike]):
		return _rev[[i, bike]]
	var l: Dictionary = t._lane[i].duplicate()
	var pts: PackedVector2Array = l.pts.duplicate()
	pts.reverse()
	var ys: PackedFloat32Array = l.ys.duplicate()
	ys.reverse()
	var c := Curve2D.new()
	c.bake_interval = 1.0
	for p in pts:
		c.add_point(p)
	var side := -1.1 if bike else 0.0
	l.merge({"pts": pts, "ys": ys, "curve": c, "ride": c, "len": c.get_baked_length(), "ride_len": c.get_baked_length(), "key": "rev%d%s" % [i, bike], "edge": "rev", "part": "rev",
		"i": 0, "n": 1, "group": "", "ctrl": "", "wait": -1, "bay": -1, "turns": "", "stop": -1.0, "bus": false, "alley": false, "pair": false, "j0": "", "j1": "",
		"start": pts[0], "start_dir": pts[0].direction_to(pts[1]), "end": pts[-1], "end_dir": pts[-2].direction_to(pts[-1]), "front": pts[-1],
		"y0": l.y1, "y1": l.y0, "right": t._lane.size(), "lim": Vector2(-1.35, -0.8), "car_side": side}, true)
	t._lane.append(l)
	t._next.append([])
	_rev[[i, bike]] = t._lane.size() - 1
	return t._lane.size() - 1


# ---------- 停在路邊的車 ----------

func tend(n: Dictionary, dt: float) -> void:
	n.flash = maxf(0.0, n.flash - dt)
	n.blink = maxf(0.0, n.blink - dt)
	var me: Dictionary = t._player
	var rel: Vector2 = n.pos - me.pos
	var ahead: float = rel.dot(me.dir) if n.dir.dot(me.dir) > 0.5 else -1.0   # 玩家從後面過來，離多遠
	match n.mode:
		"wait":   # 玩家還遠時倒數得慢，多半到了才看它開走
			n.parked -= dt * (1.0 if rel.length() < 50.0 else 0.25)
			if n.parked <= 0.0:
				_leave(n)
		"pullout":   # 沒看後方就切出來
			if ahead > 0.0 and absf(rel.dot(me.dir.orthogonal())) < 5.0 and _fair(ahead - 4.0, 25.0):
				_leave(n)
		"door":
			if ahead > 0.0 and absf(rel.dot(me.dir.orthogonal())) < 5.0 and _fair(ahead - 4.0, 12.0):
				n.mode = "opened"
				odd.open_door(n)
		"backout":
			_back_out(n, dt)


## 玩家離 d 公尺遠，夠反應、煞得住，又不會遠到沒感覺（多 span 公尺以內）
func _fair(d: float, span: float) -> bool:
	var v: float = absf(t._player.get("speed", 0.0))
	var need := v * 1.2 + v * v / 16.0 + 3.0
	return v > 2.0 and d > need and d < need + span


func _leave(n: Dictionary) -> void:
	if n.has("spot"):
		n.spot.done = true
	n.parked = 0.0
	n.mode = ""
	n.hazard = false
	n.extra = false
	n.side0 = t.home(n)
	n.blink = 0.0
	t._signal(n, -1, 2.0)


## 從巷子裡倒車出來到大路上，停一下再開回去
func _back_out(n: Dictionary, dt: float) -> void:
	if n.mood == 0.0:
		n.base = n.pos
		if not _fair(n.pos.distance_to(t._player.pos), 20.0):
			return
	var out: bool = n.get("hold", 3.0) > 0.0
	var to: float = move_toward(n.mood, 7.0 if out else 0.01, 1.6 * dt)
	var at: Vector2 = n.base - n.dir * to
	n.hazard = true
	if (at - t._player.pos).length() > 12.0 or not Geom.obb_overlap(at, n.dir, n.half + Vector2.ONE * 0.6, t._player.pos, t._player.dir, t._player.half):
		if not t.npcs.any(func(o): return o.id != n.id and t._touch(at, n.dir, n.half + Vector2.ONE * 0.4, o)):
			n.mood = to
			n.pos = at
	if n.mood >= 7.0:
		n.hold = n.get("hold", 3.0) - dt
	elif not out and n.mood <= 0.011:
		_leave(n)


## 在接大路的巷口停幾台等著倒車出來的車
func add_backouts() -> void:
	var major := {}
	for l in t._lane:
		if l.major and l.n > 1:
			major[l.j0] = true
	for i in t._lane.size():
		var l: Dictionary = t._lane[i]
		if l.alley and l.pair and major.has(l.j0) and l.len > 40.0 and randf() < 0.15:
			odd._spot(i, 5.0, 0.0, "", "backout")


# ---------- 怪習慣 ----------

## 選路口去向：外側直接左轉、內側直接右轉。回傳 true 表示已經決定
func route(n: Dictionary) -> bool:
	var l: Dictionary = t._lane[n.lane]
	if n.mode == "lost" and t._next[n.lane].size() > 0:   # 誤上國道的機車照車道走
		n.next = t._next[n.lane][0].lane
		n.next_turn = 0
		return true
	if n.quirk not in ["cut_left", "cut_right"] or l.n < 2 or l.i < 0 or l.part != "" or l.motorway or randf() < 0.4:
		return false
	var turn := -1 if n.quirk == "cut_left" else 1
	var from: int = t._by_slot.get("%s:%d" % [l.key, 0 if turn == -1 else l.n - 1], n.lane)
	if from == n.lane:
		return false
	for o in t._next[from]:
		if o.turn == turn:
			n.next = t._lane[o.lane].right if n.scooter else o.lane
			n.next_turn = turn
			return true
	return false


## 進路口時的路線：切西瓜左轉走直線切過去；網狀線路口有人會塞在裡面
func link(n: Dictionary) -> Curve2D:
	n.grid = 0.0
	if not n.scooter and randf() < GRID_P and t._map.boxes.any(func(b): return b[0].distance_to(t._lane[n.lane].end) < 25.0):
		n.grid = 4.0
	var base := t._link(n.lane, n.next, n.scooter)
	if n.quirk != "cut_corner" or n.turn != -1:
		return base
	var c := Curve2D.new()
	c.bake_interval = 1.0
	for k in base.point_count:
		c.add_point(base.get_point_position(k), base.get_point_in(k) * 0.3, base.get_point_out(k) * 0.3)
	return c


## 巷口直接衝出：玩家離路口夠近看得到，但還煞得住
func may_dash(n: Dictionary, left: float) -> bool:
	var d: float = t._lane[n.lane].end.distance_to(t._player.pos)
	return left < 10.0 and (d > 60.0 or _fair(d, 60.0))


## 每次重新看路時，依怪習慣調整想開的車速
func speed(n: Dictionary, want: float) -> float:
	if n.mode in ["", "chase"]:
		pass
	elif n.mode != "wait":
		n.vmax = pace(n)
	var l: Dictionary = t._lane[n.lane]
	var left: float = n.len - n.s
	if n.link:
		if n.get("grid", 0.0) > 0.0 and n.s > n.len * 0.4:
			n.grid -= Traffic.SCAN
			return 0.0
		return want
	if n.rev:
		if left < 14.0 and n.speed < 0.3 or n.speed < 0.3 and n.wait > 5.0:   # 到路口前靠邊停下
			n.parked = INF
			n.mode = "stay"
		return minf(want, Traffic._stop_speed(left - 12.0))
	var g: String = t._signals.state(l.group) if l.group != "" else ""
	match n.quirk:
		"hesitate":   # 快到路口突然猶豫
			if g == "G" and left < 18.0 and left > 4.0 and n.mood > 0.0:
				n.mood -= Traffic.SCAN * 1.5
				return minf(want, 1.5)
			if left > 40.0:
				n.mood = 3.0
		"phone":   # 停紅燈滑手機，綠燈亮了沒動；玩家按喇叭才醒
			if g == "R":
				n.mood = 5.0
			elif g == "G" and n.speed < 0.3 and n.mood > 0.0 and left < 30.0:
				n.mood -= Traffic.SCAN
				return 0.0
		"rage":
			if n.get("rage", 0) == 2:
				return minf(want, maxf(t._player.get("speed", 0.0) * 0.4, 2.0))
	if n.mode == "chase" and not n.after.crashed and not n.after.link and n.after.lane == n.lane:   # 跟在垃圾車後面，車停就停
		return minf(want, Traffic._stop_speed(n.after.s - n.s - 7.0))
	return want


## 玩家按喇叭：前面滑手機的人回神
func honked() -> void:
	for n in t.npcs:
		var rel: Vector2 = n.pos - t._player.pos
		if n.quirk == "phone" and rel.length() < 20.0 and rel.dot(t._player.dir) > 0.0:
			n.mood = 0.0


## 每步的動作
func act(n: Dictionary, dt: float) -> void:
	if n.quirk == "lamp" and n.blink <= 0.0:   # 方向燈一直沒關
		n.blink = 0.8
		n.blink_dir = 1 if n.id % 2 == 0 else -1
	if n.hazard and n.blink <= 0.0:
		n.blink = 0.8
	var l: Dictionary = t._lane[n.lane]
	if n.link:
		if n.mode == "gravel" and n.turn == 1:   # 內輪差：車身往內側掃
			n.side0 = 0.8
		return
	if n.mode == "coach" or n.mode == "gravel":   # 大轉彎：轉之前先往外甩
		if n.swing == 0:
			n.side0 = -0.8 if n.next_turn == 1 and n.len - n.s < 25.0 else 0.0
	match n.mode:
		"garbage":
			if n.stop < 0.0:
				n.stop = n.s + randf_range(30.0, 50.0)
				n.dwell = 12.0
				n.mood = 0.0
				if n.stop > n.len - 15.0:
					n.stop = -1.0
			elif Traffic._at_stop(n) and n.mood == 0.0:
				n.mood = 1.0
				if t.crowd:
					for k in 3:   # 提著垃圾站在車道上等
						t.crowd.stand(n.pos - n.dir * (n.half.y + 0.9 + k * 0.7) + n.dir.orthogonal() * (k - 1.2), n.dir, 12.0)
		"racer":   # 壓車切彎：往彎道內側靠，越過中線一點
			n.habit = clampf(n.steer * -8.0, -1.9, 0.9)
			n.bank = lerpf(n.get("bank", 0.0), clampf(n.steer * 6.0, -0.7, 0.7), minf(1.0, dt * 5.0))
	match n.quirk:
		"dart":
			_dart(n, l, dt)
		"uturn":
			_u_turn(n, l, dt)
		"rage":
			_rage(n, l, dt)
		"exit":   # 快到出口才從中線硬切出去
			var k := t._beside(l, 1)
			if l.motorway and k >= 0 and n.len - n.s < 60.0 and n.len - n.s > 20.0:
				for o in t._next[k]:
					if t._lane[o.lane].hw == "motorway_link" or t._next[k].size() > 1 and o != t._next[k][0]:
						if t._shift(n, k, 1, true):
							n.next = o.lane
							n.next_turn = 0
							n.quirk = ""
						break


## 突然切到路邊停下（計程車載客、買東西），一會兒再走
func _dart(n: Dictionary, l: Dictionary, dt: float) -> void:
	if n.stop >= 0.0:
		if n.speed < 0.3 and n.stop - n.s > 2.0:   # 還沒到就被擋住：不停了
			n.stop = -1.0
		return
	n.mood -= dt
	if n.mood > 0.0 or l.motorway or l.alley or l.part == "slow" or n.speed < 3.0:
		return
	var ahead: float = n.speed * n.speed / (2.0 * Traffic.BRAKE) + 8.0
	if n.s + ahead > n.len - 20.0:
		return
	var k := t._beside(l, 1)
	if k >= 0 and not t._shift(n, k, 1, true):
		return
	n.mood = randf_range(20.0, 40.0)
	if t._beside(t._lane[n.lane], 1) < 0:   # 已經在最外側
		n.stop = n.s + ahead
		n.dwell = randf_range(5.0, 9.0)


## 跨雙黃線迴轉：先靠右減速，再甩到對向車道
func _u_turn(n: Dictionary, l: Dictionary, dt: float) -> void:
	if l.motorway or not l.pair or l.i != 0 or l.part != "" or n.len - n.s < 40.0 or n.s < 25.0 or n.swing != 0 or n.stop >= 0.0:
		return
	n.mood -= dt
	if n.mood > 0.0:
		return
	var k := _opposite(n.lane)
	if k < 0:
		n.quirk = ""
		return
	if n.mood > -1.5:   # 準備動作
		n.side0 = 1.1
		n.speed = minf(n.speed, maxf(3.0, n.speed - 5.0 * dt))
		return
	var o: Dictionary = t._lane[k]
	var s: float = o.curve.get_closest_offset(n.pos)
	var at: Vector2 = o.curve.sample_baked(s)
	var d: Vector2 = at.direction_to(o.curve.sample_baked(minf(s + 1.0, o.len)))
	var to: Vector2 = at + Vector2(-d.y, d.x) * U_SIDE
	n.side0 = t.home(n)
	if s > o.len - 25.0 or n.pos.distance_to(to) < (2.0 if n.scooter else UTURN_ROOM) or t._map.crosses_curb(n.pos, to) or not t._lane_clear(k, s, n):
		n.mood = 8.0
		return
	var c := Curve2D.new()
	c.bake_interval = 1.0
	var r: float = n.pos.distance_to(to) * 0.66
	c.add_point(n.pos, Vector2.ZERO, n.dir * r)
	c.add_point(to, d * r * -1.0 if d.dot(n.dir) > 0.0 else -d * r, Vector2.ZERO)
	n.merge({"link": true, "turn": -1, "next": k, "next_turn": 0, "cross": 0, "two": 0, "bay": false, "curve": c, "len": c.get_baked_length(), "s": 0.0, "side": 0.0, "side0": 0.0, "enter": maxf(s, 0.1), "quirk": "", "grid": 0.0}, true)


## 同一條路的對向車道，取最外側
func _opposite(i: int) -> int:
	var l: Dictionary = t._lane[i]
	var mid: Vector2 = l.curve.sample_baked(l.len / 2.0)
	for m in t._map.near("lanes", mid - Vector2.ONE * 12.0, mid + Vector2.ONE * 12.0):
		var k: int = t._ids[m.id]
		if t._lane[k].edge == l.edge and t._lane[k].key != l.key:
			return t._lane[k].right
	return -1


## 逼車：貼著玩家閃燈 → 換道超車 → 切回前面急煞
func _rage(n: Dictionary, l: Dictionary, dt: float) -> void:
	var me: Dictionary = t._player_at
	var v: float = t._player.get("speed", 0.0)
	match n.get("rage", 0):
		0:
			if me.is_empty() or me.lane != n.lane or me.s < n.s or me.s - n.s > 30.0 or v < 5.0:
				return
			n.anger = n.get("anger", 0.0) + dt
			n.vmax = maxf(n.vmax, v + 3.0)
			if n.flash <= 0.0 and fmod(n.anger, 2.0) < dt:
				n.flash = 0.9
			if n.anger > 4.0:
				for di in [-1, 1]:
					var k := t._beside(l, di)
					if k >= 0 and t._shift(n, k, di, true):
						n.rage = 1
						n.back = 0.0
						n.cut = -di
						return
		1:
			n.vmax = v + 6.0
			var rel: Vector2 = n.pos - t._player.pos
			var gap: float = rel.dot(t._player.dir) - n.half.y - t._player.half.y
			if gap > maxf(6.0, v * 0.7):
				var k := t._beside(l, n.cut)
				if k >= 0 and t._shift(n, k, n.cut, true):
					n.rage = 2
					n.anger = 2.5
				else:
					n.rage = 3
			elif rel.length() > 70.0:
				n.rage = 3
		2:
			n.anger -= dt
			if n.anger <= 0.0:
				n.rage = 3
		3:
			n.vmax = l.limit / 3.6 * n.pace


## p 附近有沒有立刻會碰到的車（硬切用）
func room(n: Dictionary, p: Vector2) -> bool:
	var right := Vector2(-n.dir.y, n.dir.x)
	for o in t.npcs + [t._player]:
		if o.get("id", -1) == n.id or absf(o.get("y", 0.0) - n.y) > LaneMap.LEVEL:
			continue
		var rel: Vector2 = o.pos - p
		if absf(rel.dot(n.dir)) < n.half.y + o.half.y + 2.0 + absf(n.speed - o.speed) * 0.5 and absf(rel.dot(right)) < n.half.x + o.half.x + 0.4:
			return false
	return true


# ---------- 繞過障礙 ----------

## 一般車道上的汽車與公車：前面有不會走的東西（或慢車）就借旁邊車道繞過去，過了再回來。
## 旁邊有來車就等，等太久會硬擠
func swing(n: Dictionary, me: int, obs: Array, around: Array) -> void:
	if n.link or n.rev or n.stop >= 0.0 and n.stop - n.s < Traffic.SIGNAL_DIST and n.swing == 0 or n.quirk == "uturn" and n.mood <= 0.0:
		return
	var l: Dictionary = t._lane[n.lane]
	var dir: Vector2 = n.dir.rotated(-n.lean)
	var base := t.home(n)
	var reach: float = 14.0 + n.half.y + n.speed * n.speed / Traffic.BRAKE * 0.7
	var left := base
	var right := base
	var near := INF
	var far := 0.0
	var pace_of := 0.0   # 要繞的東西自己的車速
	for j: int in around:
		var o: Array = obs[j]
		if j == me or absf(o[3] - n.y) > LaneMap.LEVEL:
			continue
		var rel: Vector2 = o[0] - n.pos
		if rel.length_squared() > (reach + 12.0) * (reach + 12.0) or not _to_pass(n, l, o):
			continue
		var off := Traffic._offset(n, o[2] if o.size() < 5 else o[4], rel, dir)
		var gap: float = absf(off.y) - n.half.y - o[1].y
		if gap > (1.5 if off.y < 0.0 else reach):
			continue
		var side: float = n.side + off.x
		var w: float = n.half.x + o[1].x + 0.38
		if absf(side - base) >= w:
			continue
		left = minf(left, side - w)
		right = maxf(right, side + w)
		near = minf(near, maxf(gap, 0.0) if off.y > 0.0 else 0.0)
		far = maxf(far, off.y + o[1].y)
		if o[2] != null and o[2].parked == 0.0 and not Traffic._at_stop(o[2]):
			pace_of = o[2].speed
	if near == INF:
		if n.swing != 0:
			n.swing = 0
			n.side0 = base
		n.waited = 0.0
		return
	var opens := sides(n.lane)
	var want := INF
	for x: float in [left, right]:
		var edge: float = absf(x) + n.half.x
		var open: bool = edge <= HALF_LANE + 0.25 or opens[0 if x < 0.0 else 1] and edge <= HALF_LANE + LANE + 0.25
		if open and (want == INF or absf(x - n.side) < absf(want - n.side)):
			want = x
	if want == INF:
		return
	if n.swing == 0:
		n.waited += Traffic.SCAN if n.speed < 1.0 else 0.0
		if not _strip_clear(n, me, obs, want, far, pace_of):
			return
		t._signal(n, -1 if want < n.side else 1, 2.0)
	n.swing = -1 if want < base else 1
	n.side0 = want


## 要不要繞過它：不會走的一定繞；很慢的車，旁邊有同向車道就超，要跨對向的只有愛超車的人會超（雙黃線也照超）
func _to_pass(n: Dictionary, l: Dictionary, o: Array) -> bool:
	if Traffic.is_block(o):
		return true
	return o[2] != null and o[2].slow and o[2].id != n.id and n.vmax > o[2].vmax * 1.3 and not n.slow and (n.quirk == "bold" or o[2].vmax < 2.0 or t._beside(l, -1) >= 0)


## 這條車道的左、右邊實際上有沒有路可以借（不管標線，NPC 會跨雙黃線）
func sides(i: int) -> Array:
	if not _open.has(i):
		var out := []
		for di: float in [-1.0, 1.0]:
			var at := odd._at(i, t._lane[i].len / 2.0)
			var over: Vector2 = at.pos + at.dir.orthogonal() * LANE * -di
			out.append(not t._map.crosses_curb(at.pos, over) and t._map.near("lanes", over, over, at.y).any(func(m): return Geom.dist_to_polyline(m.center, over) < 1.2))
		_open[i] = out
	return _open[i]


## 要借用的那一條帶狀範圍，在繞完之前會不會有車
func _strip_clear(n: Dictionary, me: int, obs: Array, want: float, far: float, pace_of: float) -> bool:
	var c: Curve2D = n.curve
	var v: float = maxf(n.speed, 4.0)
	var secs: float = (far + n.half.y + 6.0) / maxf(v - pace_of, 2.0)
	var pushy: bool = n.waited > SWING_WAIT
	var lo: float = minf(want, n.side) - n.half.x - 0.2
	var hi: float = maxf(want, n.side) + n.half.x + 0.2
	if want < n.side:
		hi = n.side - n.half.x
	else:
		lo = n.side + n.half.x
	for j in obs.size():
		if j == me:
			continue
		var o: Array = obs[j]
		var rel: Vector2 = o[0] - n.pos
		if absf(o[3] - n.y) > LaneMap.LEVEL or rel.length_squared() > 160.0 * 160.0:
			continue
		var s: float = c.get_closest_offset(o[0])   # 沿車道量，彎道上才不會看錯來車在哪一邊
		var p := c.sample_baked(s)
		var d := (c.sample_baked(minf(s + 1.0, n.len)) - c.sample_baked(maxf(s - 1.0, 0.0))).normalized()
		var side: float = (o[0] - p).dot(Vector2(-d.y, d.x))
		var along: float = s - n.s + (o[0] - p).dot(d)
		if side + o[1].x < lo or side - o[1].x > hi:
			continue
		var u := 0.0
		if j == t._player_obs:
			u = t._player.get("speed", 0.0) * t._player.dir.dot(d)
		elif o[2] != null:
			u = o[2].speed * o[2].dir.dot(d)
		var gap: float = absf(along) - n.half.y - o[1].y
		if along > 0.0:
			if u < -0.5 and gap < ((v - u) * secs * 0.8 + 3.0 if not pushy else far + 10.0 - u):   # 對向來車
				return false
			if u >= -0.5 and gap < (far if u < 1.0 and not pushy else 2.0):
				return false
		elif gap < (0.5 if pushy else 1.0 + maxf(0.0, u - n.speed) * 2.5):
			return false
	return true
