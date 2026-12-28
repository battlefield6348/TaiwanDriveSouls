class_name Vehicle
extends CharacterBody3D
## 玩家車輛：街機式操控（M0 先求好開）、車內第一人稱、可用的後照鏡。
## 全部操作用鍵盤，滑鼠只負責轉頭看。按鍵見 docs/PLAN.md §4.3。

signal moved(prev: Dictionary, cur: Dictionary)

const SPECS := {
	"car": {"max": 180.0 / 3.6, "accel": 5.5, "brake": 15.0, "drag": 1.2, "rev_max": 4.0,
		"lock": deg_to_rad(35), "wheelbase": 2.7, "wheel_turns": deg_to_rad(540),
		"size": Vector3(1.8, 1.45, 4.5)},
	"scooter": {"max": 110.0 / 3.6, "accel": 5.0, "brake": 13.0, "drag": 1.5, "rev_max": 0.0,
		"lock": deg_to_rad(40), "wheelbase": 1.3, "wheel_turns": deg_to_rad(40),
		"size": Vector3(0.6, 1.2, 1.75)},
}
# 機車的視野與後照鏡（欄位同 Cockpit.SEDAN）
const SCOOTER_VIEW := {
	"eye": Vector3(0, 1.5, 0.3), "fov": 78.0, "pitch": 0.0,
	"mirrors": [
		{"quad": Vector3(-0.3, 1.34, -0.5), "size": Vector2(0.11, 0.07), "turn": 0.0, "cam": Vector3(-0.3, 1.34, -0.55), "yaw": PI - 0.1, "fov": 30.0},
		{"quad": Vector3(0.3, 1.34, -0.5), "size": Vector2(0.11, 0.07), "turn": 0.0, "cam": Vector3(0.3, 1.34, -0.55), "yaw": PI + 0.1, "fov": 30.0},
	],
}
const SUN_LAYER := 4          # 太陽放在自己的圖層，鏡頭才能選要哪一個（Cockpit.LAYER 是 2）
const MIRROR_SUN_LAYER := 8
const MIRROR_PX := 1900.0   # 後照鏡畫面每公尺幾個像素（約等於 1080p 螢幕上看到的大小）
const MOUSE_SENS := 0.003
const SHAKE := 0.05   # 撞擊時畫面晃動的最大角度（弧度）
const RUSH_FOV := {"car": 16.0, "scooter": 12.0}   # 極速時視野多張開幾度，周圍景物往後退得更快
const RUMBLE := 0.003   # 極速時路面細微震動的角度（弧度）
const GRIP := 10.0   # 輪胎最大側向加速度 m/s²，超過就轉不過去；比真車（約 8）高，過彎較靈活
const STEER_RATE := 9.0   # 方向盤反應快慢：約 0.25 秒打到九成

var kind := "car"
var spec: Dictionary
var controls := VehicleControls.new()
var speed := 0.0
var input_enabled := true
var visuals: VehicleVisuals
var cockpit: Cockpit   # 機車沒有
var cam: Camera3D
var _head := Node3D.new()   # 鏡頭的支點，撞擊震動加在這裡，不影響滑鼠轉的視角
var _shake := 0.0           # 目前震動強度 0～1
var _fov := 0.0             # 靜止時的視野角
var _wind := AudioStreamPlayer.new()
var clock := 0.0
var height_at: Callable   # func(p: Vector2, near_y: float) -> float：腳下路面高度，沒設就是平地
var _brake_light := false
var _fall := 0.0   # 墜河時的下墜速度
var tip := 0.0          # 機車倒向哪一側（1 左、-1 右），0＝沒倒
var rider := {}         # 摔出去的自己（Crowd 裡的那個人），視角跟著人走
var _roll := 0.0
var _rev_armed := false
var grip := 1.0    # 路面抓地力比例，壓到稻穀這類滑的東西時變小
var steer := 0.0   # 方向盤位置，-1（右打到底）～1（左打到底）
var _mirrors: Array = []   # {vp, cam, marker}
var _mirrors_on := true
var _mirror_turn := 0
var mirror_gap := 1   # 每幾幀更新一次後照鏡（自動畫質調整）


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
	var view: Dictionary = SCOOTER_VIEW
	if kind == "car":
		view = Cockpit.SEDAN
		cockpit = Cockpit.build(self, view)
	cam = Camera3D.new()
	cam.position = view.eye
	cam.rotation.x = view.pitch
	cam.near = 0.05
	_fov = view.fov
	cam.fov = _fov
	cam.cull_mask &= ~MIRROR_SUN_LAYER
	add_child(_head)
	_head.add_child(cam)
	cam.current = true
	_wind.stream = _wind_sound()
	_wind.volume_db = -80.0
	add_child(_wind)
	_wind.play()
	for m in view.mirrors:
		_add_mirror(m)


