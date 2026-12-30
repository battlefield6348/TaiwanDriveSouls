class_name Traffic
extends Node3D
## NPC 汽車、機車與市區公車：沿車道行駛（含對向車道），路口依所在車道選直行或轉彎（左轉走最左道、
## 右轉走最右道），看號誌、跟車，前方有車、行人或玩家就減速停下。
## 只在玩家附近模擬，太遠就回收、再到別處補；同車型用一個 MultiMesh 畫。
## 被玩家擋在後面會閃大燈、按喇叭，旁邊同向車道有空檔就打方向燈換道繞過；
## 跟玩家跟太近的車看到玩家煞車要反應時間，玩家急煞可能被追撞。

const RANGE := 150.0       # 離玩家超過就回收；集中在附近，路上才擠
const HIGHWAY_RANGE := 260.0   # 玩家在國道上時：車速快，太近會看到車憑空出現或消失
const SPAWN_MIN := 80.0    # 行駛中補車不在眼前憑空出現
const CITY := Vector3i(16, 64, 3)   # 市區的車數上限：汽車、機車（約 1:4）、公車
const RURAL := Vector3i(8, 4, 0)    # 郊區：車少，而且汽車比機車多
const HIGHWAY := Vector3i(36, 28, 0)   # 玩家在國道上時；機車只在橋下的平面道路
const MAX_CARS := 36       # 兩種情況的較大值，配置 MultiMesh 用
const MAX_SCOOTERS := 64
const MAX_BUSES := 3
const MAX_PARKED := 40     # 另外留給路邊停車與特殊車輛的輪子
const THIN := 120.0
const MODEL_NAMES := {"sedan": "轎車", "taxi": "計程車", "suv": "休旅車", "hatchback-sports": "小客車",
	"suv-luxury": "休旅車", "van": "廂型車", "delivery": "貨車", "truck": "小貨車"}
const CAR_MODELS := {   # 出現比例 [市區, 郊區與國道]
	"sedan": [3, 3], "taxi": [4, 1], "suv": [2, 3], "hatchback-sports": [1, 1], "suv-luxury": [1, 1], "van": [1, 2], "delivery": [1, 2], "truck": [1, 3]}
const TAXI := Color(1.0, 0.72, 0.05)
const PAINTS := [Color(0.88, 0.88, 0.86), Color(0.88, 0.88, 0.86), Color(0.6, 0.62, 0.64), Color(0.6, 0.62, 0.64),   # 白、銀、灰、黑最多
	Color(0.3, 0.32, 0.34), Color(0.3, 0.32, 0.34), Color(0.06, 0.06, 0.07), Color(0.06, 0.06, 0.07), Color(0.1, 0.2, 0.42), Color(0.55, 0.07, 0.07)]
const SCOOTERS := [   # [車身, 上衣, 安全帽]
	[Color(0.85, 0.85, 0.82), Color(0.25, 0.35, 0.6), Color(0.9, 0.9, 0.9)],
	[Color(0.12, 0.12, 0.14), Color(0.75, 0.3, 0.25), Color(0.1, 0.1, 0.1)],
	[Color(0.3, 0.45, 0.7), Color(0.85, 0.8, 0.55), Color(0.8, 0.2, 0.15)],
]
const MAJOR := ["trunk", "primary", "secondary", "tertiary"]
const ACCEL := 2.5
const BRAKE := 4.0         # 平常煞停用的減速度
const HARD_BRAKE := 8.0
const LOOK := 35.0         # 往前至少看多遠有沒有障礙，車速快時看到煞得住的距離
const TURN_SPEED := 6.0
const HAIRPIN := deg_to_rad(120)  # 轉向超過這個角度不走（銳角路口）
const RIGHT_R := 6.0               # 右轉半徑（公尺）
const HALT := 1.0          # 停車再開：停住幾秒再看路口
const YIELD_SPEED := 4.0   # 讓路線前減到這個速度
const FLASH_SPEED := 8.0   # 閃黃燈減速通過
const CROSS_LOOK := 25.0   # 支線道起步前看路口多遠內有沒有車
const GIVE_UP := 8.0       # 等太久就硬切（避免整個路口卡死）
const POSE := 7            # poses() 每台車幾個數字
const SCAN := 0.15         # 每台車每 0.15 秒重新判斷一次目標車速
const CELL := 50.0         # 找附近障礙用的方格；開得快、煞車距離超過一格的車改查全部
const CELL_V := 17.0
const FAR_SIM := 70.0      # 離玩家這麼遠的車隔步更新，省一半計算
const NEAR := 45.0         # 比這遠的車換成簡化模型、不投影子（影子只畫到 50m）、輪胎烘在車上不另外畫
const GIVE_WAY := 20.0     # 路口出口塞住時，在停止線前最多等幾秒
const HOPELESS := 40.0     # 停在路口裡這麼久、玩家又看不到，就收掉重補，免得整個路口卡死
const STUCK := 8.0         # 在路口內互相禮讓超過這麼久就先走（碰到了還是會停）
const CRASH_V := 4.5       # NPC 互撞時接近的速度（m/s）到這裡算車禍，更慢只是碰到停住
const TOPPLE_V := 1.0      # 滑過來的車多快就會撞倒旁邊的機車
const FALL_V := 2.0        # 滑過來的車多快就會把行人撞倒
const BIKE_DRAG := 0.87    # 汽車每撞開一台機車剩下的車速比例（約 1300kg 對 200kg）
const PED_DRAG := {false: 0.95, true: 0.75}   # 撞到一個人剩下的車速比例 [汽車, 機車]：人約 70kg
const BACK_V := 1.2        # 頂住別人時倒車讓開的速度
const CLEAR := Vector2(20.0, 60.0)   # 車禍後幾秒清走：玩家看不到時、看得到時
const REACT := 0.8         # 看到玩家減速到開始反應的時間
const TAILGATE := 0.25     # 跟車太近的駕駛比例
const ANNOY := 2.0         # 被玩家擋住停下幾秒開始閃燈按喇叭
const PASS := 3.5          # 被擋幾秒開始找空檔換道
const HONK_GAP := 4.0
const SHIFT_SPEED := 1.2   # 換道時橫移速度 m/s
const CROSS_V := 9.0       # 在路口內換到快（慢）車道時的車速上限 m/s
const TO_SLOW_P := 0.3     # 快車道外側的車過路口時匯出到慢車道（準備在下個路口右轉）的機率
const TO_FAST_P := 0.6     # 慢車道的汽車過路口時匯入快車道的機率
# 駕駛習慣 [市區, 郊區]；國道照市區
const PACE := [Vector2(0.8, 1.08), Vector2(0.9, 1.3)]   # 習慣開速限的幾成
const SIGNAL_P := [{false: 0.8, true: 0.5}, {false: 0.5, true: 0.25}]   # 會打方向燈的比例（汽車、機車）
const RUSH_P := [{false: 0.3, true: 0.5}, {false: 0.6, true: 0.8}]   # 看到黃燈會搶快的比例；只搶變紅前過得去的
const ROLL_P := [0.0, 0.5]         # 遇到停車再開只減速、不停下的比例
const RED_P := [0.0, 0.1]          # 確認沒車就闖紅燈的比例
const RED_LOOK := 70.0             # 闖紅燈前看橫向多遠內有沒有來車
const SIGNAL_DIST := 30.0  # 路口前多遠開始打方向燈
const WEAVE_P := 0.8       # 愛鑽車縫的機車比例
const FICKLE_P := 0.3      # 會沒事換車道的汽車比例
const RUSH := 1.15         # 搶黃燈時比平常快幾成
const BIKE_ACCEL := 1.4    # 機車起步比汽車快，綠燈一亮先衝出去
const ELBOW := 0.1        # 機車鑽車縫時和其他車留的空隙
const PLAYER_ELBOW := 0.3  # 和玩家至少留這麼多，不主動貼上來
const SQUEEZE_LOOK := 25.0 # 機車往前看多遠找車縫
const DODGE := 2.0         # 機車與巷弄裡的車繞過障礙時，最多偏離車道中間幾公尺
const SQUEEZE_V := 4.0     # 貼著車身鑽過去時，最多比旁邊的車快多少 m/s
const CAR_SIDE := -0.4     # 最外側車道的汽車略偏左，右邊留給機車
const DWELL := Vector2(8.0, 15.0)   # 公車停靠幾秒
const WAIT_SLOTS := [-0.85, 0.0, 0.85]   # 待轉區內三台機車並排的位置
const AMBER := Color(1, 0.6, 0.1)

var npcs: Array = []
var _map: LaneMap
var _signals: SignalSystem
var _lane: Array = []      # 每條車道：{curve, len, j0, j1, i, n, group, key, edge, major, start, start_dir, end, end_dir}
var _next: Array = []      # 每條車道可接的車道：[{lane, turn}]，turn -1 左、0 直、1 右、2 迴轉
var _ids := {}             # 車道 id -> 索引
var _links := {}           # "a>b" -> 路口內的連接曲線
var _nearby: Array = []    # 玩家附近的車道索引
var crowd: Crowd   # 摔下車的騎士交給它畫
var _nearby_scooter: Array = []   # 其中機車可以走的
var _refresh := 0.0
var _range := RANGE
var _limit := CITY         # 目前的車數上限
var _kinds: Array = []     # 車型：{mm, buf, half, scooter, name, far: {mm, buf} 或 null}
var _fars: Array = []      # 各車型遠處用的 {mm, buf}
var _next_id := 0
var _by_slot := {}         # "路段方向:車道序" -> 車道索引，換道找隔壁車道用
var _player := {}          # 本幀玩家 {pos, dir, half, speed}
var _player_at := {}       # 玩家在哪條車道 {lane, s, side}；不在車道上是空的
var _lead_hist := PackedFloat32Array()   # 玩家近 REACT 秒的車速，後車照延遲後的車速反應
var _rear_end: Dictionary = {}
var _still := 0.0         # 玩家停住多久了
var _player_obs := 0       # 玩家在障礙物清單裡的位置（迴圈中會回收 NPC，不能用 npcs.size()）
var _dirty := false
var replaying := false     # 正在看重播：車流照常模擬，但畫面交給重播（ReplayView）
var _clock := 0.0          # 模擬時間（累加每步的 dt）
var lag := 0.0             # 畫面時間落後最後一步模擬幾秒（main 每幀設定），畫面在前後兩步之間平順移動
var density := 1.0         # 車流比例（自動畫質調整）；超出的車在 THIN 公尺外才收掉
var _lamps: Dictionary     # 閃大燈與方向燈：{mm, buf}
var _horns: Array = []     # AudioStreamPlayer3D
var _car_pick := [[], []]  # 依出現比例展開的車型索引 [市區, 郊區]
var _bus_kind := 0
var _scooter_kinds: Array = []
var quirks: Quirks         # 台灣怪狀：沒設就全部守規矩（測試用），由 main 開啟
var _odd_step := 0
var _cells := {}           # 方格 -> 障礙物清單的索引
var blocks: Array = []     # 路上物件佔住的範圍，格式同障礙物，多一項沿車道的位置：[位置, 半寬半長, null, 高度, {lane, s, side}]
var _waits: Array = []     # 待轉區：{pos, dir, group, exit: 車道索引}
var _tires: Array = []     # 輪子 MultiMesh：[汽車輪, 機車輪]，各 {mm, buf, r}
const WHEELBASE := {false: 2.7, true: 1.3}   # 由行駛曲率推前輪轉向角用
const MAX_STEER := 0.6
const BAY_P := 0.35        # 內側車道的車進偏心式左轉車道的機率
const TWO_STAGE_P := 0.4   # 有待轉區的車道，機車選擇兩段式左轉的機率


