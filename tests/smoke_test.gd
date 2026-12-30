extends SceneTree
## 整合煙霧測試：載入主場景 → 汽車沿南臂外側車道直直開過 S 型偏移 → 結算 → 重播。
##   godot --headless --path . --script res://tests/smoke_test.gd

var _fail := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		_fail += 1
		printerr("FAIL: ", msg)


func _initialize() -> void:
	load("res://scripts/main.gd").map_index = load("res://scripts/main.gd").TEST_MAP
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var steps := []
	main._progress.value_changed.connect(func(value): steps.append(value))
	await main.menu_ready
	check(steps.size() >= 7 and steps.back() > 6.0, "地圖載入應持續回報進度直到完成")
	for i in range(1, steps.size()):
		check(steps[i] >= steps[i-1], "讀取進度不可倒退")
	var gantries: Array = main.find_children("*", "Label3D", true, false).filter(func(l): return l.text == "測試路口")
	check(gantries.size() == 4, "測試路口四個方向應有跨路牌")
	check(main._preview.current, "選車時顯示地圖預覽")
	main._chooser.find_children("*", "Button", true, false)[0].pressed.emit()
	check(main._loading.visible and main.vehicle == null, "先顯示讀取頁再建立車輛")
	check(main._stage.text.contains("上路") and main._progress.value > 0, "按下開始當下須顯示讀取進度")
	check(root.disable_3d, "讀取頁應暫停街景繪製")
	check(not main.quality.is_processing(), "上路前不應量幀數、調整畫質")
	main.spawn()
	await main.driving_ready
	check(not main._loading.visible and main.get_children().filter(func(n): return n is Vehicle).size() == 1, "讀取中不可重複建立車輛")
	var v: Vehicle = main.vehicle
	check(not root.disable_3d and v.cam.current, "選車後切回駕駛視角")
	v.speed = -2.0
	main.hud.show_state(v, {})
	check(main.hud._label.text.contains("倒車"), "倒退時應標示倒車")
	v.controls.engine_on = true
	v.controls.belt = true
	v.controls.parked = false
	v.global_position = Vector3(4.95, 0, 90)
	for i in 240:   # 約 4 秒、每秒約 12m，跨過 z≈59 的偏移虛線
		v.speed = 12.0
		await physics_frame
	v.speed = 0.0
	await physics_frame
	var ids = main.violations.map(func(x): return x.id)
	check(ids == ["lane_change_no_signal"], "應記錄一筆未打方向燈，得到 %s" % [ids])
	var told: Array = main.hud.drawer.cards.map(func(c): return [c.title.text, c.body.text])
	check(told.size() == 1 and told[0][0] == "違規：變換車道未依規定顯示方向燈" and told[0][1].ends_with("檢舉"), "違規當下應從抽屜提示項目與檢舉者，得到 %s" % [told])
	main.finish()
	await process_frame
	await process_frame
	check(main.violations.all(func(x): return x.has("clip") and not x.clip.is_empty()), "每筆違規都應有證據片段")
	for i in 30:
		await process_frame
	check(main.signals.replay_clock != null, "重播時號誌應顯示錄下的燈號")
	await _restart(main)
	main.free()
	await _hit_pole(2.0)
	await _hit_pole(12.0)
	await _touch()
	await _dashcam()
	await _river(12.0)
	await _river(1.5)
	print("smoke done, failures = %d" % _fail)
	quit(1 if _fail > 0 else 0)


## 重新開始：不重載地圖就回到選車，再開一局是乾淨的；撞斷的號誌桿要立回來
func _restart(main) -> void:
	var map = main.map
	var world: int = main.get_child_count()
	main.signals.break_pole(0, Vector2.UP)
	main.restart()
	await main.get_tree().process_frame
	await main.get_tree().process_frame
	check(main.vehicle == null and main._preview.current and main.violations.is_empty(), "重新開始應回到選車畫面")
	check(is_same(main.map, map) and not main.signals.poles[0].down, "地圖沿用、號誌桿立回來")
	check(main._told == 0, "重新開始後違規提示要從頭算")
	main.spawn()
	await main.driving_ready
	check(main.vehicle.cam.current and not main._ended, "重新開始後可以再開一局")
	check(main.get_child_count() <= world, "上一局的東西應清乾淨")
	await main.get_tree().process_frame   # 訊號發完才能釋放場景