func _add_mirror(m: Dictionary) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(int(m.size.x * MIRROR_PX), int(m.size.y * MIRROR_PX))
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var c := Camera3D.new()
	c.fov = m.fov
	c.cull_mask &= ~SUN_LAYER
	c.near = 0.3
	if absf(m.quad.x) < 0.2 and cockpit:   # 車內鏡的取景位置在後擋玻璃，看不到內裝；左右鏡要看得到自己的車身
		c.cull_mask &= ~Cockpit.LAYER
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
	quad.rotation.y = m.turn
	add_child(quad)
	_mirrors.append({"vp": vp, "cam": c, "marker": marker})


## 右後照鏡不在畫面內（視窗較窄或轉頭看左邊）時回傳它的畫面，給 HUD 另外顯示；看得到就回傳 null
func hidden_right_mirror() -> Texture2D:
	if not cockpit:
		return null
	var m: Dictionary = Cockpit.SEDAN.mirrors[1]
	var seen := true
	for side in [-0.5, 0.5]:
		seen = seen and cam.is_position_in_frustum(to_global(m.quad + Basis(Vector3.UP, m.turn).x * m.size.x * side))
	return null if seen else _mirrors[1].vp.get_texture()


func set_mirrors_active(on: bool) -> void:
	_mirrors_on = on


## 三面後照鏡輪流重畫：順的時候每幀兩面（60 幀時每面每秒 40 次），幀數不足就只畫一面，優先保住主畫面
func _process(_dt: float) -> void:
	if not _mirrors_on or _mirrors.is_empty() or Engine.get_process_frames() % mirror_gap != 0:
		return
	for i in mini(_mirrors.size(), 2 if mirror_gap == 1 and Engine.get_frames_per_second() >= 50.0 else 1):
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
	steer = steer_step(steer, steer_key, speed, dt, spec)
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
		speed = move_toward(speed, 0, spec.brake * grip * dt)
	elif gas and can_drive:
		speed = minf(speed + gas_accel(speed, spec) * dt, spec.max) if speed >= -0.3 else move_toward(speed, 0, spec.brake * dt)
	else:
		speed = move_toward(speed, 0, spec.drag * dt)
	if controls.parked:
		speed = move_toward(speed, 0, spec.brake * dt)
	_brake_light = brake and speed >= -0.05
	var slide := GRIP * grip / maxf(absf(speed), 0.1)
	var yaw_delta := clampf(yaw_rate(steer, speed, spec), -slide, slide) * dt
	rotation.y += yaw_delta
	controls.update(dt, yaw_delta, steer)
	velocity = Vector3(-sin(rotation.y), 0, -cos(rotation.y)) * speed
	move_and_slide()
	var hit := velocity_into_wall()
	_follow_ground(dt)
	if get_slide_collision_count() > 0:
		speed *= sqrt(maxf(0.0, 1.0 - pow(hit / maxf(absf(speed), 0.01), 2)))   # 只損失撞進牆的分量，擦過去可以順著牆滑
	if hit > 0.5:
		jolt(hit / 10.0)
	if tip != 0.0:
		_roll = move_toward(_roll, PI / 2, 3.0 * dt)
		rotation.z = _roll * tip
		global_position.y += 0.35 * sin(_roll)
	_shake *= exp(-6.0 * dt)
	_head.rotation = Vector3(sin(clock * 71.0), 0.5 * sin(clock * 53.0), sin(clock * 89.0)) * (SHAKE * _shake + _speed_rumble())
	cam.fov = _fov + RUSH_FOV[kind] * _rush()
	_wind.volume_db = linear_to_db(maxf(0.0001, 0.6 * _rush()))
	_wind.pitch_scale = 0.7 + 0.6 * _rush()
	if not rider.is_empty():   # 眼睛在頭的前方一點，隨著撲倒降到地面
		var ahead: Vector2 = rider.pos + rider.dir * (0.2 + 1.65 * sin(rider.fall))
		cam.global_position = Vector3(ahead.x, rider.y + 0.3 + 1.25 * cos(rider.fall), ahead.y)
		cam.global_rotation = Vector3(-0.1, atan2(-rider.dir.x, -rider.dir.y), 0.7 * rider.fall * tip)
	clock += dt
	var cur := snapshot()
	visuals.apply(cur)
	if cockpit:
		cockpit.apply(cur)
	for m in _mirrors:
		m.cam.global_transform = m.marker.global_transform
	moved.emit(prev, cur)


## 速度感 0～1：跟車速平方成正比，市區車速幾乎沒有，高速才明顯
func _rush() -> float:
	return pow(clampf(speed / spec.max, 0.0, 1.0), 2.0)


