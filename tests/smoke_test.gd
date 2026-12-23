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
	check(steps.size() >= 8 and steps.back() == 8, "地圖載入應持續回報進度直到完成")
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
	print("smoke done, failures = %d" % _fail)
	quit(1 if _fail > 0 else 0)
