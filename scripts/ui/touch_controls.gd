class_name TouchControls
extends CanvasLayer
## 手機、平板的觸控鍵。觸控鍵送出跟鍵盤一樣的按鍵事件，車子、HUD 與規則判定不必分兩套。
## 可以多指同時按（一手轉向、一手油門）；手指在轉向或油門煞車上滑到相鄰的鍵會直接換過去。
## 在畫面空白處滑動＝轉頭看（同滑鼠）。按了實體鍵盤就收起觸控鍵，再碰螢幕又會出現。

static var active := false   # 觸控模式：開局時有觸控螢幕就開，之後依最後用的是鍵盤還是螢幕切換
static var detected := false   # 只在第一次載入時判斷，換地圖重載場景後沿用玩家最後的選擇

const DEVICE := 77   # 自己送出的按鍵事件標這個裝置編號，才分得出不是實體鍵盤
const LOOK_SENS := 1.0   # 滑動轉頭的快慢（相對滑鼠）：手指橫滑約四分之一個畫面轉 90°
const FILL := Color("091d30b0")
const FILL_ON := Color("10766ee0")
const EDGE := Color("74e5ce")
const TEXT := Color.WHITE

## 觸控鍵：key 按鍵、label 文字、rect 依畫面角落換算（見 _rect_of）、hold 按住才有作用、group 同組可滑動切換
## corner：0 左下、1 右下、2 右上；rect 是離那個角的距離與大小
const BUTTONS := [
	{"key": KEY_A, "label": "◀", "corner": 0, "rect": Rect2(30, 30, 200, 200), "hold": true, "group": "steer", "big": true},
	{"key": KEY_D, "label": "▶", "corner": 0, "rect": Rect2(250, 30, 200, 200), "hold": true, "group": "steer", "big": true},
	{"key": KEY_Q, "label": "◀ 燈", "corner": 0, "rect": Rect2(30, 250, 135, 80)},
	{"key": KEY_X, "label": "雙黃燈", "corner": 0, "rect": Rect2(172, 250, 136, 80)},
	{"key": KEY_E, "label": "燈 ▶", "corner": 0, "rect": Rect2(315, 250, 135, 80)},
	{"key": KEY_W, "label": "油門", "corner": 1, "rect": Rect2(30, 30, 200, 300), "hold": true, "group": "pedal", "big": true},
	{"key": KEY_S, "label": "煞車", "corner": 1, "rect": Rect2(250, 30, 200, 200), "hold": true, "group": "pedal", "big": true},
	{"key": KEY_H, "label": "喇叭", "corner": 1, "rect": Rect2(30, 350, 200, 80), "hold": true},
	{"key": KEY_K, "label": "遠光", "corner": 1, "rect": Rect2(250, 250, 200, 80), "hold": true},
	{"key": KEY_ENTER, "label": "結算", "corner": 2, "rect": Rect2(20, 20, 120, 76)},
	{"key": KEY_M, "label": "地圖", "corner": 2, "rect": Rect2(150, 20, 120, 76)},
	{"key": KEY_L, "label": "報警", "corner": 2, "rect": Rect2(280, 20, 120, 76)},
	{"key": KEY_SPACE, "label": "手煞車", "corner": 2, "rect": Rect2(410, 20, 120, 76)},
	{"key": KEY_I, "label": "發動", "corner": 2, "rect": Rect2(540, 20, 120, 76)},
	{"key": KEY_V, "label": "紀錄器", "corner": 2, "rect": Rect2(670, 106, 120, 76)},
	{"key": KEY_B, "label": "安全帶", "corner": 2, "rect": Rect2(670, 20, 120, 76)},
]

var look := Callable()   # func(relative: Vector2)：滑動轉頭
var map_open := Callable()   # func() -> bool：全圖打開時，不在觸控鍵上的手指留給地圖
var lit := Callable()    # func(key) -> bool：觸控鍵要不要亮（例如手煞車拉著、方向燈閃）
var _fingers := {}       # 手指編號 -> 按著的觸控鍵索引；-1 表示在轉頭
var _pad := Control.new()


## 開局判斷要不要用觸控：有觸控螢幕，或網址加 ?touch=1（桌機測試用）
static func detect() -> void:
	if detected:
		return
	detected = true
	active = DisplayServer.is_touchscreen_available()
	if OS.has_feature("web") and str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('touch') || ''")) == "1":
		active = true