## 汽車平路 150 km/h 以下不額外搖鏡頭；接近極速才有很輕的振動。
## 與視野速度感分開，碰撞、路緣顛簸仍由 _shake 處理。
func _speed_rumble() -> float:
	if kind != "car":
		return RUMBLE * _rush()
	return RUMBLE * 0.2 * smoothstep(150.0 / 3.6, 180.0 / 3.6, absf(speed))


## 風切聲：低通雜訊，程式產生，不用音檔；尾端疊回開頭，循環時沒有接縫
static func _wind_sound() -> AudioStreamWAV:
	var rate := 22050
	var n := rate * 2
	var fade := rate / 4
	var raw := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var low := 0.0
	for i in n + fade:
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.12)
		raw.append(low)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var v := lerpf(raw[n + i], raw[i], float(i) / fade) if i < fade else raw[i]
		data.encode_s16(i * 2, int(clampf(v * 1.5, -1.0, 1.0) * 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w


## 震動一下；strength 0～1，連續撞擊取較強的，不累加
func jolt(strength: float) -> void:
	_shake = maxf(_shake, clampf(strength, 0.0, 1.0))


## 這一步撞上固定物的速度（垂直於撞擊面的分量），沒撞到為 0
func velocity_into_wall() -> float:
	var v := Basis(Vector3.UP, rotation.y).z * -speed
	var out := 0.0
	for i in get_slide_collision_count():
		out = maxf(out, -v.dot(get_slide_collision(i).get_normal()))
	return out


## 貼著路面：高度取車身中心處，俯仰取前後軸的高度差
func _follow_ground(dt: float) -> void:
	if not height_at.is_valid():
		return
	var p := Geom.v2(global_position)
	var y: float = height_at.call(p, global_position.y)
	var axle: Vector2 = Geom.forward_of(rotation.y) * spec.wheelbase / 2
	var rise: float = height_at.call(p + axle, y) - height_at.call(p - axle, y)
	if y < 0.0 and y < global_position.y - 0.001:   # 路面不會低於 0，只有河道：往下掉，不是貼著走
		_fall += 9.8 * dt
		speed = maxf(absf(speed) + 5.0 * dt, 3.0) * (-1.0 if speed < 0.0 else 1.0)   # 沿護岸滑下去，不會停在半路
		y = maxf(y, global_position.y - _fall * dt)
	elif y < 0.0:   # 落水後很快停住
		jolt(_fall / 10.0)
		_fall = 0.0
		speed *= exp(-3.0 * dt)
	global_position.y = y
	rotation.x = lerpf(rotation.x, atan2(rise, spec.wheelbase), minf(1.0, dt * 10.0))


## 方向盤平滑趨近目標：按下去先快後慢，不會突然跳動。車速越快能打的角度越小，剛好用滿輪胎抓地力，
## 多打沒有用、放開還得先轉回來。放開時回正，停住不回正（跟真車一樣）
static func steer_step(cur: float, key: float, spd: float, dt: float, sp: Dictionary) -> float:
	var v := absf(spd)
	var limit := minf(1.0, atan(GRIP * sp.wheelbase / maxf(v * v, 0.01)) / sp.lock)
	var rate := STEER_RATE if key != 0.0 else STEER_RATE * minf(1.0, v / 3.0)
	var target := key * limit
	return move_toward(lerpf(cur, target, 1.0 - exp(-rate * dt)), target, 0.02 * rate * dt)


## 油門只有踩與不踩，所以越快加速越慢：起步全力，接近極速時幾乎加不上去（汽車 0～100 約 7 秒、到 160 約 18 秒）
static func gas_accel(spd: float, sp: Dictionary) -> float:
	return sp.accel * (1.0 - maxf(spd, 0.0) / (sp.max * 1.04))


## 單車模型：輪胎角度＋軸距決定轉彎半徑，再受輪胎抓地力限制
static func yaw_rate(s: float, spd: float, sp: Dictionary) -> float:
	var rate: float = spd * tan(s * sp.lock) / sp.wheelbase
	var grip := GRIP / maxf(absf(spd), 0.1)
	return clampf(rate, -grip, grip)


func snapshot() -> Dictionary:
	return {
		"t": clock, "pos": global_position, "yaw": rotation.y, "pitch": rotation.x, "roll": rotation.z, "speed": speed, "kind": kind,
		"half_len": spec.size.z / 2, "turn": controls.turn, "turn_age": controls.turn_age,
		"hazard": controls.hazard, "fog_front": controls.fog_front, "fog_rear": controls.fog_rear,
		"high": controls.high_beam(), "brake": _brake_light, "reverse": speed < -0.05,
		"engine": controls.engine_on, "belt": controls.belt, "parked": controls.parked, "steer": steer,
	}
