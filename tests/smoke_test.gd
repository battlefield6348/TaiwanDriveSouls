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
	check(main._stage.text.contains("汽車") and main._progress.value > 0, "選車當下須確認車種並顯示進度")
	check(root.disable_3d, "讀取頁應暫停街景繪製")
	main.spawn("scooter")
	await main.driving_ready
	check(not main._loading.visible and main.vehicle.kind == "car", "讀取中不可重複選車")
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
	main.finish()
	await process_frame
	await process_frame
	check(main.violations.all(func(x): return x.has("clip") and not x.clip.is_empty()), "每筆違規都應有證據片段")
	for i in 30:
		await process_frame
	check(main.signals.override_clock != null, "重播時號誌應顯示錄下的燈號")
	var ghost := Node3D.new()
	var visual := VehicleVisuals.build(ghost, "scooter")
	var snap := v.snapshot()
	snap.kind = "scooter"
	for belt in [false, true]:
		snap.belt = belt
		visual.apply(snap)
		check(visual._helmet.visible == belt, "重播騎士應依紀錄顯示安全帽")
	ghost.free()
	await _restart(main)
	main.free()
	await _hit_pole("car", 2.0)
	await _hit_pole("car", 12.0)
	await _hit_pole("scooter", 12.0)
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
	main.spawn("scooter")
	await main.driving_ready
	check(main.vehicle.kind == "scooter" and main.vehicle.cam.current and not main._ended, "重新開始後可以再開一局")
	check(main.get_child_count() <= world, "上一局的東西應清乾淨")
	await main.get_tree().process_frame   # 訊號發完才能釋放場景


## 從河岸矮牆內側往河中心開：應落水並結算
func _river(speed: float) -> void:
	load("res://scripts/main.gd").map_index = 0
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main._chooser == null:
		await process_frame
	check(not main._built, "選單應在街景建完前就出現")
	main.spawn("car")
	check(main._loading.visible and main.vehicle == null, "街景建好前選車應先等待")
	await main.driving_ready
	check(main._built and not main._loading.visible and main.vehicle.kind == "car", "街景建完應直接上路")
	var v: Vehicle = main.vehicle
	var r: Dictionary = main.map.data.river[0]
	var i: int = r.pts.find_custom(func(p): return absf(p[0] + 270.0) < 0.1)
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


## 撞號誌桿：汽車事故後可報警繼續，機車仍結算；慢速只被擋下。
func _hit_pole(kind: String, speed: float) -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await main.menu_ready
	main.spawn(kind)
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
	var what := "%s以 %d m/s 撞號誌桿" % [kind, speed]
	var crashed := speed > 6.0
	check(main._ended == (crashed and kind == "scooter") and ("hit_signal" in ids) == crashed, "%s：結算 %s、得到 %s" % [what, main._ended, ids])
	check(main.signals.poles[i].down == (kind == "car" and speed > 6.0), "%s：桿子倒下 %s" % [what, main.signals.poles[i].down])
	check((pole - Geom.v2(v.global_position)).dot(dir) > 0.0, "%s 不應穿過去" % what)
	if crashed and kind == "car":
		check(v.input_enabled and main._incidents.size() == 1, "汽車事故後應可操作並建立一筆事故")
		var report := InputEventKey.new()
		report.physical_keycode = KEY_L
		report.pressed = true
		main._unhandled_input(report)
		check(main._incidents[0].state == "waiting", "現場停妥按 L 應報警")
		main._update_incidents(v.snapshot(), 12.1)
		check(main._incidents[0].state == "resolved" and not main._ended and v.input_enabled, "警方處理完成應可繼續駕駛")
	main.free()
