class_name Hud
extends CanvasLayer
## 儀表與指示燈。F1 顯示完整按鍵說明。

const HELP := """[b]按鍵[/b]（滑鼠：轉頭看）
W 油門　S 煞車（停住後放開再按住＝倒車）　A/D 轉向
I 發動/熄火　空白鍵 手煞車
Q/E 左/右方向燈　X 雙黃燈
K 按住＝閃遠光；連按兩下＝固定/解除遠光
F/G 前/後霧燈　H 喇叭　T 雨刷
B 安全帶　O 車門　P 後車廂　L 事故現場停妥報警　V 停妥後看行車紀錄器
M 全圖/小地圖　F3 顯示幀率　Enter 停妥後結束測試並結算　Esc 釋放/鎖定滑鼠"""

var _label: RichTextLabel
var _help: RichTextLabel
var _hint: Label
var _started := false   # 車子第一次開動後就不再顯示開場提示
var _map: MiniMap
var _fps: Label
var _wheels := WheelGauge.new()
var score := 0
var clips := 0     # 行車紀錄器裡還沒處理的片段
var _toast := ""
var _toast_until := 0
var quality := 0   # 自動畫質目前降了幾級
var _mirror: TextureRect   # 右後照鏡在畫面外時的小畫面
var _touch := false   # 目前是觸控版面：觸控鍵佔了左下、右下與右上，儀表改放左上


static func panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("091d30eb")
	style.border_color = Color("74e5ce")
	style.border_width_left = 5
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 18
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style


func _ready() -> void:
	_label = _rich(Vector2(20, -176), Vector2(520, 158))   # 不蓋住儀表與方向盤
	_label.anchor_top = 1.0
	_label.anchor_bottom = 1.0
	_help = _rich(Vector2(20, 20), Vector2(850, 310))
	_help.text = HELP
	_help.visible = false
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 30)
	_hint.add_theme_constant_override("outline_size", 8)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_theme_color_override("font_color", Color(1, 0.9, 0.4))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = 60
	add_child(_hint)
	_fps = Label.new()
	_fps.add_theme_font_size_override("font_size", 18)
	_fps.add_theme_constant_override("outline_size", 6)
	_fps.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_fps.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fps.offset_right = -12
	_fps.offset_top = 8
	_fps.visible = false
	add_child(_fps)
	_wheels.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_KEEP_SIZE)
	_wheels.offset_right = -MiniMap.MINI_SIZE - 24
	_wheels.offset_left = _wheels.offset_right - WheelGauge.SIZE.x
	_wheels.offset_bottom = -18
	_wheels.offset_top = -18 - WheelGauge.SIZE.y
	add_child(_wheels)
	_mirror = TextureRect.new()
	_mirror.flip_h = true
	_mirror.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mirror.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_mirror.offset_right = -12
	_mirror.offset_left = -282
	_mirror.offset_bottom = -MiniMap.MINI_SIZE - 24
	_mirror.offset_top = _mirror.offset_bottom - 167   # 與鏡面同比例
	_mirror.visible = false
	var border := ReferenceRect.new()
	border.set_anchors_preset(Control.PRESET_FULL_RECT)
	border.border_color = Color(0.05, 0.05, 0.06)
	border.border_width = 5
	border.editor_only = false
	_mirror.add_child(border)
	add_child(_mirror)


## 觸控版面：狀態列、輪胎角度、小地圖移到左上，右後照鏡小畫面移到右上觸控鍵列下方；鍵盤版面照原樣
func _layout(touch: bool) -> void:
	_touch = touch
	_label.anchor_top = 0.0 if touch else 1.0
	_label.anchor_bottom = _label.anchor_top
	_label.offset_top = 20.0 if touch else -176.0
	_label.offset_bottom = _label.offset_top + 158.0
	_hint.offset_top = 210.0 if touch else 60.0
	if touch:
		_wheels.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_wheels.offset_left = 556.0
		_wheels.offset_top = 20.0
		_mirror.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_mirror.offset_top = 116.0
	else:
		_wheels.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		_wheels.offset_left = -MiniMap.MINI_SIZE - 24 - WheelGauge.SIZE.x
		_wheels.offset_top = -18 - WheelGauge.SIZE.y
		_mirror.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		_mirror.offset_top = -MiniMap.MINI_SIZE - 24 - 167.0
	_wheels.offset_right = _wheels.offset_left + WheelGauge.SIZE.x
	_wheels.offset_bottom = _wheels.offset_top + WheelGauge.SIZE.y
	_mirror.offset_left = -282.0
	_mirror.offset_right = -12.0
	_mirror.offset_bottom = _mirror.offset_top + 167.0
	if _map:
		_map.top_left = touch
		_map.relayout()


