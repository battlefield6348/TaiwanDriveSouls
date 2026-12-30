class_name Cockpit
extends Node3D
## 汽車座艙：車頂、柱子、門板、儀表台、方向盤、中控與後照鏡外殼。只讀車輛 snapshot，不影響駕駛與判定。
## 前方為 -z、駕駛座在左。模型由 tools/gen_cockpit.py 產生，方向盤、螢幕、後照鏡是獨立物件，依下面的參數擺放。

## 每種車一組參數，鏡頭位置、視野、方向盤大小可各自調整。
## mirrors：鏡面位置、鏡面大小、鏡面轉向駕駛的角度、取景相機位置、取景朝向（PI＝正後方）、取景視野（度，越小越放大）
const SEDAN := {
	"model": preload("res://assets/vehicles/cockpit/sedan.glb"),
	"eye": Vector3(-0.35, 1.27, 0.25), "fov": 62.0, "pitch": deg_to_rad(2),
	"wheel_pos": Vector3(-0.35, 0.85, -0.3), "wheel_radius": 0.17,
	"mirrors": [
		{"quad": Vector3(-0.99, 1.03, -0.76), "size": Vector2(0.25, 0.155), "turn": 0.45, "cam": Vector3(-1.0, 1.0, -0.9), "yaw": PI - 0.17, "fov": 22.0},
		{"quad": Vector3(0.97, 1.03, -0.76), "size": Vector2(0.25, 0.155), "turn": -0.65, "cam": Vector3(1.0, 1.0, -0.9), "yaw": PI + 0.17, "fov": 22.0},
		{"quad": Vector3(-0.02, 1.45, -0.25), "size": Vector2(0.2, 0.055), "turn": -0.3, "cam": Vector3(0, 1.3, 1.45), "yaw": PI, "fov": 15.0},
	],
}

const PAINT := VehicleVisuals.PAINT
const SKIRT := VehicleVisuals.SKIRT
const LAYER := 2               # 內裝自己一層，車內鏡不必重畫
const LAMP_Y := 0.0285          # 儀表上警示燈那一排的高度
const WHEEL_TILT := -0.42      # 盤面朝向駕駛
const MODEL_WHEEL_R := 0.17    # 模型方向盤的半徑
const MODEL_MIRRORS := {"MirrorL": Vector2(0.2, 0.12), "MirrorR": Vector2(0.2, 0.12), "MirrorIn": Vector2(0.17, 0.045)}   # 模型外殼對應的鏡面大小

static var _mats := {}

var cfg: Dictionary
var _wheel: Node3D
var _screen: Node3D   # 儀表螢幕
var _speed_label: Label3D
var _gear: Label3D
var _score: Label3D
var _lane: Label3D
var _clips: Label3D
var _lamps := {}   # 名稱 -> Label3D


static func build(parent: Node3D, config: Dictionary) -> Cockpit:
	var c := Cockpit.new()
	c.cfg = config
	parent.add_child(c)
	c._outer_shell()
	c._model()
	c._cluster()
	return c


## 車內材質不接收陰影：車頂影子會讓整個車內一片漆黑
static func _mat(color: Color) -> StandardMaterial3D:
	if not _mats.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.disable_receive_shadows = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[color] = m
	return _mats[color]


func _box(p: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	return MeshUtil.box(p, size, pos, color, _mat(color))


## 車頂與車門外板：車身模型窗沿以上切掉了，從後照鏡與車外看得到的部分在這裡補上
func _outer_shell() -> void:
	_box(self, Vector3(1.42, 0.03, 1.18), Vector3(0, 1.59, 0.44), PAINT)
	for sx in [-1, 1]:
		_box(self, Vector3(0.03, 0.37, 2.2), Vector3(sx * 0.9, 0.685, 0.14), PAINT)
		_box(self, Vector3(0.03, 0.19, 2.2), Vector3(sx * 0.9, 0.405, 0.14), SKIRT)
		for z in [-0.12, 0.86]:
			_box(self, Vector3(0.04, 0.03, 0.14), Vector3(sx * 0.91, 0.8, z), SKIRT)   # 門把


## 內裝模型：各物件依車種參數擺放
func _model() -> void:
	var model: Node3D = cfg.model.instantiate()
	add_child(model)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # 車身外殼已經有影子
		mi.layers = LAYER
		for i in mi.mesh.get_surface_count():
			var m: StandardMaterial3D = mi.mesh.surface_get_material(i)
			m.disable_receive_shadows = true   # 車頂影子會讓整個車內一片漆黑
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var tilt := Basis(Vector3.RIGHT, WHEEL_TILT).scaled(Vector3.ONE * (cfg.wheel_radius / MODEL_WHEEL_R))
	model.get_node("Column").transform = Transform3D(tilt, cfg.wheel_pos)
	var pivot := Node3D.new()
	pivot.transform = Transform3D(tilt, cfg.wheel_pos)
	add_child(pivot)
	_wheel = model.get_node("Wheel")
	_wheel.reparent(pivot, false)
	_screen = model.get_node("ClusterScreen")
	_screen.transform = Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(cfg.wheel_pos.x, 0.918, -0.615))
	model.get_node("CenterScreen").transform = Transform3D(Basis.from_euler(Vector3(-0.12, -0.18, 0)), Vector3(0.05, 0.925, -0.545))
	var names := MODEL_MIRRORS.keys()
	for i in 3:
		var m: Dictionary = cfg.mirrors[i]
		var basis := Basis(Vector3.UP, m.turn)
		var ratio: Vector2 = m.size / MODEL_MIRRORS[names[i]]
		model.get_node(names[i]).transform = Transform3D(basis * Basis.from_scale(Vector3(ratio.x, ratio.y, 1)), m.quad - basis.z * 0.0015)


