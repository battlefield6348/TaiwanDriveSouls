class_name RuleEngine
## 每個物理幀比對前後兩個車輛狀態，找出違規。規則的說明、罰則在 data/rules.json；
## 這裡只放可重用的判定器（越線、號誌、方向燈、燈光）。
##
## 車輛狀態 snapshot：{t, pos: Vector3, yaw, speed, kind, half_len, turn, turn_age, hazard, fog_front, fog_rear, belt}

const SIGNAL_MIN_AGE := 1.0   # 跨線時方向燈至少已亮幾秒（遊戲判定，法規僅寫「先顯示」）
const CLEAR_DIST := 1.0       # 跨線後車身中心離線多遠才算變換完成
const DEDUPE_SEC := 360.0     # 同一規定 6 分鐘內未經路口只罰一次
const STOP_SPEED := 0.3
const OVERHANG_MAX := 4.0     # 越過自己停止線多遠內算「停等越線」（再往前就是進入路口）
const HALT_BEFORE := 8.0      # 停車再開：車頭停在停止線前這麼遠內才算有停（遊戲判定）
const HALT_FRESH := 30.0      # 停下後幾秒內越線才算數
const WRONG_SEC := 1.0        # 與車道方向相反行駛超過幾秒算逆向（遊戲判定）
const BAN_SEC := 1.0          # 機車在禁行機車車道行駛超過幾秒算違規（遊戲判定）
const SPEED_TOL := 10.0       # 超過速限未逾 10 公里不記（處理細則 §12 第1項第11款得勸導免罰）
const SPEED_SEC := 2.0        # 超速持續幾秒才記（剛開進速限較低的路段要有時間減速，遊戲判定）
const SPEED_RULES := {false: ["speeding", "speeding_20", "speeding_40", "speeding_60"],   # 一般道路、國道，各級距每 20 公里
	true: ["speeding_highway", "speeding_highway_20", "speeding_40", "speeding_60"]}
const MAJOR_SEC := 3.0        # 支線道越線時，幹線道的車幾秒內會到路口算沒讓（遊戲判定）
const TURN_MIN := deg_to_rad(45)       # 轉向超過這個角度才算轉彎，小於 STRAIGHT_MAX 才算直行；中間的斜路口不判
const STRAIGHT_MAX := deg_to_rad(25)
const TURN_MAX := deg_to_rad(150)      # 再大就是迴車，另有規定
const BOX_SEC := 1.0          # 在網狀線內停住超過幾秒算違規
const CURB_SEC := 3.0         # 紅線旁停住超過幾秒算臨時停車（遊戲判定）
const CURB_NEAR := 1.0        # 車身中心離紅線多近算「靠邊停」（在車道中間排隊約 1.4m）
const QUEUE_LOOK := 25.0      # 前方這麼遠內有自己方向的停止線＝在路口前排隊，不算

var rules: Dictionary
var map: LaneMap
var signal_state: Callable    # func(group: String) -> "R" / "Y" / "G"
var major_coming := Callable()   # func(路口 id, 秒數) -> bool：幹線道有沒有車快到了；沒有 NPC 的地圖不設
var intersections := 0        # 經過路口次數（越過進入路口的停止線）
var _last := {}               # rule_id -> {t, inter}
var _watch := {}              # 變換車道中：{pts, dir}
var _stopped_for := 0.0
var _overhang_done := false
var _fog_done := false
var _halt_front := Vector2.INF   # 最近一次停住時的車頭位置
var _halt_t := -INF
var _box_done := false
var _curb_done := false
var _two_stage := {}          # 機車越過兩段式左轉路口的停止線：{dir, t}
var _wait_done := false
var _wrong_for := 0.0
var _on_highway := false
var _ban_for := 0.0
var _from := {}               # 最近開過的車道，以及離開時已亮夠久的方向燈
var _from_turn := 0
var _speed_tier := -1         # 目前的超速級距，-1＝沒超速
var _speed_for := 0.0         # 在這個級距（或更高）持續幾秒
var _speeding := {}           # 最近一次超速違規：{v, tier, t, inter, on: 還沒降下來}
var _belt_done := []           # 這次沒繫安全帶期間已記過的違規


