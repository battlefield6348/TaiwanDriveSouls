class_name Hud
extends CanvasLayer
## 儀表與指示燈。F1 顯示完整按鍵說明。

const HELP := """[b]按鍵[/b]（滑鼠：轉頭看）
W 油門　S 煞車（停住後放開再按住＝倒車）　A/D 轉向
I 發動/熄火　空白鍵 手煞車（機車：腳架）
Q/E 左/右方向燈　X 雙黃燈
K 按住＝閃遠光；連按兩下＝固定/解除遠光
F/G 前/後霧燈　H 喇叭　T 雨刷
B 安全帶（機車：安全帽）　O 車門　P 後車廂
Enter 停妥後結束測試並結算　Esc 釋放/鎖定滑鼠"""

var _label: RichTextLabel
var _help: RichTextLabel


func _ready() -> void:
	_label = _rich(Vector2(20, -150), Vector2(900, 140))
	_label.anchor_top = 1.0
	_label.anchor_bottom = 1.0
	_help = _rich(Vector2(20, 20), Vector2(760, 260))
	_help.text = HELP
	_help.visible = false


func _rich(pos: Vector2, size: Vector2) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.position = pos
	r.size = size
	r.scroll_active = false
	r.add_theme_font_size_override("normal_font_size", 20)
	r.add_theme_font_size_override("bold_font_size", 22)
	r.add_theme_color_override("default_color", Color.WHITE)
	r.add_theme_constant_override("outline_size", 6)
	r.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(r)
	return r


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_F1:
		_help.visible = not _help.visible


func show_state(v: Vehicle, lane: Dictionary) -> void:
	var c := v.controls
	var car := v.kind == "car"
	var blink := c.blink_lit(v.clock)
	var parts := []
	parts.append(_ind("◀", "green", c.turn == -1 and blink or c.hazard and blink))
	parts.append(_ind("▶", "green", c.turn == 1 and blink or c.hazard and blink))
	parts.append(_ind("⚠雙黃燈", "orange", c.hazard))
	parts.append(_ind("遠光", "deepskyblue", c.high_beam()))
	if car:
		parts.append(_ind("前霧", "green", c.fog_front))
		parts.append(_ind("後霧", "orange", c.fog_rear))
	parts.append(_ind("引擎", "white", c.engine_on))
	parts.append(_ind("手煞車" if car else "腳架", "red", c.parked))
	if not c.belt:
		parts.append("[color=red]未繫安全帶[/color]" if car else "[color=red]未戴安全帽[/color]")
	if c.door_open:
		parts.append("[color=red]車門開[/color]")
	if c.trunk_open:
		parts.append("[color=yellow]後車廂開[/color]")
	if c.horn:
		parts.append("[color=yellow]叭！[/color]")
	var lane_txt: String = {"through": "直行車道", "left_only": "左轉專用道"}.get(lane.get("type", ""), "—")
	_label.text = "[b]%d km/h[/b]　車道：%s\n%s\n[color=gray]F1 按鍵說明　Enter 停妥後結算（測試模式：所有違規都會記錄）[/color]" % [
		roundi(absf(v.speed) * 3.6), lane_txt, "  ".join(parts)]


func _ind(text: String, color: String, on: bool) -> String:
	return "[color=%s]%s[/color]" % [color if on else "#444444", text]
