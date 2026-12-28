class_name Quality
extends Node
## 自動畫質：幀數連續幾秒跟不上就降一級，讓內建顯示的電腦也順；只降不升，避免畫面忽好忽壞，重新開始時從最高級重來。

const TARGET := 45.0     # 低於這個幀數算跟不上
const VERY_LOW := 25.0   # 低於這個幀數一次降兩級
const SUN := 0.6           # 太陽亮度；相容渲染器較亮，預設 1.0 會讓淺色地面過曝
const SUN_FLAT := 1.2      # 沒有陰影的光疊加方式不同會偏暗，實測要加倍才跟有陰影時一樣亮
const PATIENCE := 3      # 連續幾秒跟不上才降
## 先少畫後照鏡、減車流與視距，最後才關陰影、降解析度：卡多半是處理器忙不過來，降解析度只會變糊
## scale：3D 解析度比例（介面文字不受影響）；mirrors：每幀重畫幾面後照鏡；view：看得多遠（公尺）；density：車流與行人比例；
## npc：車流與行人每幾個物理步走一次（2＝每秒 30 次，這一級的裝置本來就只有 30 幀上下，看不出差別）
const LEVELS := [
	{"scale": 1.0, "shadow": true, "mirrors": 2.0, "view": 500.0, "density": 1.0, "npc": 1},
	{"scale": 1.0, "shadow": true, "mirrors": 1.0, "view": 450.0, "density": 0.85, "npc": 1},
	{"scale": 1.0, "shadow": true, "mirrors": 0.5, "view": 350.0, "density": 0.7, "npc": 2},
	{"scale": 0.85, "shadow": false, "mirrors": 0.5, "view": 300.0, "density": 0.55, "npc": 2},
	{"scale": 0.7, "shadow": false, "mirrors": 0.34, "view": 200.0, "density": 0.4, "npc": 2},
]
## 3D 畫面最多畫這麼多像素（約 1920×1080）：高解析度螢幕（Retina、手機）實際像素是 1600×900 的 2～4 倍，
## 全畫會讓顯示卡吃不消；多出來的用放大補，介面文字仍是原生解析度
const PIXEL_BUDGET := 1920.0 * 1080.0

var level := 0
var main: Node3D
var sun: DirectionalLight3D
var env: Environment
var _sec := 0.0
var _frames := 0
var _low := -2   # 剛上路的頭兩秒在編譯著色器，不列入


func _process(delta: float) -> void:
	_sec += delta
	_frames += 1
	if _sec < 1.0:
		return
	var fps := _frames / _sec
	_sec = 0.0
	_frames = 0
	_low = _low + 1 if fps < TARGET or _low < 0 else 0
	if _low >= PATIENCE and level < LEVELS.size() - 1:
		_low = 0
		apply(next_level(level, fps))


## 視窗 size（實際像素）要把 3D 解析度縮成幾倍才不超過 PIXEL_BUDGET
static func budget_scale(size: Vector2i) -> float:
	return minf(1.0, sqrt(PIXEL_BUDGET / maxf(1.0, size.x * size.y)))


func _ready() -> void:
	get_viewport().size_changed.connect(_resized)


## 手機轉向、改視窗大小後重算解析度
func _resized() -> void:
	if main.vehicle:
		apply(level)


static func next_level(from: int, fps: float) -> int:
	return mini(from + (2 if fps < VERY_LOW else 1), LEVELS.size() - 1)


func apply(to: int) -> void:
	level = to
	var q: Dictionary = LEVELS[level]
	get_viewport().scaling_3d_scale = q.scale * budget_scale(DisplayServer.window_get_size())
	sun.shadow_enabled = q.shadow
	sun.light_energy = SUN if q.shadow else SUN_FLAT
	env.fog_depth_end = q.view
	env.fog_depth_begin = q.view * 0.2
	main.vehicle.cam.far = q.view * 1.3   # 霧全白之後就不必畫；多留一些給天際線
	main.vehicle.mirror_rate = q.mirrors
	main.npc_every = q.npc
	if main.traffic:
		main.traffic.density = q.density
		main.crowd.density = q.density
