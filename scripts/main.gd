extends Node3D
## 選地圖與車 → 自由駕駛 → Enter 停妥後結算。
## 測試模式：所有違規都記錄（檢舉機率、警察、科技執法在 M2 才加入）。
## 大安區有 NPC 車輛與行人；撞到就當場結束。

const MAPS := ["res://maps/daan.json", "res://maps/test_intersection.json"]
const RULES_PATH := "res://data/rules.json"

static var map_index := 0   # 切換地圖時重載場景，用 static 保留選擇

var map: LaneMap
var rules_data: Dictionary
var signals: SignalSystem
var vehicle: Vehicle
var engine: RuleEngine
var recorder := StateRecorder.new()
var violations: Array = []   # {id, t, pos, yaw, witness, clip}
var hud: Hud
var traffic: Traffic   # 測試路口地圖沒有 NPC，違規測試才可重現
var crowd: Crowd
var _chooser: Label
var _ended := false


func _ready() -> void:
	_build_environment()
	map = LaneMap.load_json(MAPS[map_index])
	rules_data = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
	MapBuilder.build(self, map)
	signals = SignalSystem.new()
	add_child(signals)
	signals.setup(map.data.signals)
	var layer := CanvasLayer.new()
	add_child(layer)
	var credits := Label.new()   # 開放資料授權規定須標示來源
	credits.text = "\n".join(map.data.get("attribution", []))
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credits.add_theme_font_size_override("font_size", 14)
	credits.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	credits.offset_left = 20
	credits.offset_right = -20
	credits.offset_top = -90
	layer.add_child(credits)
	_chooser = Label.new()
	_chooser.text = "地圖：%s\nM 切換地圖\n\n1　汽車\n2　機車" % map.data.name
	_chooser.add_theme_font_size_override("font_size", 40)
	_chooser.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chooser.set_anchors_preset(Control.PRESET_CENTER)
	_chooser.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_chooser.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(_chooser)


func _build_environment() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR   # 相容渲染器用天空環境光會整片泛白
	env.environment.ambient_light_color = Color(0.62, 0.66, 0.72)
	env.environment.ambient_light_energy = 0.35
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.fog_enabled = true   # 遠景淡出，也藏住地圖邊緣
	env.environment.fog_light_color = Color(0.72, 0.78, 0.86)
	env.environment.fog_mode = Environment.FOG_MODE_DEPTH   # 近處不受霧影響，只淡出遠景
	env.environment.fog_density = 1.0
	env.environment.fog_depth_begin = 100.0
	env.environment.fog_depth_end = 500.0   # 配合 TiledMesh 的可視距離
	env.environment.fog_sky_affect = 0.0
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.6   # 相容渲染器較亮，預設 1.0 會讓淺色地面過曝
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 50.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL   # 單層陰影，網頁版較省
	add_child(sun)


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey) or not e.pressed or e.echo:
		return
	if vehicle == null:
		if e.physical_keycode == KEY_M:
			map_index = (map_index + 1) % MAPS.size()
			get_tree().reload_current_scene()
		elif e.physical_keycode == KEY_1:
			spawn("car")
		elif e.physical_keycode == KEY_2:
			spawn("scooter")
	elif e.physical_keycode == KEY_ENTER and not _ended and vehicle.stopped():
		finish()


func spawn(kind: String) -> void:
	_chooser.get_parent().queue_free()
	vehicle = Vehicle.new()
	vehicle.setup(kind)
	add_child(vehicle)
	var s: Dictionary = map.data.spawn
	vehicle.global_position = Vector3(s.pos[0], 0, s.pos[1])
	vehicle.rotation.y = s.yaw
	vehicle.moved.connect(_on_moved)
	engine = RuleEngine.new(rules_data, map, signals.state)
	hud = Hud.new()
	add_child(hud)
	hud.setup_map(map.data.roads, vehicle)
	if map.data.lanes[0].has("j1"):   # 有車道連接資料的地圖才放 NPC
		crowd = Crowd.new()
		add_child(crowd)
		crowd.setup(map, signals)
		crowd.fill(Geom.v2(vehicle.global_position))
		traffic = Traffic.new()
		add_child(traffic)
		traffic.setup(map, signals)
		traffic.fill(Geom.v2(vehicle.global_position))


func _process(_delta: float) -> void:
	if vehicle and not _ended:
		hud.show_state(vehicle, map.lane_at(Geom.v2(vehicle.global_position)))


func _on_moved(prev: Dictionary, cur: Dictionary) -> void:
	if _ended:
		return
	var npc = null
	if traffic:
		_step_npcs(prev, cur)
		if _ended:
			return
		if Engine.get_physics_frames() % 2 == 0:   # 重播用的 NPC 位置隔幀存，省記憶體
			npc = [traffic.snapshot(), crowd.snapshot()]
	recorder.push(cur, signals.clock, npc)
	for v in engine.step(prev, cur):
		v.witness = _pick_witness(v)
		violations.append(v)
	# 違規後再錄 POST 秒才定稿證據片段
	for v in violations:
		if not v.has("clip") and cur.t >= v.t + StateRecorder.POST:
			v.clip = recorder.clip_around(v.t)


func _step_npcs(prev: Dictionary, cur: Dictionary) -> void:
	var dt: float = cur.t - prev.t
	var me := {"pos": Geom.v2(cur.pos), "dir": Geom.forward_of(cur.yaw),
		"half": Vector2(vehicle.spec.size.x / 2, vehicle.spec.size.z / 2)}
	crowd.step(dt, me.pos)
	traffic.step(dt, me, crowd.positions())
	# 停住被 NPC 碰到不算玩家肇事
	if absf(cur.speed) > 0.5 and (traffic.hit(me.pos, me.dir, me.half) or crowd.hit(me.pos, me.dir, me.half)):
		var v := {"id": "crash", "t": cur.t, "pos": cur.pos, "yaw": cur.yaw}
		recorder.push(cur, signals.clock, [traffic.snapshot(), crowd.snapshot()])
		v.witness = _pick_witness(v)
		violations.append(v)
		finish()


## 測試模式：檢舉人是虛擬的，隨機為路人或後方行車紀錄器
func _pick_witness(v: Dictionary) -> Dictionary:
	if randf() < 0.5:
		var fwd := Vector3(-sin(v.yaw), 0, -cos(v.yaw))
		var right := Vector3(cos(v.yaw), 0, -sin(v.yaw))
		return {"type": "static", "label": "路人（測試模式）", "eye": v.pos + right * 7.0 + fwd * 6.0 + Vector3.UP * 1.6}
	return {"type": "follow", "label": "行車紀錄器（測試模式）"}


func finish() -> void:
	_ended = true
	for v in violations:
		if not v.has("clip"):
			v.clip = recorder.clip_around(v.t)
	vehicle.input_enabled = false
	vehicle.set_physics_process(false)
	vehicle.set_mirrors_active(false)
	vehicle.visible = false   # 重播時只顯示幽靈車
	hud.queue_free()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var screen := ResultScreen.new()
	add_child(screen)
	screen.show_result(self, signals, rules_data.rules, vehicle.kind, violations, map.data.name)
