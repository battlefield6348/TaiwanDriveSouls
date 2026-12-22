class_name Vehicle
extends CharacterBody3D
## 玩家車輛：街機式操控（M0 先求好開）、車內第一人稱、可用的後照鏡。
## 全部操作用鍵盤，滑鼠只負責轉頭看。按鍵見 docs/PLAN.md §4.3。

signal moved(prev: Dictionary, cur: Dictionary)

const SPECS := {
	"car": {"max": 31.0, "accel": 5.5, "brake": 15.0, "drag": 1.2, "rev_max": 4.0,
		"lock": deg_to_rad(35), "wheelbase": 2.7, "wheel_turns": deg_to_rad(540),
		"size": Vector3(1.8, 1.45, 4.5), "eye": Vector3(-0.37, 1.2, 0.25)},
	"scooter": {"max": 16.0, "accel": 5.0, "brake": 13.0, "drag": 1.5, "rev_max": 0.0,
		"lock": deg_to_rad(40), "wheelbase": 1.3, "wheel_turns": deg_to_rad(40),
		"size": Vector3(0.6, 1.2, 1.75), "eye": Vector3(0, 1.5, 0.3)},
}
# 後照鏡：鏡面位置、鏡面大小、取景相機位置、取景朝向（PI＝正後方）
const MIRRORS := {
	"car": [
		{"quad": Vector3(-0.95, 0.96, -0.79), "size": Vector2(0.18, 0.11), "cam": Vector3(-1.0, 1.0, -0.9), "yaw": PI - 0.12},
		{"quad": Vector3(0.95, 0.96, -0.79), "size": Vector2(0.18, 0.11), "cam": Vector3(1.0, 1.0, -0.9), "yaw": PI + 0.2},
		{"quad": Vector3(0, 1.32, -0.3), "size": Vector2(0.26, 0.07), "cam": Vector3(0, 1.3, 1.45), "yaw": PI},
	],
	"scooter": [
		{"quad": Vector3(-0.3, 1.34, -0.5), "size": Vector2(0.11, 0.07), "cam": Vector3(-0.3, 1.34, -0.55), "yaw": PI - 0.1},
		{"quad": Vector3(0.3, 1.34, -0.5), "size": Vector2(0.11, 0.07), "cam": Vector3(0.3, 1.34, -0.55), "yaw": PI + 0.1},
	],
}
const MOUSE_SENS := 0.003
const GRIP := 7.0   # 輪胎最大側向加速度 m/s²，超過就轉不過去（推頭）

var kind := "car"
var spec: Dictionary
var controls := VehicleControls.new()
var speed := 0.0
var input_enabled := true
var visuals: VehicleVisuals
var cam: Camera3D
var clock := 0.0
var height_at: Callable   # func(p: Vector2, near_y: float) -> float：腳下路面高度，沒設就是平地
var _brake_light := false
var _rev_armed := false
var steer := 0.0   # 方向盤位置，-1（右打到底）～1（左打到底）
var _mirrors: Array = []   # {vp, cam, marker}
var _mirrors_on := true
var _mirror_turn := 0


func setup(k: String) -> void:
	kind = k
	spec = SPECS[k]


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = spec.size - Vector3(0, 0.3, 0)
	cs.shape = shape
	cs.position.y = spec.size.y / 2 + 0.15   # 底部離地，可壓過緣石
	add_child(cs)
	visuals = VehicleVisuals.build(self, kind, true)
	cam = Camera3D.new()
	cam.position = spec.eye
	cam.near = 0.05
	cam.fov = 78   # 座位往後移、視野放寬，右後照鏡才看得到
	add_child(cam)
	cam.current = true
	for m in MIRRORS[kind]:
		_add_mirror(m)


func _add_mirror(m: Dictionary) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(int(m.size.x * 700), int(m.size.y * 700))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var c := Camera3D.new()
	c.fov = 30
	c.near = 0.3
	c.far = 150.0   # 後照鏡只需要看近處，遠景本來就在霧裡
	vp.add_child(c)
	c.current = true
	var marker := Node3D.new()
	marker.position = m.cam
	marker.rotation.y = m.yaw
	add_child(marker)
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = m.size
	quad.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = vp.get_texture()
	mat.uv1_scale = Vector3(-1, 1, 1)   # 鏡像左右翻轉
	quad.material_override = mat
	quad.position = m.quad
	add_child(quad)
	_mirrors.append({"vp": vp, "cam": c, "marker": marker})


func set_mirrors_active(on: bool) -> void:
	_mirrors_on = on


## 每幀只重畫一面後照鏡（輪流），整個場景多畫 1 次而不是 3 次
func _process(_dt: float) -> void:
	if not _mirrors_on or _mirrors.is_empty():
		return
	_mirror_turn = (_mirror_turn + 1) % _mirrors.size()
	_mirrors[_mirror_turn].vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func stopped() -> bool:
	return absf(speed) < 0.3


