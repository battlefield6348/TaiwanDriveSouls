class_name Bench
extends Node
## 效能量測模式：網址加 ?bench=1（桌面版命令列 -- --bench）。
## 跳過選單，依序在幾個代表地點上路，各量幾秒的幀時間與繪製量，數字寫到主控台（網頁版是瀏覽器主控台）。
## ?q=0..3 固定畫質等級（不給就照自動畫質）；?spots=x,z;x,z 指定地點。

const SPOTS := ["-28,-13", "816,106", "187,-569", "1123,-330", "1362,-1454"]   # 車站前、幹道、巷弄、國道、山路
const WARM := 2.5   # 上路後先等著色器編好
const SPAN := 5.0   # 每個地點量幾秒

var main: Node3D
static var prof := {}   # 量測中各段物理計算花的微秒數（main.gd 呼叫 lap 累計）
static var _lap := 0
static var on := false


## 從上次 lap 到現在算給 name；沒在量就不做事
static func lap(name := "") -> void:
	if not on:
		return
	var now := Time.get_ticks_usec()
	if name != "":
		prof[name] = prof.get(name, 0) + now - _lap
	_lap = now
var _times: PackedFloat32Array = []
var _calls := 0
var _prims := 0
var _objs := 0
var _cpu := 0.0
var _last := 0
var _measuring := false
var _t := 0.0
var _still := false   # 量切換畫質時鏡頭不動，免得量到第一次看到某些東西的編譯


static func arg(key: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a == "--" + key:
			return "1"
		if a.begins_with("--%s=" % key):
			return a.get_slice("=", 1)
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('%s') || ''" % key))
	return ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	on = true
	await main.menu_ready
	if arg("showroom") != "":
		await Showroom.run(main)
		print("BENCH_DONE")
		return
	var spots := arg("spots").split(";", false) if arg("spots") != "" else PackedStringArray(SPOTS)
	var q := arg("q")
	print("BENCH_START ", JSON.stringify({"spots": spots, "q": q, "size": get_viewport().get_visible_rect().size,
		"window": DisplayServer.window_get_size(), "adapter": RenderingServer.get_video_adapter_name()}))
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if arg("census") != "":
		_census(main.map.pick_spawn(spots[0]).pos)
	for spot in spots:
		main.set("spawn_at", spot)
		if main.vehicle:
			await main.restart()
		else:
			main.set("_start", main.map.pick_spawn(spot))
		await main.spawn()
		if q != "":
			main.quality.set_process(false)
			main.quality.apply(int(q))
		await get_tree().create_timer(WARM).timeout
		if arg("census") != "" and spot == spots[0]:
			_census(main.vehicle.global_position)
		if arg("split") != "":
			await _split(spot)
			continue
		if arg("switch") != "":
			await _switch(spot)
			continue
		await _measure(spot)
	print("BENCH_DONE")


func _measure(label: String, span := SPAN) -> void:
	_times.clear()
	_calls = 0
	_prims = 0
	_objs = 0
	_cpu = 0.0
	_last = Time.get_ticks_usec()
	_t = 0.0
	_measuring = true
	prof.clear()
	var steps0 := Engine.get_physics_frames()
	await get_tree().create_timer(span).timeout
	var steps := maxi(1, Engine.get_physics_frames() - steps0)
	var parts := {}
	for k in prof:
		parts[k] = snappedf(prof[k] / 1000.0 / steps, 0.01)
	print("BENCH_PROF ", label, " 每步毫秒 ", JSON.stringify(parts), " 每幀物理步數 ", snappedf(float(steps) / maxi(1, _times.size()), 0.01))
	_measuring = false
	if main.vehicle:
		main.vehicle.cam.rotation.y = 0.0   # 截圖朝正前方
	_report(label)
	await get_tree().create_timer(1.0).timeout   # 留時間給量測程式截圖


## 切換畫質時最慢的一幀：依序換到每一級（再換回 0），各看之後 1 秒內最長的幀時間
func _switch(label: String) -> void:
	main.quality.set_process(false)
	_still = true
	var worst := []
	# seq=s0.86,h0,...：s 改解析度、h 開關影子，分出是哪一項卡
	for what in (arg("seq") if arg("seq") != "" else "h0,s0.86,s0.84,h1").split(","):
		_times.clear()
		_last = Time.get_ticks_usec()
		_measuring = true
		if what[0] == "s":
			get_viewport().scaling_3d_scale = float(what.substr(1))
		else:
			main.quality.sun.shadow_enabled = what.substr(1) == "1"
		await get_tree().create_timer(1.0).timeout
		_measuring = false
		var w := 0.0
		for t in _times:
			w = maxf(w, t)
		worst.append("%s:%.1f" % [what, w])
	main.quality.apply(0)
	await get_tree().create_timer(1.0).timeout
	for to in [1, 2, 3, 4, 2, 0]:
		_times.clear()
		_last = Time.get_ticks_usec()
		_measuring = true
		main.quality.apply(to)
		await get_tree().create_timer(1.0).timeout
		_measuring = false
		var ms := 0.0
		for t in _times:
			ms = maxf(ms, t)
		worst.append("%d:%.1f" % [to, ms])
	print("BENCH_SWITCH ", label, " ", JSON.stringify(worst))


func _process(delta: float) -> void:
	if not _measuring:
		return
	var now := Time.get_ticks_usec()
	_times.append((now - _last) / 1000.0)
	_last = now
	_t += delta
	_calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_prims += int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_objs += int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	_cpu += RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid())
	if main.vehicle and not _still:   # 慢慢左右轉頭，各個方向都量到
		main.vehicle.cam.rotation.y = sin(_t * 0.8) * 1.6


