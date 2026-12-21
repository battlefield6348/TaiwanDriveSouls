class_name VehicleControls
## 車輛的開關狀態（燈、引擎、安全帶…）。純邏輯、不碰輸入裝置，方便測試。

const DOUBLE_TAP := 0.3                  # 遠光燈連按兩下的判定間隔（秒）
const AUTO_CANCEL_TURN := deg_to_rad(30) # 往方向燈方向累積轉過此角度後回正 → 方向燈自動熄滅
const BLINK_PERIOD := 0.7

var engine_on := false
var parked := true          # 汽車：手煞車；機車：腳架
var turn := 0               # -1 左、0 無、1 右
var turn_age := 0.0         # 方向燈已持續亮幾秒
var hazard := false
var fog_front := false
var fog_rear := false
var horn := false
var wiper := false
var belt := false           # 汽車：安全帶；機車：安全帽
var door_open := false
var trunk_open := false
var high_latched := false
var high_held := false
var _last_k := -INF
var _turned := 0.0


func high_beam() -> bool:
	return high_latched or high_held


## 遠光燈 K：按住＝閃燈；0.3 秒內連按兩下＝固定／解除；固定時單按無作用
func press_high(t: float) -> void:
	if t - _last_k <= DOUBLE_TAP:
		high_latched = not high_latched
		_last_k = -INF
	else:
		_last_k = t
	high_held = not high_latched


func release_high() -> void:
	high_held = false


## 方向燈：同方向再按一次關閉，反方向直接切換
func toggle_turn(dir: int) -> void:
	turn = 0 if turn == dir else dir
	turn_age = 0.0
	_turned = 0.0


## yaw_delta：本幀車頭轉角（正＝左轉）；steer：方向輸入（正＝左）
func update(dt: float, yaw_delta: float, steer: float) -> void:
	if turn == 0:
		return
	turn_age += dt
	_turned = maxf(0.0, _turned + yaw_delta * -turn)  # 左燈(-1)時左轉為正
	if _turned >= AUTO_CANCEL_TURN and is_zero_approx(steer):
		turn = 0
		turn_age = 0.0
		_turned = 0.0


func blink_lit(t: float) -> bool:
	return fmod(t, BLINK_PERIOD) < BLINK_PERIOD / 2