func setup(m: LaneMap, signals: SignalSystem) -> void:
	_map = m
	_signals = signals
	var by_start := {}
	for i in m.lanes.size():
		var d: Dictionary = m.data.lanes[i]
		var pts: PackedVector2Array = m.lanes[i].center
		var c := Curve2D.new()
		c.bake_interval = 1.0
		for p in pts:
			c.add_point(p)
		var n := pts.size()
		var ys: PackedFloat32Array = m.lanes[i].ys
		var key: String = d.id.get_slice("_", 0)   # 路段＋方向，例如 e12f
		_lane.append({"curve": c, "len": c.get_baked_length(), "j0": d.j0, "j1": d.j1, "i": int(d.i), "n": int(d.n),
			"group": d.group, "key": key, "edge": key.left(-1), "major": String(d.hw).trim_suffix("_link") in MAJOR,
			"limit": float(d.get("limit", 50)), "no_scooter": bool(d.get("no_scooter", false)), "right": i, "motorway": String(d.hw).begins_with("motorway"),
			"turns": String(d.get("turns", "")), "ctrl": String(d.get("ctrl", "")), "wait": int(d.get("wait", -1)),
			"part": String(d.get("part", "")), "hw": String(d.hw),
			"pair": not bool(d.get("oneway", false)), "alley": d.get("alley", false),
			"rural": not m.lanes[i].city and not String(d.hw).begins_with("motorway"),
			"bay": -1, "from": 0.0,   # 偏心式左轉車道的索引，以及在本車道哪裡分出去
			"pts": pts, "ys": ys, "y0": ys[0] if not ys.is_empty() else 0.0, "y1": ys[-1] if not ys.is_empty() else 0.0,
			"start": pts[0], "start_dir": (pts[1] - pts[0]).normalized(),
			"end": pts[n - 1], "end_dir": (pts[n - 1] - pts[n - 2]).normalized()})
		_ids[d.id] = i
		_by_slot["%s:%d" % [key, int(d.i)]] = i
		if not by_start.has(d.j0):
			by_start[d.j0] = []
		by_start[d.j0].append(i)
	for i in _lane.size():
		if _lane[i].i < 0:
			var inner: Dictionary = _lane[_by_slot[_lane[i].key + ":0"]]
			inner.bay = i
			inner.from = inner.curve.get_closest_offset(_lane[i].start)
	for w in m.data.get("waits", []):
		_waits.append({"pos": Vector2(w.pos[0], w.pos[1]), "dir": Vector2(w.dir[0], w.dir[1]), "group": w.group,
			"exit": _ids.get(w.exit, -1)})
	var rightmost := {}   # 路段＋方向 -> 最外側車道
	for i in _lane.size():
		var k: String = _lane[i].key
		if not rightmost.has(k) or _lane[i].i > _lane[rightmost[k]].i:
			rightmost[k] = i
	for i in _lane.size():
		_lane[i].right = rightmost[_lane[i].key]
	var box := {}   # 路段＋方向 -> 機慢車停止線上一點
	for st in m.data.stop_lines:
		if st.kind == "scooter":
			box[st.id.trim_suffix("_scooter")] = Vector2(st.a[0], st.a[1])
	for l in _lane:
		# 機車的路線多一段停等區，停到前面那條停止線
		var ahead: float = (box[l.key] - l.end).dot(l.end_dir) if box.has(l.key) and l.i >= 0 and not l.no_scooter else 0.0
		l.front = l.end + l.end_dir * maxf(ahead, 0.0)
		l.ride = l.curve
		if ahead > 0.5:
			l.ride = l.curve.duplicate()
			l.ride.add_point(l.front)
		l.ride_len = l.ride.get_baked_length()
		# 機車在車道內能靠到多左、多右：隔壁是同向車道就能騎在車道線上，否則不越過中線、不碰路緣
		var narrow: bool = l.hw == "unclassified"
		l.lim = Vector2(-1.65 if _beside(l, -1) >= 0 else (-0.4 if narrow else -1.0), 1.65 if _beside(l, 1) >= 0 else (0.8 if narrow else 1.2))
		if l.alley:   # 巷弄：可以跨到對向車道繞過行人；單行巷只有一條車道寬
			l.lim = Vector2(-2.7, 1.2) if l.pair else Vector2(-0.9, 0.7)
		l.car_side = CAR_SIDE if l.i == l.n - 1 and not l.motorway and not narrow else 0.0
	for i in _lane.size():
		_next.append(_options(i, by_start))
	for model in CAR_MODELS:
		var scene: PackedScene = load("res://assets/vehicles/%s.glb" % model)
		var mesh := VehicleVisuals.bake_car(scene, false)
		var size := VehicleVisuals.bake_car(scene, true, false).get_aabb().size   # 半寬半長含輪子，不算車牌
		for area in 2:
			for k in CAR_MODELS[model][area]:
				_car_pick[area].append(_kinds.size())
		_add_kind(mesh, Vector2(size.x / 2, size.z / 2), MAX_CARS, false, VehicleVisuals.bake_car_far(scene))
		_kinds[-1].axles = VehicleVisuals.car_axles(scene)
		_kinds[-1].name = MODEL_NAMES[model]
		_kinds[-1].paints = [TAXI] if model == "taxi" else PAINTS
	for c in SCOOTERS:
		var trunk: bool = c == SCOOTERS[1]   # 黑色那款加置物箱
		_scooter_kinds.append(_kinds.size())
		_add_kind(VehicleVisuals.bake_scooter(c[0], c[1], c[2], true, true, false, false, trunk), Vector2(0.35, 0.9), MAX_SCOOTERS, true, VehicleVisuals.bake_scooter(c[0], c[1], c[2], true, true, false, true, trunk))
		_kinds[-1].name = "機車"
		_kinds[-1].axles = VehicleVisuals.SCOOTER_AXLES
		_kinds[-1].bare = _kinds.size()   # 倒地後換成沒有人的車，人交給 Crowd
		_kinds[-1].rider = [c[1], c[2]]
		_add_kind(VehicleVisuals.bake_scooter(c[0], c[1], c[2], false, true, false, false, trunk), Vector2(0.35, 0.9), MAX_SCOOTERS, true, VehicleVisuals.bake_scooter(c[0], c[1], c[2], false, true, false, true, trunk))
		_kinds[-1].name = "機車"
		_kinds[-1].axles = VehicleVisuals.SCOOTER_AXLES
	_bus_kind = _kinds.size()
	_add_kind(VehicleVisuals.bake_bus(), Vector2(1.25, 5.5), MAX_BUSES, false, VehicleVisuals.bake_bus(true))
	_kinds[-1].name = "公車"
	_kinds[-1].paints = [Color.WHITE]
	_kinds[-1].axles = VehicleVisuals.BUS_AXLES
	for i in _lane.size():
		_lane[i].bus = LaneMap.is_bus_lane(m.lanes[i], _lane[i].i)
		_lane[i].stop = -1.0
	for b in m.bus_stops:
		_lane[b.lane].stop = b.s
	for t in [[VehicleVisuals.WHEEL_R, 0.113, (MAX_CARS + MAX_BUSES + MAX_PARKED) * 4], [VehicleVisuals.SCOOTER_WHEEL_R, 0.063, MAX_SCOOTERS * 2]]:
		var buf := PackedFloat32Array()
		buf.resize(t[2] * 12)
		_tires.append({"mm": MeshUtil.multimesh(self, VehicleVisuals.wheel(t[0], t[1], true), t[2]), "buf": buf, "r": t[0]})
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp_mat.vertex_color_use_as_albedo = true
	var lamp := BoxMesh.new()
	lamp.material = lamp_mat
	var lamp_count := (MAX_CARS + MAX_SCOOTERS + MAX_BUSES) * 2
	var lamp_buf := PackedFloat32Array()
	lamp_buf.resize(lamp_count * 16)
	_lamps = {"mm": MeshUtil.multimesh(self, lamp, lamp_count, true), "buf": lamp_buf}
	var horn: AudioStream = preload("res://assets/audio/horn.wav")   # 實錄的汽車喇叭單響（CC0）
	for k in 3:
		var a := AudioStreamPlayer3D.new()
		a.stream = horn
		a.unit_size = 12.0
		a.max_distance = 120.0
		add_child(a)
		_horns.append(a)


## 公車靠站：打右燈靠邊停好，乘客上下車的時間到了再打左燈開走
func _serve_stop(n: Dictionary, dt: float) -> void:
	if n.stop < 0.0 or n.stop - n.s > SIGNAL_DIST:
		return
	n.side0 = 0.25 if n.bus and not n.extra else 1.0   # 公車停在車道裡，其他車切到路邊
	if _at_stop(n):
		n.dwell -= dt
	if n.dwell <= 0.0 or n.s > n.stop + 1.0:
		n.stop = -1.0
		n.side0 = home(n)
		n.blink = 0.0
		_signal(n, -1, 2.5)
	else:
		_signal(n, 1, 0.8)


static func _at_stop(n: Dictionary) -> bool:
	return n.stop >= 0.0 and n.speed < 0.3 and absf(n.stop - n.s) < 1.0


## 平常開在車道的哪個位置
func home(n: Dictionary) -> float:
	return 0.0 if n.bus else _lane[n.lane].car_side


## 停著不會走的東西（路上物件、停放中或靠邊上下客的車）：後車要繞過去，不是排隊等
static func is_block(o: Array) -> bool:
	return o.size() > 4 or o[2] != null and (o[2].parked > 0.0 or _at_stop(o[2]) or o[2].rev and o[2].speed < 0.5)


## 停在靠站的公車後面，等一下就從旁邊車道繞過去
func _pass_bus(n: Dictionary, dt: float) -> void:
	n.behind_bus = n.behind_bus + dt if n.by_bus and n.speed < 1.0 else 0.0
	if n.behind_bus > 1.5 and not n.bus and not n.scooter and not n.link:
		_change_lane(n)


## 左（-1）或右（1）邊中間沒有分隔島的同向車道，沒有回傳 -1
func _beside(l: Dictionary, di: int) -> int:
	var k: int = _by_slot.get("%s:%d" % [l.key, l.i + di], -1) if l.i >= 0 and l.i + di >= 0 else -1
	return k if k >= 0 and _lane[k].part == l.part else -1


## 換到車道 k 的路線上；機車的路線含停等區
func _put_on(n: Dictionary, k: int) -> void:
	var l: Dictionary = _lane[k]
	n.lane = k
	n.curve = l.ride if n.scooter else l.curve
	n.len = l.ride_len if n.scooter else l.len
	n.swing = 0
	if l.rural != n.rural:
		_habits(n, l.rural)
	if not n.scooter:
		n.side0 = 0.0 if n.bus else l.car_side
	if l.alley:
		n.habit = _alley_habit(l)
	n.stop = l.stop if n.bus and not n.extra else -1.0
	if n.bus:
		n.dwell = randf_range(DWELL.x, DWELL.y)


## 巷弄裡喜歡靠路中央開
static func _alley_habit(l: Dictionary) -> float:
	return randf_range(maxf(l.lim.x, -1.5), 0.0)


## 個性只抽一次；道路環境改變行為門檻，不重新換一個駕駛。比例是遊戲調校，非人口統計。
func _habits(n: Dictionary, rural: bool) -> void:
	if not n.has("dna"):
		n.dna = {"pace": randf(), "signal": randf(), "rush": randf(), "roll": randf(), "red": randf(), "launch": randf()}
	var dna: Dictionary = n.dna
	var a := int(rural)
	n.rural = rural
	n.pace = lerpf(PACE[a].x, PACE[a].y, dna.pace) * (0.9 if n.scooter else 1.0)
	n.signals = dna.signal < SIGNAL_P[a][n.scooter]
	n.rush = dna.rush < RUSH_P[a][n.scooter]
	n.rolls = dna.roll < ROLL_P[a]
	n.runs_red = dna.red < RED_P[a]
	n.accel = lerpf(0.75, 1.2, dna.launch)
	n.headway = lerpf(1.8, 1.0, dna.pace) if not n.scooter else lerpf(1.1, 0.65, dna.pace)
	n.launch_delay = lerpf(0.25, 0.95, 1.0 - dna.launch)
	if n.bus:   # 職業駕駛比較守規矩
		n.pace = lerpf(0.8, 0.95, dna.pace)
		n.accel = 0.65
		n.headway = 2.0
		n.signals = true
		n.rush = false
		n.rolls = false
		n.runs_red = false


