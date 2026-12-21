class_name ReplayView
extends SubViewport
## 結算重播：在檢舉人位置放相機，讓幽靈車照錄下的狀態重演，號誌也顯示當時燈號。

const HOLD := 0.8   # 每輪播完停留秒數

var _clip: Array = []
var _witness: Dictionary
var _signals: SignalSystem
var _world: Node3D
var _ghost: Node3D
var _vis: VehicleVisuals
var _cam: Camera3D
var _t := 0.0


func _init() -> void:
	size = Vector2i(960, 540)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS


## world：幽靈車要放進的 3D 場景節點；witness：{type: "static"/"follow", eye: Vector3}
func setup(world: Node3D, kind: String, clip: Array, witness: Dictionary, signals: SignalSystem) -> void:
	_clip = clip
	_witness = witness
	_signals = signals
	_world = world
	_ghost = Node3D.new()
	world.add_child(_ghost)
	_vis = VehicleVisuals.build(_ghost, kind)
	_cam = Camera3D.new()
	_cam.fov = 60
	add_child(_cam)
	_cam.current = true
	_t = 0.0
	_show(0.0)


func _exit_tree() -> void:
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	if _signals:
		_signals.override_clock = null


func _process(delta: float) -> void:
	if _clip.is_empty():
		return
	var length: float = _clip[-1].t - _clip[0].t
	_t = fmod(_t + delta, length + HOLD)
	_show(minf(_t, length))


func _show(offset: float) -> void:
	if _clip.is_empty():
		return
	var want: float = _clip[0].t + offset
	var f: Dictionary = _clip[-1]
	var npc = null   # NPC 位置隔幀才存，用最近一筆
	for c in _clip:
		if c.get("npc") != null:
			npc = c.npc
		if c.t >= want:
			f = c
			break
	if npc != null and _world.get("traffic") != null:
		_world.traffic.show_snapshot(npc[0])
		_world.crowd.show_snapshot(npc[1])
	var v: Dictionary = f.veh
	_ghost.global_position = v.pos
	_ghost.rotation.y = v.yaw
	_vis.apply(v)
	_signals.override_clock = f.sig
	var target: Vector3 = v.pos + Vector3.UP * 0.9
	if _witness.type == "follow":   # 行車紀錄器：跟在後方同車道
		var back := Vector3(sin(v.yaw), 0, cos(v.yaw))
		_cam.global_position = v.pos + back * 9.0 + Vector3.UP * 1.3
		target = v.pos + Vector3(-sin(v.yaw), 0, -cos(v.yaw)) * 10.0 + Vector3.UP * 0.8
	else:
		_cam.global_position = _witness.eye
	if _cam.global_position.distance_to(target) > 0.5:
		_cam.look_at(target)
