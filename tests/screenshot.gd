extends SceneTree
## 截圖檢查（需要顯示環境）：godot --path . --script res://tests/screenshot.gd -- <輸出資料夾>
## 產生：車內視角、機車視角、結算畫面。

func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://"
	for kind in ["car", "scooter"]:
		var main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		await process_frame
		main.spawn(kind)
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
	quit()