## far：遠處用的簡化模型（含不轉的輪子）；公車沒有，遠近都用同一個
func _add_kind(mesh: Mesh, half: Vector2, count: int, scooter: bool, far: Mesh = null) -> void:
	var buf := PackedFloat32Array()
	buf.resize(count * (12 if scooter else 16))   # 汽車多存每台的烤漆顏色
	var kind := {"mm": MeshUtil.multimesh(self, mesh, count, not scooter), "buf": buf, "half": half, "scooter": scooter, "far": null}
	if far:
		kind.far = {"mm": MeshUtil.multimesh(self, far, count, not scooter, false), "buf": buf.duplicate()}
		_fars.append(kind.far)
	_kinds.append(kind)


## 一條車道到了終點能接哪些車道。每個去向只接一條：左轉接最左道、右轉接最右道、直行接同位置；
## 依車道的指定方向（turns：L 左、S 直、R 右）決定能走哪些，沒有指定時只有最左道能左轉、最右道能右轉。路口找不到就接前方 30m 內的車道（匯入時略過的短路段），
## 再沒有就是死巷，迴轉到對向。
func _options(i: int, by_start: Dictionary) -> Array:
	var l: Dictionary = _lane[i]
	var fixed: Array = _map.data.lanes[i].get("next", [])   # 國道：地圖直接指定（直行、進減速車道、匯入主線）
	if not fixed.is_empty():
		return fixed.map(func(id): return {"lane": _ids[id], "turn": 0})
	var cand: Array = by_start.get(l.j1, []).filter(func(k): return _lane[k].edge != l.edge)
	if cand.is_empty():
		for near_lane in _map.near("lanes", l.end - Vector2.ONE * 30, l.end + Vector2.ONE * 30):
			var k: int = _ids[near_lane.id]
			var o: Dictionary = _lane[k]
			var v: Vector2 = o.start - l.end
			if o.i >= 0 and o.edge != l.edge and absf(o.y0 - l.y1) < LaneMap.LEVEL and v.length() < 30 and v.dot(l.end_dir) > 0 and o.start_dir.dot(l.end_dir) > -0.3:
				cand.append(k)
	var by_key := {}
	for k in cand:
		if not by_key.has(_lane[k].key):
			by_key[_lane[k].key] = []
		by_key[_lane[k].key].append(k)
	var allowed: Array = []
	var all: Array = []
	for key in by_key:
		var ks: Array = by_key[key]
		ks.sort_custom(func(a, b): return _lane[a].i < _lane[b].i)
		var start_dir: Vector2 = _lane[ks[0]].start_dir
		var ang := atan2(l.end_dir.cross(start_dir), l.end_dir.dot(start_dir))   # 正值＝右轉
		if absf(ang) > HAIRPIN:   # 銳角路口的髮夾彎會甩過兩路之間的尖角人行道，不走
			continue
		var turn := 0 if absf(ang) < 0.6 else (1 if ang > 0 else -1)
		var target: int = ks[0] if turn == -1 else (ks[-1] if turn == 1 else ks[mini(l.i, ks.size() - 1)])
		var opt := {"lane": target, "turn": turn}
		all.append(opt)
		# 車道有指定方向（指向線）就照指定；沒有的話只有最內側能左轉、最外側能右轉
		var ok: bool = ("LSR"[turn + 1] in l.turns) if l.turns != "" else \
			(l.n == 1 or turn == 0 or (turn == -1 and l.i == 0) or (turn == 1 and l.i == l.n - 1))
		if ok:
			allowed.append(opt)
	if not allowed.is_empty():
		return allowed
	if not all.is_empty():
		return all
	for k in by_start.get(l.j1, []):
		if _lane[k].edge == l.edge and _lane[k].i == 0:
			return [{"lane": k, "turn": 2}]
	return []


## 路口連接線的控制點 [[位置, 進入把手, 離開把手], ...]（tools/check_map.py 有相同算法）。
## 右轉：沿原車道直走到兩車道延長線交點前 RIGHT_R，以約 RIGHT_R 的半徑轉入，再直走接上下一條車道；
## 行人穿越道往外退的路口車道終點離路口較遠，一整條大弧線會切到內側轉角。其他方向用一段三次曲線。
static func link_points(p0: Vector2, d0: Vector2, p1: Vector2, d1: Vector2) -> Array:
	var ang := atan2(d0.cross(d1), d0.dot(d1))
	var den := d0.cross(d1)
	if ang > 0.6 and absf(den) > 0.1:
		var v := p1 - p0
		var s := v.cross(d1) / den   # p0 沿 d0 到交點的距離
		var u := -v.cross(d0) / den  # 交點沿 d1 到 p1 的距離
		if s > 0 and u > 0:
			var x := p0 + d0 * s
			var t := minf(RIGHT_R, minf(s, u))
			var h := t * 0.55
			return [[p0, Vector2.ZERO, Vector2.ZERO], [x - d0 * t, Vector2.ZERO, d0 * h],
				[x + d1 * t, -d1 * h, Vector2.ZERO], [p1, Vector2.ZERO, Vector2.ZERO]]
	var k := p0.distance_to(p1) * 0.45
	return [[p0, Vector2.ZERO, d0 * k], [p1, -d1 * k, Vector2.ZERO]]


## 開局時一口氣在玩家周圍放滿車
func fill(player_pos: Vector2, y := 0.0) -> void:
	_refresh_nearby(player_pos, y)
	_spawn_some(player_pos, 15.0, 3000)
	_draw()


func _refresh_nearby(p: Vector2, y: float) -> void:
	var on := _map.lane_at(p, y)
	if not on.is_empty():   # 在路肩或路口內查不到車道，維持原狀
		var highway: bool = String(on.get("hw", "")).begins_with("motorway")
		_range = HIGHWAY_RANGE if highway else RANGE
		_limit = HIGHWAY if highway else CITY
	_nearby.clear()
	_nearby_scooter.clear()
	var streets := 0.0
	var town := 0.0
	for l in _map.near("lanes", p - Vector2.ONE * _range, p + Vector2.ONE * _range):
		var k: int = _ids[l.id]
		_nearby.append(k)
		if _lane[k].i >= 0 and not _lane[k].no_scooter:   # 機車不進禁行機車車道（含國道、匝道）與左轉車道
			_nearby_scooter.append(k)
		if not _lane[k].motorway:
			streets += _lane[k].len
			town += 0.0 if _lane[k].rural else _lane[k].len
	if _limit != HIGHWAY:   # 市區邊緣依附近的道路有多少在市區內，車數慢慢變
		_limit = Vector3i(Vector3(RURAL).lerp(Vector3(CITY), town / maxf(streets, 1.0)).round())


func _spawn_some(p: Vector2, min_dist: float, attempts: int) -> void:
	if _nearby.is_empty():
		return
	var cars := 0
	var buses := 0
	var extras := 0   # 路邊停車與特殊車輛另計
	for n in npcs:
		if n.extra:
			extras += 1
			continue
		buses += int(n.bus)
		cars += int(not n.scooter and not n.bus)
	var scooters := npcs.size() - cars - buses - extras
	var max_buses := int(_limit.z * density)
	var max_cars := int(_limit.x * density)
	var max_scooters := int(_limit.y * density)
	for a in attempts:
		if cars >= max_cars and scooters >= max_scooters and buses >= max_buses:
			return
		var li: int = _nearby.pick_random()
		var l: Dictionary = _lane[li]
		var bus: bool = buses < max_buses and l.bus   # 公車少又只能在幹道，先放
		var scooter := not bus and (cars >= max_cars or (scooters < max_scooters and randf() < 0.45))
		if not bus and cars >= max_cars and scooters >= max_scooters:
			continue
		if scooter:
			if _nearby_scooter.is_empty():
				continue
			li = _nearby_scooter.pick_random()
			l = _lane[li]
		if l.rural and randf() > (float(RURAL.y) / CITY.y if scooter else float(RURAL.x) / CITY.x):   # 市區邊緣的車多半在市區那一側
			continue
		var s: float = randf() * l.len
		var pos: Vector2 = l.curve.sample_baked(s)
		var d := pos.distance_to(p)
		if d < min_dist or d > _range - 20:
			continue
		if npcs.any(func(o): return o.pos.distance_to(pos) < (5.0 if scooter and o.scooter else (16.0 if bus or o.bus else 12.0))) or blocks.any(func(o): return o[0].distance_to(pos) < o[1].y + 8.0):
			continue
		_spawn(li, s, scooter, bus)
		if scooter:
			npcs[-1].speed = minf(npcs[-1].speed, 4.0)   # 前方幾公尺就可能停著機車，太快會煞不住
			scooters += 1
		elif bus:
			buses += 1
		else:
			cars += 1


func _spawn(lane: int, s: float, scooter: bool, bus := false) -> void:
	var l: Dictionary = _lane[lane]
	var kind: int = _bus_kind if bus else _scooter_kinds.pick_random() if scooter else _car_pick[int(l.rural or l.motorway)].pick_random()
	var weave := scooter and randf() < WEAVE_P
	var side: float = minf(0.9, l.lim.y) if scooter else (0.0 if bus else l.car_side)
	if l.alley:
		side = _alley_habit(l)
	elif weave:
		side = randf_range(l.lim.x, l.lim.y)
	var n := {"kind": kind, "paint": null if scooter else _kinds[kind].paints.pick_random(), "scooter": scooter, "bus": bus, "stop": l.stop if bus else -1.0, "dwell": randf_range(DWELL.x, DWELL.y), "behind_bus": 0.0, "by_bus": false, "half": _kinds[kind].half, "side": side,
		"lane": lane, "curve": l.ride if scooter else l.curve, "len": l.ride_len if scooter else l.len, "s": s, "link": false, "turn": 0, "next": -1, "next_turn": 0,
		"scan": randf() * SCAN, "wait": 0.0, "ghost": 0.0, "near": [], "near_peds": [], "held": 0.0, "back": 0.0, "down": 0.0,
		"go": false, "halt": 0.0, "two": 0, "bay": false, "spin": 0.0, "steer": 0.0,
		"y": LaneMap.y_on(l.pts, l.ys, l.curve.sample_baked(s)), "pitch": 0.0,
		"jam": false, "pos": Vector2.ZERO, "dir": Vector2.UP, "id": _next_id, "crashed": false, "slide": Vector2.ZERO, "roll": 0.0,
		"side0": side, "weave": weave, "habit": side, "drift": 0.0, "squeeze": INF, "slot": 0,   # side0：想靠的位置；habit：平常習慣的位置
		"wander": randf_range(3.0, 12.0) if weave else (randf_range(8.0, 40.0) if not scooter and not bus and randf() < FICKLE_P else INF),   # 幾秒後沒事換車道
		"tailgate": not scooter and randf() < TAILGATE, "by_player": false,
		"annoy": 0.0, "honk": 0.0, "flash": 0.0, "blink": 0.0, "blink_dir": 0,
		"parked": 0.0, "mode": "", "extra": false, "hazard": false, "still": 0.0, "full": 0.0, "swing": 0, "waited": 0.0, "slow": false, "rev": false, "enter": 0.0, "quirk": "", "mood": 0.0,   # 怪狀（見 Quirks）
		"cross": 0, "lean": 0.0, "launch_wait": 0.0, "lag": 0.0}   # cross：過路口時換到慢車道（1）或快車道（-1）
	_next_id += 1
	_habits(n, l.rural)
	n.vmax = l.limit / 3.6 * n.pace   # 速限 km/h → m/s
	n.speed = n.vmax * 0.7
	n.want = n.vmax
	if quirks:
		quirks.assign(n)
	_choose(n)
	_place(n)
	npcs.append(n)


