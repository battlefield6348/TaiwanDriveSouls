extends SceneTree
## 截圖檢查（需要顯示環境）：godot --path . --script res://tests/screenshot.gd -- <輸出資料夾>
## 產生：測試路口的車內視角、機車視角、結算畫面；三張城市地圖的車內視角、全圖與空拍。

func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://"
	load("res://scripts/main.gd").map_index = load("res://scripts/main.gd").TEST_MAP
	for kind in ["car", "scooter"]:
		var main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		await main.menu_ready
		await main.spawn(kind)
		var v: Vehicle = main.vehicle
		v.controls.engine_on = true
		v.controls.parked = false
		v.controls.toggle_turn(-1)
		v.global_position = Vector3(4.95, 0, 75)
		for i in 90:
			v.speed = 8.0
			await physics_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out + "/%s_view.png" % kind)
		if kind == "car":
			v.controls.toggle_turn(-1)
			for i in 150:
				v.speed = 10.0
				await physics_frame
			v.speed = 0
			await physics_frame
			main.finish()
			for i in 60:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out + "/result.png")
		main.queue_free()
		await process_frame
	for k in 3:
		await _city(out, k)
	quit()


func _city(out: String, k: int) -> void:
	load("res://scripts/main.gd").map_index = k
	var name := "%s/city%d_" % [out, k + 1]
	var t0 := Time.get_ticks_msec()
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await main.menu_ready
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(name + "menu.png")
	print("%d 號城載入 %d ms" % [k + 1, Time.get_ticks_msec() - t0])
	await main.spawn("car")
	var v: Vehicle = main.vehicle
	v.controls.engine_on = true
	v.controls.parked = false
	for i in 120:
		v.speed = 10.0
		await physics_frame
		if main._ended:   # 出生點前方剛好有 NPC 會撞上，空拍照樣拍
			break
	await RenderingServer.frame_post_draw
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE   # 有視窗時真實滑鼠移動會轉動視角
	v.cam.rotation = Vector3.ZERO
	await process_frame
	root.get_texture().get_image().save_png(name + "view.png")
	if is_instance_valid(main.hud):
		main.hud._map.toggle_full()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(name + "fullmap.png")
		main.hud._map.toggle_full()
	var top := Camera3D.new()
	main.add_child(top)
	top.global_position = v.global_position + Vector3(0, 120, 0)
	top.rotation_degrees.x = -90
	top.current = true
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(name + "top.png")
	top.global_position = v.global_position + Vector3(0, 45, 0)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(name + "junction.png")
	main.queue_free()
	await process_frame
