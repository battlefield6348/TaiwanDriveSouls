class_name WheelGauge
extends Control
## 輪胎角度顯示：車子俯視圖，前輪照實際角度轉。鍵盤操作感覺不到方向盤，停車、起步前用來確認輪胎有沒有回正。

const SIZE := Vector2(130, 158)
const BODY := Color("8599ab")
const TIRE := Color("e8eef2")
const TURNED := Color("ffb347")

var _angle := 0.0   # 正值＝往左（弧度）
var _car := true


func _init() -> void:
	custom_minimum_size = SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_angle(angle: float, car: bool) -> void:
	if is_equal_approx(angle, _angle) and car == _car:
		return
	_angle = angle
	_car = car
	queue_redraw()


static func text_of(angle: float) -> String:
	var deg := absf(rad_to_deg(angle))
	if deg < 0.5:
		return "回正"
	return "%s %d°" % ["左" if angle > 0.0 else "右", roundi(deg)]


func _draw() -> void:
	draw_style_box(Hud.panel_style(), Rect2(Vector2.ZERO, SIZE))
	var color := TIRE if text_of(_angle) == "回正" else TURNED
	var c := Vector2(SIZE.x / 2, 64)
	var axle := 32.0   # 前後軸離車中心
	if _car:
		draw_rect(Rect2(c - Vector2(19, 48), Vector2(38, 96)), BODY, false, 2.0)
		draw_line(c + Vector2(-13, -16), c + Vector2(13, -16), BODY, 2.0)   # 擋風玻璃，看得出車頭
	else:
		draw_line(c + Vector2(0, -axle), c + Vector2(0, axle), BODY, 4.0)
	for x: float in ([-23.0, 23.0] if _car else [0.0]):
		_tire(c + Vector2(x, axle), 0.0, TIRE)
		_tire(c + Vector2(x, -axle), -_angle, color)
	draw_string(get_theme_default_font(), Vector2(0, 144), text_of(_angle), HORIZONTAL_ALIGNMENT_CENTER, SIZE.x, 20, color)


func _tire(at: Vector2, turn: float, color: Color) -> void:
	draw_set_transform(at, turn)
	draw_rect(Rect2(-5, -13, 10, 26), color)
	draw_set_transform(Vector2.ZERO)
