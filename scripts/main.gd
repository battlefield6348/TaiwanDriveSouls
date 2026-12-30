extends Node3D
## 選地圖 → 開車上路 → Enter 停妥後結算。行進越久分數越高；停車時可以看行車紀錄器檢舉別人。
## 測試模式：所有違規都記錄（檢舉機率、警察攔停在 M2 才加入）；超速例外，只有開過測速點才記。
## 城市地圖（tools/gen_city.py 隨機生成）有 NPC 車輛與行人；撞到後讓車禍演完，5 秒後結算。
## 檢舉與重播都來自其他車輛的行車紀錄器；車禍重播自己與對方的行車紀錄器。

const MAPS := ["res://maps/taiwan.json", "res://maps/test_intersection.json"]
const TEST_MAP := 1   # 測試路口沒有 NPC，違規測試才可重現
const RULES_PATH := "res://data/rules.json"
## 民眾不可檢舉、現場也沒有警察的違規
const UNREPORTED := "無人舉發（民眾不可檢舉，當時附近沒有警察或科技執法）"
const CRASHES := ["crash", "rear_end", "struck", "hit_signal", "river", "hit_object", "hit_animal", "fall"]
const POLE_BREAK := 20.0 / 3.6   # 撞上號誌桿的車速到這裡才算車禍（汽車會撞斷），更慢只是被擋下
const CRASH_HOLD := 5.0   # 車禍發生後幾秒結算
const SETTINGS := "user://settings.cfg"

static var spawn_at := ""   # 指定出生點（"x,z" 或路名），空字串＝隨機；也可用網址 ?spawn= 或命令列 -- --spawn= 指定
static var map_index := 0   # 切換地圖時重載場景，用 static 保留選擇

var map: LaneMap
var rules_data: Dictionary
var signals: SignalSystem
var vehicle: Vehicle
var engine: RuleEngine
var recorder := StateRecorder.new()
var violations: Array = []   # {id, who, t, pos, yaw, witness, clip}
var dashcam: Dashcam         # 玩家的行車紀錄器；沒有 NPC 的地圖沒有
var drive_time := 0.0        # 行進了幾秒，每秒 1 分
var hud: Hud
var touch: TouchControls   # 手機、平板的觸控鍵
var traffic: Traffic   # 測試路口地圖沒有 NPC，違規測試才可重現
var crowd: Crowd
var oddities: Oddities   # 台灣怪狀：路上的東西；NPC 的怪行為在 Traffic.quirks
var quality: Quality
var npc_every := 2     # 車流與行人每幾個物理步走一次（每秒 30 次；畫面在兩步之間平順移動，看起來一樣順）
var _npc_dt := 0.0
var _crash_t := -1.0   # 車禍發生的時間，沒有為 -1
var _incidents: Array = []
var _incident_notice: Label
var _notice_until := 0.0
var _chooser: CanvasLayer
var _preview: Camera3D
var _ended := false
var _screen: ResultScreen
var _review: DashcamScreen   # 正在看行車紀錄器
var _start := {}       # 這一局的出生點 {pos, yaw}
var _loading := CanvasLayer.new()
var _stage := Label.new()
var _built := false        # 街景與號誌建好了
var _wanted := ""          # 街景還沒建完就選好的車
var _yielded := 0          # 上次讓出畫面的時間（毫秒）
var _status: Label         # 選單上的街景進度
var _told := 0             # 練習模式：已經提示過的違規筆數
var _practice := false     # 這一局開了練習模式
var _loading_title := "台灣駕駛魂"
var _progress := ProgressBar.new()
signal menu_ready
signal driving_ready


func _ready() -> void:
	TouchControls.detect()
	Engine.max_physics_steps_per_frame = 4   # 跟不上時就慢一點，不要每幀補算更多步、越補越慢
	process_priority = -1   # 先算好 NPC 畫面要畫到哪，Traffic 等才畫
	if Bench.arg("bench") != "":
		var bench := Bench.new()
		bench.main = self
		add_child(bench)
	_loading.layer = 10
	add_child(_loading)
	var bg := ColorRect.new()
	bg.color = Color("091d30")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading.add_child(bg)
	_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage.add_theme_font_size_override("font_size", 30)
	_stage.add_theme_color_override("font_color", Color("74e5ce"))
	bg.add_child(_stage)
	_progress.set_anchors_preset(Control.PRESET_CENTER)
	_progress.offset_left = -230
	_progress.offset_top = 88
	_progress.size = Vector2(460, 12)
	_progress.show_percentage = false
	_progress.step = 0.01
	_progress.max_value = 7
	for part in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("203b4e") if part == "background" else Color("74e5ce")
		style.set_corner_radius_all(6)
		_progress.add_theme_stylebox_override(part, style)
	bg.add_child(_progress)
	await _show_stage("讀取地圖", 1)
	_build_environment()
	map = LaneMap.load_json(MAPS[map_index])
	rules_data = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
	# 先出選單，街景在選車時於背後建完；還沒建完就選了車，會等建完直接上路
	_show_menu()
	get_viewport().disable_3d = true
	_loading.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	_yielded = Time.get_ticks_msec()
	await MapBuilder.build(self, map, _build_stage)
	await _add_signals(_build_stage)
	_built = true
	_loading.hide()
	if _wanted == "":
		get_viewport().disable_3d = false
		_status.text = ""
		_chooser.get_node("Backdrop").hide()
	menu_ready.emit()
	if _wanted != "":
		spawn()


