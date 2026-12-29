class_name Showroom
## 看車模型用：網址加 ?bench=1&showroom=1，把 NPC 的公車、機車、汽車排在空地上，鏡頭依序拍幾個角度。
## 每拍一個角度寫一行 BENCH，tools/web_bench.mjs 加 --shot 就會存成截圖。

const AT := Vector3(4000, 0, 4000)   # 地圖外的空地
const SHOTS := [   # [名稱, 看哪裡（相對 AT）, 鏡頭方位角（度，0＝從車頭前方）, 仰角, 距離]
	["全部", Vector3(0, 1, 0), 35.0, 18.0, 22.0],
	["機車前", Vector3(-4, 0.8, 0), 30.0, 10.0, 3.2],
	["機車後", Vector3(-4, 0.8, 0), 150.0, 12.0, 3.2],
	["機車側", Vector3(-4, 0.8, 0), 90.0, 4.0, 3.0],
	["空車", Vector3(-6, 0.6, 0), 60.0, 20.0, 2.8],
	["公車前", Vector3(4, 1.6, 0), 30.0, 8.0, 12.0],
	["公車側", Vector3(4, 1.6, 0), 95.0, 6.0, 13.0],
	["公車後", Vector3(4, 1.6, 0), 150.0, 10.0, 12.0],
	["汽車", Vector3(-10, 0.8, 0), 40.0, 12.0, 7.0],
	["汽車後", Vector3(-10, 0.8, 0), 145.0, 12.0, 7.0],
]


static func run(main: Node3D) -> void:
	for c in main.get_children():
		if c is CanvasLayer or c is Control:
			c.hide()
	main.get_viewport().disable_3d = false
	var root := Node3D.new()
	root.position = AT
	main.add_child(root)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	ground.mesh = plane
	ground.material_override = MeshUtil.mat(Color(0.32, 0.33, 0.35))
	root.add_child(ground)
	var c: Array = Traffic.SCOOTERS[0]
	_put(root, VehicleVisuals.bake_bus(), Vector3(4, 0, 0), Color.WHITE)
	_put(root, VehicleVisuals.bake_scooter(c[0], c[1], c[2], true, true, true), Vector3(-4, 0, 0))
	_put(root, VehicleVisuals.bake_scooter(Traffic.SCOOTERS[1][0], c[1], c[2], false, true, true, false, true), Vector3(-6, 0, 0))
	_put(root, VehicleVisuals.bake_car(load("res://assets/vehicles/sedan.glb")), Vector3(-10, 0, 0), Color(0.75, 0.12, 0.1))   # 紅色：看飾條、輪子有沒有被染色
	_put(root, VehicleVisuals.bake_car(load("res://assets/vehicles/taxi.glb")), Vector3(-13, 0, 0), Traffic.TAXI)
	_put(root, VehicleVisuals.bake_scooter(c[0], c[1], c[2], true, true, true, true), Vector3(-4, 0, 6))   # 遠處用的簡化版
	_put(root, VehicleVisuals.bake_bus(true), Vector3(4, 0, 14), Color.WHITE)
	var bus_wheel := VehicleVisuals.wheel(VehicleVisuals.WHEEL_R * 1.41, 0.113 * 1.41)
	for a in VehicleVisuals.BUS_AXLES:
		var w := MeshInstance3D.new()
		w.mesh = bus_wheel
		w.position = Vector3(4, 0, 0) + a[0]
		root.add_child(w)
	var cam := Camera3D.new()
	cam.fov = 50
	root.add_child(cam)
	cam.make_current()
	var tree := main.get_tree()
	for s in SHOTS:
		var look: Vector3 = AT + s[1]
		cam.global_position = look + Vector3(sin(deg_to_rad(s[2])), 0, -cos(deg_to_rad(s[2]))) * cos(deg_to_rad(s[3])) * s[4] + Vector3.UP * sin(deg_to_rad(s[3])) * s[4]
		cam.look_at(look)
		for i in 8:
			await RenderingServer.frame_post_draw
		print("BENCH ", JSON.stringify({"shot": s[0]}))
		await tree.create_timer(0.8).timeout


static func _put(root: Node3D, mesh: Mesh, pos: Vector3, paint := Color.WHITE) -> void:
	# NPC 是 MultiMesh 逐車上色，這裡用只有一台的 MultiMesh 照樣畫
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(Basis(), Vector3.ZERO))
	mm.set_instance_color(0, paint)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = pos
	root.add_child(mi)