## 行車紀錄器：前方的車跨雙白實線 → 自動存一段 → 停妥才能看 → 看片時車流與號誌照走、畫面演錄下的 → 檢舉 → 結算公布
func _dashcam() -> void:
	load("res://scripts/main.gd").map_index = 0
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await main.menu_ready
	main.spawn()
	await main.driving_ready
	var v: Vehicle = main.vehicle
	var t: Traffic = main.traffic
	var cam: Dashcam = main.dashcam
	t.density = 0.0
	t.quirks._lapse = INF
	await physics_frame
	t.npcs.clear()
	main.crowd.peds.clear()
	var lane: int = range(t._lane.size()).filter(func(i): return t._lane[i].len > 100.0 and t._lane[i].group != "" and t._lane[i].i == 1 and not t._lane[i].motorway and t._beside(t._lane[i], -1) >= 0)[0]
	var l: Dictionary = t._lane[lane]
	var at: Vector2 = l.curve.sample_baked(l.len - 52.0)
	var dir: Vector2 = at.direction_to(l.curve.sample_baked(l.len - 47.0))
	v.global_position = Vector3(at.x, 0, at.y)
	v.rotation.y = atan2(-dir.x, -dir.y)
	t._spawn(lane, l.len - 38.0, false)
	var n: Dictionary = t.npcs[0]
	n.merge({"next_turn": 0, "bay": false, "speed": 9.0, "signals": true, "quirk": "", "wander": INF}, true)
	for k in 20:
		await physics_frame
	check(t._shift(n, t._beside(l, -1), -1), "前車應開始換道")
	for k in 240:
		await physics_frame
	var got: Array = cam.clips.filter(func(c): return c.who == n.id and "cross_no_change_line" in c.ids)
	check(got.size() == 1 and got[0].has("clip"), "前車跨雙白實線應自動存一段，得到 %s" % [cam.clips.map(func(c): return c.ids)])
	check(main.violations.all(func(x): return x.who == RuleEngine.PLAYER), "別人的違規不應算到玩家頭上")
	cam.clips = got
	v.controls.parked = false
	main._open_review()
	check(main._review == null, "沒拉手煞車不能看片")
	v.controls.parked = true
	main._open_review()
	check(main._review != null and not v.input_enabled, "停妥拉手煞車可以看片")
	var clock: float = main.signals.clock
	var sim: float = t._clock
	for k in 30:
		await physics_frame
		await process_frame
	check(main.signals.clock > clock and t._clock > sim and main.signals.override_clock == null, "看片時車流與號誌應照常進行")
	check(t.replaying and main.signals.replay_clock < clock, "看片時畫面應演錄下的時刻")
	if not got.is_empty():
		check(main._review._replay._target().size() == 3, "重播應框出違規的車")
		var rv: ReplayView = main._review._replay
		check(rv._cam.fov == 70 and absf(angle_difference(rv._cam.global_rotation.y, rv._ghost.rotation.y)) < 0.01, "自己的行車紀錄器應固定朝車頭，不追著違規的車")
		main._review._report("cross_no_change_line")
	check(cam.clips.is_empty() and cam.reports.size() == 1, "檢舉後應移出待處理清單")
	main._close_review()
	await process_frame
	check(not t.replaying and main.signals.replay_clock == null and v.visible and v.input_enabled and not root.disable_3d, "關掉後應回到駕駛")
	v.controls.parked = false
	var before: float = main.drive_time
	for k in 60:
		v.speed = 5.0
		await physics_frame
	check(absf(main.drive_time - before - 1.0) < 0.1, "行進 1 秒應加 1 分（%.2f）" % (main.drive_time - before))
	v.speed = 0.0
	main.finish()
	await process_frame
	check(main._screen._points == Dashcam.POINTS and main._screen._summary().contains("檢舉 +30"), "結算應公布檢舉成立並加分")
	main._screen._select(main.violations.size())
	check(main._screen._detail.text.contains("成立"), "結算可以重看檢舉的片段")
	main.free()


## 從河岸矮牆內側往河中心開：應落水並結算
func _river(speed: float) -> void:
	load("res://scripts/main.gd").map_index = 0
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main._chooser == null:
		await process_frame
	check(not main._built, "選單應在街景建完前就出現")
	main.spawn()
	check(main._loading.visible and main.vehicle == null, "街景建好前按開始應先等待")
	await main.driving_ready
	check(main._built and not main._loading.visible and main.vehicle != null, "街景建完應直接上路")
	var v: Vehicle = main.vehicle
	var r: Dictionary = main.map.data.river[0]
	var i: int = r.pts.find_custom(func(p): return absf(p[0] + 240.0) < 0.1)
	var mid := Vector2(r.pts[i][0], r.pts[i][1])
	var dir := mid.direction_to(Vector2(r.pts[i + 1][0], r.pts[i + 1][1])).orthogonal()
	var from := mid - dir * 29.0
	v.rotation.y = atan2(-dir.x, -dir.y)
	v.global_position = Vector3(from.x, 0, from.y)
	for k in 900:
		if main._crash_t < 0.0:
			v.speed = speed
		await physics_frame
		if main._ended:
			break
	var ids: Array = main.violations.map(func(x): return x.id)
	check(main._ended and "river" in ids and v.global_position.y < -4.0 and v.stopped(), "以 %s m/s 開進河裡應落水停住：結算 %s、得到 %s、高度 %s" % [speed, main._ended, ids, v.global_position])
	main.free()


