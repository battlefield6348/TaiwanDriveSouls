extends SceneTree
## 整合煙霧測試：載入主場景 → 汽車沿南臂外側車道直直開過 S 型偏移 → 結算 → 重播。
##   godot --headless --path . --script res://tests/smoke_test.gd

var _fail := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		_fail += 1
		printerr("FAIL: ", msg)


func _initialize() -> void:
	load("res://scripts/main.gd").map_index = 1   # 測試路口
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.spawn("car")
	await process_frame
	var v: Vehicle = main.vehicle
	v.controls.engine_on = true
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
	print("smoke done, failures = %d" % _fail)
	quit(1 if _fail > 0 else 0)