func _unhandled_input(e: InputEvent) -> void:
	if not input_enabled:
		return
	# 瀏覽器只允許在點擊後鎖定滑鼠
	if e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam.rotation.y = clampf(cam.rotation.y - e.relative.x * MOUSE_SENS, deg_to_rad(-120), deg_to_rad(120))
		cam.rotation.x = clampf(cam.rotation.x - e.relative.y * MOUSE_SENS, -0.7, 0.45)
		return
	if not (e is InputEventKey) or e.echo:
		return
	var car := kind == "car"
	if e.physical_keycode == KEY_K:
		if e.pressed:
			controls.press_high(Time.get_ticks_msec() / 1000.0)
		else:
			controls.release_high()
		return
	if not e.pressed:
		return
	match e.physical_keycode:
		KEY_Q: controls.toggle_turn(-1)
		KEY_E: controls.toggle_turn(1)
		KEY_X: controls.hazard = not controls.hazard
		KEY_F: if car: controls.fog_front = not controls.fog_front
		KEY_G: if car: controls.fog_rear = not controls.fog_rear
		KEY_T: if car: controls.wiper = not controls.wiper
		KEY_B: controls.belt = not controls.belt
		KEY_I: if stopped(): controls.engine_on = not controls.engine_on
		KEY_SPACE: if car or stopped(): controls.parked = not controls.parked
		KEY_O: if car and stopped(): controls.door_open = not controls.door_open
		KEY_P: if car and stopped(): controls.trunk_open = not controls.trunk_open
		KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED


func _key(k: Key) -> bool:
	return input_enabled and Input.is_physical_key_pressed(k)


func _physics_process(dt: float) -> void:
	var prev := snapshot()
	var gas := _key(KEY_W)
	var brake := _key(KEY_S)
	var steer_key := (1.0 if _key(KEY_A) else 0.0) - (1.0 if _key(KEY_D) else 0.0)
	steer = steer_step(steer, steer_key, speed, dt)
	controls.horn = _key(KEY_H)
	var can_drive := controls.engine_on and not controls.parked and not controls.door_open
	# 倒車：停住後「放開 S 再按住」才倒，避免紅燈踩著煞車就往後退
	if stopped() and not brake:
		_rev_armed = true
	elif speed > 0.5:
		_rev_armed = false
	if brake and _rev_armed and can_drive and spec.rev_max > 0 and speed <= 0.3:
		speed = maxf(speed - spec.accel * 0.5 * dt, -spec.rev_max)
	elif brake:
		speed = move_toward(speed, 0, spec.brake * dt)
	elif gas and can_drive:
		speed = minf(speed + spec.accel * dt, spec.max) if speed >= -0.3 else move_toward(speed, 0, spec.brake * dt)
	else:
		speed = move_toward(speed, 0, spec.drag * dt)
	if controls.parked:
		speed = move_toward(speed, 0, spec.brake * dt)
	_brake_light = brake and speed >= -0.05
	var yaw_delta := yaw_rate(steer, speed, spec) * dt
	rotation.y += yaw_delta
	controls.update(dt, yaw_delta, steer)
	velocity = Vector3(-sin(rotation.y), 0, -cos(rotation.y)) * speed
	move_and_slide()
	_follow_ground(dt)
	if get_slide_collision_count() > 0:
		speed *= 0.3
	clock += dt
	var cur := snapshot()
	visuals.apply(cur)
	for m in _mirrors:
		m.cam.global_transform = m.marker.global_transform
	moved.emit(prev, cur)


## 貼著路面：高度取車身中心處，俯仰取前後軸的高度差
func _follow_ground(dt: float) -> void:
	if not height_at.is_valid():
		return
	var p := Geom.v2(global_position)
	var y: float = height_at.call(p, global_position.y)
	var axle: Vector2 = Geom.forward_of(rotation.y) * spec.wheelbase / 2
	var rise: float = height_at.call(p + axle, y) - height_at.call(p - axle, y)
	global_position.y = y
	rotation.x = lerpf(rotation.x, atan2(rise, spec.wheelbase), minf(1.0, dt * 10.0))


## 方向盤往按鍵方向漸進轉動：停車約 1 秒打到底，越快轉得越慢、能打的角度也越小；
## 放開時依車速自動回正，停住不回正（跟真車一樣）
static func steer_step(cur: float, key: float, spd: float, dt: float) -> float:
	var v := absf(spd)
	if key == 0.0:
		return move_toward(cur, 0.0, v / 6.0 * dt)
	var limit := 1.0 / (1.0 + pow(v / 12.0, 2))
	var target := key * limit
	if signf(cur) == signf(key) and absf(cur) > limit:
		return move_toward(cur, target, 0.8 * dt)   # 加速中超出上限時慢慢鬆回
	return move_toward(cur, target, dt / (1.0 + v / 8.0))


## 單車模型：輪胎角度＋軸距決定轉彎半徑，再受輪胎抓地力限制
static func yaw_rate(s: float, spd: float, sp: Dictionary) -> float:
	var rate: float = spd * tan(s * sp.lock) / sp.wheelbase
	var grip := GRIP / maxf(absf(spd), 0.1)
	return clampf(rate, -grip, grip)


func snapshot() -> Dictionary:
	return {
		"t": clock, "pos": global_position, "yaw": rotation.y, "pitch": rotation.x, "speed": speed, "kind": kind,
		"half_len": spec.size.z / 2, "turn": controls.turn, "turn_age": controls.turn_age,
		"hazard": controls.hazard, "fog_front": controls.fog_front, "fog_rear": controls.fog_rear,
		"high": controls.high_beam(), "brake": _brake_light, "reverse": speed < -0.05,
		"engine": controls.engine_on, "belt": controls.belt, "parked": controls.parked, "steer": steer,
	}