## 撞號誌桿：事故後可報警繼續；慢速只被擋下。
func _hit_pole(speed: float) -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await main.menu_ready
	main.spawn()
	await main.driving_ready
	var v: Vehicle = main.vehicle
	v.controls.engine_on = true
	v.controls.parked = false
	var i: int = main.signals.poles.find_custom(func(p): return not p.thin)
	var pole: Vector2 = main.signals.poles[i].pos
	var dir := Vector2.LEFT   # 從人行道內側開向桿子；路面那一側有行道樹擋著
	var from := pole - dir * 5.0
	v.rotation.y = atan2(-dir.x, -dir.y)
	v.global_position = Vector3(from.x, 0, from.y)
	for k in 420:
		if not main.violations.any(func(event): return event.id == "hit_signal"):
			v.speed = speed
		await physics_frame
		if main._ended:
			break
	var ids: Array = main.violations.map(func(x): return x.id)
	var what := "以 %d m/s 撞號誌桿" % speed
	var crashed := speed > 6.0
	check(not main._ended and ("hit_signal" in ids) == crashed, "%s：結算 %s、得到 %s" % [what, main._ended, ids])
	check(main.signals.poles[i].down == crashed, "%s：桿子倒下 %s" % [what, main.signals.poles[i].down])
	check((pole - Geom.v2(v.global_position)).dot(dir) > 0.0, "%s 不應穿過去" % what)
	if crashed:
		check(v.input_enabled and main._incidents.size() == 1, "汽車事故後應可操作並建立一筆事故")
		var report := InputEventKey.new()
		report.physical_keycode = KEY_L
		report.pressed = true
		main._unhandled_input(report)
		check(main._incidents[0].state == "waiting", "現場停妥按 L 應報警")
		main._update_incidents(v.snapshot(), 12.1)
		check(main._incidents[0].state == "resolved" and not main._ended and v.input_enabled, "警方處理完成應可繼續駕駛")
	main.free()


## 觸控模式：按鈕送出的按鍵跟鍵盤一樣有效（多指同時按、滑動換鍵），實體鍵盤一按就收起按鈕
func _touch() -> void:
	TouchControls.detected = true
	TouchControls.active = true
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await main.menu_ready
	check(main._chooser.find_children("*", "Button", true, false)[0].text == "開始駕駛", "觸控模式選單不顯示鍵盤快捷鍵")
	main.spawn()
	await main.driving_ready
	var v: Vehicle = main.vehicle
	var pad: TouchControls = main.touch
	check(pad.visible and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED, "觸控模式應顯示按鈕、不鎖滑鼠")
	await process_frame
	main.hud.show_state(v, {})
	check(main.hud._label.anchor_top == 0.0 and main.hud._hint.text.contains("「發動」"), "觸控版面：狀態列移到上方，提示改成按鈕名稱")
	var center := func(key: Key) -> Vector2:
		return pad._rect_of(TouchControls.BUTTONS[TouchControls.BUTTONS.find_custom(func(b): return b.key == key)]).get_center()
	var tap := func(finger: int, at: Vector2, down: bool) -> void:
		var e := InputEventScreenTouch.new()
		e.index = finger
		e.position = at
		e.pressed = down
		pad._input(e)
	for key in [KEY_I, KEY_SPACE, KEY_B]:
		tap.call(0, center.call(key), true)
		tap.call(0, center.call(key), false)
	await process_frame
	check(v.controls.engine_on and not v.controls.parked and v.controls.belt, "點「發動」「手煞車」「安全帶」應跟按 I、空白鍵、B 一樣")
	tap.call(0, center.call(KEY_W), true)   # 一指油門、一指左轉
	tap.call(1, center.call(KEY_A), true)
	for i in 30:
		await physics_frame
	check(v.speed > 1.0 and v.steer > 0.3, "同時按住油門與左轉應前進並左轉（車速 %.1f、方向盤 %.2f）" % [v.speed, v.steer])
	var slide := InputEventScreenDrag.new()   # 左轉滑到右轉
	slide.index = 1
	slide.position = center.call(KEY_D)
	pad._input(slide)
	for i in 30:
		await physics_frame
	check(v.steer < -0.1 and Input.is_physical_key_pressed(KEY_D) and not Input.is_physical_key_pressed(KEY_A), "手指滑到右轉鍵應改成右轉")
	tap.call(1, center.call(KEY_D), false)
	tap.call(0, center.call(KEY_W), false)
	for i in 3:
		await process_frame
	check(not Input.is_physical_key_pressed(KEY_W) and not Input.is_physical_key_pressed(KEY_D), "放開手指應放開按鍵")
	var yaw := v.cam.rotation.y
	tap.call(2, Vector2(pad._pad.size.x / 2, 300), true)   # 空白處拖曳＝轉頭
	var look := InputEventScreenDrag.new()
	look.index = 2
	look.position = Vector2(pad._pad.size.x / 2 - 80, 300)
	look.relative = Vector2(-80, 0)
	pad._input(look)
	tap.call(2, look.position, false)
	check(v.cam.rotation.y > yaw, "空白處往左拖應往左看")
	tap.call(0, center.call(KEY_W), true)
	var key := InputEventKey.new()   # 實體鍵盤
	key.physical_keycode = KEY_Q
	key.pressed = true
	pad._input(key)
	await process_frame
	check(not TouchControls.active and not pad.visible and not Input.is_physical_key_pressed(KEY_W), "按實體鍵盤應收起按鈕並放開按著的油門")
	main.free()