## 建置街景的進度。每做滿一小段時間才讓出一幀，讓選單保持能按；已經選好車就做久一點，早點建完
func _build_stage(message: String, step: int, fraction := 0.0) -> void:
	_progress.value = step - 1 + fraction
	var percent := 100.0 * _progress.value / _progress.max_value
	_stage.text = "%s\n\n%s中… %d%%" % [_loading_title, message, percent]
	_status.text = "街景準備中，可以先選車　%d%%" % percent
	if Time.get_ticks_msec() - _yielded < (25 if _wanted == "" else 120):
		return
	await get_tree().process_frame
	_yielded = Time.get_ticks_msec()


func _add_signals(progress := Callable()) -> void:
	signals = SignalSystem.new()
	add_child(signals)
	await signals.setup(map.data.signals, map.data.get("crosswalks", []), map.data.get("flashers", []), map.data.lanes, progress)


## 重新開始：地圖留著不重建，只清掉這一局的車、車流、行人與結算畫面；號誌桿被撞斷過才重做號誌
func restart() -> void:
	for n in [_screen, vehicle, traffic, crowd, oddities]:
		if n:
			n.queue_free()
	_screen = null
	vehicle = null
	traffic = null
	crowd = null
	oddities = null
	engine = null
	recorder = StateRecorder.new()
	violations = []
	dashcam = null
	drive_time = 0.0
	_crash_t = -1.0
	_incidents.clear()
	_notice_until = 0.0
	if is_instance_valid(_incident_notice):
		_incident_notice.queue_free()
	_ended = false
	await get_tree().process_frame
	if signals.poles.any(func(p): return p.down):
		signals.free()
		_add_signals()
	_show_menu()


func _show_stage(message: String, step: int, fraction := 0.0) -> void:
	_loading.show()
	_progress.value = step - 1 + fraction
	_stage.text = "%s\n\n%d / %d　%s中…" % [_loading_title, step, _progress.max_value, message]
	# process_frame 在繪製之前觸發，跨兩次確保至少呈現一幀。
	if fraction == 0.0:
		await get_tree().process_frame
	await get_tree().process_frame


func _spawn_request() -> String:
	if spawn_at != "":
		return spawn_at
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--spawn="):
			return a.trim_prefix("--spawn=")
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('spawn') || ''"))
	return ""


func _show_menu() -> void:
	_start = map.pick_spawn(_spawn_request())
	_preview = Camera3D.new()
	_preview.cull_mask &= ~Vehicle.MIRROR_SUN_LAYER
	_preview.position = _start.pos + Vector3.UP * 3.4
	_preview.rotation = Vector3(-0.16, _start.yaw + 0.28, 0)
	add_child(_preview)
	_chooser = CanvasLayer.new()
	add_child(_chooser)
	var backdrop := ColorRect.new()   # 街景還沒建好時的底色
	backdrop.name = "Backdrop"
	backdrop.color = Color("091d30")
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.visible = not _built
	_chooser.add_child(backdrop)
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color("091d3038")
	_chooser.add_child(shade)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.panel_style())
	panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.offset_left = 64
	_chooser.add_child(panel)
	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 14)
	panel.add_child(menu)
	var title := Label.new()
	title.text = "台灣駕駛魂"
	title.add_theme_font_size_override("font_size", 52)
	menu.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "TAIWAN   /   DRIVE SOULS"
	subtitle.add_theme_color_override("font_color", Color("74e5ce"))
	menu.add_child(subtitle)
	var location := Label.new()
	location.text = map.data.name + "\n" + ("台北、台中、高雄、花蓮　國道1、3號　北中南橫與台9線\n碰撞即結算" if map_index == 0 else "無車流與行人　練習路口駕駛")
	location.add_theme_font_size_override("font_size", 19)
	menu.add_child(location)
	var keys := not TouchControls.active   # 觸控模式不顯示鍵盤按鍵提示
	for item in [["1　 開始駕駛" if keys else "開始駕駛", spawn], ["M　切換地圖" if keys else "切換地圖", _switch_map]]:
		var button := Button.new()
		button.text = item[0]
		button.custom_minimum_size = Vector2(370, 54)
		button.add_theme_font_size_override("font_size", 22)
		for state in ["normal", "hover", "pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("203b4e") if state == "normal" else Color("10766e")
			style.set_corner_radius_all(6)
			button.add_theme_stylebox_override(state, style)
		button.pressed.connect(item[1])
		menu.add_child(button)
	var practice := CheckButton.new()   # 預設關：違規要到結算才知道；打開後違規當下就提示
	practice.text = "練習模式：違規當下提示"
	practice.button_pressed = practice_mode()
	practice.add_theme_font_size_override("font_size", 20)
	practice.custom_minimum_size = Vector2(370, 48)   # 觸控也好按
	practice.focus_mode = Control.FOCUS_NONE
	practice.toggled.connect(_set_practice)
	menu.add_child(practice)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 18)
	_status.add_theme_color_override("font_color", Color("74e5ce"))
	menu.add_child(_status)
	var credits := Label.new()
	credits.text = "\n".join(map.data.get("attribution", []))
	credits.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credits.add_theme_font_size_override("font_size", 14)
	credits.add_theme_constant_override("outline_size", 5)
	credits.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	credits.offset_left = 20
	credits.offset_right = -20
	credits.offset_top = -80
	_chooser.add_child(credits)


