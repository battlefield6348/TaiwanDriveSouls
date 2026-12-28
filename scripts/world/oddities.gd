class_name Oddities
extends Node3D
## 台灣怪狀裡「在路上」的東西：占道物件、坑洞稻穀等路面、國道掉落物、落石與動物，每局隨機擺放。
## 停在路邊的車是 NPC（spots，靠近才生成，由 Quirks 管），這裡只決定位置。
## 擋住車道的東西只放在旁邊有同向車道、或中線可以合法跨越的地方，玩家一定有合法的走法。

## half：半寬半長；solid：撞上算車禍；light：撞飛；flat：路面，輾過才有影響；都沒有就只是擋視線
const KINDS := {
	"cone": {"half": Vector2(0.17, 0.17), "how": "light", "max": 60}, "pot": {"half": Vector2(0.25, 0.25), "how": "light"},
	"chair": {"half": Vector2(0.2, 0.2), "how": "light"}, "cartons": {"half": Vector2(0.4, 0.3), "how": "light"},
	"rubble": {"half": Vector2(0.45, 0.8), "how": "solid"}, "vendor": {"half": Vector2(0.55, 0.9), "how": "solid"},
	"tent": {"half": Vector2(1.45, 4.5), "how": "solid"}, "barrier": {"half": Vector2(1.1, 0.2), "how": "solid"},
	"pole": {"half": Vector2(0.15, 0.15), "how": "solid"}, "door": {"half": Vector2(0.47, 0.06), "how": "solid"},
	"flags": {"half": Vector2(0.05, 2.8), "how": "view"},
	"mattress": {"half": Vector2(0.75, 0.95), "how": "solid"}, "pallet": {"half": Vector2(0.55, 0.6), "how": "solid"}, "tire": {"half": Vector2(0.4, 0.5), "how": "light"},
	"rock": {"half": Vector2(0.4, 0.4), "how": "solid"},
	"pothole": {"half": Vector2(0.35, 0.35), "how": "flat"}, "manhole": {"half": Vector2(0.35, 0.35), "how": "flat"},
	"rice": {"half": Vector2(0.8, 9.0), "how": "flat"}, "ghost": {"half": Vector2(1.4, 14.0), "how": "view"},
	"dog": {"half": Vector2(0.15, 0.4), "how": "beast"}, "monkey": {"half": Vector2(0.2, 0.2), "how": "beast"},
}
## 每種路段會出現什麼，數字是相對比例；[間距（公尺）, {種類: 比例}]
const MIX := {
	"wide": [100.0, {"double": 3, "load": 2, "row": 3, "shop": 2, "door": 2, "place": 2, "vendor": 2, "work": 2, "argue": 1, "manhole": 2, "pothole": 2, "ghost": 1, "flags": 1}],
	"narrow": [100.0, {"row": 2, "shop": 3, "door": 3, "wait": 2, "place": 3, "vendor": 2, "tent": 1, "pole": 2, "manhole": 2, "pothole": 2, "flags": 1}],
	"closed": [100.0, {"edge": 3, "manhole": 2, "pothole": 2, "ghost": 2, "flags": 1}],   # 旁邊不能借道：只放占一點邊的
	"rural": [250.0, {"rice": 3, "pothole": 3, "pole": 2, "vendor": 1, "dogs": 3, "row": 1}],
	"hill": [200.0, {"rock": 4, "monkeys": 3, "pothole": 2}],
	"motorway": [4000.0, {"mattress": 2, "tire": 4, "pallet": 2}],
}
const NEAR := 200.0          # 多遠內才畫
const ACTIVE := 60.0         # 多遠內才做碰撞與觸發
const GAP_START := 22.0      # 離車道兩端多遠內不放（路口、停等區）
const GAP_END := 30.0
const CORNER_P := 0.12      # 路口轉角（10 公尺內）有車違停的比例
const FALL_V := 40.0 / 3.6   # 機車壓到坑洞時，快過這個會摔車
const SLIP_V := 25.0 / 3.6   # 機車在稻穀上，快過這個又煞車或轉向會摔車
const RICE_GRIP := 0.45
const DOG_V := 3.5
const FLEE_V := 4.5