func _choose(n: Dictionary, right := false) -> void:
	var opts: Array = _next[n.lane]
	var here: Dictionary = _lane[n.lane]
	n.cross = 0
	if right:   # 剛匯出到慢車道：就是要右轉
		var rights := opts.filter(func(o): return o.turn == 1)
		opts = rights if not rights.is_empty() else opts
	n.two = 0
	if quirks and quirks.route(n):
		return
	n.bay = not n.scooter and not n.bus and _lane[n.lane].bay >= 0 and randf() < BAY_P
	var w: int = _lane[n.lane].wait
	var taken: Array = npcs.filter(func(o): return o.two in [1, 2] and _lane[o.lane].wait == w).map(func(o): return o.slot)
	if n.scooter and w >= 0 and _waits[w].exit >= 0 and taken.size() < WAIT_SLOTS.size() and randf() < TWO_STAGE_P:
		# 兩段式左轉：1＝往待轉區、2＝在待轉區候轉、3＝橫向綠燈後駛出
		n.two = 1
		n.slot = range(WAIT_SLOTS.size()).filter(func(k): return k not in taken)[0]
		n.next = _waits[w].exit
		n.next_turn = 0
		return
	if n.scooter:   # 機車不上國道（誤上國道的在 Quirks.route 決定）
		opts = opts.filter(func(o): return not _lane[o.lane].motorway)
	if n.scooter:   # 沒有待轉區的路口，機車不左轉
		var no_left := opts.filter(func(o): return o.turn != -1)
		if not no_left.is_empty():
			opts = no_left
	if opts.is_empty():
		n.next = -1
		return
	if n.bus:   # 公車盡量沿幹道直行，沒得直行才右轉
		for ok in [func(o): return o.turn == 0 and _lane[_lane[o.lane].right].bus, func(o): return o.turn == 0, func(o): return o.turn == 1]:
			if opts.any(ok):
				opts = opts.filter(ok)
				break
	var o: Dictionary = opts.pick_random()
	n.next = o.lane
	if n.bus and o.turn == 0 or n.scooter and _lane[o.lane].no_scooter:   # 公車與機車改接最外側車道
		n.next = _lane[o.lane].right
	n.next_turn = o.turn
	# 快慢車道之間有連續的分隔島，只能趁直行過路口時換
	var to: Dictionary = _lane[n.next]
	if n.scooter or n.bus or o.turn != 0 or here.part == "" or to.part != here.part:
		return
	if here.part == "slow" and randf() < TO_FAST_P:
		n.cross = -1
	elif here.part == "fast" and to.i == to.n - 2 and here.i == here.n - 2 and "R" in _lane[to.right].turns and randf() < TO_SLOW_P:
		n.cross = 1
	if n.cross != 0:
		n.next = _by_slot["%s:%d" % [to.key, to.i + n.cross]]


func _place(n: Dictionary) -> void:
	var c: Curve2D = n.curve
	var s: float = n.s
	var p := c.sample_baked(s)
	var d := c.sample_baked(s + 1.0) - p if s + 1.0 <= n.len else p - c.sample_baked(s - 1.0)
	if d.length() > 0.01:
		n.dir = d.normalized()
	if n.two == 2 and s >= n.len - 0.5:   # 在待轉區內轉向候轉方向
		n.dir = _waits[_lane[n.lane].wait].dir
	n.pos = p + Vector2(-n.dir.y, n.dir.x) * n.side
	n.dir = n.dir.rotated(n.lean)   # 橫移時車頭跟著斜
	var l: Dictionary = _lane[n.lane]
	if l.ys.is_empty() and (not n.link or n.next == -1 or _lane[n.next].ys.is_empty()):   # 平面道路不用查高度
		n.y = 0.0
		n.pitch = 0.0
	else:
		_settle(n)


## 貼著腳下的路面：高度與坡度
func _settle(n: Dictionary) -> void:
	n.y = _map.height_at(n.pos, n.y)
	n.pitch = atan2(_map.height_at(n.pos + n.dir * 1.3, n.y) - _map.height_at(n.pos - n.dir * 1.3, n.y), 2.6)


## player：{pos, dir, half, speed, y}；peds：行人位置
func step(dt: float, player: Dictionary, peds: PackedVector2Array) -> void:
	_player = player
	_clock += dt
	_still = _still + dt if absf(player.get("speed", 0.0)) < 0.5 else 0.0
	_odd_step = 1 - _odd_step
	_lead_hist.append(player.get("speed", 0.0))
	if _lead_hist.size() > int(REACT / maxf(dt, 0.001)):
		_lead_hist.remove_at(0)
	var on := _map.lane_at(player.pos, player.get("y", 0.0))
	_player_at = {}
	if not on.is_empty():
		var c: Curve2D = _lane[_ids[on.id]].curve
		var s := c.get_closest_offset(player.pos)
		var a := c.sample_baked(maxf(s - 0.5, 0.0))
		_player_at = {"lane": _ids[on.id], "s": s, "side": (player.pos - c.sample_baked(s)).dot((c.sample_baked(s + 0.5) - a).normalized().orthogonal() * -1.0)}
	_refresh -= dt
	if _refresh <= 0.0:
		_refresh = 1.0
		_refresh_nearby(player.pos, player.get("y", 0.0))
	_spawn_some(player.pos, SPAWN_MIN, 4)
	# 障礙物：[位置, 半寬半長, NPC 本身或 null, 高度]；前 npcs.size() 筆與 npcs 同順序
	var obs: Array = []
	for n in npcs:
		obs.append([n.pos, n.half, n, n.y])
	_player_obs = obs.size()
	var py: float = player.get("y", 0.0)
	obs.append([player.pos, player.half, null, py])
	for p in peds:
		obs.append([p, Vector2(0.3, 0.3), null, 0.0])
	obs.append_array(blocks)
	_cells.clear()
	for j in obs.size():
		_cells.get_or_add(Vector2i((obs[j][0] / CELL).floor()), []).append(j)
	var cap := int((_limit.x + _limit.y + _limit.z) * density) + 2 + npcs.filter(func(n): return n.extra).size()
	for i in range(npcs.size() - 1, -1, -1):
		var n: Dictionary = npcs[i]
		if n.pos.distance_to(player.pos) > (THIN if npcs.size() > cap else _range):
			npcs.remove_at(i)
			continue
		if n.crashed:   # 被撞：往撞擊方向滑行減速，機車倒地
			_moving(n, dt)
			if n.scooter:
				_shove(n, player)
			if n.slide != Vector2.ZERO:
				_slide_into(n, dt)
				n.pos += n.slide * dt
				_settle(n)
			n.slide = n.slide.move_toward(Vector2.ZERO, 6.0 * dt)
			n.down += dt
			if n.down > (CLEAR.x if unseen(n.pos, player) else CLEAR.y):
				npcs.remove_at(i)
				continue
			if n.scooter:
				n.roll = move_toward(n.roll, PI / 2, 3.0 * dt)
			continue
		n.lag += dt
		if n.lag < dt * 1.5 and (n.id + _odd_step) % 2 == 0 and n.pos.distance_squared_to(player.pos) > FAR_SIM * FAR_SIM:   # 遠處的車隔步更新，一次走兩步
			continue
		var h: float = n.lag
		n.lag = 0.0
		_moving(n, h)
		if n.parked > 0.0:
			quirks.tend(n, h)
			continue
		n.scan -= h
		if n.scan <= 0.0:
			n.scan = SCAN
			var around := _around(n, obs)
			obs[_player_obs][1] = _span(player, n.dir)   # 玩家斜停、橫停時佔的寬度不同
			if n.scooter or _lane[n.lane].alley and not n.link:
				_pick_side(n, i, obs, around)
			elif quirks and not n.link:
				quirks.swing(n, i, obs, around)
			n.want = _target_speed(n, i, obs, around)
			if quirks:
				n.want = quirks.speed(n, n.want)
			_find_near(n, i, obs, around)
		n.still = n.still + h if n.link and n.speed < 0.3 and n.two != 2 else 0.0
		if quirks and n.still > HOPELESS and unseen(n.pos, player):
			npcs.remove_at(i)
			continue
		n.ghost = maxf(0.0, n.ghost - h)
		if n.jam and n.speed < 0.3:
			n.wait += h
			if n.wait > STUCK:
				n.ghost = 3.0
				n.wait = 0.0
		else:
			n.wait = 0.0
		if n.speed < n.want:
			# 停等後各自反應，形成機車先起步、汽車逐台跟上的波動。
			n.launch_wait = maxf(0.0, n.launch_wait - h)
			if n.launch_wait <= 0.0:
				n.speed = minf(n.want, n.speed + ACCEL * n.accel * (BIKE_ACCEL if n.scooter else 1.0) * h)
		else:
			n.speed = maxf(n.want, n.speed - HARD_BRAKE * h)
			if n.speed < 0.1 and n.want < 0.1:
				n.launch_wait = n.launch_delay * (0.55 if n.scooter else 1.0)
		if _blocked(n, h):
			if n.crashed:
				continue
			n.speed = 0.0
			n.held += h
			if n.held > 1.5 + n.id % 5:   # 各等不同的時間，不會兩台一起倒車
				n.held = 0.0
				n.back = 1.5
		elif n.speed > 0.5:
			n.held = 0.0
		if n.back > 0.0:
			n.back -= h
			n.speed = 0.0
			var rear: Vector2 = n.pos - n.dir * (n.half.y + 0.3)
			if n.s > 0.5 and not n.near.any(func(m): return _touch(rear, n.dir, Vector2(n.half.x, 0.3), m)):
				n.s -= BACK_V * h
		n.s += n.speed * h
		if n.bay and not n.link:
			_enter_bay(n, n.speed * h)
		if not _advance(n):
			npcs.remove_at(i)
			continue
		var yaw0 := atan2(-n.dir.x, -n.dir.y)
		var to_side: int = n.cross if n.cross != 0 else (n.turn if n.link else n.next_turn)
		if to_side in [-1, 1] and (n.link or n.len - n.s < SIGNAL_DIST):
			_signal(n, to_side, 0.8)
		if not n.link:
			_serve_stop(n, h)
		_pass_bus(n, h)
		_wander(n, h)
		if quirks:
			quirks.act(n, h)
		# 機車橫移要靠前進帶動，停著時只能慢慢挪
		var rate := clampf(n.speed * 0.35, 0.3, 1.5) if n.scooter or _lane[n.lane].alley else SHIFT_SPEED
		var to := move_toward(n.side, n.side0, rate * h)
		if to != n.side:
			var beside: Vector2 = n.pos + Vector2(-n.dir.y, n.dir.x) * (to - n.side)
			if (n.near + ([player] if absf(n.y - py) < LaneMap.LEVEL else [])).any(func(m): return _touch(beside, n.dir, n.half, m) and not _touch(n.pos, n.dir, n.half, m)):
				to = n.side
		var tilt: float = clampf(atan2(to - n.side, n.speed * h), -0.08, 0.08) if n.speed > 2.0 else 0.0
		n.lean = move_toward(n.lean, tilt, 1.5 * h)
		n.side = to
		_react_to_player(n, h)
		_place(n)
		_roll_wheels(n, angle_difference(yaw0, atan2(-n.dir.x, -n.dir.y)), n.speed * h, h)
		if _rear_end.is_empty() and n.speed > 1.0 and absf(n.y - py) < LaneMap.LEVEL and is_rear_end(n, player) \
				and Geom.obb_overlap(n.pos, n.dir, n.half, player.pos, player.dir, player.half):
			_rear_end = n
	_dirty = true


## 這一步要動之前記下原本的位置，畫面才能從這裡移到新位置
func _moving(n: Dictionary, h: float) -> void:
	n.p0 = n.pos
	n.y0 = n.y
	n.d0 = n.dir
	n.t1 = _clock
	n.h = h


## 畫面上的位置 [平面位置, 高度, 車頭方向]：從上次移動前平順移到現在。遠處隔步更新的車 h 是兩步，
## 會慢兩步但一樣連續
func _shown(n: Dictionary) -> Array:
	if not n.has("t1"):
		return [n.pos, n.y, n.dir]
	var a := clampf((lag + _clock - n.t1) / maxf(n.h, 0.001), 0.0, 1.0)
	return [n.p0.lerp(n.pos, a), lerpf(n.y0, n.y, a), n.d0.slerp(n.dir, a)]


## 附近方格裡的障礙物索引
func _around(n: Dictionary, obs: Array) -> Array:
	if n.speed > CELL_V or _lane[n.lane].motorway:
		return range(obs.size())
	var out := []
	var c := Vector2i((n.pos / CELL).floor())
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			out.append_array(_cells.get(c + Vector2i(x, y), []))
	return out