func _init(rule_data: Dictionary, lane_map: LaneMap, state_fn: Callable) -> void:
	rules = rule_data.rules
	map = lane_map
	signal_state = state_fn


## 回傳本幀成立的違規：[{id, t, pos, yaw}]
func step(prev: Dictionary, cur: Dictionary) -> Array:
	var out: Array = []
	var dt: float = cur.t - prev.t
	var p1 := Geom.v2(prev.pos)
	var p2 := Geom.v2(cur.pos)
	var fwd := Geom.forward_of(cur.yaw)
	var f1: Vector2 = p1 + Geom.forward_of(prev.yaw) * prev.half_len
	var f2: Vector2 = p2 + fwd * cur.half_len
	if absf(cur.speed) <= STOP_SPEED:
		_halt_front = f2
		_halt_t = cur.t
	_check_red_light(f1, f2, cur, out)
	if cur.pos.y < LaneMap.LEVEL:   # 網狀線、槽化線、待轉區都在平面道路，從上方橋面經過不算
		_check_box(p2, cur, out)
		_check_hatch(p2, cur, out)
		_check_two_stage(p2, fwd, cur, out)
		_check_wait_box(p2, cur, out)
		_check_sidewalk(p1, p2, cur, out)
	_check_overhang(f2, fwd, cur, dt, out)
	_check_red_curb(p2, fwd, cur, out)
	_check_lines(p1, p2, fwd, cur, out)
	if cur.kind == "scooter" and _in_any(map.waits, p2):   # 兩段式左轉：進待轉區後不再算從原車道轉彎
		_from = {}
	var lane := map.lane_at(p2, cur.pos.y)
	if not lane.is_empty():   # 路口內、路肩上：維持前一刻的狀態
		_check_direction(lane, p2, fwd, cur, dt, out)
		_check_scooter_ban(lane, cur, dt, out)
		_check_speed(lane, cur, dt, out)
		_check_turn(lane, p2, fwd, cur, out)
	_check_watch(p2, cur, out)
	_check_fog(cur, out)
	_check_belt(cur, out)
	return out


## 由外部（需要 NPC 資訊的判定）回報違規，一樣套用車種與重複處罰限制
func report(id: String, s: Dictionary) -> Array:
	var out: Array = []
	_emit(id, s, out)
	return out


func _emit(id: String, s: Dictionary, out: Array) -> void:
	if not s.kind in rules[id].vehicles:
		return
	var last = _last.get(id)
	if last and s.t - last.t < DEDUPE_SEC and last.inter == intersections:
		return
	_last[id] = {"t": s.t, "inter": intersections}
	out.append({"id": id, "t": s.t, "pos": s.pos, "yaw": s.yaw})


## 車頭越過「進入路口」的停止線（機慢車停止線，或唯一的停止線）
func _check_red_light(f1: Vector2, f2: Vector2, s: Dictionary, out: Array) -> void:
	for l in map.near("stops", f1, f2, s.pos.y):
		if l.kind == "car" or (f2 - f1).dot(l.dir) <= 0 or not Geom.crosses(f1, f2, l.a, l.b):
			continue
		intersections += 1
		if l.two_stage and s.kind == "scooter":
			_two_stage = {"dir": l.dir, "t": s.t}
		if signal_state.call(l.group) == "R":
			_emit("red_light", s, out)
		elif (l.ctrl == "stop" or l.ctrl == "flash_red") and not _halted_at(l, s.t):
			_emit("stop_sign", s, out)
		elif l.ctrl != "" and major_coming.is_valid() and not _from.is_empty() and major_coming.call(_from.j1, MAJOR_SEC):
			_emit("no_yield_major", s, out)


## 越線前有沒有在這條停止線前停住過（車頭在線前 HALT_BEFORE 內、線的左右範圍內）
func _halted_at(l: Dictionary, t: float) -> bool:
	if t - _halt_t > HALT_FRESH:
		return false
	var before: float = (l.a - _halt_front).dot(l.dir)
	var along: float = (_halt_front - l.a).dot((l.b - l.a).normalized())
	return before > -0.5 and before < HALT_BEFORE and along > -1.5 and along < l.a.distance_to(l.b) + 1.5