var items: Array = []    # {kind, pos, dir, y, half, block: NPC 要不要繞, vel, spin, up, ...}
var spots: Array = []    # 停在路邊的車 {lane, s, side, model, mode, secs, id: 目前的 NPC, done}
var _map: LaneMap
var _t: Traffic
var _mm := {}            # 種類 -> {mm, buf}
var _near: Array = []
var _refresh := 0.0


## start：玩家的出生點，附近先不放
func setup(m: LaneMap, t: Traffic, start: Vector2) -> void:
	_map = m
	_t = t
	for kind in KINDS:
		var count: int = KINDS[kind].get("max", 16)
		var buf := PackedFloat32Array()
		buf.resize(count * 12)
		_mm[kind] = {"mm": MeshUtil.multimesh(self, OddMeshes.item(kind), count), "buf": buf}
	for i in t._lane.size():
		_place_on(i, start)
	for b in m.bus_stops:
		if randf() < 0.35 and passable(b.lane, b.s):
			_spot(b.lane, b.s + 3.0, 0.7, "", "stay")
	look(start)


## 這條車道屬於哪種路段；"" 表示不放
func area(i: int, s: float) -> String:
	var l: Dictionary = _t._lane[i]
	if l.i < 0 or l.hw == "motorway_link" or l.i != l.n - 1 and not l.motorway:
		return ""
	if l.motorway:
		return "motorway" if l.n >= 3 else ""
	if l.part == "rev" or l.len < GAP_START + GAP_END:
		return ""
	if not l.ys.is_empty():
		return "hill"
	if not l.pair:   # 單行巷只有一條車道寬，放了就過不去
		return ""
	if not [s - 9.0, s, s + 9.0].all(func(x): return passable(i, x)):   # 占道的東西有長度，前後都要能借道
		return "closed"
	return "wide" if l.n > 1 else ("rural" if l.rural else "narrow")


## 從車道 i 的 s 處能不能合法借左邊的車道：左邊有車道，中間沒有路緣，線也不是實線
func passable(i: int, s: float) -> bool:
	var at := _at(i, s)
	var over: Vector2 = at.pos + at.dir.orthogonal() * 3.3
	return not _map.crosses_curb(at.pos, over) \
		and _map.near("lanes", over, over, at.y).any(func(l): return Geom.dist_to_polyline(l.center, over) < 1.2) \
		and not _map.near("lines", at.pos, over, at.y).any(func(l): return l.style not in ["dashed", "yellow_dashed"] and Geom.polyline_crossing(l.pts, at.pos, over) >= 0)


## 車道 i 上 s 公尺、往右 side 公尺的位置
func _at(i: int, s: float, side := 0.0) -> Dictionary:
	var l: Dictionary = _t._lane[i]
	var p: Vector2 = l.curve.sample_baked(s)
	var d := p.direction_to(l.curve.sample_baked(s + 1.0)) if s + 1.0 < l.len else (l.curve.sample_baked(s - 1.0) as Vector2).direction_to(p)
	return {"pos": p + Vector2(-d.y, d.x) * side, "dir": d, "y": LaneMap.y_on(l.pts, l.ys, p)}


func _straight(i: int, s: float) -> bool:
	return _at(i, maxf(s - 15.0, 0.0)).dir.dot(_at(i, minf(s + 15.0, _t._lane[i].len - 1.0)).dir) > 0.97


func _place_on(i: int, start: Vector2) -> void:
	var where := area(i, _t._lane[i].len / 2.0)
	if where == "":
		return
	var l: Dictionary = _t._lane[i]
	var gap: float = MIX[where][0] * maxf(1.0 - (GAP_START + GAP_END) / l.len, 0.3)   # 兩端不放，中間放密一點補回來
	if randf() < CORNER_P and area(i, 10.0) in ["wide", "narrow"] and _at(i, 10.0).pos.distance_to(start) > 40.0:
		put("corner", i, 10.0)
	var s := GAP_START + randf() * gap
	while s < l.len - GAP_END:
		var here := area(i, s)
		if here != "" and _at(i, s).pos.distance_to(start) > 40.0 and (_straight(i, s) or here == "hill") and absf(l.stop - s) > 25.0:
			put(_pick(MIX[here][1]), i, s)
		s += gap * randf_range(0.7, 1.3)


