class_name ResultScreen
extends CanvasLayer
## 結算畫面：左側違規清單（↑↓ 選擇），右側檢舉人視角重播＋法條與白話說明。全鍵盤操作。

## 測速照片的質感：偏灰、對比高、有雜訊、四角較暗
const PHOTO := """shader_type canvas_item;
void fragment() {
	vec3 c = texture(TEXTURE, UV).rgb;
	c = mix(vec3(dot(c, vec3(0.3, 0.59, 0.11))), c, 0.35);
	c = (c - 0.5) * 1.15 + 0.47;
	c += fract(sin(dot(floor(UV * 700.0), vec2(12.9898, 78.233))) * 43758.5) * 0.08 - 0.04;
	COLOR = vec4(c * (1.0 - 0.45 * dot(UV - 0.5, UV - 0.5)), 1.0);
}"""

var _world: Node3D
var _signals: SignalSystem
var _rules: Dictionary
var _violations: Array
var _reports: Array = []   # 玩家用行車紀錄器檢舉的
var _drive_time := 0.0
var _points := 0           # 檢舉加扣的分數
var _video: TextureRect
var _detail: RichTextLabel
var _replay: ReplayView
var _rec: RichTextLabel
var _rec_head := ""
var _map_name: String


func show_result(world: Node3D, signals: SignalSystem, rules: Dictionary, violations: Array, map_name: String, drive_time := 0.0, dashcam: Dashcam = null) -> void:
	_drive_time = drive_time
	if dashcam:
		_reports = dashcam.reports
		_points = dashcam.points()
	_map_name = map_name
	_world = world
	_signals = signals
	_rules = rules
	_violations = violations
	var bg := ColorRect.new()
	bg.color = Color("081724f5")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 30
	root.offset_top = 30
	root.offset_right = -30
	root.offset_bottom = -30
	root.add_theme_constant_override("separation", 24)
	add_child(root)

	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 420
	root.add_child(left)
	left.add_child(_text("[color=#74e5ce][b]駕駛結算[/b][/color]", 34))
	left.add_child(_text(_summary(), 20))
	var scroll := ScrollContainer.new()   # 違規很多時清單可捲動，會跟著 ↑↓ 選到的那筆
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	left.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var buttons: Array[Button] = []
	for i in violations.size():
		var v: Dictionary = violations[i]
		var b := Button.new()
		b.text = "%d. %s（第 %.0f 秒）%s" % [i + 1, rules[v.id].name, v.t, "　無人舉發" if v.get("unreported", false) else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 20)
		b.focus_entered.connect(_select.bind(i))
		list.add_child(b)
		buttons.append(b)
	for i in _reports.size():
		var v: Dictionary = _reports[i]
		var b := Button.new()
		b.text = "檢舉%s：%s" % [v.name, "成立 +%d" % Dashcam.POINTS if Dashcam.upheld(v, rules) else "駁回 -%d" % Dashcam.POINTS]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 20)
		b.focus_entered.connect(_select.bind(violations.size() + i))
		list.add_child(b)
		buttons.append(b)
	left.add_child(_text("[color=#afc3d1]點選或 ↑↓、滾輪瀏覽違規　R 重新開始[/color]", 18))
	var again := Button.new()   # 手機沒有鍵盤，要有按得到的重新開始
	again.text = "重新開始"
	again.custom_minimum_size.y = 64
	again.add_theme_font_size_override("font_size", 24)
	again.focus_mode = Control.FOCUS_NONE   # 不搶違規清單的 ↑↓ 選取
	again.pressed.connect(func(): _world.restart())
	left.add_child(again)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(right)
	_video = TextureRect.new()
	_video.custom_minimum_size = Vector2(960, 540)
	_video.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_video.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_video.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN   # 照片的資料列與特寫貼著畫面邊緣
	right.add_child(_video)
	_detail = _text("", 20)
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_detail)

	if buttons.is_empty():
		_video.hide()
		_detail.text = "[font_size=36][color=#74e5ce]全程守法！[/color][/font_size]\n這趟沒有任何違規紀錄。"
	else:
		buttons[0].grab_focus()


func _summary() -> String:
	var fines := 0
	var free := 0
	for v in _violations:
		if v.get("unreported", false):   # 沒有人能開單，不罰錢
			free += 1
		else:
			fines += int(_rules[v.id].fine.get("car", 0))
	return "分數 [b]%d[/b]（行進 %d 分 %02d 秒，檢舉 %+d）\n違規 %d 筆%s　罰鍰合計 [b]%d 元[/b]\n記點 0 點（只有警察當場舉發才記點）\n評等：[b]%s[/b]" % [
		int(_drive_time) + _points, int(_drive_time) / 60, int(_drive_time) % 60, _points,
		_violations.size(), "（%d 筆無人舉發）" % free if free > 0 else "", fines, _grade(fines, _violations.any(func(v): return v.id in load("res://scripts/main.gd").CRASHES), free > 0)]


static func _grade(fines: int, crashed := false, got_away := false) -> String:
	if crashed:
		return "F 肇事"
	if fines == 0:
		return "A 沒被抓到" if got_away else "S 模範駕駛"
	if fines <= 1200:
		return "A"
	if fines <= 3000:
		return "B"
	if fines <= 6000:
		return "C"
	return "D 罰單收集者"