## 路口紅線（禁止臨時停車線）旁靠邊停住超過 CURB_SEC；前方有自己方向的停止線（路口前排隊）不算
func _check_red_curb(p: Vector2, fwd: Vector2, s: Dictionary, out: Array) -> void:
	if absf(s.speed) > STOP_SPEED:
		_curb_done = false
		return
	if _stopped_for < CURB_SEC or _curb_done:
		return
	var near := false
	for l in map.near("lines", p - Vector2.ONE * CURB_NEAR, p + Vector2.ONE * CURB_NEAR, s.pos.y):
		if l.style == "red" and Geom.dist_to_polyline(l.pts, p) < CURB_NEAR:
			near = true
			break
	if not near:
		return
	for l in map.near("stops", p, p + fwd * QUEUE_LOOK, s.pos.y):
		var ahead: float = ((l.a + l.b) / 2 - p).dot(fwd)
		if fwd.dot(l.dir) > 0.7 and ahead > 0 and ahead < QUEUE_LOOK:
			return
	_curb_done = true
	_emit("red_curb_stop", s, out)


## 兩段式左轉路口：機車越過停止線後 20 秒內車頭轉向左方（與原方向的左側夾角 < 37°），
## 轉過去時不在待轉區內＝直接左轉
func _check_two_stage(p: Vector2, fwd: Vector2, s: Dictionary, out: Array) -> void:
	if _two_stage.is_empty():
		return
	if s.t - _two_stage.t > 20.0:
		_two_stage = {}
		return
	var d: Vector2 = _two_stage.dir
	if fwd.dot(Vector2(d.y, -d.x)) < 0.8:
		return
	_two_stage = {}
	if not _in_any(map.waits, p):
		_emit("scooter_direct_left", s, out)


## 車身中心越過路緣開上人行道；開回車道不算，分隔島由黃線判定
func _check_sidewalk(p1: Vector2, p2: Vector2, s: Dictionary, out: Array) -> void:
	for c in map.near("curbs", p1, p2):
		var i := -1 if c.island else Geom.polyline_crossing(c.pts, p1, p2)
		if i >= 0 and Geom.side(c.pts[i], c.pts[i + 1], p1) < 0:
			_emit("sidewalk", s, out)
			return


## 汽車在待轉區內停住超過 1 秒
func _check_wait_box(p: Vector2, s: Dictionary, out: Array) -> void:
	if absf(s.speed) > STOP_SPEED:
		_wait_done = false
		return
	if _stopped_for < 1.0 or _wait_done or not _in_any(map.waits, p):
		return
	_wait_done = true
	_emit("car_in_wait_box", s, out)


static func _in_any(polys: Array, p: Vector2) -> bool:
	for poly in polys:
		if poly[0].distance_squared_to(p) < 400.0 and Geometry2D.is_point_in_polygon(p, poly):
			return true
	return false


## 車身中心進入槽化線範圍（設置規則 §171：禁止跨越）
func _check_hatch(p: Vector2, s: Dictionary, out: Array) -> void:
	for poly in map.hatches:
		if poly[0].distance_squared_to(p) < 400.0 and Geometry2D.is_point_in_polygon(p, poly):
			_emit("cross_channel", s, out)
			return


## 網狀線範圍內停住超過 BOX_SEC（車身中心在範圍內）
func _check_box(p: Vector2, s: Dictionary, out: Array) -> void:
	if absf(s.speed) > STOP_SPEED:
		_box_done = false
		return
	if _stopped_for < BOX_SEC or _box_done:   # _stopped_for 由 _check_overhang 累計（上一幀的值）
		return
	for poly in map.boxes:
		if Geometry2D.is_point_in_polygon(p, poly):
			_box_done = true
			_emit("box_stop", s, out)
			return


