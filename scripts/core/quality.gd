class_name Quality
extends Node
## 自動畫質：幀數連續幾秒跟不上就降一級，讓內建顯示的電腦也順；只降不升，避免畫面忽好忽壞，重新開始時從最高級重來。

const TARGET := 45.0     # 低於這個幀數算跟不上
const VERY_LOW := 25.0   # 低於這個幀數一次降兩級
const SUN := 0.6           # 太陽亮度；相容渲染器較亮，預設 1.0 會讓淺色地面過曝
const SUN_FLAT := 1.2      # 沒有陰影的光疊加方式不同會偏暗，實測要加倍才跟有陰影時一樣亮
const PATIENCE := 3      # 連續幾秒跟不上才降
## 先減車流、後照鏡與視距，最後才降解析度：卡多半是處理器忙不過來，降解析度只會變糊
## scale：3D 解析度比例（介面文字不受影響）；gap：每幾幀更新一面後照鏡；view：看得多遠（公尺）；density：車流與行人比例
const LEVELS := [
	{"scale": 1.0, "shadow": true, "gap": 1, "view": 500.0, "density": 1.0},
	{"scale": 1.0, "shadow": true, "gap": 2, "view": 400.0, "density": 0.75},
	{"scale": 0.9, "shadow": false, "gap": 2, "view": 300.0, "density": 0.55},
	{"scale": 0.7, "shadow": false, "gap": 3, "view": 200.0, "density": 0.4},
]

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


static func next_level(from: int, fps: float) -> int:
	return mini(from + (2 if fps < VERY_LOW else 1), LEVELS.size() - 1)


func apply(to: int) -> void:
	level = to
	var q: Dictionary = LEVELS[level]
	get_viewport().scaling_3d_scale = q.scale
	sun.shadow_enabled = q.shadow
	sun.light_energy = SUN if q.shadow else SUN_FLAT
	env.fog_depth_end = q.view
	env.fog_depth_begin = q.view * 0.2
	main.vehicle.cam.far = q.view * 1.3   # 霧全白之後就不必畫；多留一些給天際線
	main.vehicle.mirror_gap = q.gap
	if main.traffic:
		main.traffic.density = q.density
		main.crowd.density = q.density
