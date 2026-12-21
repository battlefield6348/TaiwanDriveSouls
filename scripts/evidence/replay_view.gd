class_name ReplayView
extends SubViewport
## 結算重播：從行車紀錄器的視角，讓幽靈車與 NPC 照錄下的狀態重演，號誌也顯示當時燈號。
## 視角（witness.views，沒有就用 witness 本身）每播完一輪換下一個：
##   own：自己的行車紀錄器；npc：某台 NPC 車的行車紀錄器（依 id 從錄下的 NPC 位置找）；
##   follow：沒有 NPC 的地圖，假想一台同車道後方的車。

const HOLD := 0.8   # 每輪播完停留秒數

var label := ""     # 目前視角的名稱，結算畫面顯示用
var _clip: Array = []
var _views: Array = []
var _view := 0
var _signals: SignalSystem
var _world: Node3D
var _ghost: Node3D
var _vis: VehicleVisuals
var _cam: Camera3D
var _t := 0.0


func _init() -> void:
	size = Vector2i(960, 540)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS


## world：幽靈車要放進的 3D 場景節點（main，NPC 也從它取得）
func setup(world: Node3D, kind: String, clip: Array, witness: Dictionary, signals: SignalSystem) -> void:
	_clip = clip
	_views = witness.get("views", [witness])
	_signals = signals
	_world = world
	_ghost = Node3D.new()
	world.add_child(_ghost)
	_vis = VehicleVisuals.build(_ghost, kind)
	_cam = Camera3D.new()
	_cam.fov = 70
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
	_t += delta
	if _t > length + HOLD:
		_t = 0.0
		_view = (_view + 1) % _views.size()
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
	var view: Dictionary = _views[_view]
	label = view.label
	_ghost.visible = view.type != "own"   # 自己的行車紀錄器在車內，不畫自己的車身
	match view.type:
		"own":
			_dashcam(Geom.v2(v.pos), v.yaw, 1.25)
		"npc":
			var pose := _pose_of(npc, view.id)
			if pose.is_empty():
				_follow(v)
			else:
				_dashcam(pose[0], pose[1], 1.4)
		_:
			_follow(v)


## 行車紀錄器裝在擋風玻璃上緣，朝車頭方向拍
func _dashcam(pos: Vector2, yaw: float, height: float) -> void:
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	_cam.global_position = Vector3(pos.x, height, pos.y) + fwd * 0.6
	_cam.look_at(_cam.global_position + fwd * 20.0 + Vector3.DOWN * 1.5)


## 沒有 NPC 的地圖：假想同車道後方一台車的行車紀錄器
func _follow(v: Dictionary) -> void:
	var back := Vector3(sin(v.yaw), 0, cos(v.yaw))
	_cam.global_position = v.pos + back * 9.0 + Vector3.UP * 1.3
	_cam.look_at(v.pos + Vector3(-sin(v.yaw), 0, -cos(v.yaw)) * 10.0 + Vector3.UP * 0.8)


## 從錄下的 NPC 位置 [id, x, z, yaw, ...] 找出某台車：[位置, 朝向]
static func _pose_of(npc, id: int) -> Array:
	if npc == null or npc.size() < 3:
		return []
	var p: PackedFloat32Array = npc[2]
	for i in range(0, p.size(), 4):
		if int(p[i]) == id:
			return [Vector2(p[i + 1], p[i + 2]), p[i + 3]]
	return []