static func _pick(weights: Dictionary) -> String:
	var r: float = randf() * weights.values().reduce(func(a, b): return a + b)
	for k in weights:
		r -= weights[k]
		if r < 0.0:
			return k
	return weights.keys()[-1]


## 在車道 i 的 s 處放一處怪狀
func put(what: String, i: int, s: float) -> void:
	var l: Dictionary = _t._lane[i]
	match what:
		"double":   # 併排：占掉大半條車道
			_spot(i, s, 0.35, "", "stay", INF, true)
		"wait":   # 只有一條車道的路上臨停：等一下就會走
			_spot(i, s, 0.4, "", "wait", randf_range(12.0, 25.0), true)
		"load":
			_spot(i, s, 0.35, ["truck", "delivery"].pick_random(), "stay", INF, true)
			item("cartons", i, s - 3.6, 0.9)
		"row":   # 紅線整排：一般車、排班計程車或廢棄車
			var kind: String = ["", "", "taxi", "junk"].pick_random()
			for k in 1 if kind == "junk" else 3:
				if s + k * 5.4 < l.len - GAP_END + 8.0:
					_spot(i, s + k * 5.4, 1.1, kind, "stay")
		"corner":
			_spot(i, s, 1.1, "", "stay")
		"shop":
			_spot(i, s, 1.1, "", "pullout")
		"door":
			_spot(i, s, 1.1, "", "door")
		"argue":   # 擦撞後兩台車停在路中間理論
			_spot(i, s, 0.0, "", "argue", INF, true)
			_spot(i, s + 4.9, 0.1, "", "stay", INF, true)
		"place", "edge":
			var kind: String = ["cone", "pot", "chair"].pick_random() if what == "edge" or randf() < 0.75 else "rubble"
			for k in 1 if kind == "rubble" else 3:
				item(kind, i, s + k * 1.8, 1.35, true)
		"vendor":
			item("vendor", i, s, 1.4, true)
		"tent":
			item("tent", i, s, 0.6, true)
			item("cone", i, s - 6.0, 0.0, true)
		"work":
			for k in 5:
				item("cone", i, s - 9.0 + k * 2.2, 1.3 - k * 0.6)
			item("barrier", i, s + 2.5, 0.5, true)
			item("manhole", i, s + 5.0, 0.2)
			item("barrier", i, s + 8.0, 0.5, true)
		"pole":
			item("pole", i, s, 1.4, true)
		"flags":
			item("flags", i, l.len - 6.0, 2.3)
		"pothole":
			item("pothole", i, s, [-0.7, 0.7].pick_random())
			item("cone", i, s - 0.9, 1.35)
		"manhole":
			item("manhole", i, s, [-0.7, 0.0, 0.7].pick_random())
		"rice":
			item("rice", i, s, 0.85)
			for z: float in [-9.5, 9.5]:
				item("cone", i, s + z, 1.4)
		"ghost":
			item("ghost", i, s, 0.0)
		"rock":
			item("rock", i, s, 1.2, true)
			item("rock", i, s + 4.0, 1.45, true)
		"mattress", "pallet", "tire":
			item(what, i, s, 0.0, what != "tire")
		"dogs":
			for k in randi_range(1, 3):
				item("dog", i, s + k * 1.1, 2.1)
		"monkeys":
			for k in 3:
				item("monkey", i, s + k * 1.3, 0.3 + k * 0.5, true)


func item(kind: String, i: int, s: float, side: float, block := false) -> Dictionary:
	var it := _at(i, s, side)
	it.merge({"kind": kind, "lane": i, "s": s, "side": side, "half": KINDS[kind].half, "block": block, "vel": Vector2.ZERO, "up": 0.0, "lift": 0.0, "spin": 0.0, "state": "", "t": 0.0, "on": false})
	items.append(it)
	return it


## hazard：閃雙黃燈
func _spot(i: int, s: float, side: float, model: String, mode: String, secs := INF, hazard := false) -> void:
	spots.append({"lane": i, "s": s, "side": side, "model": model, "mode": mode, "secs": secs, "hazard": hazard, "pos": _at(i, s).pos, "id": -1, "done": false})


