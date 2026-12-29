class_name Dashcam
## 玩家車上的行車紀錄器：附近每台車都用跟玩家一樣的 RuleEngine 判定，違規當下鏡頭拍得到就存一段。
## 玩家停車後看片，選違規項目檢舉或刪除；檢舉成不成立到結算才公布。
## 一段片段＝一筆違規紀錄 {who 違規車, by 拍攝車, id, ids, t, pos, yaw, witness, clip, name, box, locked, report}，
## 不含節點參照，日後多人連線時可以整筆送給伺服器審核。

const MAX := 10          # 最多留幾段沒處理的，滿了刪最舊、沒鎖定的
const EVERY := 0.1       # 每幾秒判定一次附近的車
const RANGE := 70.0      # 判定多近的車；比鏡頭看得到的遠，開進畫面前就知道方向燈打了多久
const WARM := 4.0        # 看著這麼久以後才判需要前因後果的違規（有沒有停過、燈亮多久）
const POINTS := 30       # 檢舉成立加幾分、駁回扣幾分
## 看片時的選項；其中有民眾不能檢舉的，選了會被駁回
const CHOICES := ["red_light", "stop_overhang", "cross_no_change_line", "cross_double_yellow", "lane_change_no_signal", "signal_off_early",
	"turn_no_signal", "lane_direction", "fast_slow_turn", "wrong_way", "car_in_wait_box", "stop_sign", "box_stop"]

var clips: Array = []     # 還沒處理的
var reports: Array = []   # 已檢舉的
var _rules: Dictionary
var _map: LaneMap
var _state: Callable
var _watched := {}        # NPC 編號 -> {engine, prev, t0, turn, since}
var _next := -INF


func _init(rule_data: Dictionary, map: LaneMap, signal_state: Callable) -> void:
	_rules = rule_data
	_map = map
	_state = signal_state


## 判定附近的車；回傳有沒有存到新片段。skip：射線要略過的碰撞體（玩家自己的車）
func step(t: float, traffic: Traffic, skip: Array = []) -> bool:
	if t < _next or traffic._player.is_empty():   # 剛上路，車流還沒走第一步
		return false
	_next = t + EVERY
	var saved := false
	var seen := {}
	for n in traffic.npcs:
		if n.crashed or n.parked > 0.0 or n.pos.distance_squared_to(traffic._player.pos) > RANGE * RANGE:
			continue
		var turn: int = n.blink_dir if n.blink > 0.0 else 0
		var w: Dictionary = _watched.get(n.id, {})
		if w.is_empty():
			w = {"engine": RuleEngine.new(_rules, _map, _state), "t0": t, "turn": turn, "since": t}
			w.engine.who = n.id
		if turn != w.turn:
			w.turn = turn
			w.since = t
		var cur := {"t": t, "pos": Vector3(n.pos.x, n.y, n.pos.y), "yaw": atan2(-n.dir.x, -n.dir.y), "speed": n.speed, "kind": "car",
			"half_len": n.half.y, "turn": turn, "turn_age": t - w.since, "hazard": n.hazard}
		if w.has("prev"):
			for v in w.engine.step_seen(w.prev, cur, n.scooter):
				if v.id in CHOICES and (t - w.t0 >= WARM or not _needs_past(v.id, turn)) and traffic.player_sees(n, skip):
					saved = _save(v, n, traffic) or saved
		w.prev = cur
		seen[n.id] = w
	_watched = seen
	return saved


## 剛看到這台車時判不準的違規：之前有沒有停過、方向燈亮了多久
static func _needs_past(id: String, turn: int) -> bool:
	return id in ["stop_sign", "turn_no_signal"] or id == "lane_change_no_signal" and turn != 0


## 同一台車接連違規算同一段
func _save(v: Dictionary, n: Dictionary, traffic: Traffic) -> bool:
	for c in clips:
		if c.who == v.who and v.t - c.t < StateRecorder.PRE + StateRecorder.POST:
			if v.id not in c.ids:
				c.ids.append(v.id)
			return false
	if clips.size() >= MAX:
		var old := clips.find_custom(func(c): return not c.locked)
		if old < 0:
			return false
		clips.remove_at(old)
	v.merge({"ids": [v.id], "by": RuleEngine.PLAYER, "name": traffic.name_of(n), "locked": false, "report": "",
		"box": Vector3(n.half.x, 3.1 if n.bus else 1.6, n.half.y), "witness": {"type": "own", "label": "我的行車紀錄器"}})
	clips.append(v)
	return true


## 看片時的四個選項，一個是拍到的違規；同一段每次打開都一樣
static func options(v: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([v.who, v.t])
	var rest := CHOICES.filter(func(id): return id not in v.ids)
	var out := [v.id]
	while out.size() < 4:
		out.append(rest.pop_at(rng.randi() % rest.size()))
	return CHOICES.filter(func(id): return id in out)


func report(v: Dictionary, id: String) -> void:
	v.report = id
	clips.erase(v)
	reports.append(v)


## 檢舉成不成立：片段裡真的有這項違規，而且是民眾可以檢舉的項目
static func upheld(v: Dictionary, rules: Dictionary) -> bool:
	return v.report in v.ids and rules[v.report].reportable


func points() -> int:
	var sum := 0
	for v in reports:
		sum += POINTS if upheld(v, _rules.rules) else -POINTS
	return sum
