class_name Drawer
extends Control
## 畫面右側的抽屜提示：違規、檢舉、事故處理等訊息從螢幕邊緣滑出來，過幾秒自己收回去，不擋住前方路況。

const WIDTH := 390.0
const GAP := 10.0
const MOST := 2         # 最多同時幾張，多的先收掉最舊的；再多會蓋到右後照鏡小畫面與觸控的喇叭鍵
const SLIDE := 5.0      # 滑進滑出的速度（每秒幾次）
const BAD := Color("ff8176")
const INFO := Color("74e5ce")

var cards: Array = []   # {key, panel, title, body, left（剩幾秒）, out（0 收起～1 全開）}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## key 相同的提示只更新內容，不會多一張（例如事故處理的倒數）
func push(title: String, body := "", color := INFO, secs := 4.0, key := "") -> void:
	for c in cards:
		if key != "" and c.key == key:
			c.title.text = title
			c.body.text = body
			c.left = secs
			return
	var panel := PanelContainer.new()
	var style := Hud.panel_style()
	style.border_color = color
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size.x = WIDTH
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	var c := {"key": key, "panel": panel, "title": _text(title, 21, Color.WHITE), "body": _text(body, 17, color), "left": secs, "out": 0.0}
	box.add_child(c.title)
	box.add_child(c.body)
	add_child(panel)
	cards.append(c)
	for old in cards.slice(0, maxi(0, cards.size() - MOST)):
		old.left = 0.0


func _text(text: String, px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = WIDTH - 40.0
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	return l


func _process(dt: float) -> void:
	var y := 0.0
	for c in cards.duplicate():
		c.left -= dt
		c.out = move_toward(c.out, 1.0 if c.left > 0.0 else 0.0, SLIDE * dt)
		if c.left <= 0.0 and c.out == 0.0:
			c.panel.queue_free()
			cards.erase(c)
			continue
		c.body.visible = c.body.text != ""
		c.panel.size = c.panel.get_combined_minimum_size()
		c.panel.position = Vector2(-WIDTH * ease(c.out, 0.4), y)
		y += (c.panel.size.y + GAP) * c.out