## 停著的車打開左前車門
func open_door(n: Dictionary) -> void:
	var left: Vector2 = n.dir.orthogonal()
	items.append({"kind": "door", "lane": n.lane, "s": n.s + 0.7, "side": n.side - n.half.x - 0.42, "pos": n.pos + left * (n.half.x + 0.42) + n.dir * 0.7, "dir": n.dir, "y": n.y, "half": KINDS.door.half, "block": true,
		"vel": Vector2.ZERO, "up": 0.0, "lift": 0.0, "spin": 0.0, "state": "", "t": 6.0, "on": false})
	_refresh = 0.0


## 重新找玩家附近的東西；NPC 要繞的交給 Traffic
func look(p: Vector2) -> void:
	_near = items.filter(func(o): return o.pos.distance_squared_to(p) < NEAR * NEAR)
	_t.blocks = _near.filter(func(o): return o.block).map(func(o): return [o.pos, o.half, null, o.y, o])


## 每步更新：動物與撞飛的東西。me：{pos, dir, half, speed, y}
func step(dt: float, me: Dictionary, horn: bool, scooter: bool) -> void:
	_refresh -= dt
	if _refresh <= 0.0:
		_refresh = 0.5
		look(me.pos)
	for o in _near:
		if o.kind == "door":
			o.t -= dt
			if o.t <= 0.0:
				items.erase(o)
				_refresh = 0.0
		elif KINDS[o.kind].how == "beast":
			_beast(o, dt, me, horn, scooter)
		if o.vel != Vector2.ZERO:
			o.pos += o.vel * dt
			o.lift = maxf(0.0, o.lift + o.up * dt)
			o.up -= 9.8 * dt
			if KINDS[o.kind].how == "light":   # 撞飛的落地後滑一小段停住
				o.spin += dt * 9.0 * float(o.lift > 0.0)
				o.vel = o.vel.move_toward(Vector2.ZERO, (2.0 if o.lift > 0.0 else 9.0) * dt)


## 狗：機車慢慢經過就追，否則從路邊竄出，到路中間猶豫一下再跑掉。猴子：坐在路上，靠近或按喇叭才慢慢走開。
## 竄出的時機留了 1.2 秒反應加上煞車的距離
func _beast(o: Dictionary, dt: float, me: Dictionary, horn: bool, scooter: bool) -> void:
	var rel: Vector2 = o.pos - me.pos
	var ahead := rel.dot(me.dir)
	var need: float = me.speed * 1.2 + me.speed * me.speed / 20.0 + 5.0
	var left: Vector2 = o.dir.orthogonal()
	if absf(o.y - me.y) > LaneMap.LEVEL:
		return
	o.t -= dt
	match o.state:
		"":
			if o.kind == "monkey":
				if rel.length() < 12.0 or horn and rel.length() < 35.0:
					o.state = "flee"
					o.t = randf_range(0.2, 1.2)
			elif scooter and me.speed > 2.0 and me.speed < 11.0 and rel.length() < 12.0:
				o.state = "chase"
				o.t = 5.0
			elif me.speed > (11.0 if scooter else 4.0) and ahead > need and ahead < need + 6.0 and absf(rel.dot(me.dir.orthogonal())) < 9.0:
				o.state = "dash"
				o.vel = left * DOG_V
				o.t = 0.7
		"dash":
			if o.t <= 0.0:
				o.state = "pause"
				o.t = 0.8
				o.vel = Vector2.ZERO
		"pause":
			if o.t <= 0.0:
				o.state = "gone"
				o.t = 3.0
				o.vel = left * FLEE_V
		"flee":
			if o.t <= 0.0:
				o.block = false
				o.state = "gone"
				o.t = 1.5
				o.vel = -left * FLEE_V
		"chase":   # 跟在機車旁邊跑，不會真的咬上來
			var want: Vector2 = me.pos + me.dir.orthogonal() * -1.3 - me.dir * 0.8 - o.pos
			o.vel = want.limit_length(1.0) * minf(6.5, me.speed + 1.5)
			if o.t <= 0.0 or me.speed > 11.0:
				o.state = "gone"
				o.t = 2.0
				o.vel = -me.dir * 1.5
		"gone":
			if o.t <= 0.0:
				o.vel = Vector2.ZERO
				o.state = "done"
				o.pos += Vector2(0, 99999)   # 跑遠了
	if o.vel.length() > 0.1:
		o.lift = absf(sin(o.t * 12.0)) * 0.1


