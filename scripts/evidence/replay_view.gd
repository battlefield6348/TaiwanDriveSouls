class_name ReplayView
extends SubViewport
## 重播違規片段：從行車紀錄器的視角，讓幽靈車與 NPC 照錄下的狀態重演，號誌也顯示當時燈號。
## 視角（witness.views，沒有就用 witness 本身）每播完一輪換下一個：
##   own：自己的行車紀錄器；own_rear：自己的後鏡頭；npc：某台 NPC 車的行車紀錄器（依 id 從錄下的 NPC 位置找）；
##   cam：測速照相，從儀器的位置定格拍車尾；
##   follow：沒有 NPC 的地圖，假想一台同車道後方的車。

const HOLD := 0.8   # 每輪播完停留秒數
const MARK := Color(1.0, 0.25, 0.2)
## 標記框用的車身半尺寸（左右、高、前後），車身原點在地面
const HALF := Vector3(0.95, 1.5, 2.3)

var label := ""     # 目前視角的名稱，結算畫面顯示用
var _event: Dictionary
var _npc = null     # 這一刻的 NPC 紀錄
var _clip: Array = []
var _views: Array = []
var _view := 0
var _signals: SignalSystem
var _world: Node3D
var _ghost: Node3D
var _vis: VehicleVisuals
var _cam: Camera3D
var _t := 0.0
var plate := Rect2()   # 測速照片裡車牌的位置（像素），給特寫用
const PLATE := ["TDS-0520", Vector3(0, 0.52, 2.36)]   # 車牌、位置
var _overlay: Control   # 在行車紀錄器畫面上框出違規的車


func _init() -> void:
	size = Vector2i(960, 540)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS


## world：幽靈車要放進的 3D 場景節點（main，NPC 也從它取得）
## event：違規紀錄 {who, clip, witness, box}；box 是 NPC 車身的半尺寸，標記框用
func setup(world: Node3D, event: Dictionary, signals: SignalSystem) -> void:
	_event = event
	_clip = event.clip
	_views = event.witness.get("views", [event.witness])
	_signals = signals
	_world = world
	_borrow(true)
	_ghost = Node3D.new()
	world.add_child(_ghost)
	_vis = VehicleVisuals.build(_ghost)
	_cam = Camera3D.new()
	_cam.fov = 70
	_cam.cull_mask &= ~Vehicle.MIRROR_SUN_LAYER
	add_child(_cam)
	_cam.current = true
	_overlay = Control.new()
	_overlay.size = size
	_overlay.draw.connect(_draw_mark)
	add_child(_overlay)
	_t = 0.0
	if _views[0].type == "cam":
		size = Vector2i(1920, 1080)   # 車牌特寫是放大同一張照片
		_overlay.size = size
		_add_plate()
		_t = _views[0].t - _clip[0].t
	_show(_t)


func _exit_tree() -> void:
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	if _signals:
		_signals.replay_clock = null
	if is_instance_valid(_world):
		_borrow(false)


## 重播期間借用 NPC 的畫面；模擬照常進行，還回去後就畫出最新的位置
func _borrow(on: bool) -> void:
	for n in [_world.get("traffic"), _world.get("crowd"), _world.get("oddities")]:
		if n:
			n.replaying = on