## 紅燈停住超過 1 秒，車頭越過自己車種的停止線（汽車停止線在機慢車停等區後方）
func _check_overhang(f: Vector2, fwd: Vector2, s: Dictionary, dt: float, out: Array) -> void:
	if absf(s.speed) > STOP_SPEED:
		_stopped_for = 0.0
		_overhang_done = false
		return
	_stopped_for += dt
	if _stopped_for < 1.0 or _overhang_done:
		return
	var own := "car" if s.kind == "car" else "scooter"   # 只有一條停止線的路口為 "all"，兩種車都適用
	for l in map.near("stops", f - Vector2.ONE * 5, f + Vector2.ONE * 5, s.pos.y):
		if (l.kind != own and l.kind != "all") or fwd.dot(l.dir) < 0.7 or signal_state.call(l.group) != "R":
			continue
		var beyond: float = (f - l.a).dot(l.dir)
		var along: float = (f - l.a).dot((l.b - l.a).normalized())
		if beyond > 0 and beyond < OVERHANG_MAX and along > -0.5 and along < l.a.distance_to(l.b) + 0.5:
			_overhang_done = true
			_emit("stop_overhang", s, out)


func _check_lines(p1: Vector2, p2: Vector2, fwd: Vector2, s: Dictionary, out: Array) -> void:
	for l in map.near("lines", p1, p2, s.pos.y):
		var i := Geom.polyline_crossing(l.pts, p1, p2)
		if i < 0:
			continue
		var a: Vector2 = l.pts[i]
		var b: Vector2 = l.pts[i + 1]
		match l.style:
			"double_yellow", "yellow_solid":   # 單黃實線在分隔島與左轉車道旁，同樣是分向限制線（§165）
				_emit("cross_double_yellow", s, out)
			"solid", "double_white":
				_emit("cross_no_change_line", s, out)
			"single_side":
				var on_left := Geom.side(a, b, p1) < 0
				if on_left == (l.dashed_side == "left"):
					_lane_change(l.pts, a, b, p1, fwd, s, out)
				else:
					_emit("cross_no_change_line", s, out)
			"shoulder":
				_emit("highway_shoulder", s, out)
			"dashed":
				_lane_change(l.pts, a, b, p1, fwd, s, out)


## 單行道逆向；國道上機車進入、逆向與倒車。每次進入國道、每次開始逆向各判一次
func _check_direction(lane: Dictionary, p: Vector2, fwd: Vector2, s: Dictionary, dt: float, out: Array) -> void:
	var highway: bool = lane.hw.begins_with("motorway")
	if highway and not _on_highway:
		_emit("highway_scooter", s, out)
	_on_highway = highway
	# 一般道路倒車（路邊停車）不算逆向，國道倒車算
	var moving := fwd * signf(s.speed) if highway else fwd
	if not (highway or lane.oneway) or (s.speed < 1.0 and not (highway and s.speed < -1.0)) \
			or moving.dot(Geom.dir_at(lane.center, p)) > -0.5:
		_wrong_for = 0.0
		return
	var before := _wrong_for
	_wrong_for += dt
	if before < WRONG_SEC and _wrong_for >= WRONG_SEC:
		_emit("highway_wrong_way" if highway else "wrong_way", s, out)


## 合法可跨的線：方向燈需為移動方向、已亮夠久，並開始監看是否提早關閉
func _lane_change(pts: PackedVector2Array, a: Vector2, b: Vector2, p1: Vector2, fwd: Vector2, s: Dictionary, out: Array) -> void:
	var d := b - a
	if d.dot(fwd) < 0:
		d = -d
	var need := -1 if Geom.side(Vector2.ZERO, d, p1 - a) > 0 else 1  # 原本在線右側 → 往左換
	if s.hazard or s.turn != need or s.turn_age < SIGNAL_MIN_AGE:
		_emit("lane_change_no_signal", s, out)
		_watch = {}
	else:
		_watch = {"pts": pts, "dir": need}


func _check_watch(p: Vector2, s: Dictionary, out: Array) -> void:
	if _watch.is_empty():
		return
	if s.turn != _watch.dir:
		_emit("signal_off_early", s, out)
		_watch = {}
	elif Geom.dist_to_polyline(_watch.pts, p) >= CLEAR_DIST:
		_watch = {}


## 第一版固定晴天：行駛中開霧燈即違規（每次開啟只算一次）
func _check_fog(s: Dictionary, out: Array) -> void:
	var on: bool = s.get("fog_front", false) or s.get("fog_rear", false)
	if not on:
		_fog_done = false
	elif absf(s.speed) > 1.0 and not _fog_done:
		_fog_done = true
		_emit("fog_light_clear", s, out)