## 玩家碰到什麼。回傳車禍規則 id、"bump"（慢速被擋下）或 ""；撞飛、顛簸、打滑直接作用在 v 上
func touch(v: Vehicle, prev: Dictionary, cur: Dictionary, crash_v: float) -> String:
	var c := Geom.v2(cur.pos)
	var f := Geom.forward_of(cur.yaw)
	var h := Vector2(v.spec.size.x / 2, v.spec.size.z / 2)
	var speed := maxf(absf(prev.speed), absf(cur.speed))
	var bike: bool = v.kind == "scooter"
	var out := ""
	v.grip = 1.0
	for o in _near:
		if absf(o.y - cur.pos.y) > LaneMap.LEVEL or o.pos.distance_squared_to(c) > ACTIVE * ACTIVE:
			continue
		var how: String = KINDS[o.kind].how
		var hit: bool = how != "view" and Geom.obb_overlap(c, f, h, o.pos, o.dir, o.half)
		var fresh: bool = hit and not o.on
		o.on = hit
		if not hit:
			continue
		match how:
			"light":
				if fresh and speed > 0.5:
					o.vel = f * speed * signf(cur.speed) * 0.7 + f.orthogonal() * randf_range(-2.0, 2.0)
					o.up = minf(4.0, speed * 0.3)
					o.block = false
					v.jolt(0.1 + speed / 40.0)
					v.speed *= 0.9
			"flat":
				if o.kind == "rice":
					v.grip = RICE_GRIP
					if bike and speed > SLIP_V and (cur.brake or absf(cur.steer) > 0.25):
						out = "fall"
				elif fresh:
					var deep: bool = o.kind == "pothole"
					v.jolt((0.3 if deep else 0.12) + speed / (30.0 if deep else 60.0))
					if deep:
						v.speed *= 0.85
						if bike and speed > FALL_V:
							out = "fall"
			"solid", "beast":
				if (o.pos - c).dot(f) * cur.speed < 0.0 or absf(cur.speed) < 0.05:   # 正在離開，或停著時自己靠過來
					continue
				if how == "beast":
					if speed >= SLIP_V:
						out = "hit_animal"
				else:
					out = "hit_object" if speed >= crash_v else "bump"
	return out


## 停在車道中的理由：前面被東西擋住
func positions() -> Array:
	return _near.filter(func(o): return o.block).map(func(o): return o.pos)


func _process(_dt: float) -> void:
	_draw()


func _draw() -> void:
	var counts := {}
	for o in _near:
		var m: Dictionary = _mm[o.kind]
		var i: int = counts.get(o.kind, 0)
		if i >= m.mm.instance_count:
			continue
		var face: Vector2 = o.vel.normalized() if KINDS[o.kind].how == "beast" and o.vel.length() > 0.1 else o.dir
		var basis := Basis(Vector3.UP, atan2(-face.x, -face.y)) * Basis(Vector3.RIGHT, o.spin)
		MeshUtil.mm_put(m.buf, i, Transform3D(basis, Vector3(o.pos.x, o.y + o.lift, o.pos.y)))
		counts[o.kind] = i + 1
	for kind in _mm:
		var n: int = counts.get(kind, 0)
		if n > 0:
			_mm[kind].mm.buffer = _mm[kind].buf
		_mm[kind].mm.visible_instance_count = n


## 重播用，格式同 Traffic.snapshot
func snapshot() -> Array:
	return _mm.values().map(func(m): return [m.mm.visible_instance_count, m.buf.duplicate() if m.mm.visible_instance_count > 0 else m.buf])


func show_snapshot(snap: Array) -> void:
	set_process(false)
	var i := 0
	for m in _mm.values():
		m.mm.buffer = snap[i][1]
		m.mm.visible_instance_count = snap[i][0]
		i += 1