func _process(delta: float) -> void:
	if _clip.is_empty() or _views[0].type == "cam":   # 照片是定格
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
			_npc = npc
		if c.t >= want:
			f = c
			break
	if npc != null and _world.get("traffic") != null:
		_world.traffic.show_snapshot(npc[0])
		_world.crowd.show_snapshot(npc[1])
		_world.oddities.show_snapshot(npc[3])
	var v: Dictionary = f.veh
	_ghost.global_position = v.pos
	_ghost.rotation = Vector3(v.get("pitch", 0.0), v.yaw, v.get("roll", 0.0))
	_vis.apply(v)
	_signals.replay_clock = f.sig
	var view: Dictionary = _views[_view]
	label = view.label
	_ghost.visible = not view.type.begins_with("own")   # 自己的行車紀錄器在車內，不畫自己的車身
	match view.type:
		"own":
			_dashcam(Geom.v2(v.pos), v.yaw, v.pos.y + 1.25 - 0.95 * absf(sin(v.get("roll", 0.0))))
			_cam.rotation.z = v.get("roll", 0.0)   # 機車倒地，裝在車上的鏡頭跟著倒
			var target := _target()
			if not target.is_empty():   # 拍到別人違規：放大對準那台車，才看得清有沒有壓線、打燈
				_cam.fov = 28
				_cam.look_at(target[0].origin + Vector3.UP * 0.5)
		"cam":
			_speed_photo(view.cam, v)
		"own_rear":   # 後鏡頭裝在後擋風玻璃，往後拍
			_dashcam(Geom.v2(v.pos) - Geom.forward_of(v.yaw) * 1.4, v.yaw + PI, v.pos.y + 1.3)
		"npc":
			var pose := _pose_of(npc, view.id)
			if pose.is_empty():
				_follow(v)
			else:
				_dashcam(pose[0], pose[1], pose[2] + pose[4], pose[3])
		_:
			_follow(v)
	_overlay.queue_redraw()


## 違規的車在哪裡：[車身位置與朝向, 半尺寸, 標示文字]；不用框就回傳空陣列
func _target() -> Array:
	if _event.get("who", RuleEngine.PLAYER) == RuleEngine.PLAYER:
		return [_ghost.global_transform, HALF, "你"] if _ghost.visible else []
	var p := _pose_of(_npc, _event.who)
	return [] if p.is_empty() else [Transform3D(Basis(Vector3.UP, p[1]), Vector3(p[0].x, p[2], p[0].y)), _event.box, "這台"]


## 框出違規的車並標示；被擋住也照樣框，出了畫面就在邊緣用箭頭指方向
func _draw_mark() -> void:
	var target := _target()
	if target.is_empty():
		return
	if _views[_view].type == "cam":
		if _views[_view].cam.kind == "police":   # 手持式雷射測速儀的瞄準標記
			var at := _cam.unproject_position(_ghost.global_position + Vector3.UP * 1.25)   # 不蓋到車牌
			_overlay.draw_arc(at, 26, 0, TAU, 32, MARK, 3)
			for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				_overlay.draw_line(at + d * 14, at + d * 52, MARK, 3)
		return
	var xf: Transform3D = target[0]
	var h: Vector3 = target[1]
	var text: String = target[2]
	var half_w := Vector2(-13.0 * text.length(), 0)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var seen := 0
	for x in [-1, 1]:
		for y in [0, 1]:
			for z in [-1, 1]:
				var p := xf * Vector3(x * h.x, y * h.y, z * h.z)
				if _cam.is_position_behind(p):
					continue
				var q := _cam.unproject_position(p)
				lo = lo.min(q)
				hi = hi.max(q)
				seen += 1
	var font := _overlay.get_theme_default_font()
	var screen := Rect2(Vector2.ZERO, Vector2(size))
	var box := Rect2(lo, hi - lo)
	if seen == 8 and screen.intersects(box):
		box = box.grow(6)
		var arm := clampf(minf(box.size.x, box.size.y) * 0.3, 8, 28)
		for c in [[box.position, Vector2(1, 1)], [Vector2(box.end.x, box.position.y), Vector2(-1, 1)],
				[Vector2(box.position.x, box.end.y), Vector2(1, -1)], [box.end, Vector2(-1, -1)]]:
			_overlay.draw_line(c[0], c[0] + Vector2(arm * c[1].x, 0), MARK, 3)
			_overlay.draw_line(c[0], c[0] + Vector2(0, arm * c[1].y), MARK, 3)
		var tag := Vector2(box.get_center().x, maxf(box.position.y - 10, 30))
		_overlay.draw_string_outline(font, tag + half_w, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 6, Color.BLACK)
		_overlay.draw_string(font, tag + half_w, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, MARK)
		return
	# 不在畫面內：從畫面中心朝玩家方向，在邊緣畫箭頭
	var local := _cam.global_transform.affine_inverse() * xf.origin
	var dir := Vector2(local.x, -local.y).normalized() if absf(local.x) + absf(local.y) > 0.01 else Vector2.RIGHT
	if local.z > 0 and absf(local.x) < 0.01:
		dir = Vector2.DOWN
	var c := screen.get_center()
	var reach := minf((c.x - 40) / maxf(absf(dir.x), 0.001), (c.y - 40) / maxf(absf(dir.y), 0.001))
	var tip := c + dir * reach
	var side := dir.orthogonal() * 14
	_overlay.draw_colored_polygon(PackedVector2Array([tip + dir * 18, tip + side, tip - side]), MARK)
	_overlay.draw_string_outline(font, tip - dir * 26 + half_w + Vector2(0, 9), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, 6, Color.BLACK)
	_overlay.draw_string(font, tip - dir * 26 + half_w + Vector2(0, 9), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, MARK)