## 路口的出口還塞著，開進去會停在路口中間
func _exit_full(n: Dictionary) -> bool:
	var room: float = n.half.y * 2.0 + 1.5
	for o in npcs:
		if o.id != n.id and o.speed < 0.5 and (o.lane == n.next and not o.link and o.s - o.half.y < room or o.link and o.next == n.next and o.lane != n.lane) \
				and absf(o.side - n.side) < n.half.x + o.half.x and o.parked == 0.0:
			return true
	return false


## 這一刻想開多快：速限、轉彎、號誌、前方障礙取最小。around：附近障礙物的索引，沒給就看全部
func _target_speed(n: Dictionary, me: int, obs: Array, around := range(obs.size())) -> float:
	var want: float = minf(n.vmax, n.squeeze)
	n.jam = false
	if n.link:
		if n.turn != 0:
			want = minf(want, TURN_SPEED)
		elif n.cross != 0:
			want = minf(want, CROSS_V)
		if n.two == 2 and (n.len - n.s > 1.0 or _signals.state(_waits[_lane[n.lane].wait].group) != "G"):
			want = minf(want, _stop_speed(n.len - n.s - 0.3))   # 開進待轉區停在框內；橫向綠燈才起步
		elif n.two == 2:
			want = minf(want, TURN_SPEED)
	else:
		var left: float = n.len - n.s
		if n.next_turn != 0:
			want = minf(want, sqrt(TURN_SPEED * TURN_SPEED + 2.0 * BRAKE * left))
		var group: String = _lane[n.lane].group
		if group != "":
			var st := _signals.state(group)
			if n.bus and left < n.half.y - 0.5:   # 車頭已過停止線，紅燈也要開完
				st = "G"
			# 黃燈：煞得住就停，要急煞才停得下來就過
			var rush: bool = st == "Y" and n.rush and left + 1.0 < n.speed * _signals.phase_left(group)
			if rush and want == n.vmax:
				want *= RUSH
			var runs: bool = n.runs_red or n.quirk == "red_right" and n.next_turn == 1
			n.go = st == "R" and runs and left < 12.0 and _red_clear(n, me, obs)
			if st == "R" and runs:   # 想闖的人也先減速，看清楚才過
				want = minf(want, sqrt(YIELD_SPEED * YIELD_SPEED + 2.0 * BRAKE * left))
			if (st == "R" and not n.go) or (st == "Y" and not rush and left > n.speed * n.speed / (1.5 * HARD_BRAKE) + n.half.y):
				# 車頭停在停止線後；佔用機車停等區的車開到底才停
				want = minf(want, _stop_speed(left - (0.1 if n.quirk == "in_box" and _lane[n.lane].ride_len > n.len + 0.5 else n.half.y + 0.3)))
		want = minf(want, _yield_speed(n, me, obs, left))
		if quirks and left < 14.0 and n.next >= 0 and n.two == 0 and n.full < GIVE_WAY and _exit_full(n):
			n.full += SCAN
			want = minf(want, _stop_speed(left - n.half.y - 0.3))
		if n.stop >= 0.0:
			want = minf(want, _stop_speed(n.stop - n.s))
	var dir: Vector2 = n.dir.rotated(-n.lean)   # 橫移時車頭斜著，看的還是沿路的前方
	var reach := maxf(LOOK, n.speed * n.speed / (2.0 * BRAKE) + 10.0)
	var alley: bool = _lane[n.lane].alley and not n.link
	n.by_player = false
	n.by_bus = false
	for j: int in around:
		if j == me:
			continue
		var o: Array = obs[j]
		var rel: Vector2 = o[0] - n.pos
		if not n.link and rel.length_squared() > reach * reach:   # 先排除遠的，大多數在這裡就結束
			continue
		if absf(o[3] - n.y) > LaneMap.LEVEL:   # 橋上、橋下互不影響
			continue
		var other = o[2]
		var bike: bool = other != null and (n.scooter or other.scooter)
		if bike and n.two == 2 and other.two == 2 and other.lane == n.lane:   # 待轉區內各有位置，不必排隊
			continue
		var beside: bool = bike and absf(n.side - other.side) > n.half.x + other.half.x + ELBOW * 0.5
		if bike and n.link and other.link and other.lane == n.lane and other.next == n.next and other.two == n.two and n.two < 2:
			# 同一條路線：錯開的並排走，沒錯開的照剩下的路程排前後（彎道上只看正前方會漏掉）
			var lead: float = (n.len - n.s) - (other.len - other.s)
			if not beside and lead > 0.0:
				want = minf(want, _stop_speed(lead - n.half.y - other.half.y - 0.8))
			continue
		var facing: bool = other != null and (alley or n.swing != 0 or n.rev or other.rev or other.swing != 0) and other.dir.dot(n.dir) < -0.3   # 巷弄裡、借對向車道時迎面會車
		if other != null and n.ghost > 0.0 and (other.link or facing):   # 互卡時只忽略路口內的車，不穿過排隊的車
			continue
		var path := _path_gap(n, other) if other != null and not other.link and not beside else -1.0
		if path > 0.0:
			var v_path := _stop_speed(path - n.half.y - other.half.y - 1.5)
			if v_path < want:
				want = v_path
				n.jam = n.link
				n.by_bus = false
		if n.link and other != null and other.link and other.next == n.next and not (bike and other.lane == n.lane and other.two == n.two):
			# 匯入同一條車道：離匯入點遠的讓近的
			var mine: float = n.len - n.s
			var theirs: float = other.len - other.s
			if theirs < mine:
				var v_merge := _stop_speed(mine - theirs - n.half.y - other.half.y - 1.0)
				if v_merge < want:
					want = v_merge
					n.jam = true
			continue
		var off := _offset(n, other if o.size() < 5 else o[4], rel, dir)
		if j == _player_obs and not _player_at.is_empty() and n.two == 0 and _player_at.lane in [n.lane, n.next] and not (n.link and _player_at.lane == n.lane):
			# 玩家在這條路線上：沿路線量，車頭還沒對正時才看得到停在路口出口的玩家
			var ahead: float = _player_at.s - n.s
			if _player_at.lane == n.next:
				ahead += n.len + (0.0 if n.link else _lane[n.lane].end.distance_to(_lane[n.next].start))
			off = Vector2(_player_at.side - n.side, ahead)
		var along := off.y
		if along <= 0.0 or along > reach:
			continue
		if absf(off.x) > n.half.x + o[1].x + (ELBOW * 0.5 if bike else 0.3):
			continue
		if j == _player_obs:   # 玩家：照 REACT 秒前的車速跟車，跟太近的人急煞時會來不及
			var lead: float = maxf(0.0, _lead_hist[0] * _player.dir.dot(n.dir)) if not _lead_hist.is_empty() else 0.0
			var margin: float = 0.6 if n.tailgate else 2.0 + 1.5 * n.speed   # 一般駕駛約 1.5 秒車距
			var gap: float = along - n.half.y - o[1].y - margin
			# 距離不夠就比前車慢一點把距離拉開；夠的話照「前車速度＋剩餘距離煞得住」的車速跟
			var v_follow := sqrt(lead * lead + 2.0 * (HARD_BRAKE if lead > 1.0 else BRAKE) * gap) if gap >= 0.0 else maxf(0.0, lead + gap)
			if v_follow < want:
				want = v_follow
				n.by_player = true
				n.jam = false
			continue
		var v := _stop_speed(along - n.half.y - o[1].y - (0.8 if n.scooter else (0.6 if n.swing != 0 else (5.0 if quirks and is_block(o) else 2.0))))   # 要繞的東西前面多留幾公尺才切得出去
		if other != null and other.dir.dot(n.dir) > 0.8 and not n.link and not other.link and n.swing == 0 and not is_block(o):
			var moving: float = maxf(0.0, other.speed * other.dir.dot(n.dir))
			v = following_speed(along - n.half.y - o[1].y, moving, n.speed, n.headway, n.tailgate, n.scooter)
		if v < want:
			want = v
			n.by_player = false
			n.by_bus = other != null and _at_stop(other)
			n.jam = other != null and (n.link or other.link or facing)   # 路口內互卡才算，紅燈前排隊不算
	return want


## 同向跟車：保留個人的時間車距；不足時確實減到比前車慢，避免高速車流擠成一團。
static func following_speed(gap: float, lead: float, speed: float, headway: float, tailgate: bool, scooter: bool) -> float:
	var reserve := (0.8 if scooter else 2.0) + speed * (0.35 if tailgate else headway)
	var spare := gap - reserve
	if spare < 0.0:
		return maxf(0.0, lead + spare / maxf(headway, 0.5))
	return sqrt(lead * lead + 2.0 * BRAKE * spare)


## 附近可能碰到的車與行人，每次重新看路時更新，每一步只檢查這些
func _find_near(n: Dictionary, me: int, obs: Array, around: Array) -> void:
	n.near = []
	n.near_peds = []
	for j: int in around:
		var o: Array = obs[j]
		if j == me or j == _player_obs or absf(o[3] - n.y) > LaneMap.LEVEL:
			continue
		var reach: float = n.half.y + o[1].y + 3.0 + n.speed * SCAN * 2.0
		if n.pos.distance_squared_to(o[0]) > reach * reach:
			continue
		if o[2] != null:
			n.near.append(o[2])
		elif crowd and j - _player_obs - 1 < crowd.peds.size():
			n.near_peds.append(crowd.peds[j - _player_obs - 1])


static func _touch(pos: Vector2, dir: Vector2, half: Vector2, m: Dictionary) -> bool:
	var far: float = half.x + half.y + m.half.x + m.half.y   # 大多數離得遠，先用距離排除
	return pos.distance_squared_to(m.pos) < far * far and Geom.obb_overlap(pos, dir, half, m.pos, m.dir, m.half)


## m 沿 dir 方向看過去佔的半寬半長
static func _span(m: Dictionary, dir: Vector2) -> Vector2:
	var c := absf(m.dir.dot(dir))
	var s := absf(m.dir.cross(dir))
	return Vector2(m.half.x * c + m.half.y * s, m.half.y * c + m.half.x * s)


## 行人 p 附近走路會碰到的車與東西（玩家的車另外看，它每步都是新資料）
func things_near(p: Vector2) -> Array:
	return (npcs + blocks.map(func(b): return b[4])).filter(func(m): return m.y < LaneMap.LEVEL and m.pos.distance_to(p) < m.half.y + 4.0)


## 行人在 p、往前 reach 公尺內碰到的車或東西，沒有回傳空字典。things 來自 things_near
func in_the_way(p: Vector2, dir: Vector2, things: Array, reach := 0.0) -> Dictionary:
	for m in things + ([_player] if _player.has("half") and _player.get("y", 0.0) < LaneMap.LEVEL else []):
		if _touch(p + dir * reach / 2.0, dir, Vector2(0.25, 0.2 + reach / 2.0), m):
			return m
	return {}


