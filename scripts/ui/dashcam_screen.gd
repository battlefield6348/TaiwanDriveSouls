class_name DashcamScreen
extends CanvasLayer
## 停車時看行車紀錄器：左側片段清單，右側重播；選違規項目檢舉，或刪除、鎖定。
## 看片時世界照常運作，只是畫面先讓給重播。

signal closed

var _world: Node3D
var _signals: SignalSystem
var _rules: Dictionary
var _cam: Dashcam
var _replay: ReplayView
var _picked := {}
var _list := VBoxContainer.new()
var _video := TextureRect.new()
var _title := Label.new()
var _choices := GridContainer.new()
var _lock: Button
var _delete: Button


func setup(world: Node3D, signals: SignalSystem, rules: Dictionary, cam: Dashcam) -> void:
	_world = world
	_signals = signals
	_rules = rules
	_cam = cam


func _ready() -> void:
	layer = 6   # 蓋過觸控鍵
	var bg := ColorRect.new()
	bg.color = Color("081724")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 30)
	root.add_theme_constant_override("separation", 24)
	add_child(root)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 420
	left.add_theme_constant_override("separation", 12)
	root.add_child(left)
	left.add_child(_label("行車紀錄器", 34, Color("74e5ce")))
	left.add_child(_label("拍到的疑似違規，看完決定要不要檢舉。\n檢舉成立加 %d 分，駁回扣 %d 分，結算時公布。\n有些違規民眾不能檢舉。" % [Dashcam.POINTS, Dashcam.POINTS], 18, Color("afc3d1")))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	left.add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	left.add_child(_button("回到駕駛" if TouchControls.active else "回到駕駛（V）", closed.emit))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	root.add_child(right)
	_video.custom_minimum_size = Vector2(960, 540)
	_video.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_video.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	right.add_child(_video)
	right.add_child(_title)
	_title.add_theme_font_size_override("font_size", 22)
	_choices.columns = 2
	right.add_child(_choices)
	var row := HBoxContainer.new()
	right.add_child(row)
	_delete = _button("刪除，不檢舉", _drop)
	_lock = _button("", _toggle_lock)
	row.add_child(_delete)
	row.add_child(_lock)
	refresh()


## 依目前的片段重畫清單；新片段錄完也會呼叫
func refresh() -> void:
	for b in _list.get_children():
		_list.remove_child(b)
		b.queue_free()
	var ready := _cam.clips.filter(func(c): return c.has("clip"))
	for c in ready:
		var b := _button("%s　第 %.0f 秒%s" % [c.name, c.t, "　［鎖定］" if c.locked else ""], _pick.bind(c))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_list.add_child(b)
	if not ready.any(func(c): return is_same(c, _picked)):
		_pick(ready[0] if not ready.is_empty() else {})


func _pick(c: Dictionary) -> void:
	_picked = c
	if _replay:
		_replay.free()
		_replay = null
	for b in _choices.get_children():
		_choices.remove_child(b)
		b.queue_free()
	var any := not c.is_empty()
	_video.visible = any
	_delete.visible = any
	_lock.visible = any
	if not any:
		_title.text = "沒有要處理的片段。前方有車違規時會自動存下來。"
		return
	_replay = ReplayView.new()
	add_child(_replay)
	_replay.setup(_world, c, _signals)
	_video.texture = _replay.get_texture()
	_title.text = "紅框的%s有沒有違規？要檢舉就選違規項目：" % c.name
	for id in Dashcam.options(c):
		_choices.add_child(_button("檢舉：" + _rules[id].name, _report.bind(id)))
	_lock.text = "解除鎖定" if c.locked else "鎖定保留"


func _report(id: String) -> void:
	_cam.report(_picked, id)
	refresh()


func _drop() -> void:
	_cam.clips.erase(_picked)
	refresh()


func _toggle_lock() -> void:
	_picked.locked = not _picked.locked
	_lock.text = "解除鎖定" if _picked.locked else "鎖定保留"
	refresh()


func _label(t: String, px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	return l


func _button(t: String, then: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(300, 56)   # 手機按得到
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(then)
	return b