func _rich(pos: Vector2, size: Vector2) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.position = pos
	r.size = size
	r.scroll_active = false
	r.add_theme_font_size_override("normal_font_size", 20)
	r.add_theme_font_size_override("bold_font_size", 22)
	r.add_theme_color_override("default_color", Color.WHITE)
	r.add_theme_stylebox_override("normal", panel_style())
	r.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(r)
	return r


func setup_map(roads: Array, decks: Array, vehicle: Node3D, river: Array = [], coast: Array = [], places: Array = []) -> void:
	_map = MiniMap.new()
	add_child(_map)
	_map.setup(roads + decks, vehicle, roads.size(), river, coast, places)


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	if e.physical_keycode == KEY_F1:
		_help.visible = not _help.visible
	elif e.physical_keycode == KEY_F3:
		_fps.visible = not _fps.visible
	elif e.physical_keycode == KEY_M and _map:
		_map.toggle_full()


## 全圖打開時，畫面空白處的手指用來移動地圖
func map_open() -> bool:
	return _map != null and _map.full


## 畫面上方短暫顯示一句話
func toast(text: String) -> void:
	_toast = text
	_toast_until = Time.get_ticks_msec() + 3000


func show_state(v: Vehicle, lane: Dictionary) -> void:
	if TouchControls.active != _touch:
		_layout(TouchControls.active)
	_mirror.texture = v.hidden_right_mirror()
	_mirror.visible = _mirror.texture != null
	_wheels.show_angle(v.steer * v.spec.lock)
	var c := v.controls
	var blink := c.blink_lit(v.clock)
	var parts := []
	parts.append(_ind("◀", "green", c.turn == -1 and blink or c.hazard and blink))
	parts.append(_ind("▶", "green", c.turn == 1 and blink or c.hazard and blink))
	parts.append(_ind("⚠雙黃燈", "orange", c.hazard))
	parts.append(_ind("遠光", "deepskyblue", c.high_beam()))
	parts.append(_ind("前霧", "green", c.fog_front))
	parts.append(_ind("後霧", "orange", c.fog_rear))
	parts.append("[color=white]引擎[/color]" if c.engine_on else "[color=#ff8176]引擎未發動[/color]")
	parts.append(_ind("手煞車", "red", c.parked))
	if c.door_open:
		parts.append("[color=#ff8176]車門開[/color]")
	if c.trunk_open:
		parts.append("[color=yellow]後車廂開[/color]")
	if c.horn:
		parts.append("[color=yellow]叭！[/color]")
	if Time.get_ticks_msec() < _toast_until:
		_hint.text = _toast
	else:
		_hint.text = "" if _started or _help.visible else _next_step(v)
	if _fps.visible:
		_fps.text = "FPS %d　畫質 %d/%d　繪製 %d　三角形 %dk" % [Engine.get_frames_per_second(), Quality.LEVELS.size() - quality, Quality.LEVELS.size(),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000]
	var lane_txt: String = {"through": "直行車道", "left_only": "左轉專用道"}.get(lane.get("type", ""), "—")
	var direction := "[color=#ffcc70]倒車[/color]" if v.speed < -0.05 else ""
	var display := "[font_size=30][b]%d[/b][/font_size] km/h　分數 [b]%d[/b]　%s　[color=#74e5ce]%s[/color]\n%s\n[color=#afc3d1]%s[/color]" % [
		roundi(absf(v.speed) * 3.6), score, direction, lane_txt, "  ".join(parts),
		"停妥後按「結算」　空白處滑動轉頭看" if _touch else "F1 按鍵說明　Enter 停妥後結算"]
	if clips > 0:
		display += "\n[color=#ffcc70]行車紀錄器有 %d 段，停妥後按%s查看[/color]" % [clips, "「紀錄器」" if _touch else " V "]
	if _label.text != display:
		_label.text = display


## 開場提示：依序帶玩家完成上路前的動作，只顯示下一步
func _next_step(v: Vehicle) -> String:
	var c := v.controls
	if c.door_open:
		return "按 O 關上車門"
	if not c.engine_on:
		return "按「發動」發動引擎" if _touch else "按 I 發動引擎"
	if c.parked:
		return "按「手煞車」放下手煞車" if _touch else "按 空白鍵 放下手煞車"
	if v.stopped():
		return "按住「油門」前進" if _touch else "按 W 前進（F1 看全部按鍵）"
	_started = true
	return ""


func _ind(text: String, color: String, on: bool) -> String:
	return "[color=%s]%s[/color]" % [color if on else "#8599ab", text]