## 儀表：從方向盤上緣內側看得到的範圍是面板中間偏上，字都排在那裡
func _cluster() -> void:
	var green := Color(0.2, 1, 0.3)
	var red := Color(1, 0.35, 0.3)
	var amber := Color(1, 0.75, 0.25)
	for ind in [["turn_l", "◀", green], ["turn_r", "▶", green], ["high", "遠光", Color(0.4, 0.7, 1)], ["fog", "前霧", green], ["fog_rear", "後霧", amber],
			["belt", "安全帶", red], ["park", "手煞車", red], ["engine", "未發動", red], ["door", "車門", red], ["trunk", "後車廂", amber]]:
		_lamps[ind[0]] = _text(_screen, ind[1], 30, Vector3(0, LAMP_Y, 0.002), ind[2])
	_lamps.turn_l.position.x = -0.13
	_lamps.turn_r.position.x = 0.13
	_speed_label = _text(_screen, "0", 58, Vector3(-0.012, 0.0, 0.002), Color(0.9, 0.95, 1))
	_text(_screen, "km/h", 22, Vector3(0.048, -0.006, 0.002), Color(0.6, 0.65, 0.7))
	_score = _text(_screen, "", 28, Vector3(-0.12, 0.006, 0.002), Color(0.9, 0.95, 1))
	_clips = _text(_screen, "", 28, Vector3(-0.12, -0.016, 0.002), amber)
	_lane = _text(_screen, "", 28, Vector3(0.12, 0.006, 0.002), Color(0.45, 0.9, 0.8))
	_gear = _text(_screen, "倒車", 28, Vector3(0.12, -0.016, 0.002), amber)


func _text(p: Node3D, text: String, size: int, pos: Vector3, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.0006
	l.position = pos
	l.modulate = color
	l.outline_size = 0
	p.add_child(l)
	return l


func apply(snap: Dictionary) -> void:
	var blink := fmod(snap.t, VehicleControls.BLINK_PERIOD) < VehicleControls.BLINK_PERIOD / 2
	for state in [
		["turn_l", blink and (snap.hazard or snap.turn == -1)], ["turn_r", blink and (snap.hazard or snap.turn == 1)],
		["high", snap.high], ["fog", snap.fog_front], ["fog_rear", snap.fog_rear], ["belt", snap.engine and not snap.belt],
		["park", snap.parked], ["engine", not snap.engine], ["door", snap.door], ["trunk", snap.trunk],
	]:
		_lamps[state[0]].visible = state[1]
	# 亮著的警示燈由中間往兩側排開
	var lit := _lamps.keys().filter(func(k): return not k.begins_with("turn") and _lamps[k].visible)
	for i in lit.size():
		_lamps[lit[i]].position.x = (i - (lit.size() - 1) / 2.0) * 0.06
	_wheel.rotation.z = snap.steer * Vehicle.SPECS.car.wheel_turns   # 左轉（steer > 0）從駕駛看是逆時針
	_speed_label.text = "%d" % roundi(absf(snap.speed) * 3.6)
	_gear.visible = snap.speed < -0.05


## 行車電腦：分數、目前車道、行車紀錄器待處理的片段
func show_trip(score: int, lane: Dictionary, clips: int) -> void:
	_score.text = "分數 %d" % score
	_lane.text = {"through": "直行車道", "left_only": "左轉專用"}.get(lane.get("type", ""), "")
	_clips.text = "紀錄器 %d" % clips if clips > 0 else ""