func _ready() -> void:
	layer = 5
	_pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad.draw.connect(_draw_pad)
	add_child(_pad)
	visible = active


func _exit_tree() -> void:
	release_all()


## 切到別的 App、來電或瀏覽器切走時收不到放開手指的事件，先全部放開，油門才不會卡住
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		release_all()
		_pad.queue_redraw()


## 依角落把觸控鍵位置換成畫面座標
func _rect_of(b: Dictionary) -> Rect2:
	var view := _pad.size
	var r: Rect2 = b.rect
	match int(b.corner):
		0: return Rect2(r.position.x, view.y - r.position.y - r.size.y, r.size.x, r.size.y)
		1: return Rect2(view.x - r.position.x - r.size.x, view.y - r.position.y - r.size.y, r.size.x, r.size.y)
		_: return Rect2(view.x - r.position.x - r.size.x, r.position.y, r.size.x, r.size.y)


func button_at(p: Vector2, group := "") -> int:
	for i in BUTTONS.size():
		if (group == "" or BUTTONS[i].get("group", "") == group) and _rect_of(BUTTONS[i]).grow(6).has_point(p):
			return i
	return -1


func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.device != DEVICE:   # 實體鍵盤
		if active:
			_set_active(false)
		return
	if e is InputEventScreenTouch:
		if not active:
			_set_active(true)
		if e.pressed:
			var i := button_at(e.position)
			if i < 0 and map_open.is_valid() and map_open.call():
				return
			_fingers[e.index] = i
			if i >= 0:
				_press(i)
		elif _fingers.has(e.index):
			var i: int = _fingers[e.index]
			_fingers.erase(e.index)
			if i >= 0:
				_release(i)
		else:
			return
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and _fingers.has(e.index):
		var i: int = _fingers[e.index]
		if i < 0:
			if look.is_valid():
				look.call(e.relative * LOOK_SENS)
		elif BUTTONS[i].has("group"):   # 轉向、油門煞車：滑到同組另一顆就換過去
			var j := button_at(e.position, BUTTONS[i].group)
			if j >= 0 and j != i:
				_fingers[e.index] = j   # 先換掉，_release 才知道已經沒有手指按著舊的那顆
				_release(i)
				_press(j)
		get_viewport().set_input_as_handled()


func _set_active(on: bool) -> void:
	active = on
	visible = on
	if on:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		release_all()


func _press(i: int) -> void:
	var b: Dictionary = BUTTONS[i]
	_send(b.key, true)
	if not b.get("hold", false):   # 切換類的鍵按一下就放開
		_send(b.key, false)
	_pad.queue_redraw()


func _release(i: int) -> void:
	if BUTTONS[i].get("hold", false) and not _fingers.values().has(i):
		_send(BUTTONS[i].key, false)
	_pad.queue_redraw()


## 放開所有按著的鍵（切回鍵盤、結算時），免得油門卡住
func release_all() -> void:
	for i in _fingers.values():
		if i >= 0 and BUTTONS[i].get("hold", false):
			_send(BUTTONS[i].key, false)
	_fingers.clear()


func _send(k: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.device = DEVICE
	e.keycode = k
	e.physical_keycode = k
	e.pressed = pressed
	Input.parse_input_event(e)


func _process(_dt: float) -> void:
	if visible and lit.is_valid():
		_pad.queue_redraw()   # 指示燈會閃，每幀重畫；只有十幾個方塊


func _draw_pad() -> void:
	var font := _pad.get_theme_default_font()
	var held: Array = _fingers.values()
	for i in BUTTONS.size():
		var b: Dictionary = BUTTONS[i]
		var r := _rect_of(b)
		var on: bool = held.has(i) or (lit.is_valid() and lit.call(b.key))
		var style := StyleBoxFlat.new()
		style.bg_color = FILL_ON if on else FILL
		style.border_color = EDGE
		style.set_border_width_all(3 if b.get("big", false) else 2)
		style.set_corner_radius_all(18)
		_pad.draw_style_box(style, r)
		var px := 54 if b.label in ["◀", "▶"] else (38 if b.get("big", false) else 26)
		var y := r.position.y + r.size.y / 2 + px * 0.36
		_pad.draw_string_outline(font, Vector2(r.position.x, y), b.label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, px, 5, Color.BLACK)
		_pad.draw_string(font, Vector2(r.position.x, y), b.label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, px, TEXT)