func _select(i: int) -> void:
	var v: Dictionary = (_violations + _reports)[i]
	var r: Dictionary = _rules[v.id]
	if _replay:
		_replay.free()   # 馬上釋放，不然它收尾時會把下一段重播借來的畫面還回去
	_replay = ReplayView.new()
	add_child(_replay)
	_replay.setup(_world, v, _signals)
	_video.texture = _replay.get_texture()
	for c in _video.get_children():
		c.queue_free()
	_video.material = null
	if v.has("cam"):
		_show_photo(v, r)
		return
	var rec := _text("", 18)
	_rec = rec
	_rec_head = "[color=red]● REC[/color]  %s  第 %.1f 秒" % [_map_name, v.t]
	rec.position = Vector2(14, 10)
	rec.add_theme_color_override("default_color", Color.WHITE)
	rec.add_theme_constant_override("outline_size", 6)
	rec.add_theme_color_override("font_outline_color", Color.BLACK)
	rec.size.x = 600
	_video.add_child(rec)
	if v.has("report"):
		_detail.text = "[b]你檢舉%s：%s[/b]\n%s\n\n影片裡的違規：%s\n%s\n%s" % [v.name, _rules[v.report].name, _verdict(v),
			"、".join(v.ids.map(func(id): return _rules[id].name)), r.law, r.explain]
		return
	var note := "" if r.get("verified", true) else "\n[color=orange]※ 法條對應為推定，尚待查證[/color]"
	var crash: bool = v.id in load("res://scripts/main.gd").CRASHES or v.id == "hit_and_run"
	var source: String = v.witness.label
	if v.get("unreported", false):
		source = "無人舉發。這項民眾不可檢舉，只有警察當場舉發或科技執法能開單；這次沒被抓到，不罰錢"
	elif crash:
		source = "事故由警方處理（重播：%s）" % source
	else:
		source += "（民眾可檢舉）" if r.reportable else "（民眾不可檢舉）"
	_detail.text = "[b]%s[/b]\n%s\n\n%s\n\n罰鍰 %d 元　若被警察當場舉發記 %d 點\n舉發來源：%s%s" % [
		r.name, r.law, r.explain, int(r.fine.get("car", 0)), int(r.points), source, note]


func _verdict(v: Dictionary) -> String:
	if Dashcam.upheld(v, _rules):
		return "[color=#74e5ce]成立，加 %d 分[/color]" % Dashcam.POINTS
	return "[color=#ff8176]駁回，扣 %d 分[/color]：%s" % [Dashcam.POINTS,
		"這項違規民眾不可檢舉" if v.report in v.ids else "影片看不出這項違規"]


## 測速照片：逕行舉發通知單上的採證照片，上緣資料列、右下角車牌特寫
func _show_photo(v: Dictionary, r: Dictionary) -> void:
	var c: Dictionary = v.cam
	var d: Dictionary = v.date
	var date := "%d/%02d/%02d" % [d.year - 1911, d.month, d.day]
	var time := "%02d:%02d:%02d" % [d.hour, d.minute, d.second]
	var way: String = ["東", "南", "西", "北"][posmod(roundi(c.dir.angle() / (PI / 2)), 4)]
	var place := "%s（往%s）" % [c.road if c.road != "" else _map_name, way]
	var device := "固定式測速照相" if c.kind == "fixed" else "警察測速儀"
	var shader := Shader.new()
	shader.code = PHOTO   # 要先寫好再指定給材質，反過來不會生效
	_video.material = ShaderMaterial.new()
	_video.material.shader = shader
	var bar := ColorRect.new()
	bar.color = Color.BLACK
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 58
	_video.add_child(bar)
	var info := _text("日期 %s　時間 %s　地點 %s\n速限 %d km/h　[color=#ffe14a]車速 %d km/h[/color]　車尾　%s" % [date, time, place, v.limit, v.kmh, device], 18)
	info.position = Vector2(12, 3)
	info.size.x = 930
	bar.add_child(info)
	var close := Control.new()   # 車牌特寫：放大同一張照片
	close.clip_contents = true
	close.size = Vector2(240, 120)
	close.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 10)
	_video.add_child(close)
	var zoom := TextureRect.new()
	zoom.texture = _video.texture
	zoom.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	zoom.material = _video.material
	var k: float = close.size.x / maxf(_replay.plate.size.x, 1.0)
	zoom.size = Vector2(_replay.size) * k
	zoom.position = -_replay.plate.position * k
	close.add_child(zoom)
	var frame := ReferenceRect.new()
	frame.editor_only = false
	frame.border_color = Color.WHITE
	frame.border_width = 3
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	close.add_child(frame)
	_detail.text = "[b]違反道路交通管理事件通知單（逕行舉發）[/b]\n車號 %s　%s %s　%s\n違規事實　限速 %d 公里，經測速時速 %d 公里，超速 %d 公里（%s）\n%s\n\n%s\n\n罰鍰 %d 元　不記點（警察當場攔停才記 %d 點）\n舉發來源：%s（民眾不可檢舉）" % [
		ReplayView.PLATE[0], date, time, place, v.limit, v.kmh, v.kmh - v.limit, r.name, r.law, r.explain, int(r.fine.get("car", 0)), int(r.points), device]


## 重播換視角時（自己／對方的行車紀錄器）更新畫面上的標示
func _process(_delta: float) -> void:
	if is_instance_valid(_replay) and is_instance_valid(_rec):
		_rec.text = "%s\n%s" % [_rec_head, _replay.label]


func _text(t: String, px: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = t
	r.add_theme_font_size_override("normal_font_size", px)
	r.add_theme_font_size_override("bold_font_size", px + 2)
	return r


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_R and not e.ctrl_pressed:
		_world.restart()
