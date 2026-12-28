extends SceneTree
## 截圖檢查（需要顯示環境）：godot --path . --script res://tests/screenshot.gd -- <輸出資料夾>
## 產生：測試路口的車內視角、觸控版面、結算畫面；大地圖市區的車內視角、全圖與空拍，以及國道、匝道、鄉間、山路各一張。

func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://"
	load("res://scripts/main.gd").map_index = load("res://scripts/main.gd").TEST_MAP
	for kind in ["car", "touch"]:
		TouchControls.detected = true
		TouchControls.active = kind == "touch"
		var main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		await main.menu_ready
		await main.spawn()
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
	await _city(out, 0)
	quit()


func _city(out: String, k: int) -> void:
	load("res://scripts/main.gd").map_index = k
	load("res://scripts/main.gd").spawn_at = "-28,-13"   # 固定在車站前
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
	top.cull_mask &= ~Vehicle.MIRROR_SUN_LAYER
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
	v.cam.current = true
	for spot in [["highway", "he0m0f_l1", 0.3], ["ramp", "he0xrf_l0", 0.45], ["onramp", "he0nrf_l0", 0.3]]:
		for l in main.map.lanes:
			if l.id == spot[1]:
				await _drive_view(main, l, spot[2], name + spot[0])
	var farm := false
	var hill := 0
	for i in main.map.lanes.size():
		var d: Dictionary = main.map.data.lanes[i]
		var l: Dictionary = main.map.lanes[i]
		if not farm and d.road == "" and d.hw == "unclassified" and l.center.size() > 8:
			farm = true
			await _drive_view(main, l, 0.3, name + "farm")
		if d.road.begins_with("山路") and d.id.contains("f_") and not l.ys.is_empty():
			hill += 1
			await _drive_view(main, l, 0.4, name + "hill%d" % hill)
	_under(main, top)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(name + "under.png")
	main.queue_free()
	await process_frame


## 把玩家的車放到車道 l 的 t（0～1）處，拍車內視角
func _drive_view(main: Node3D, l: Dictionary, t: float, file: String) -> void:
	var i := int((l.center.size() - 1) * t)
	var d: Vector2 = l.center[i].direction_to(l.center[i + 1])
	var v: Vehicle = main.vehicle
	v.set_physics_process(true)
	v.speed = 0.0
	v.global_position = Vector3(l.center[i].x, 0.0 if l.ys.is_empty() else l.ys[i], l.center[i].y)
	v.rotation = Vector3(0, atan2(-d.x, -d.y), 0)
	for k in 40:
		await physics_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(file + ".png")


## 橋下與山區的外部鏡頭
func _under(main: Node3D, cam: Camera3D) -> void:
	var p: Array = main.map.data.piers[20].pos
	cam.current = true
	cam.global_position = Vector3(p[0] - 45, 14, p[1] + 55)
	cam.look_at(Vector3(p[0], 6, p[1]))