## 這一步車頭會不會碰到別的車或行人。慢慢碰到只是停住，快的就是車禍。
## 只看車頭那一條：側面被別人頂住的車還可以往前離開
func _blocked(n: Dictionary, dt: float) -> bool:
	if n.speed <= 0.0:
		return false
	var nose: Vector2 = n.pos + n.dir * (n.half.y - 0.2 + n.speed * dt)
	var strip := Vector2(n.half.x * (0.7 if n.scooter else 0.9), 0.2)   # 並排的機車輕輕擦到不算
	# 玩家的車：讓車頭先碰到 0.3m（main 靠重疊判定車禍），之後就擋住，不會開進車裡
	if _player.has("half") and absf(_player.get("y", 0.0) - n.y) < LaneMap.LEVEL:
		if _still > REACT:   # 玩家已經停好：再急也看得到，先急煞，最後一定停在車外
			var brake: float = n.speed * n.speed / (4.0 * HARD_BRAKE) + 0.4
			if _touch(nose + n.dir * brake, n.dir, Vector2(n.half.x, brake), _player):
				n.want = 0.0
			if _touch(nose + n.dir * 0.2, n.dir, Vector2(n.half.x, 0.2), _player):
				return true
		elif _touch(nose - n.dir * 0.5, n.dir, strip, _player):
			return true
	var careful: bool = n.link or _lane[n.lane].alley   # 路口與巷弄會有人從旁邊切出來，快撞上就急煞
	var stop: float = n.speed * n.speed / (2.0 * HARD_BRAKE) * 0.5 + 0.2
	for m in n.near:
		if not _touch(nose, n.dir, strip, m):
			if careful and n.speed > 1.0:
				var gap: Vector2 = nose + n.dir * stop - m.dir * m.speed * n.speed / HARD_BRAKE * 0.5   # 煞停途中對方也在移動
				if _touch(gap, n.dir, Vector2(strip.x, stop), m):
					n.want = 0.0
			continue
		var v: Vector2 = n.dir * n.speed - m.dir * m.speed
		if v.dot(n.pos.direction_to(m.pos)) >= CRASH_V:
			knock(m, v * (0.5 if n.scooter or not m.scooter else 1.0), n.pos)
			var keep: Vector2 = n.dir * n.speed * BIKE_DRAG
			knock(n, v * -0.1 if not n.scooter else v * 0.2, m.pos)
			if m.scooter and not n.scooter:   # 汽車撞機車不會當場停住
				n.slide = keep
			return true
		var along: float = m.speed * m.dir.dot(n.dir)
		if along > 0.5:   # 同向行進中擦到：退到比對方慢一點，不會突然停在車陣裡
			n.speed = minf(n.speed, along * 0.9)
			continue
		return true
	for p in n.near_peds:
		if p.has("fall") or not Geom.obb_overlap(nose, n.dir, strip, p.pos, p.dir, Vector2(0.25, 0.2)):
			continue
		if n.speed >= CRASH_V:
			var keep: Vector2 = n.dir * n.speed
			crowd.knock(p, keep)
			knock(n, keep, p.pos)
			n.slide = keep * PED_DRAG[n.scooter]   # 人擋不住車，撞到後才煞停
		return true
	return false


## 玩家看不到 p（在後方或很遠）：車禍現場可以清走
static func unseen(p: Vector2, player: Dictionary) -> bool:
	var rel: Vector2 = p - player.pos
	return rel.length() > 90.0 or rel.length() > 30.0 and rel.dot(player.dir) < 0.0


## 對方在 n 的 (右方, 前方) 幾公尺；同車道照沿路位置算，彎道上才不會算偏
static func _offset(n: Dictionary, other, rel: Vector2, dir: Vector2) -> Vector2:
	if other != null and other.lane == n.lane and not n.link and not other.get("link", false) and not other.get("crashed", false):
		return Vector2(other.side - n.side, other.s - n.s)
	return Vector2(rel.dot(Vector2(-dir.y, dir.x)), rel.dot(dir))


## 機車（巷弄裡汽車也是）想靠在車道的哪個位置：平常照習慣左右飄，前面被擋就找最空的車縫鑽。
## 旁邊有車時一次最多靠過去空隙的一半，兩台同時往中間靠也不會碰到
func _pick_side(n: Dictionary, me: int, obs: Array, around := range(obs.size())) -> void:
	var dir: Vector2 = n.dir.rotated(-n.lean)
	var lim: Vector2 = _lane[n.next if n.link else n.lane].lim
	if n.link and n.turn == 1 or not n.link and n.next_turn == 1 and n.len - n.s < 3.0:
		lim.y = minf(lim.y, 0.3)   # 右轉不切進轉角的人行道
	var alley: bool = _lane[n.lane].alley and not n.link
	if alley and _lane[n.lane].pair and n.len - n.s < 15.0:   # 到路口前回到自己這一側
		lim.x = -0.4
	var cur: float = n.side
	var lo := -INF
	var hi := INF
	var dodge := false      # 前面有不會走的東西，不愛鑽的機車也得繞
	var ahead: Array = []   # 前方的車 [橫向位置, 要錯開多少, 車距, 還能走多遠]
	n.squeeze = INF
	for j: int in around:
		if j == me:
			continue
		var o: Array = obs[j]
		var rel: Vector2 = o[0] - n.pos
		if rel.length_squared() > SQUEEZE_LOOK * SQUEEZE_LOOK or absf(o[3] - n.y) > LaneMap.LEVEL:
			continue
		var player := j == _player_obs
		var off := _offset(n, o[2] if o.size() < 5 else o[4], rel, dir)
		var along := off.y
		var side := cur + off.x
		var w: float = n.half.x + o[1].x + (ELBOW if o[2] != null and (n.scooter or o[2].scooter) else PLAYER_ELBOW) + (0.08 if is_block(o) else 0.0)   # 對玩家、行人與汽車之間留多一點；要繞的東西再多留，才不會剛好卡在會煞停的寬度
		var gap: float = absf(along) - n.half.y - o[1].y
		var v := 0.0
		if player:
			v = _player.get("speed", 0.0) * _player.dir.dot(dir)
		elif o[2] != null:
			v = o[2].speed * o[2].dir.dot(dir)
		# 並排、切到前車後面會煞不住、切到後車前面會被追撞，這三種都不能靠過去（對玩家留更多）
		var closing: float = n.speed + (maxf(0.0, -v) if alley else 0.0)   # 對向來車會靠近
		var need: float = closing * 0.3 + closing * closing / (2.0 * HARD_BRAKE) if along > 0.0 \
			else maxf(0.0, v - n.speed) * 1.5 + v * 0.3 + (2.0 if player else 1.0)
		if gap < maxf(0.3, need):
			var room := maxf(0.0, absf(side - cur) - w)
			if is_block(o):   # 貼到障礙旁了還不夠寬：繼續讓開，不然會一直停在那裡
				if side > cur:
					hi = minf(hi, side - w)
				else:
					lo = maxf(lo, side + w)
			elif side > cur:
				hi = minf(hi, cur + room / 2)
			else:
				lo = maxf(lo, cur - room / 2)
			if gap < 0.3 and room < 0.5:
				n.squeeze = minf(n.squeeze, maxf(0.0, v) + SQUEEZE_V)
		if along > 0.0 and gap >= 0.3:
			dodge = dodge or is_block(o)
			ahead.append([side, w, gap, gap + 3.0 * (v if alley else maxf(0.0, v))])
	if n.link:   # 路口內不鑽，只避開下一條車道的邊緣；待轉的停到自己的位置
		n.side0 = clampf(WAIT_SLOTS[n.slot] if n.two == 2 else clampf(cur, lim.x, lim.y), lo, hi)
		return
	if dodge and quirks:   # 要繞的時候可以借用旁邊的車道
		var open: Array = quirks.sides(n.lane)
		lim = Vector2(minf(lim.x, -DODGE) if open[0] else lim.x, maxf(lim.y, DODGE) if open[1] else lim.y)
	var spots: Array = [clampf(n.habit, lim.x, lim.y)]
	if n.weave or alley or dodge:
		spots.append(clampf(cur, lim.x, lim.y))
		for q in ahead:
			for x in [q[0] - q[1] - 0.02, q[0] + q[1] + 0.02]:
				if x >= lim.x and x <= lim.y:
					spots.append(x)
	var sweep := 0.3 if dodge and n.speed < 1.0 else 3.0   # 停在障礙前時可以原地慢慢挪出去
	var best: float = spots[0]
	var best_score := -INF
	for x in spots:
		var free := SQUEEZE_LOOK
		for q in ahead:
			var through: bool = absf(q[0] - cur) >= q[1] and (q[0] - cur) * (q[0] - x) < 0.0 and q[2] < absf(x - cur) * sweep   # 橫移途中會掃到
			if absf(q[0] - x) < q[1] or through:
				free = minf(free, q[3])
		var score: float = free - absf(x - cur) - 2.0 * absf(x - n.habit)
		if score > best_score:
			best_score = score
			best = x
	n.side0 = clampf(best, lo, hi)


## 路線飄忽：機車每隔幾秒換個習慣的位置；愛亂換的駕駛沒事就換到隔壁車道
func _wander(n: Dictionary, dt: float) -> void:
	var l: Dictionary = _lane[n.lane]
	if n.weave:
		n.drift -= dt
		if n.drift <= 0.0:
			n.drift = randf_range(2.0, 6.0)
			n.habit = _alley_habit(l) if l.alley else randf_range(l.lim.x, l.lim.y)
	n.wander -= dt
	if n.wander > 0.0 or n.link or n.bay or l.motorway or n.speed < 3.0 or n.len - n.s < 40.0:
		return
	n.wander = randf_range(5.0, 15.0) if n.scooter else randf_range(15.0, 40.0)
	var di: int = [-1, 1].pick_random()
	var k := _beside(l, di)
	if k >= 0 and not (n.scooter and _lane[k].no_scooter):
		_shift(n, k, di)


## 沿著 n 要走的路線，到前方 other 的距離；不在路線上回傳 -1。車頭還沒對正時（轉彎中、要進左轉車道），
## 只看正前方會漏掉這些車
func _path_gap(n: Dictionary, other: Dictionary) -> float:
	var l: Dictionary = _lane[n.lane]
	if l.motorway:
		return -1.0
	if n.link:
		return n.len - n.s + other.s - n.enter if other.lane == n.next and n.two == 0 else -1.0
	return l.from + other.s - n.s if n.bay and other.lane == l.bay else -1.0


## 無號誌路口支線道：停車再開／閃紅燈先停住 HALT 秒，讓路則減速；路口淨空才把 n.go 設成可以通過
func _yield_speed(n: Dictionary, me: int, obs: Array, left: float) -> float:
	var ctrl: String = _lane[n.lane].ctrl
	if ctrl == "flash_yellow":
		return sqrt(FLASH_SPEED * FLASH_SPEED + 2.0 * BRAKE * left)
	if ctrl == "" or n.go:
		return INF
	if n.quirk == "dash" and quirks.may_dash(n, left):
		n.go = true
		return INF
	var must_stop: bool = ctrl != "yield" and not n.rolls
	if left < 4.0 and n.speed < 0.3:
		n.halt += SCAN
	var clear: bool = n.halt > GIVE_UP or _cross_clear(n, me, obs)
	n.go = clear and (n.halt >= HALT if must_stop else left < 12.0)
	if n.go:
		return INF
	if must_stop or not clear:
		return _stop_speed(left - n.half.y - 0.3)   # 車頭停在停止線後，不伸進橫向道路
	return sqrt(YIELD_SPEED * YIELD_SPEED + 2.0 * BRAKE * left)


## 路口（車道終點）附近有沒有會衝突的車：玩家、路口內的 NPC、行駛中的 NPC（同一條路排隊的不算）
func _cross_clear(n: Dictionary, me: int, obs: Array) -> bool:
	var at: Vector2 = _lane[n.lane].end
	for j in obs.size():
		if j == me:
			continue
		var o: Array = obs[j]
		if o[0].distance_to(at) > CROSS_LOOK or absf(o[3] - n.y) > LaneMap.LEVEL:
			continue
		var other = o[2]
		if other == null:
			if j == _player_obs:   # 再後面是行人
				return false
			continue
		if not other.link and _lane[other.lane].key == _lane[n.lane].key:
			continue
		if other.link or other.speed > 1.0:
			return false
	return true


## 闖紅燈前：路口內沒有車、橫向與對向沒有來車（含玩家）、旁邊沒有行人。同一條路上跟在後面或並排的不算
func _red_clear(n: Dictionary, me: int, obs: Array) -> bool:
	var at: Vector2 = _lane[n.lane].end
	for j in obs.size():
		if j == me or absf(obs[j][3] - n.y) > LaneMap.LEVEL:
			continue
		var d: float = obs[j][0].distance_to(at)
		var other = obs[j][2]
		if j == _player_obs:
			if d < RED_LOOK and _player.dir.dot(n.dir) < 0.7:
				return false
		elif other == null:
			if d < 15.0:
				return false
		elif other.link:
			if d < CROSS_LOOK:
				return false
		elif d < RED_LOOK and other.speed > 1.0 and _lane[other.lane].key != _lane[n.lane].key and other.dir.dot(at - other.pos) > 0.0:
			return false
	return true