## 練習模式存在 user://settings.cfg（網頁版存在瀏覽器裡），下次開遊戲還記得
static func practice_mode() -> bool:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	return cfg.get_value("play", "practice", false)


func _set_practice(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("play", "practice", on)
	cfg.save(SETTINGS)


## 練習模式：新記下的違規馬上在畫面上方提示（車禍另有現場處理的提示，不重複）
func _tell_new_violations() -> void:
	if _told >= violations.size():
		return
	var names := []
	for v in violations.slice(_told):
		if v.id not in CRASHES:
			names.append(rules_data.rules[v.id].name + ("（無人舉發）" if v.get("unreported", false) else ""))
	_told = violations.size()
	if not names.is_empty():
		hud.toast("違規：" + "、".join(names))


func _switch_map() -> void:
	if not _built:   # 街景建到一半不能重載場景
		return
	map_index = (map_index + 1) % MAPS.size()
	get_tree().reload_current_scene()


func _build_environment() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("386ca0")
	sky.sky_horizon_color = Color("c4d9e4")
	sky.sky_curve = 0.24
	sky.ground_horizon_color = Color("c4d9e4")   # 從高處看，地圖盡頭與天空同色，不露出棕色的帶子
	sky.ground_bottom_color = Color(0.72, 0.78, 0.86)
	env.environment.sky.sky_material = sky
	env.environment.sky.radiance_size = Sky.RADIANCE_SIZE_32   # 只用在淡淡的反光，預設大小要多花時間準備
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
	quality = Quality.new()
	quality.env = env.environment
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_color = Color("fff1da")
	sun.light_energy = Quality.SUN
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 50.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL   # 單層陰影，網頁版較省
	sun.layers = Vehicle.SUN_LAYER
	add_child(sun)
	quality.sun = sun
	quality.main = self
	add_child(quality)
	quality.set_process(false)   # 上路後才開始量幀數；要在 add_child 之後，節點 ready 時會自動打開
	var mirror_sun: DirectionalLight3D = sun.duplicate()   # 後照鏡用同樣的陽光但沒有陰影，不必每面鏡子再畫一次陰影
	mirror_sun.shadow_enabled = false
	mirror_sun.light_energy = Quality.SUN_FLAT
	mirror_sun.layers = Vehicle.MIRROR_SUN_LAYER
	add_child(mirror_sun)


func _unhandled_input(e: InputEvent) -> void:
	if _loading.visible or not (e is InputEventKey) or not e.pressed or e.echo:
		return
	if vehicle == null:
		if e.physical_keycode == KEY_M:
			_switch_map()
		elif e.physical_keycode == KEY_1:
			spawn()
	elif _review:   # 看片時其他按鍵都不作用
		if e.physical_keycode in [KEY_V, KEY_ESCAPE]:
			_close_review()
	elif e.physical_keycode == KEY_V:
		_open_review()
	elif e.physical_keycode == KEY_L and not _ended and vehicle.stopped():
		for incident in _incidents:
			if incident.state == "pending" and vehicle.position.distance_to(incident.pos) <= 30.0:
				incident.state = "waiting"
				incident.remaining = 12.0
	elif e.physical_keycode == KEY_ENTER and not _ended and vehicle.stopped():
		finish()


## 停妥、拉手煞車才能看行車紀錄器。看片時不畫街景，省下來給重播；車流與號誌照常進行
func _open_review() -> void:
	if _ended or not dashcam or _crash_t >= 0.0:
		return
	if not (vehicle.stopped() and vehicle.controls.parked):
		hud.toast("停妥並拉起手煞車，才能看行車紀錄器")
		return
	_show_driving(false)
	_review = DashcamScreen.new()
	_review.setup(self, signals, rules_data.rules, dashcam)
	_review.closed.connect(_close_review)
	add_child(_review)


func _close_review() -> void:
	if not _review:
		return
	_review.queue_free()
	_review = null
	_show_driving(true)


func _show_driving(on: bool) -> void:
	vehicle.input_enabled = on
	vehicle.visible = on
	vehicle.set_mirrors_active(on)
	hud.visible = on
	touch.release_all()
	touch.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	touch.visible = on and TouchControls.active
	quality.set_process(on)
	get_viewport().disable_3d = not on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on and not TouchControls.active else Input.MOUSE_MODE_VISIBLE


## 還在載入畫面時，先把會用到的兩種畫法各往四個方向畫一幀，著色器都編好：
## 第 0～2 級有影子、原解析度，第 3、4 級沒影子、降解析度（3D 解析度不是 1 時改畫到中間畫面再放大，
## 要另一套著色器）。不然自動畫質降到第 3 級時會卡零點幾秒，差的手機更久
func _prewarm() -> void:
	var full := Quality.budget_scale(DisplayServer.window_get_size())
	for mode in [[false, Quality.LEVELS[3].scale * full], [true, full]]:
		quality.sun.shadow_enabled = mode[0]
		get_viewport().scaling_3d_scale = mode[1]
		vehicle.cam.rotation.y = 0.0
		var shown := _showcase()
		var t0 := Time.get_ticks_msec()
		await RenderingServer.frame_post_draw
		if Bench.on:
			print("BENCH_PREWARM 展示所有車種 %d 毫秒" % (Time.get_ticks_msec() - t0))
		_showcase_end(shown)
		for k in 4:
			vehicle.cam.rotation.y = k * PI / 2
			await RenderingServer.frame_post_draw
	vehicle.cam.rotation.y = 0.0


## 車流、行人、路上物件的每個 MultiMesh 各拿一個放到鏡頭前排成一片，畫一幀就把著色器都編好：
## 特殊車輛（垃圾車、陣頭…）平常要等第一次出現才編，行駛中會卡一下。回傳原本的狀態給 _showcase_end 還原
func _showcase() -> Array:
	var saved := []
	if not traffic:
		return saved
	var eye := vehicle.cam.global_transform
	for root in [traffic, crowd, oddities]:
		for mi: MultiMeshInstance3D in root.find_children("*", "MultiMeshInstance3D", true, false):
			var mm := mi.multimesh
			if mm.instance_count == 0:
				continue
			saved.append([mi, mi.visible, mm.visible_instance_count, mm.get_instance_transform(0)])
			var i := saved.size() - 1
			mm.set_instance_transform(0, Transform3D(Basis(), eye * Vector3((i % 8 - 3.5) * 2.4, -1.2, -8.0 - i / 8 * 3.5)))
			mm.visible_instance_count = 1
			mi.visible = true
	return saved


func _showcase_end(saved: Array) -> void:
	for s in saved:
		s[0].multimesh.set_instance_transform(0, s[3])
		s[0].multimesh.visible_instance_count = s[2]
		s[0].visible = s[1]


func spawn() -> void:
	if _loading.visible or vehicle:
		return
	_loading_title = "準備上路"
	if not _built:
		_wanted = "car"
		_loading.show()
		return
	if OS.has_feature("web"):
		# 讓瀏覽器合成器在 WebGL 忙碌時仍能顯示動態回饋。
		JavaScriptBridge.get_interface("document").body.setAttribute("data-driving", _loading_title)
	_chooser.hide()
	_practice = practice_mode()
	get_viewport().disable_3d = true
	if not TouchControls.active:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var has_traffic: bool = map.data.lanes[0].has("j1")
	_progress.max_value = 5 if has_traffic else 3
	# 完成選車，下一步才建立車輛。
	await _show_stage("載入車輛與儀表", 2)
	_chooser.queue_free()
	_preview.clear_current()
	_preview.queue_free()
	vehicle = Vehicle.new()
	vehicle.setup()
	vehicle.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(vehicle)
	vehicle.global_position = _start.pos
	vehicle.rotation.y = _start.yaw
	vehicle.height_at = map.height_at
	vehicle.moved.connect(_on_moved)
	engine = RuleEngine.new(rules_data, map, signals.state)
	hud = Hud.new()
	add_child(hud)
	hud.setup_map(map.data.roads, map.data.get("decks", []), vehicle, map.data.get("river", []), map.data.get("coast", []), map.data.get("places", []))
	touch = TouchControls.new()
	touch.look = vehicle.look
	touch.map_open = hud.map_open
	touch.lit = _touch_lit
	add_child(touch)
	if has_traffic:   # 有車道連接資料的地圖才放 NPC
		await _show_stage("建立行人", 3)
		crowd = Crowd.new()
		add_child(crowd)
		crowd.setup(map, signals)
		crowd.fill(Geom.v2(vehicle.global_position))
		await _show_stage("建立車流", 4)
		traffic = Traffic.new()
		add_child(traffic)
		traffic.setup(map, signals)
		traffic.crowd = crowd
		crowd.traffic = traffic
		oddities = Oddities.new()
		add_child(oddities)
		oddities.setup(map, traffic, Geom.v2(vehicle.global_position))
		Quirks.new(traffic, oddities).add_backouts()
		crowd.odd = true
		traffic.fill(Geom.v2(vehicle.global_position), vehicle.global_position.y)
		engine.major_coming = traffic.major_coming
		dashcam = Dashcam.new(rules_data, map, signals.state)
	await _show_stage("準備駕駛視角", int(_progress.max_value))
	get_viewport().disable_3d = false
	if DisplayServer.get_name() != "headless":
		await _prewarm()
	vehicle.process_mode = Node.PROCESS_MODE_INHERIT
	quality.apply(0)
	quality.set_process(true)
	_progress.value = _progress.max_value
	_loading.hide()
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("document").body.removeAttribute("data-driving")
	driving_ready.emit()


## 觸控鍵亮不亮：跟儀表上的指示燈一致
func _touch_lit(key: Key) -> bool:
	var c := vehicle.controls
	var blink := c.blink_lit(vehicle.clock)
	match key:
		KEY_Q: return (c.turn == -1 or c.hazard) and blink
		KEY_E: return (c.turn == 1 or c.hazard) and blink
		KEY_X: return c.hazard
		KEY_K: return c.high_beam()
		KEY_B: return c.belt
		KEY_I: return c.engine_on
		KEY_SPACE: return c.parked
		KEY_V: return dashcam != null and not dashcam.clips.is_empty()
		KEY_L: return _incidents.any(func(i): return i.state == "pending")
	return false


func _process(_delta: float) -> void:
	if vehicle and not _ended:
		hud.quality = quality.level
		hud.score = int(drive_time)
		hud.clips = dashcam.clips.size() if dashcam else 0
		if traffic:   # 畫面時間＝最後一次 NPC 模擬之後又過了多久（含物理步之間的零頭）
			var lag := _npc_dt + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second
			traffic.set_lag(lag)
			crowd.set_lag(lag)
			oddities.lag = lag
		hud.show_state(vehicle, map.lane_at(Geom.v2(vehicle.global_position), vehicle.global_position.y))


func _on_moved(prev: Dictionary, cur: Dictionary) -> void:
	if _ended:
		return
	Bench.lap("vehicle")
	if cur.pos.y < LaneMap.STEP_UP:   # 前輪或後輪壓過路緣：顛一下
		for k in [-0.5, 0.5]:
			var axle: float = k * vehicle.spec.wheelbase
			if map.crosses_curb(Geom.v2(prev.pos) + Geom.forward_of(prev.yaw) * axle, Geom.v2(cur.pos) + Geom.forward_of(cur.yaw) * axle):
				vehicle.jolt(0.15 + absf(cur.speed) / 40.0)
	_check_pole(prev, cur)
	if oddities:
		_check_oddities(prev, cur)
	if _crash_t < 0.0 and cur.pos.y < -0.5:
		_crash(cur, {}, {}, "river")
	Bench.lap("checks")
	var npc = null
	if traffic:
		_step_npcs(prev, cur)
		if _ended:
			return
		if Engine.get_physics_frames() % 2 == 0:   # 重播用的 NPC 位置隔幀存，省記憶體
			npc = [traffic.snapshot(), crowd.snapshot(), traffic.poses(), oddities.snapshot()]
	recorder.push(cur, signals.clock, npc)
	Bench.lap("record")
	if absf(cur.speed) > 1.0:
		drive_time += cur.t - prev.t
	if dashcam and dashcam.step(cur.t, traffic, [vehicle.get_rid()]):
		hud.toast("行車紀錄器已存下一段")
	if _review and _crash_t >= 0.0:   # 看片時被撞
		_close_review()
	_update_incidents(cur, maxf(0.0, cur.t - prev.t))
	if _crash_t >= 0.0:
		if not vehicle.input_enabled and cur.t >= _crash_t + CRASH_HOLD:
			finish()
			return
		if vehicle.input_enabled and cur.t >= _crash_t + 2.0:
			_crash_t = -1.0
	for v in engine.step(prev, cur):
		v.witness = _pick_witness(v)
		violations.append(v)
	if _practice:
		_tell_new_violations()
	Bench.lap("rules")
	# 違規後再錄 POST 秒才定稿證據片段
	for v in violations:
		var post := CRASH_HOLD if v.id in CRASHES else StateRecorder.POST
		if not v.has("clip") and cur.t >= v.t + post:
			v.clip = recorder.clip_around(v.t, post)
	if dashcam:
		for v in dashcam.clips:
			if not v.has("clip") and cur.t >= v.t + StateRecorder.POST:
				v.clip = recorder.clip_around(v.t)
				if _review:
					_review.refresh()


## 撞上號誌桿：慢速被擋下；快的算車禍，會把桿子撞斷
func _check_pole(prev: Dictionary, cur: Dictionary) -> void:
	if _crash_t >= 0.0 or cur.pos.y > LaneMap.LEVEL or is_zero_approx(cur.speed):
		return
	var dir := Geom.forward_of(cur.yaw) * signf(cur.speed)
	var i := signals.pole_hit(Geom.v2(cur.pos), dir, Vector2(vehicle.spec.size.x / 2, vehicle.spec.size.z / 2))
	if i < 0 or (signals.poles[i].pos - Geom.v2(cur.pos)).dot(dir) < 0.0:   # 正在離開桿子
		return
	if maxf(absf(prev.speed), absf(cur.speed)) < POLE_BREAK:   # 桿子後面就是房子時，這一步可能已經先被牆擋慢
		_bump(prev, cur)
		return
	signals.break_pole(i, dir)
	_crash(cur, {}, {}, "hit_signal")


## 慢速頂到固定物：退回上一步停住
func _bump(prev: Dictionary, cur: Dictionary) -> void:
	vehicle.global_position = prev.pos
	vehicle.speed = 0.0
	vehicle.jolt(absf(cur.speed) / 10.0)


## 路上的東西：輕的撞飛、重的算車禍
func _check_oddities(prev: Dictionary, cur: Dictionary) -> void:
	var id := oddities.touch(vehicle, prev, cur, POLE_BREAK)
	if id == "bump":
		_bump(prev, cur)
	elif id != "" and _crash_t < 0.0:
		_crash(cur, {}, {}, id)


## 車流、行人、路上的東西走一步；每 npc_every 步才走一次（一次走完累積的時間），
## 自己的車照樣每步都算，碰撞與禮讓行人的判定也每步都做
func _step_npcs(prev: Dictionary, cur: Dictionary) -> void:
	var me := {"pos": Geom.v2(cur.pos), "dir": Geom.forward_of(cur.yaw),
		"half": Vector2(vehicle.spec.size.x / 2, vehicle.spec.size.z / 2), "speed": cur.speed, "y": cur.pos.y}
	_npc_dt += cur.t - prev.t
	if Engine.get_physics_frames() % npc_every == 0 or _npc_dt > 0.1:
		var dt := _npc_dt
		_npc_dt = 0.0
		Bench.lap("checks")
		crowd.step(dt, me.pos, traffic.positions() + PackedVector2Array([me.pos]), me)
		Bench.lap("crowd")
		oddities.step(dt, me, vehicle.controls.horn)
		if vehicle.controls.horn:
			traffic.quirks.honked()
		traffic.quirks.step(dt)
		if dashcam and not traffic._player.is_empty():
			traffic.quirks.misbehave(dt)
		Bench.lap("odd")
		traffic.step(dt, me, crowd.positions())
		Bench.lap("traffic")
	if _crash_t >= 0.0:
		if not vehicle.stopped():   # 同一場車禍還在往前衝：後面的也會撞到
			vehicle.speed *= traffic.ram(me)
			var next := crowd.hit(me.pos, me.dir, me.half) if me.y < LaneMap.LEVEL else {}
			if not next.is_empty():
				crowd.knock(next, me.dir * me.speed)
				vehicle.speed *= Traffic.PED_DRAG[false]
		return
	var rear := traffic.take_rear_end()
	if not rear.is_empty():
		_rear_ended(cur, me, rear)
		return
	if cur.pos.y < LaneMap.LEVEL and cur.speed > 0.0 and crowd.must_yield(
			Geom.v2(prev.pos) + Geom.forward_of(prev.yaw) * prev.half_len, me.pos + me.dir * cur.half_len, me.half.x):
		for v in engine.report("no_yield_pedestrian", cur):
			v.witness = _pick_witness(v)
			violations.append(v)
	var behind := traffic.blocked_behind()
	if not behind.is_empty() and not _stop_reason(me):
		_report_stop(cur, behind)
	var car := traffic.hit(me.pos, me.dir, me.half, me.y)
	if absf(cur.speed) <= 0.5:   # 停住時被 NPC 開過來撞上，不算玩家肇事
		if not car.is_empty() and car.speed > 1.0:
			_crash(cur, car, {}, "struck")
		return
	var ped := crowd.hit(me.pos, me.dir, me.half) if car.is_empty() and me.y < LaneMap.LEVEL else {}
	if not car.is_empty() or not ped.is_empty():
		var keep: float = Traffic.PED_DRAG[false] if car.is_empty() else (traffic.ram(me) if car.scooter else 0.0)
		_crash(cur, car, ped)
		vehicle.speed = cur.speed * keep   # 撞到人或機車不會當場停住，要自己煞車


## 車禍：汽車停下後可繼續操控，現場報警處理；墜河則讓過程演完，CRASH_HOLD 秒後結算。
## 重播用自己的行車紀錄器，再加上對方（撞人時改用路過車輛）的行車紀錄器。
func _crash(cur: Dictionary, car: Dictionary, ped: Dictionary, id := "crash") -> void:
	_crash_t = cur.t
	var push := Geom.forward_of(cur.yaw) * absf(cur.speed)
	vehicle.jolt(0.3 + absf(cur.speed) / 15.0)
	if id != "river":   # 墜河是帶著車速衝下去
		vehicle.speed = 0.0
	vehicle.input_enabled = id != "river"
	if vehicle.input_enabled:
		_incidents.append({"pos": cur.pos, "state": "pending", "remaining": 0.0})
	var views := [{"type": "own", "label": "自己的行車紀錄器"}]
	if not car.is_empty():
		traffic.knock(car, push, Geom.v2(cur.pos))
		views.append({"type": "npc", "id": car.id, "label": "對方（%s）的行車紀錄器" % traffic.name_of(car)})
	elif traffic:
		if not ped.is_empty():
			crowd.knock(ped, push)
		var w := traffic.witness_for(Geom.v2(cur.pos), -1, [vehicle.get_rid()], cur.pos.y)
		if not w.is_empty():
			views.append(w)
	violations.append({"id": id, "who": RuleEngine.PLAYER, "t": cur.t, "pos": cur.pos, "yaw": cur.yaw,
		"witness": {"label": "、".join(views.map(func(x): return x.label)), "views": views}})


## 被後車追撞：記為車禍（後車未保持安全距離）；若是無故停在車道中，自己的驟停也另記一筆。
## 重播自己的後方行車紀錄器與後車的行車紀錄器。
func _rear_ended(cur: Dictionary, me: Dictionary, rear: Dictionary) -> void:
	_crash_t = cur.t
	vehicle.jolt(0.3 + absf(rear.speed - cur.speed) / 15.0)
	traffic.knock(rear, Vector2.ZERO, me.pos)
	vehicle.speed = 0.0
	_incidents.append({"pos": cur.pos, "state": "pending", "remaining": 0.0})
	if not _stop_reason(me):
		_report_stop(cur, rear)
	var views := [{"type": "own_rear", "label": "自己的行車紀錄器（後鏡頭）"},
		{"type": "npc", "id": rear.id, "label": "後車（%s）的行車紀錄器" % traffic.name_of(rear)}]
	violations.append({"id": "rear_end", "who": RuleEngine.PLAYER, "t": cur.t, "pos": cur.pos, "yaw": cur.yaw,
		"witness": {"label": "、".join(views.map(func(x): return x.label)), "views": views}})


## 無故在車道中暫停：由被擋住的後車行車紀錄器檢舉
func _report_stop(cur: Dictionary, by: Dictionary) -> void:
	for v in engine.report("sudden_stop", cur):
		v.witness = {"type": "npc", "id": by.id, "label": "後車（%s）的行車紀錄器" % traffic.name_of(by)}
		violations.append(v)


## 停在車道中有沒有正當理由：不在車道上（路口內）、前方 30m 內停止線非綠燈或須停車再開／讓路、前方近距離有車或行人
func _stop_reason(me: Dictionary) -> bool:
	var y: float = me.get("y", 0.0)
	if map.lane_at(me.pos, y).is_empty():
		return true
	var right := Vector2(-me.dir.y, me.dir.x)
	for l in map.near("stops", me.pos - Vector2.ONE * 30, me.pos + Vector2.ONE * 30, y):
		var ahead: float = (l.a - me.pos).dot(me.dir)
		if l.dir.dot(me.dir) > 0.7 and ahead > -1.0 and ahead < 30.0 \
				and (signals.state(l.group) != "G" or l.ctrl in ["stop", "flash_red", "yield"]):
			return true
	var blockers: Array = traffic.npcs.filter(func(n): return absf(n.y - y) < LaneMap.LEVEL).map(func(n): return n.pos)
	if oddities:
		blockers.append_array(oddities.positions())
	if y < LaneMap.LEVEL:
		blockers.append_array(Array(crowd.positions()))
	for p in blockers:
		var rel: Vector2 = p - me.pos
		if rel.dot(me.dir) > 0.0 and rel.dot(me.dir) < 15.0 and absf(rel.dot(right)) < 2.5:
			return true
	return false


## 舉發來源：測速照相（科技執法、警察測速）；民眾可檢舉（§7-1）的才由其他車的行車紀錄器檢舉，
## 找當時拍得到玩家的 NPC 車，沒有 NPC 的地圖假想同車道後方一台車。
## 民眾不可檢舉、現場又沒有警察或科技執法的違規沒有人能開單：標 unreported，不罰錢，結算只拿來說明法規
func _pick_witness(v: Dictionary) -> Dictionary:
	if v.has("cam"):
		return {"type": "cam", "cam": v.cam, "t": v.t, "label": "測速照相"}
	var view := {"type": "follow", "label": "後方車輛的行車紀錄器"}
	if traffic:
		var w := traffic.witness_for(Geom.v2(v.pos), -1, [vehicle.get_rid()], v.pos.y)
		if not w.is_empty():
			view = w
	if rules_data.rules[v.id].reportable:
		return view
	v.unreported = true
	view.label = "重播（路過車輛的畫面）"
	return {"label": UNREPORTED, "views": [view]}


## 簡化事故處理：現場停車報警，等待到場及處理；完成後繼續本局。
func _update_incidents(cur: Dictionary, dt: float) -> void:
	var message := ""
	var active_message := ""
	for incident in _incidents:
		if incident.state == "resolved" or incident.state == "fled":
			continue
		var distance: float = cur.pos.distance_to(incident.pos)
		if distance > 80.0:
			incident.state = "fled"
			violations.append({"id": "hit_and_run", "who": RuleEngine.PLAYER, "t": cur.t, "pos": cur.pos, "yaw": cur.yaw,
				"witness": {"type": "own", "label": "事故後駛離紀錄"}})
			message = "已記錄事故後駛離現場；可繼續駕駛"
		elif incident.state == "pending":
			message = "事故現場距離 %d 公尺｜停妥按 L 報警｜未處理駛離會記錄逃逸" % roundi(distance)
			active_message = message
		else:
			if distance <= 30.0 and vehicle.stopped():
				incident.remaining -= dt
			if incident.remaining <= 0.0:
				incident.state = "resolved"
				message = "警方已完成事故處理，可以繼續駕駛"
			elif distance > 30.0 or not vehicle.stopped():
				message = "請回到事故附近停妥，等待警方處理"
			else:
				message = ("已報警，等待警方到場：%d 秒" % ceili(incident.remaining - 6.0)) if incident.remaining > 6.0 else ("警方正在處理事故：%d 秒" % ceili(incident.remaining))
			if incident.state == "waiting":
				active_message = message
	if not active_message.is_empty():
		message = active_message
	if not message.is_empty():
		_notice_until = cur.t + 5.0
		if not is_instance_valid(_incident_notice):
			_incident_notice = Label.new()
			_incident_notice.position = Vector2(24, 340)
			_incident_notice.size.x = 650
			_incident_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_incident_notice.add_theme_font_size_override("font_size", 20)
			_incident_notice.add_theme_constant_override("outline_size", 6)
			_incident_notice.add_theme_color_override("font_outline_color", Color.BLACK)
			hud.add_child(_incident_notice)
		_incident_notice.text = message
	if is_instance_valid(_incident_notice):
		_incident_notice.visible = cur.t < _notice_until


func finish() -> void:
	_ended = true
	quality.set_process(false)
	for v in violations:
		if not v.has("clip"):
			v.clip = recorder.clip_around(v.t, CRASH_HOLD if v.id in CRASHES else StateRecorder.POST)
	vehicle.input_enabled = false
	vehicle.set_physics_process(false)
	vehicle.set_mirrors_active(false)
	vehicle.visible = false   # 重播時只顯示幽靈車
	hud.queue_free()
	touch.queue_free()
	touch = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_screen = ResultScreen.new()
	add_child(_screen)
	_screen.show_result(self, signals, rules_data.rules, violations, map.data.name, drive_time, dashcam)