func _report(spot: String) -> void:
	var n := _times.size()
	var sorted := _times.duplicate()
	sorted.sort()
	var total := 0.0
	for t in _times:
		total += t
	print("BENCH ", JSON.stringify({
		"spot": spot, "level": main.quality.level, "frames": n,
		"window": "%dx%d" % [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y], "scale3d": snappedf(get_viewport().scaling_3d_scale, 0.01),
		"fps": snappedf(1000.0 * n / total, 0.1),
		"ms_avg": snappedf(total / n, 0.01),
		"ms_p95": snappedf(sorted[int(n * 0.95)], 0.01),
		"ms_max": snappedf(sorted[n - 1], 0.01),
		"draw_calls": _calls / n, "prims": _prims / n, "objects": _objs / n,
		"render_cpu_ms": snappedf(_cpu / n, 0.01),
		"process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01),
		"physics_ms": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01),
		"mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
	}))


## 統計場景裡各類網格的三角形數（只算離 at 500m 內的），找出最吃繪圖的東西
func _census(at: Vector3) -> void:
	var tally := {}
	var stack: Array = []
	for c in main.get_children():
		stack.append([c, c.get_script().get_global_name() if c.get_script() else c.get_class()])
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		for c in n.get_children():
			stack.append([c, item[1]])
		if not (n is GeometryInstance3D) or not n.visible:
			continue
		var mesh: Mesh = null
		var count := 1
		var key: String = item[1]
		if n is MeshInstance3D:
			mesh = n.mesh
			var m = n.material_override if n.material_override else (mesh.surface_get_material(0) if mesh and mesh.get_surface_count() > 0 else null)
			if key == "Node3D" or key == "MeshInstance3D":
				key = "mesh " + (m.albedo_color.to_html(false) if m is StandardMaterial3D else (m.get_class() if m else "none"))
		elif n is MultiMeshInstance3D and n.multimesh:
			mesh = n.multimesh.mesh
			count = n.multimesh.visible_instance_count if n.multimesh.visible_instance_count >= 0 else n.multimesh.instance_count
			key += " multimesh%d" % (mesh.get_surface_count() if mesh else 0)
			if key.begins_with("Traffic") or key.begins_with("Crowd") or key.begins_with("Oddities"):
				var tris1 := 0
				for s in mesh.get_surface_count():
					var a1 := mesh.surface_get_arrays(s)
					tris1 += (a1[Mesh.ARRAY_INDEX].size() if a1[Mesh.ARRAY_INDEX] else a1[Mesh.ARRAY_VERTEX].size()) / 3
				print("BENCH_NPC %s 每個 %d 三角形 × %d 個" % [key, tris1, count])
		if mesh == null or (n as Node3D).global_position.distance_to(at) > 500.0:
			continue
		var tris := 0
		for s in mesh.get_surface_count():
			var a := mesh.surface_get_arrays(s)
			var idx = a[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx else a[Mesh.ARRAY_VERTEX].size()) / 3
		if not tally.has(key):
			tally[key] = [0, 0, 0]
		tally[key][0] += 1
		tally[key][1] += tris * count
		tally[key][2] += mesh.get_surface_count()
	var keys := tally.keys()
	keys.sort_custom(func(a, b): return tally[a][1] > tally[b][1])
	for k in keys.slice(0, 30):
		print("BENCH_CENSUS %-40s 物件 %5d  三角形 %8d  表面 %5d" % [k, tally[k][0], tally[k][1], tally[k][2]])


## 逐項關掉場景裡的各類東西，各量一次，看每一類的成本
func _split(spot: String) -> void:
	var groups := {}
	for c in main.get_children():
		var key := ""
		if c is MultiMeshInstance3D and c.multimesh and c.multimesh.mesh:
			var m: Mesh = c.multimesh.mesh
			key = "marks" if m is TextMesh else ("trees" if m.get_surface_count() == 2 else "lights_etc")
		elif c is MeshInstance3D:
			key = "buildings" if c.material_override is ShaderMaterial and c.material_override != MapBuilder.ground_mat() else ("ground" if c.material_override == MapBuilder.ground_mat() else "solid_other")
		elif c is SignalSystem:
			for n in c.get_children():
				var sk := "sig_label" if n is Label3D else ("sig_lamp" if n is MeshInstance3D and n.material_override is StandardMaterial3D and n.material_override.emission != Color.BLACK else "sig_mesh")
				groups.get_or_add(sk, []).append(n)
			continue
		elif c is Traffic or c is Crowd or c is Oddities:
			key = "npc"
		if key != "":
			if not groups.has(key):
				groups[key] = []
			groups[key].append(c)
	await _measure(spot + " 全部", 3.0)
	for key in groups:
		for n in groups[key]:
			n.visible = false
		await get_tree().create_timer(0.5).timeout
		await _measure(spot + " 不畫" + key, 3.0)
		for n in groups[key]:
			n.visible = true
	main.quality.sun.shadow_enabled = false
	await _measure(spot + " 關陰影", 3.0)
	main.quality.sun.shadow_enabled = true
	main.vehicle.set_mirrors_active(false)
	await _measure(spot + " 關後照鏡", 3.0)
	main.vehicle.set_mirrors_active(true)