## 輪子滾動角度依行駛距離累計；前輪轉向角由這一幀的轉向量（曲率 × 軸距）推算並平滑
func _roll_wheels(n: Dictionary, dyaw: float, ds: float, dt: float) -> void:
	n.spin = fmod(n.spin + ds / (0.48 if n.bus else _tires[1 if n.scooter else 0].r), TAU)
	var want := 0.0
	if ds > 0.005:
		want = clampf(atan(dyaw / ds * (5.7 if n.bus else WHEELBASE[n.scooter])), -MAX_STEER, MAX_STEER)
	n.steer = lerpf(n.steer, want, minf(1.0, dt * 8.0))


## 被玩家擋住停下：閃大燈、按喇叭，再久就找隔壁同向車道換過去
func _react_to_player(n: Dictionary, dt: float) -> void:
	n.flash = maxf(0.0, n.flash - dt)
	n.blink = maxf(0.0, n.blink - dt)
	n.honk = maxf(0.0, n.honk - dt)
	if not n.by_player or n.speed > 1.0 or _player.get("speed", 0.0) > 1.0:
		n.annoy = 0.0
		return
	n.annoy += dt
	if n.annoy > ANNOY and n.honk <= 0.0:
		n.honk = HONK_GAP
		n.flash = 1.2
		_play_horn(Vector3(n.pos.x, n.y + 1.0, n.pos.y))
	if n.annoy > PASS and not n.link and absf(n.side - n.side0) < 0.1:
		_change_lane(n)


## 打方向燈 secs 秒（0.8 秒閃一次）；正在打同一邊就不重來，不打燈的駕駛什麼都不做
func _signal(n: Dictionary, di: int, secs: float) -> void:
	if n.quirk == "wrong_lamp":
		di = -di
	if n.signals and (n.blink <= 0.0 or n.blink_dir != di):
		n.blink = secs
		n.blink_dir = di


## 要左轉的車開到漸變段起點就接進左轉車道（起點在內側車道中心線上，位置連續），之前 15m 開始打方向燈
## 換到新車道時想開的車速：照速限；特殊車輛（垃圾車、微電車等）維持自己的車速，不等下次看路才蓋回來
func _vmax(n: Dictionary) -> float:
	if quirks and n.get("mode", "") not in ["", "chase", "wait"]:
		return quirks.pace(n)
	return _lane[n.lane].limit / 3.6 * n.pace


func _enter_bay(n: Dictionary, moved: float) -> void:
	var l: Dictionary = _lane[n.lane]
	if n.s > l.from - 15.0 and n.s <= l.from + moved:
		_signal(n, -1, 2.5)
	if n.s < l.from or n.s - moved >= l.from:
		return
	_put_on(n, l.bay)
	n.s -= l.from
	_choose(n)


## 換到車道 k（在右 di=1 或在左 -1）；沒有空檔回傳 false
## tight：硬切，只要不會當場碰到就換
func _shift(n: Dictionary, k: int, di: int, tight := false) -> bool:
	if _lane[k].part != _lane[n.lane].part:   # 中間是分隔島
		return false
	var c: Curve2D = _lane[k].curve
	var s2 := c.get_closest_offset(n.pos)
	if tight and not quirks.room(n, c.sample_baked(s2)) or not tight and (_lane[k].len - s2 < 25.0 or not _lane_clear(k, s2, n)):
		return false
	var p := c.sample_baked(s2)
	var d := (c.sample_baked(minf(s2 + 1.0, _lane[k].len)) - p).normalized()
	n.side = (n.pos - p).dot(Vector2(-d.y, d.x))   # 從目前位置橫移過去
	_put_on(n, k)
	n.s = s2
	if n.scooter:   # 先不橫移，下一步重新看過旁邊的車再靠過去
		n.side0 = n.side
		n.scan = 0.0
	n.annoy = 0.0
	_signal(n, di, 3.0)
	n.vmax = _vmax(n)
	_choose(n)
	return true


func _change_lane(n: Dictionary) -> void:
	var l: Dictionary = _lane[n.lane]
	for di in [1, -1]:   # 先往外側（右）再往內側
		var k = _by_slot.get("%s:%d" % [l.key, l.i + di])
		if k == null or l.i + di < 0 or (n.scooter and _lane[k].no_scooter):
			continue
		if _shift(n, k, di):
			return


## 隔壁車道在 s 前後有沒有空檔（其他 NPC 與玩家都算）
func _lane_clear(k: int, s: float, n: Dictionary) -> bool:
	var c: Curve2D = _lane[k].curve
	var at := c.sample_baked(s)
	for o in npcs:
		if o.id == n.id:
			continue
		var bikes: bool = n.scooter and o.scooter   # 機車之間不需要留那麼多
		var back: float = 5.0 if bikes else 12.0 + (4.0 if o.bus else 0.0)
		var front: float = 4.0 if bikes else 15.0 + (4.0 if o.bus else 0.0)
		if o.lane == k and not o.link and o.s > s - back and o.s < s + front:
			return false
		if o.link or o.lane == k or o.pos.distance_squared_to(at) > 64.0:
			continue
		# 騎在車道線上的機車屬於別條車道，照位置再看一次有沒有擋在要橫移過去的範圍
		var rel: Vector2 = o.pos - at
		var side := rel.dot(Vector2(-n.dir.y, n.dir.x))
		var mine: float = (n.pos - at).dot(Vector2(-n.dir.y, n.dir.x))
		if absf(rel.dot(n.dir)) < n.half.y + o.half.y + 1.5 and side > minf(mine, 0.0) - 1.6 and side < maxf(mine, 0.0) + 1.6:
			return false
	var ps := c.get_closest_offset(_player.pos)
	return not (c.sample_baked(ps).distance_to(_player.pos) < 2.5 and ps > s - 12.0 and ps < s + 15.0)


## 兩車已接觸時，是不是 n 從後面撞上玩家：同方向、n 在玩家後方而且比較快，撞的是車尾（不是側面擦撞）。
## 對撞、路口側撞、玩家倒車或變換車道擦撞都不算
static func is_rear_end(n: Dictionary, player: Dictionary) -> bool:
	var rel: Vector2 = n.pos - player.pos
	var back := -rel.dot(player.dir)
	var side := absf(rel.dot(Vector2(-player.dir.y, player.dir.x)))
	var v: float = player.get("speed", 0.0)
	return back > 0.0 and n.dir.dot(player.dir) > 0.7 and v > -0.3 and n.speed > v \
		and n.half.y + player.half.y - back < n.half.x + player.half.x - side   # 前後重疊得比左右少＝從車尾撞進來


## 這一幀是否有 NPC 追撞玩家（取走後清空）
func take_rear_end() -> Dictionary:
	var n := _rear_end
	_rear_end = {}
	return n


## 路口 j 的幹線道上，有沒有行駛中的車 secs 秒內會到停止線
func major_coming(j: String, secs: float) -> bool:
	for n in npcs:
		var l: Dictionary = _lane[n.lane]
		if l.j1 == j and l.ctrl in ["", "flash_yellow"] and not n.link and not n.crashed and n.speed > 2.0 and n.len - n.s < n.speed * secs:
			return true
	return false


## 被玩家擋住、已經在按喇叭的後車
func blocked_behind() -> Dictionary:
	for n in npcs:
		if n.annoy > ANNOY and not n.crashed:
			return n
	return {}


