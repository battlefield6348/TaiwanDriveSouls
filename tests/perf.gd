extends SceneTree
## 效能量測（需要顯示環境）：godot --path . --rendering-driver opengl3 --script res://tests/perf.gd
## 在大地圖車站前量每幀時間、繪製呼叫與三角形數，並逐項關閉功能看各自的成本。
## 軟體繪圖環境的毫秒數只能看相對比例。

func _measure(label: String) -> void:
	for i in 20:
		await process_frame
	var t0 := Time.get_ticks_usec()
	var n := 60
	var calls := 0
	var tris := 0
	for i in n:
		await process_frame
		calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		tris += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
	print("%-12s %7.2f ms/幀  繪製呼叫 %5d  三角形 %8d" % [label, ms, calls / n, tris / n])


func _initialize() -> void:
	load("res://scripts/main.gd").map_index = 0
	load("res://scripts/main.gd").spawn_at = "-28,-13"   # 固定在車站前，每次量的才能比
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await main.menu_ready
	await main.spawn("car")
	var v: Vehicle = main.vehicle
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var sun: DirectionalLight3D
	for c in main.get_children():
		if c is DirectionalLight3D:
			sun = c
	await _measure("全部開啟")
	v.set_mirrors_active(false)
	await _measure("關後照鏡")
	sun.shadow_enabled = false
	await _measure("再關陰影")
	v.set_mirrors_active(true)
	sun.shadow_enabled = true
	main.hud._map.toggle_full()
	await _measure("全開＋全圖")
	quit()