## 從測速儀的鏡頭拍車尾
func _speed_photo(c: Dictionary, v: Dictionary) -> void:
	var at: Vector2 = c.pos + c.dir * 0.5
	_cam.fov = 26
	_cam.global_position = Vector3(at.x, c.y + (2.9 if c.kind == "fixed" else 1.3), at.y)
	_cam.look_at(v.pos + Vector3.UP * 1.0)
	var p: Vector3 = _ghost.to_global(PLATE[1])
	var mid := _cam.unproject_position(p)
	var half := _cam.unproject_position(p + _cam.global_basis.x * 0.3).x - mid.x
	plate = Rect2(mid - Vector2(half, half * 0.5), Vector2(half * 2, half))


## 車牌：白底黑字
func _add_plate() -> void:
	var at: Vector3 = PLATE[1]
	MeshUtil.box(_ghost, Vector3(0.38, 0.17, 0.02), at, Color(0.95, 0.95, 0.93))
	var text := Label3D.new()
	text.text = PLATE[0]
	text.font = preload("res://fonts/default_font.tres")
	text.font_size = 96
	text.pixel_size = 0.0008
	text.outline_size = 0
	text.modulate = Color(0.05, 0.05, 0.05)
	text.position = at + Vector3(0, 0, 0.012)
	_ghost.add_child(text)


## 行車紀錄器朝車頭方向拍；ahead：離車身中心多遠。NPC 的裝在車頭最前面，各種車都不會拍到自己的車廂
func _dashcam(pos: Vector2, yaw: float, height: float, ahead := 0.6) -> void:
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	_cam.global_position = Vector3(pos.x, height, pos.y) + fwd * ahead
	_cam.look_at(_cam.global_position + fwd * 20.0 + Vector3.DOWN * 1.5)


## 沒有 NPC 的地圖：假想同車道後方一台車的行車紀錄器
func _follow(v: Dictionary) -> void:
	var back := Vector3(sin(v.yaw), 0, cos(v.yaw))
	_cam.global_position = v.pos + back * 9.0 + Vector3.UP * 1.3
	_cam.look_at(v.pos + Vector3(-sin(v.yaw), 0, -cos(v.yaw)) * 10.0 + Vector3.UP * 0.8)


## 從錄下的 NPC 位置 [id, x, z, yaw, y, ...] 找出某台車：[位置, 朝向, 高度, 半車長, 鏡頭高度]
static func _pose_of(npc, id: int) -> Array:
	if npc == null or npc.size() < 3:
		return []
	var p: PackedFloat32Array = npc[2]
	for i in range(0, p.size(), Traffic.POSE):
		if int(p[i]) == id:
			return [Vector2(p[i + 1], p[i + 2]), p[i + 3], p[i + 4], p[i + 5], p[i + 6]]
	return []