## 玩家正後方 dist 公尺內最近的 NPC 車
func follower(pos: Vector2, dir: Vector2, dist: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d := dist
	for n in npcs:
		var rel: Vector2 = pos - n.pos
		var along := rel.dot(dir)
		if along > 0.0 and along < best_d and absf(rel.dot(Vector2(-dir.y, dir.x))) < 1.8 and n.dir.dot(dir) > 0.8:
			best = n
			best_d = along
	return best


func _play_horn(at: Vector3) -> void:
	for a in _horns:
		if not a.playing:
			a.global_position = at
			a.play()
			return


static func _stop_speed(dist: float) -> float:
	return sqrt(2.0 * BRAKE * maxf(dist, 0.0))


## 走到車道或路口連接曲線的盡頭就換到下一段；沒有下一段回傳 false（回收）
func _advance(n: Dictionary) -> bool:
	while n.s > n.len:
		if n.link and n.two == 2:   # 待轉區候轉：橫向綠燈才走，接到目標車道
			if _signals.state(_waits[_lane[n.lane].wait].group) != "G":
				n.s = n.len
				n.speed = 0.0
				n.want = 0.0
				return true
			var wt: Dictionary = _waits[_lane[n.lane].wait]
			var c2 := Curve2D.new()
			c2.bake_interval = 1.0
			for q in link_points(wt.pos, wt.dir, _lane[n.next].start, _lane[n.next].start_dir):
				c2.add_point(q[0], q[1], q[2])
			n.s -= n.len
			n.curve = c2
			n.len = c2.get_baked_length()
			n.two = 3
			continue
		# 兩次速度掃描之間可能轉紅，進入路口前再確認一次。
		if not n.link and not n.go and (_signals.state(_lane[n.lane].group) == "R" or _lane[n.lane].ctrl in ["stop", "flash_red", "yield"]):
			n.s = n.len
			n.speed = 0.0
			n.want = 0.0
			return true
		n.s -= n.len
		if n.link:
			n.link = false
			_put_on(n, n.next)
			if n.enter > 0.0:   # 迴轉：接在對向車道的中途
				n.s += n.enter
				n.enter = 0.0
				n.side = Quirks.U_SIDE
			n.vmax = _vmax(n)
			n.go = false
			n.full = 0.0
			n.halt = 0.0
			_choose(n, n.cross == 1)
		else:
			if n.next == -1:
				return false
			n.link = true
			n.turn = n.next_turn
			if n.two == 1:   # 直行進待轉區（車頭先朝原方向，候轉時再轉向）
				var wt: Dictionary = _waits[_lane[n.lane].wait]
				var c1 := Curve2D.new()
				c1.bake_interval = 1.0
				for q in link_points(_lane[n.lane].front, _lane[n.lane].end_dir, wt.pos, _lane[n.lane].end_dir):
					c1.add_point(q[0], q[1], q[2])
				n.curve = c1
				n.len = c1.get_baked_length()
				n.two = 2
				continue
			n.curve = quirks.link(n) if quirks else _link(n.lane, n.next, n.scooter)
			n.len = n.curve.get_baked_length()
	return true


func _link(a: int, b: int, scooter: bool) -> Curve2D:
	var key := "%d>%d%s" % [a, b, "s" if scooter else ""]
	if not _links.has(key):
		var la: Dictionary = _lane[a]
		var lb: Dictionary = _lane[b]
		var c := Curve2D.new()
		c.bake_interval = 1.0
		for p in link_points(la.front if scooter else la.end, la.end_dir, lb.start, lb.start_dir):
			c.add_point(p[0], p[1], p[2])
		_links[key] = c
	return _links[key]


## 物理每秒固定 60 步，幀數較低時一幀會跑好幾步；模型位置每幀只上傳一次。
## 車流每秒只模擬 30 次，畫面每幀都在前後兩步之間平順移動，高更新率螢幕上一樣順
func set_lag(t: float) -> void:
	if t != lag:
		lag = t
		_dirty = true


func _process(_dt: float) -> void:
	if _dirty:
		_dirty = false
		_draw()


func _draw() -> void:
	var counts := []
	counts.resize(_kinds.size())
	counts.fill(0)
	var far_counts := counts.duplicate()
	var tire_counts := [0, 0]
	for n in npcs:
		var k: Dictionary = _kinds[n.kind]
		var far: bool = k.far != null and _player.has("pos") and n.pos.distance_squared_to(_player.pos) > NEAR * NEAR
		var c: int = far_counts[n.kind] if far else counts[n.kind]
		if c >= k.mm.instance_count:
			continue
		var at := _shown(n)
		var basis := _facing(n, at[2]) * Basis(Vector3.BACK, n.roll * n.get("tip", 1.0))   # 倒地時繞車身縱軸翻倒
		var body := Transform3D(basis, Vector3(at[0].x, at[1] + 0.35 * sin(n.roll), at[0].y))
		if far:
			MeshUtil.mm_put(k.far.buf, c, body, n.paint)
			far_counts[n.kind] = c + 1
			continue
		MeshUtil.mm_put(k.buf, c, body, n.paint)
		counts[n.kind] = c + 1
		var t: int = 1 if n.scooter else 0
		for a in k.axles:   # 與玩家車相同：先繞 y 轉向，再繞輪軸 x 滾動
			if tire_counts[t] >= _tires[t].mm.instance_count:
				break
			var wb := Basis(Vector3.UP, n.steer if a[1] else 0.0) * Basis(Vector3.RIGHT, -n.spin)
			MeshUtil.mm_put(_tires[t].buf, tire_counts[t], body * Transform3D(wb.scaled(Vector3.ONE * (1.41 if n.bus else 1.0)), a[0]))
			tire_counts[t] += 1
	for i in _kinds.size():
		MeshUtil.mm_show(_kinds[i], counts[i], replaying)
		if _kinds[i].far:
			MeshUtil.mm_show(_kinds[i].far, far_counts[i], replaying)
	for t in 2:
		MeshUtil.mm_show(_tires[t], tire_counts[t], replaying)
	_draw_lamps()


static func _facing(n: Dictionary, dir: Vector2) -> Basis:
	return Basis(Vector3.UP, atan2(-dir.x, -dir.y)) * Basis(Vector3.RIGHT, n.pitch) * Basis(Vector3.BACK, n.get("bank", 0.0))


## 閃大燈（車頭兩盞白燈，每 0.15 秒亮暗）與換道方向燈（車頭車尾琥珀色，每 0.4 秒）
func _draw_lamps() -> void:
	var count := 0
	var cap: int = _lamps.mm.instance_count
	for n in npcs:
		if n.flash <= 0.0 and n.blink <= 0.0:
			continue
		var at := _shown(n)
		var body := Transform3D(_facing(n, at[2]), Vector3(at[0].x, at[1], at[0].y))
		var hx: float = n.half.x - 0.2
		var hy: float = n.half.y + 0.02
		var y := 1.0 if n.scooter else 0.62
		if n.flash > 0.0 and fmod(n.flash, 0.3) > 0.15:
			for sx in ([0.0] if n.scooter else [-hx, hx]):
				if count < cap:
					MeshUtil.mm_put(_lamps.buf, count, body * Transform3D(Basis.from_scale(Vector3(0.3, 0.14, 0.05)), Vector3(sx, y, -hy)), Color(1, 1, 0.92))
					count += 1
		if n.blink > 0.0 and fmod(n.blink, 0.8) > 0.4:
			for z in [-hy, hy]:
				for dx in ([-1, 1] if n.hazard else [n.blink_dir]):
					if count < cap:
						MeshUtil.mm_put(_lamps.buf, count, body * Transform3D(Basis.from_scale(Vector3(0.14, 0.12, 0.05)), Vector3(dx * (n.half.x - 0.05), y, z)), AMBER)
						count += 1
	MeshUtil.mm_show(_lamps, count, replaying)


## 倒地的機車被玩家的車頂到：至少跟車子一樣快，被推著走
func _shove(n: Dictionary, player: Dictionary) -> void:
	var v: Vector2 = player.dir * player.get("speed", 0.0)
	if v.dot(n.pos - player.pos) > 0.0 and n.slide.dot(v) < v.length_squared() \
			and absf(n.y - player.get("y", 0.0)) < LaneMap.LEVEL and _touch(player.pos, player.dir, player.half, n):
		n.slide = v


## 滑行中的車這一步碰到別台：機車被撞倒、分走一半速度，再去撞下一台；汽車太重，擋下來
func _slide_into(n: Dictionary, dt: float) -> void:
	if absf(_player.get("y", 0.0) - n.y) < LaneMap.LEVEL and n.slide.dot(_player.pos - n.pos) > 0.0 \
			and _touch(n.pos + n.slide * dt, n.dir, n.half, _player) and not _touch(n.pos, n.dir, n.half, _player):
		n.slide = Vector2.ZERO
		return
	for m in npcs:
		if m.id == n.id or absf(m.y - n.y) > LaneMap.LEVEL or not _touch(n.pos + n.slide * dt, n.dir, n.half, m):
			continue
		var v: Vector2 = n.slide - (m.slide if m.crashed else m.dir * m.speed)
		if v.dot(m.pos - n.pos) <= 0.0:   # 正在分開
			continue
		if not m.scooter:
			n.slide = Vector2.ZERO
			return
		elif v.length() >= TOPPLE_V:
			if m.crashed:
				m.slide += v * 0.5
			else:
				knock(m, v * 0.5, n.pos)
			n.slide -= v * 0.5
	_slide_into_things(n, dt)


## 滑行中的車碰到行人與路上的東西：人被撞倒、輕的撞飛，都只慢一點；重的擋下來
func _slide_into_things(n: Dictionary, dt: float) -> void:
	var at: Vector2 = n.pos + n.slide * dt
	if crowd and n.y < LaneMap.LEVEL:
		for p in crowd.peds:
			if p.has("fall") or n.slide.dot(p.pos - n.pos) <= 0.0 or not Geom.obb_overlap(at, n.dir, n.half, p.pos, p.dir, Vector2(0.25, 0.2)):
				continue
			if n.slide.length() < FALL_V:
				n.slide = Vector2.ZERO
				return
			crowd.knock(p, n.slide)
			n.slide *= PED_DRAG[n.scooter]
	for b in blocks:
		var o: Dictionary = b[4]
		if not o.block or absf(o.y - n.y) > LaneMap.LEVEL or n.slide.dot(o.pos - n.pos) <= 0.0 or not Geom.obb_overlap(at, n.dir, n.half, o.pos, o.dir, o.half):
			continue
		if Oddities.KINDS[o.kind].how != "light":
			n.slide = Vector2.ZERO
			return
		Oddities.fling(o, n.slide)
		n.slide *= 0.9


## 玩家的汽車往前撞開碰到的每一台車，回傳車速剩下的比例：機車只減速一點，撞上汽車就停住
func ram(me: Dictionary) -> float:
	var keep := 1.0
	var v: Vector2 = me.dir * me.speed
	for n in npcs:
		if n.crashed or absf(n.y - me.y) > LaneMap.LEVEL or v.dot(n.pos - me.pos) <= 0.0 or not _touch(me.pos, me.dir, me.half, n):
			continue
		knock(n, v * keep, me.pos)
		keep *= BIKE_DRAG if n.scooter else 0.0
	return keep


## 玩家車身（中心、車頭方向、半寬半長）撞到的 NPC 車，沒有回傳空字典。已經倒地的機車是被推開，不算再撞一次
func hit(c: Vector2, f: Vector2, h: Vector2, y := 0.0) -> Dictionary:
	for n in npcs:
		if not (n.crashed and n.scooter) and absf(n.y - y) < LaneMap.LEVEL and Geom.obb_overlap(c, f, h, n.pos, n.dir, n.half):
			return n
	return {}


## 被撞：停下並往撞擊方向滑出；機車往 from 的另一側倒地，騎士摔離機車
func knock(n: Dictionary, push: Vector2, from: Vector2) -> void:
	if n.crashed:
		return
	n.crashed = true
	n.speed = 0.0
	n.slide = push * (0.9 if n.scooter else 0.3)
	if n.scooter:
		n.tip = Crowd.tip_side(n.pos, n.dir, from)
		if crowd:
			crowd.throw_rider(n.pos, n.dir, n.tip, push * 0.6, _kinds[n.kind].rider[0], _kinds[n.kind].rider[1], n.y)
		n.kind = _kinds[n.kind].bare


## 挑一台拍得到玩家的 NPC 車：50m 內、玩家在鏡頭 ±40° 內、中間沒有房子或其他車擋住，接下來也不轉彎。
## 玩家越靠近畫面中央、距離越接近 15m 越優先；都拍不到就回傳 {}。
## skip：射線要略過的碰撞體（玩家自己的車）
func witness_for(pos: Vector2, exclude := -1, skip: Array = [], y := 0.0) -> Dictionary:
	var best: Dictionary = {}
	var best_score := INF
	for n in npcs:
		if n.id == exclude or n.crashed or absf(n.y - y) > LaneMap.LEVEL or _turning(n):
			continue
		var eye: Vector2 = n.pos + n.dir * n.half.y
		var rel: Vector2 = pos - eye
		var d := rel.length()
		if d < 4.0 or d > 50.0:
			continue
		var off := absf(rel.angle_to(n.dir))
		if off > deg_to_rad(40):
			continue
		if not _clear_view(Vector3(eye.x, n.y + _eye(n), eye.y), Vector3(pos.x, y + 1.4, pos.y), skip, n.id):
			continue
		var score := off / deg_to_rad(40) + absf(d - 15.0) / 35.0
		if score < best_score:
			best = n
			best_score = score
	if best.is_empty():
		return {}
	return {"type": "npc", "id": best.id, "label": "路過%s的行車紀錄器" % _kinds[best.kind].name}


## 中間沒有房子（碰撞體）也沒有汽車、公車擋住。skip：略過的碰撞體；id：略過的車
func _clear_view(from: Vector3, to: Vector3, skip: Array, id: int) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	var ignore: Array[RID] = []
	ignore.assign(skip)
	ray.exclude = ignore
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty() and not _hidden_by_car(Geom.v2(from), Geom.v2(to), to.y - 1.4, id)


## 玩家的行車紀錄器（前鏡頭）現在拍不拍得清楚 n
func player_sees(n: Dictionary, skip: Array = []) -> bool:
	var eye: Vector2 = _player.pos + _player.dir * 0.6
	var rel: Vector2 = n.pos - eye
	var y: float = _player.get("y", 0.0)
	return rel.length() > 4.0 and rel.length() < 45.0 and absf(rel.angle_to(_player.dir)) < deg_to_rad(40) \
		and absf(n.y - y) < LaneMap.LEVEL and _clear_view(Vector3(eye.x, y + 1.25, eye.y), Vector3(n.pos.x, n.y + 1.4, n.pos.y), skip, n.id)


func name_of(n: Dictionary) -> String:
	return _kinds[n.kind].name


## 行車紀錄器離地多高：公車裝在大擋風玻璃上，其他車略高過轎車車頂，貼著前車也拍得到
static func _eye(n: Dictionary) -> float:
	return 2.2 if n.bus else 1.6


## 接下來幾秒會轉彎：鏡頭會甩開，拍不到整段
static func _turning(n: Dictionary) -> bool:
	return n.turn != 0 if n.link else n.next_turn != 0 and n.len - n.s < n.speed * StateRecorder.POST + 3.0


## 從 a 看 b，中間有沒有被其他汽車、公車擋住
func _hidden_by_car(a: Vector2, b: Vector2, y: float, skip: int) -> bool:
	var half := Vector2(0.3, a.distance_to(b) / 2)
	return npcs.any(func(o): return o.id != skip and not o.scooter and absf(o.y - y) < LaneMap.LEVEL \
		and Geom.obb_overlap((a + b) / 2, a.direction_to(b), half, o.pos, o.dir, o.half))


## 重播用：每台 NPC 的 [id, x, z, 朝向, 高度, 半車長, 鏡頭高度]，行車紀錄器視角靠 id 找到拍攝的車
func poses() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for n in npcs:
		out.append_array([n.id, n.pos.x, n.pos.y, atan2(-n.dir.x, -n.dir.y), n.y, n.half.y, _eye(n)])
	return out


## 重播用：目前畫面上所有 NPC 車（車身各車型、再接兩種輪子，最後一筆是車燈）的位置
## 所有車的位置
func positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	for n in npcs:
		out.append(n.pos)
	return out


## 只存畫得到的那幾台，省記憶體（重播存 5 秒、每秒 30 份）
func snapshot() -> Array:
	return (_kinds + _fars + _tires + [_lamps]).map(func(k): return [k.get("n", 0), k.buf.slice(0, k.get("n", 0) * (k.buf.size() / k.mm.instance_count))])


func show_snapshot(snap: Array) -> void:
	var all: Array = _kinds + _fars + _tires + [_lamps]
	for i in mini(all.size(), snap.size()):
		var buf: PackedFloat32Array = snap[i][1].duplicate()
		buf.resize(all[i].buf.size())
		all[i].mm.buffer = buf
		MeshUtil.mm_count(all[i].mm, snap[i][0])