## 行駛中沒繫安全帶、沒戴安全帽；繫上之前只記一次，國道罰則不同另記
func _check_belt(s: Dictionary, out: Array) -> void:
	if s.get("belt", true):
		_belt_done.clear()
		return
	var id := "no_helmet" if s.kind == "scooter" else ("no_belt_highway" if _on_highway else "no_belt")
	if absf(s.speed) > 1.0 and not id in _belt_done:
		_belt_done.append(id)
		_emit(id, s, out)


## 機車在禁行機車車道行駛；離開車道前只記一次
func _check_scooter_ban(lane: Dictionary, s: Dictionary, dt: float, out: Array) -> void:
	if not lane.get("no_scooter", false):
		_ban_for = 0.0
	elif absf(s.speed) > STOP_SPEED:
		var before := _ban_for
		_ban_for += dt
		if before < BAN_SEC and _ban_for >= BAN_SEC:
			_emit("scooter_ban_lane", s, out)


## 超速：同一次超速（或 6 分鐘內未經路口）只記最高級距，級距升高時以 replaces 取代前一筆
func _check_speed(lane: Dictionary, s: Dictionary, dt: float, out: Array) -> void:
	var limit: float = lane.get("limit", 0.0)
	var over := absf(s.speed) * 3.6 - limit
	var tier := -1 if limit <= 0.0 or over <= SPEED_TOL else clampi(ceili(over / 20.0) - 1, 0, 3)
	_speed_for = 0.0 if tier > _speed_tier else _speed_for + dt
	_speed_tier = tier
	if tier < 0:
		if not _speeding.is_empty():
			_speeding.on = false
		return
	if _speed_for < SPEED_SEC:
		return
	var same: bool = not _speeding.is_empty() and (_speeding.on or (s.t - _speeding.t < DEDUPE_SEC and _speeding.inter == intersections))
	if same and tier <= _speeding.tier:
		_speeding.on = true
		return
	var v := {"id": SPEED_RULES[lane.hw.begins_with("motorway")][tier], "t": s.t, "pos": s.pos, "yaw": s.yaw}
	if same:
		v.replaces = _speeding.v
	_speeding = {"v": v, "tier": tier, "t": s.t, "inter": intersections, "on": true}
	out.append(v)


## 從路口的一條車道開到另一條路：比對實際轉向與離開時的方向燈、車道允許的方向
func _check_turn(lane: Dictionary, p: Vector2, fwd: Vector2, s: Dictionary, out: Array) -> void:
	if fwd.dot(Geom.dir_at(lane.center, p)) < 0.7:   # 還在轉、或從對向車道上經過
		return
	if not _from.is_empty() and lane.id != _from.id and lane.get("j0", "") == _from.j1:
		_judge_turn(lane, s, out)
	_from = lane if lane.get("turns", "") != "" else {}   # 沒有 turns＝死巷或道路直接接續，不是路口
	_from_turn = s.turn if not s.hazard and s.turn_age >= SIGNAL_MIN_AGE else 0


func _judge_turn(to: Dictionary, s: Dictionary, out: Array) -> void:
	var c: PackedVector2Array = _from.center
	var ang := c[-2].direction_to(c[-1]).angle_to(to.center[0].direction_to(to.center[1]))   # 正值＝右轉
	if absf(ang) > TURN_MAX or (absf(ang) > STRAIGHT_MAX and absf(ang) < TURN_MIN):
		return
	var turn := 0 if absf(ang) < TURN_MIN else int(signf(ang))
	if turn != 0 and _from_turn != turn:
		_emit("turn_no_signal", s, out)
	if (_from.part == "fast" and turn == 1) or (_from.part == "slow" and turn == -1 and s.kind == "car"):
		_emit("fast_slow_turn", s, out)
		return
	# 單車道沒有畫指向線，不判；機車直接左轉已由兩段式左轉的判定記過
	if _from.n < 2 or "LSR"[turn + 1] in _from.turns or (turn == -1 and _last.has("scooter_direct_left") and s.t - _last.scooter_direct_left.t < 20.0):
		return
	_emit("lane_direction", s, out)
