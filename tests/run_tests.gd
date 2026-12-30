extends SceneTree
## 單元測試（不需畫面）：
##   godot --headless --path . --script res://tests/run_tests.gd
## 失敗時以 exit code 1 結束。

var _fail := 0
var _signal := "G"


func check(cond: bool, msg: String) -> void:
	if not cond:
		_fail += 1
		printerr("FAIL: ", msg)


func _initialize() -> void:
	test_geom()
	test_driver_identity()
	test_controls()
	test_steering()
	test_rules()
	test_signals()
	test_levels()
	test_direction_rules()
	test_lane_rules()
	test_turn_rules(BIG_MAP)
	test_yield_pedestrian()
	test_yield_major(BIG_MAP)
	test_cockpit()
	test_curbs(BIG_MAP)
	test_left_bays(BIG_MAP)
	test_mini_map()
	test_map_zoom()
	test_drawer()
	test_quality()
	test_city_map(BIG_MAP)
	test_player_after_junction("res://maps/taiwan.json")
	test_poles("res://maps/taiwan.json")
	test_buses("res://maps/taiwan.json")
	test_areas("res://maps/taiwan.json")
	test_car_paint()
	test_traffic(BIG_MAP)
	test_rear_traffic(BIG_MAP)
	test_npc_signals(BIG_MAP)
	test_filtering(BIG_MAP)
	test_rush_yellow(BIG_MAP)
	test_crash_kind()
	test_slow_lanes(BIG_MAP)
	test_stop_reason(BIG_MAP)
	test_highway(BIG_MAP)
	test_arrow_lamps()
	test_speed_cams()
	test_gas()
	test_wheel_gauge()
	test_alleys()
	test_river()
	test_npc_collision(BIG_MAP)
	test_ram_group(BIG_MAP)
	test_slide_hits(BIG_MAP)
	test_slide_slope(BIG_MAP)
	test_solid(BIG_MAP)
	test_npc_dashcam(BIG_MAP)
	test_dashcam()
	test_public_report()
	test_left_phase(BIG_MAP)
	test_speed_feel()
	test_building_budget(BIG_MAP)
	test_lane_marks(BIG_MAP)
	test_font()
	test_oddity_places(BIG_MAP)
	test_oddity_passing(BIG_MAP)
	test_oddity_touch(BIG_MAP)
	test_quirks(BIG_MAP)
	test_specials(BIG_MAP)
	print("tests done, failures = %d" % _fail)
	quit(1 if _fail > 0 else 0)


func test_driver_identity() -> void:
	var traffic := Traffic.new()
	var driver := {"scooter": false, "bus": false}
	traffic._habits(driver, false)
	var original: Dictionary = driver.duplicate(true)
	traffic._habits(driver, true)
	traffic._habits(driver, false)
	for key in ["dna", "pace", "signals", "rush", "rolls", "runs_red", "headway", "accel"]:
		check(driver[key] == original[key], "進出市區應保留駕駛個性：" + key)
	check(Traffic.following_speed(4.0, 10.0, 15.0, 1.5, false, false) < 10.0, "車距不足應慢於前車")
	check(Traffic.following_speed(0.0, 0.0, 10.0, 1.5, false, false) == 0.0, "前車停住且沒有空間時應停車")
	check(Traffic.following_speed(50.0, 10.0, 10.0, 1.5, false, false) > 10.0, "有足夠車距時可接近前車")
	traffic.free()


func test_geom() -> void:
	var a := Vector2(0, 0)
	var b := Vector2(0, -10)  # 往北
	check(Geom.side(a, b, Vector2(-1, -5)) < 0, "西側應為行進方向左側")
	check(Geom.side(a, b, Vector2(1, -5)) > 0, "東側應為行進方向右側")
	check(Geom.crosses(Vector2(-1, -5), Vector2(1, -5), a, b), "橫越應判定穿越")
	check(not Geom.crosses(Vector2(1, -5), Vector2(2, -5), a, b), "同側不穿越")
	var poly := PackedVector2Array([Vector2(0, 0), Vector2(0, -10), Vector2(5, -20)])
	check(Geom.polyline_crossing(poly, Vector2(-1, -10), Vector2(1, -10)) >= 0, "頂點處穿越至少算一次")
	var hits := 0
	for i in poly.size() - 1:
		if Geom.crosses(Vector2(-1, -10), Vector2(1, -10), poly[i], poly[i + 1]):
			hits += 1
	check(hits == 1, "頂點處穿越不得重複計算（得到 %d）" % hits)
	check(is_equal_approx(Geom.dist_to_polyline(poly, Vector2(3, -5)), 3.0), "點到多段線距離")
	check(Geom.forward_of(0).is_equal_approx(Vector2(0, -1)), "yaw 0 朝北")
	check(Geom.forward_of(PI / 2).is_equal_approx(Vector2(-1, 0)), "yaw +90° 朝西（左轉）")
	var up := Vector2(0, -1)
	var car := Vector2(0.9, 2.25)
	check(Geom.obb_overlap(Vector2.ZERO, up, car, Vector2(1.5, 0), up, car), "並排間距 1.5m 的兩車應重疊")
	check(not Geom.obb_overlap(Vector2.ZERO, up, car, Vector2(2.0, 0), up, car), "並排間距 2m 的兩車不重疊")
	check(Geom.obb_overlap(Vector2.ZERO, up, car, Vector2(0, -2.6), Vector2(1, 0), car), "前方橫向車輛應重疊")


func test_controls() -> void:
	var c := VehicleControls.new()
	# 遠光燈：按住閃燈
	c.press_high(10.0)
	check(c.high_beam(), "按住 K 應亮遠光")
	c.release_high()
	check(not c.high_beam(), "放開 K 應熄滅")
	# 連按兩下固定
	c.press_high(10.2)
	c.release_high()
	check(c.high_latched and c.high_beam(), "0.3 秒內連按兩下應固定遠光")
	# 固定時單按無作用
	c.press_high(12.0)
	c.release_high()
	check(c.high_latched, "固定時單按不應關閉")
	c.press_high(12.2)
	c.release_high()
	check(not c.high_latched and not c.high_beam(), "固定時連按兩下應關閉")
	# 太慢的兩下不固定
	c.press_high(20.0)
	c.release_high()
	c.press_high(20.5)
	c.release_high()
	check(not c.high_latched, "間隔 0.5 秒不應固定")

	# 方向燈自動回正
	c.toggle_turn(-1)
	for i in 40:
		c.update(0.05, deg_to_rad(1.0), 1.0)  # 左轉中，方向鍵按著
	check(c.turn == -1, "轉彎途中方向燈不應熄")
	c.update(0.05, 0.0, 0.0)
	check(c.turn == 0, "左轉超過 30° 回正後應自動熄滅")
	c.toggle_turn(1)
	for i in 10:
		c.update(0.05, deg_to_rad(-0.5), 0.0)  # 換車道小角度
	check(c.turn == 1, "換車道的小角度不應自動熄滅")
	c.toggle_turn(1)
	check(c.turn == 0, "同方向再按應關閉")
	c.toggle_turn(-1)
	c.toggle_turn(1)
	check(c.turn == 1, "反方向應直接切換")


func test_steering() -> void:
	var car: Dictionary = Vehicle.SPECS.car
	var s := 0.0
	for i in 15:
		s = Vehicle.steer_step(s, 1.0, 0.0, 1.0 / 60, car)
	check(s > 0.85 and s < 1.0, "按 0.25 秒應打到約九成（得到 %.2f）" % s)
	for i in 60:
		s = Vehicle.steer_step(s, 1.0, 0.0, 1.0 / 60, car)
	check(is_equal_approx(s, 1.0), "按住應打到底")
	check(Vehicle.steer_step(s, 0.0, 0.0, 1.0, car) == 1.0, "停住放開不應回正")
	for kind in ["car"]:
		var sp: Dictionary = Vehicle.SPECS[kind]
		for v in [12.0, 16.7, 30.0]:
			var fast := 0.0
			for i in 60:
				fast = Vehicle.steer_step(fast, 1.0, v, 1.0 / 60, sp)
			var lat: float = Vehicle.yaw_rate(fast, v, sp) * v
			check(absf(lat - Vehicle.GRIP) < 0.1 and Vehicle.yaw_rate(fast * 0.9, v, sp) * v < Vehicle.GRIP, "%s 時速 %d 打到底應剛好用滿抓地力（得到 %.1f）" % [kind, v * 3.6, lat])
			for i in 30:
				fast = Vehicle.steer_step(fast, 0.0, v, 1.0 / 60, sp)
			check(fast == 0.0, "放開半秒內應完全回正，方向燈才會自動關（剩 %f）" % fast)
	var r := 3.0 / Vehicle.yaw_rate(1.0, 3.0, car)
	check(r > 3.5 and r < 4.5, "汽車打到底低速迴轉半徑約 4m（得到 %.1f）" % r)
	var lat := Vehicle.yaw_rate(1.0, 16.7, car) * 16.7
	check(lat <= Vehicle.GRIP + 0.01, "高速打到底側向加速度不超過抓地力")
	check(Vehicle.yaw_rate(0.5, -2.0, car) < 0, "倒車時左打方向，車頭應往右")


# ---------- 規則 ----------

func _engine() -> RuleEngine:
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var m := LaneMap.load_json("res://maps/test_intersection.json")
	return RuleEngine.new(rules, m, func(_g): return _signal)


## 從 a 開到 b（直線，朝向固定 yaw），回傳違規 id 陣列
func _drive(e: RuleEngine, a: Vector2, b: Vector2, yaw: float, extra := {}, t0 := 0.0, steps := 200) -> Array:
	var ids: Array = []
	var prev := _snap(a, yaw, t0, extra)
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / steps)
		var cur := _snap(p, yaw, t0 + i * 0.05, extra)
		for v in e.step(prev, cur):
			ids.append(v.id)
		prev = cur
	return ids


func _snap(p: Vector2, yaw: float, t: float, extra: Dictionary) -> Dictionary:
	var s := {"t": t, "pos": Vector3(p.x, 0, p.y), "yaw": yaw, "speed": 10.0, "kind": "car", "half_len": 2.25,
		"turn": 0, "turn_age": 0.0, "hazard": false, "fog_front": false, "fog_rear": false}
	s.merge(extra, true)
	return s


## 民眾可檢舉（§7-1）與只能由警察、科技執法舉發的違規要分清楚：rules.json 的 reportable 逐條對照法條
func test_public_report() -> void:
	check(PublicReport.cites("處罰條例 §48 第2款、第7款；安全規則") == ["48-1-2", "48-1-7"], "法條解析：§48 不分項")
	check(PublicReport.cites("處罰條例 §43 第1項第6款、第4項；高速公路") == ["43-1-6", "43-4"], "法條解析：同條不同項")
	check(PublicReport.cites("處罰條例 §60 第2項第3款（推定）；設置規則") == ["60-2-3"], "法條解析：去掉括號註記")
	check(PublicReport.verdict("處罰條例 §40；安全規則 §93") == 0, "超速民眾不可檢舉")
	check(PublicReport.verdict("處罰條例 §42；安全規則") == 1, "燈光整條可檢舉")
	check(PublicReport.verdict("處罰條例 §55 第1項第3款") == 0, "網狀線、紅線臨停民眾不可檢舉")
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json")).rules
	var crashes: Array = load("res://scripts/main.gd").CRASHES
	for id in rules:
		var r: Dictionary = rules[id]
		if id in crashes or id == "hit_and_run":   # 事故由警方到場處理，不是檢舉
			check(not r.reportable, "%s 是事故，不能標成民眾可檢舉" % id)
			continue
		var want: int = PublicReport.verdict(r.law)
		check(want != -1, "%s 的法條有的可檢舉有的不行，要拆開或人工確認：%s" % [id, r.law])
		if want != -1:
			check(r.reportable == (want == 1), "%s reportable 應為 %s（%s）" % [id, want == 1, r.law])
		check(r.reportable == (r.report_chance > 0.0), "%s 只有民眾可檢舉的違規才有檢舉機率" % id)


func test_rules() -> void:
	# 南臂外側車道 x=4.95 直直往北：S 型偏移處跨過虛線 → 未打方向燈（使用者舉的例子）
	var e := _engine()
	_signal = "G"
	var ids := _drive(e, Vector2(4.95, 120), Vector2(4.95, 50), 0.0)
	check(ids == ["lane_change_no_signal"], "S 型偏移直直開應判未打燈，得到 %s" % [ids])

	# 同樣路線，提前打左燈 → 合法
	e = _engine()
	ids = _drive(e, Vector2(4.95, 120), Vector2(4.95, 50), 0.0, {"turn": -1, "turn_age": 3.0})
	check(ids.is_empty(), "打左燈跨 S 型偏移應合法，得到 %s" % [ids])

	# 打錯方向（右燈）→ 未依規定
	e = _engine()
	ids = _drive(e, Vector2(4.95, 120), Vector2(4.95, 50), 0.0, {"turn": 1, "turn_age": 3.0})
	check(ids == ["lane_change_no_signal"], "方向燈方向錯誤應違規，得到 %s" % [ids])

	# 才剛打燈就跨線 → 未依規定
	e = _engine()
	ids = _drive(e, Vector2(4.95, 120), Vector2(4.95, 50), 0.0, {"turn": -1, "turn_age": 0.2})
	check(ids == ["lane_change_no_signal"], "方向燈亮不到 1 秒應違規，得到 %s" % [ids])

	# 跨線後馬上關燈 → 提早熄滅
	e = _engine()
	ids = _drive(e, Vector2(4.95, 70), Vector2(4.95, 59), 0.0, {"turn": -1, "turn_age": 3.0}, 0.0, 50)  # 剛跨過 z≈59.4 的偏移虛線
	ids += _drive(e, Vector2(4.95, 59), Vector2(4.95, 58.5), 0.0, {"turn": 0}, 10.0, 5)
	check(ids == ["signal_off_early"], "換道未完成關燈應違規，得到 %s" % [ids])

	# 單邊禁止變換車道線（虛線在左轉道側）：左轉道 → 直行道 合法（打右燈）
	e = _engine()
	ids = _drive(e, Vector2(1.65, 35), Vector2(4.95, 25), -atan2(3.3, 10), {"turn": 1, "turn_age": 3.0})
	check(ids.is_empty(), "從虛線側（左轉道）換出應合法，得到 %s" % [ids])

	# 直行道 → 左轉道（實線側）→ 跨越禁止變換車道線，打燈也一樣違規
	e = _engine()
	ids = _drive(e, Vector2(4.95, 35), Vector2(1.65, 25), atan2(3.3, 10), {"turn": -1, "turn_age": 3.0})
	check(ids == ["cross_no_change_line"], "從實線側切入左轉道應違規，得到 %s" % [ids])

	# 路口前雙白實線
	e = _engine()
	ids = _drive(e, Vector2(4.95, 30), Vector2(8.3, 20), -atan2(3.3, 10), {"turn": 1, "turn_age": 3.0})
	check(ids == ["cross_no_change_line"], "路口前跨雙白實線應違規，得到 %s" % [ids])

	# 雙黃線
	e = _engine()
	ids = _drive(e, Vector2(1.65, 100), Vector2(-1.65, 90), atan2(3.3, 10), {"turn": -1, "turn_age": 3.0})
	check(ids == ["cross_double_yellow"], "跨雙黃線應違規，得到 %s" % [ids])

	# 闖紅燈：南臂往北穿越機慢車停止線（z=13）
	e = _engine()
	_signal = "R"
	ids = _drive(e, Vector2(4.95, 24), Vector2(4.95, 5), 0.0)
	check(ids == ["red_light"], "紅燈越過停止線應判闖紅燈，得到 %s" % [ids])
	check(e.intersections == 1, "應計入經過一個路口")
	_signal = "G"
	e = _engine()
	ids = _drive(e, Vector2(4.95, 24), Vector2(4.95, 5), 0.0)
	check(ids.is_empty(), "綠燈通過不應違規，得到 %s" % [ids])

	# 紅燈停在機慢車停等區內（汽車車頭越過汽車停止線 z=16.3）
	_signal = "R"
	e = _engine()
	var stopped := {"speed": 0.0}
	ids = []
	var prev := _snap(Vector2(4.95, 17.8), 0.0, 0.0, stopped)  # 車頭 z=15.55
	for i in range(1, 30):
		var cur := _snap(Vector2(4.95, 17.8), 0.0, i * 0.05, stopped)
		for v in e.step(prev, cur):
			ids.append(v.id)
		prev = cur
	check(ids == ["stop_overhang"], "紅燈停在停等區應判越線，得到 %s" % [ids])

	# 停車再開：把南臂停止線當成「停」字路口。沒停直接開過 → 違規；先在線前停住再開 → 合法
	_signal = "G"
	e = _engine()
	for l in e.map.stop_lines:
		l.ctrl = "stop"
	ids = _drive(e, Vector2(4.95, 24), Vector2(4.95, 5), 0.0)
	check(ids == ["stop_sign"], "停車再開沒停應違規，得到 %s" % [ids])
	e = _engine()
	for l in e.map.stop_lines:
		l.ctrl = "stop"
	ids = _drive(e, Vector2(4.95, 24), Vector2(4.95, 17), 0.0, {}, 0.0, 40)   # 車頭停在 z=14.75（線前 1.75m）
	ids += _drive(e, Vector2(4.95, 17), Vector2(4.95, 17), 0.0, {"speed": 0.0}, 2.0, 20)
	ids += _drive(e, Vector2(4.95, 17), Vector2(4.95, 5), 0.0, {}, 3.0, 60)
	check(ids.is_empty(), "停車再開先停住應合法，得到 %s" % [ids])
	for l in e.map.stop_lines:
		l.ctrl = ""

	# 網狀線：在範圍內停住超過 1 秒違規一次；範圍外停住不算
	e = _engine()
	e.map.boxes.append(PackedVector2Array([Vector2(0, -3), Vector2(8, -3), Vector2(8, 3), Vector2(0, 3)]))
	ids = _drive(e, Vector2(4.95, 0), Vector2(4.95, 0), 0.0, {"speed": 0.0}, 0.0, 60)
	check(ids == ["box_stop"], "網狀線內停車應違規一次，得到 %s" % [ids])
	ids = _drive(e, Vector2(4.95, 40), Vector2(4.95, 40), 0.0, {"speed": 0.0}, 10.0, 60)
	check(ids.is_empty(), "網狀線外停車不算，得到 %s" % [ids])
	e.map.boxes.clear()

	# 路口紅線：駛離路口那側靠邊停 3 秒以上違規；路口前（前方有停止線）排隊不算；在車道中間停不算
	e = _engine()
	for red in [PackedVector2Array([Vector2(6.3, -40), Vector2(6.3, -25)]), PackedVector2Array([Vector2(6.3, 16), Vector2(6.3, 30)])]:
		e.map.lines.append({"id": "red", "pts": red, "style": "red", "dashed_side": ""})
		e.map._index("lines", e.map.lines.size() - 1, red)
	ids = _drive(e, Vector2(5.6, -30), Vector2(5.6, -30), 0.0, {"speed": 0.0}, 0.0, 100)
	check(ids == ["red_curb_stop"], "紅線旁靠邊停應違規一次，得到 %s" % [ids])
	ids = _drive(e, Vector2(5.6, 20), Vector2(5.6, 20), 0.0, {"speed": 0.0}, 10.0, 100)
	check(ids.is_empty(), "路口前排隊停在紅線旁不算，得到 %s" % [ids])
	ids = _drive(e, Vector2(4.6, -30), Vector2(4.6, -30), 0.0, {"speed": 0.0}, 20.0, 100)
	check(ids.is_empty(), "在車道中間停住不算靠邊停，得到 %s" % [ids])

	# 槽化線：車身中心開進斜紋區違規一次；旁邊經過不算
	e = _engine()
	e.map.hatches.append(PackedVector2Array([Vector2(-1, -60), Vector2(1, -60), Vector2(1, -54), Vector2(-1, -54)]))
	ids = _drive(e, Vector2(4.95, -40), Vector2(4.95, -70), 0.0)
	check(ids.is_empty(), "沒碰到槽化線不應違規，得到 %s" % [ids])
	ids = _drive(e, Vector2(0, -50), Vector2(0, -65), 0.0, {}, 30.0)
	check(ids == ["cross_channel"], "開進槽化線應違規一次，得到 %s" % [ids])
	e.map.hatches.clear()

	# 汽車停在機車待轉區 → 違規
	var west := PI / 2 if Geom.forward_of(PI / 2).x < 0 else -PI / 2
	e = _engine()
	e.map.waits.append(PackedVector2Array([Vector2(8, -6), Vector2(11, -6), Vector2(11, -3), Vector2(8, -3)]))
	ids = _drive(e, Vector2(9.5, -4.5), Vector2(9.5, -4.5), west, {"speed": 0.0}, 100.0, 40)
	check(ids == ["car_in_wait_box"], "汽車停在待轉區應違規，得到 %s" % [ids])
	e.map.waits.clear()

	# 晴天開霧燈：每次開啟只算一次
	_signal = "G"
	e = _engine()
	ids = _drive(e, Vector2(4.95, 140), Vector2(4.95, 130), 0.0, {"fog_front": true})
	check(ids == ["fog_light_clear"], "行駛中開霧燈應違規一次，得到 %s" % [ids])

	# 安全帶：開車後才算，繫上前只記一次；沒動不算
	for c in [[{"belt": false}, ["no_belt"]], [{"belt": false, "speed": 0.0}, []], [{"belt": true}, []]]:
		e = _engine()
		ids = _drive(e, Vector2(4.95, 140), Vector2(4.95, 130), 0.0, c[0])
		check(ids == c[1], "%s 應得 %s，得到 %s" % [c[0], c[1], ids])

	# 6 分鐘內未經路口，同一規定只罰一次
	e = _engine()
	ids = _drive(e, Vector2(4.95, 120), Vector2(4.95, 50), 0.0)
	ids += _drive(e, Vector2(4.95, 50), Vector2(1.65, 40), atan2(3.3, 10), {}, 20.0, 50)
	check(ids == ["lane_change_no_signal"], "6 分鐘內同規定應合併，得到 %s" % [ids])


## 座艙只讀 snapshot：方向盤方向、車速數字、指示燈
func test_quality() -> void:
	check(Quality.next_level(0, 40.0) == 1 and Quality.next_level(0, 10.0) == 2, "略慢降一級、很慢降兩級")
	check(Quality.next_level(2, 10.0) == Quality.LEVELS.size() - 1, "最低級之後不再降")


func test_mini_map() -> void:
	var road := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(0, 100)]), "w": 8.0, "color": Color.RED}
	var tiles := MiniMap._build_tiles([road, road])
	check(tiles.size() == 1, "100 m 的路應在同一塊小地圖網格（%d 塊）" % tiles.size())
	var mesh: ArrayMesh = tiles.values()[0]
	var arr := mesh.surface_get_arrays(0)
	check(arr[Mesh.ARRAY_VERTEX].size() == 2 * (2 * 24 + 6) and arr[Mesh.ARRAY_COLOR].size() == arr[Mesh.ARRAY_VERTEX].size(), "小地圖網格每段路要有路面與兩端圓角")
	var box := mesh.get_aabb()
	check(is_equal_approx(box.size.x, 8.0) and is_equal_approx(box.size.y, 108.0), "小地圖路寬應等於實際路寬")
	var long := {"pts": PackedVector2Array([Vector2(10, 10), Vector2(10, 500), Vector2(10, 1000)]), "w": 8.0, "color": Color.RED}
	check(MiniMap._build_tiles([long]).size() == 3, "長路應依線段中點分到不同塊")


## 全圖縮放：游標指的地點不動、有上下限；拖曳不會跑出地圖
func test_map_zoom() -> void:
	var car := Node3D.new()
	var map := MiniMap.new()
	map.setup([{"pts": [[0, 0], [0, 8000]], "wl": 5.0, "wr": 5.0}], car, 1)
	map.size = Vector2(800, 800)
	map._k = map._fit()
	map._center = map._bounds.get_center()
	var at := Vector2(400, 300)
	var world := func(): return map._center + (at - map.size / 2) / map._k
	var before: Vector2 = world.call()
	map._zoom(3.0, at)
	check(before.distance_to(world.call()) < 0.1 and is_equal_approx(map._k, map._fit() * 3.0), "縮放時游標下的地點不應移動")
	map._zoom(1000.0, at)
	check(map._k == MiniMap.MAX_SCALE, "放大應有上限")
	map._zoom(0.00001, at)
	check(is_equal_approx(map._k, map._fit()), "縮小到看得到全部為止")
	map._pan(Vector2(1e7, 1e7))
	check(map._bounds.grow(0.1).has_point(map._center), "拖曳不應離開地圖範圍")
	map.free()
	car.free()


## 抽屜提示：同 key 只更新、超過上限收掉最舊的、時間到自己收起
func test_drawer() -> void:
	var d := Drawer.new()
	d.push("事故", "12 秒", Drawer.INFO, 5.0, "incident")
	d.push("事故", "11 秒", Drawer.INFO, 5.0, "incident")
	check(d.cards.size() == 1 and d.cards[0].body.text == "11 秒", "同一件事只更新，不多一張")
	for i in 5:
		d.push("違規 %d" % i)
	d._process(1.0)
	check(d.cards.size() == Drawer.MOST and d.cards[-1].title.text == "違規 4", "超過上限，先收最舊的（%d）" % d.cards.size())
	d._process(10.0)
	check(d.cards.is_empty(), "時間到應收起")
	d.free()


func test_cockpit() -> void:
	var parent := Node3D.new()
	var c := Cockpit.build(parent, Cockpit.SEDAN)
	var s := {"t": 0.0, "speed": 10.0, "steer": 0.5, "turn": -1, "hazard": false, "high": false, "fog_front": false,
		"fog_rear": false, "engine": true, "belt": false, "parked": false, "door": true, "trunk": false}
	c.apply(s)
	c.show_trip(66, {"type": "through"}, 2)
	check(c._score.text == "分數 66" and c._lane.text == "直行車道" and c._clips.text == "紀錄器 2" and not c._gear.visible, "儀表應顯示分數、車道與待處理片段")
	check(c._speed_label.text == "36", "車速應顯示 36，得到 %s" % c._speed_label.text)
	check(c._wheel.rotation.z > 0, "左轉時方向盤從駕駛看應逆時針")
	check(c._lamps.turn_l.visible and not c._lamps.turn_r.visible, "左方向燈指示應單獨亮")
	check(c._lamps.belt.visible and c._lamps.door.visible and c._lamps.belt.position.x != c._lamps.door.position.x, "未繫安全帶、車門未關應同時亮且不重疊")
	parent.free()


## 單行道逆向、國道逆向與倒車、行駛路肩
func test_direction_rules() -> void:
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var up := {"speed": 10.0}
	var cases := [   # [車道類型, 車頭與車道同向, 附加狀態, 應得違規]
		["residential", true, up, []], ["residential", false, up, ["wrong_way"]],
		["residential", true, {"speed": -3.0}, []], ["motorway", true, up, []],
		["motorway", false, up, ["highway_wrong_way"]], ["motorway", true, {"speed": -3.0}, ["highway_wrong_way"]],
		["motorway", true, {"speed": 10.0, "belt": false}, ["no_belt_highway"]],
	]
	for c in cases:
		var m := LaneMap.new()
		m.lanes.append({"id": "a", "type": "through", "center": PackedVector2Array([Vector2(0, 100), Vector2(0, -100)]), "ys": PackedFloat32Array(), "hw": c[0], "oneway": true})
		m._index("lanes", 0, m.lanes[0].center)
		m.lines.append({"id": "s", "pts": PackedVector2Array([Vector2(1.8, 100), Vector2(1.8, -100)]), "ys": PackedFloat32Array(), "style": "shoulder", "dashed_side": ""})
		m._index("lines", 0, m.lines[0].pts)
		var ids := _drive(RuleEngine.new(rules, m, func(_g): return "G"), Vector2.ZERO, Vector2(0, -40), 0.0 if c[1] else PI, c[2])
		check(ids == c[3], "%s 應得 %s，得到 %s" % [c.slice(0, 3), c[3], ids])
		if c[0] == "motorway" and c[1] and c[2] == up:
			ids = _drive(RuleEngine.new(rules, m, func(_g): return "G"), Vector2.ZERO, Vector2(3, -40), 0.0)
			check(ids == ["highway_shoulder"], "駛入路肩應違規，得到 %s" % [ids])


## 開過一條自訂車道，回傳違規 id
func _lane_run(lane: Dictionary, extra: Dictionary) -> Array:
	var m := LaneMap.new()
	m.lanes.append({"id": "a", "type": "through", "center": PackedVector2Array([Vector2(0, 100), Vector2(0, -300)]), "ys": PackedFloat32Array(), "hw": "primary", "oneway": false}.merged(lane, true))
	m._index("lanes", 0, m.lanes[0].center)
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	return _drive(RuleEngine.new(rules, m, func(_g): return "G"), Vector2.ZERO, Vector2(0, -100), 0.0, extra)


func test_lane_rules() -> void:
	for c in [[{"no_scooter": true}, {}, []],
			[{"limit": 50.0}, {"speed": 85.0 / 3.6}, []], [{}, {"speed": 30.0}, []]]:
		var ids := _lane_run(c[0], c[1])
		check(ids == c[2], "%s 應得 %s，得到 %s" % [c.slice(0, 2), c[2], ids])


## 超速只有開過測速點才記；同一路段 6 分鐘內只罰一次
func test_speed_cams() -> void:
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	for c in [["primary", 50.0, 59, []], ["primary", 50.0, 65, ["speeding"]], ["primary", 50.0, 85, ["speeding_20"]], ["primary", 40.0, 95, ["speeding_40"]],
			["primary", 50.0, 130, ["speeding_60"]], ["motorway", 80.0, 105, ["speeding_highway_20"]]]:
		var m := LaneMap.new()
		m.lanes.append({"id": "a", "type": "through", "center": PackedVector2Array([Vector2(0, 100), Vector2(0, -300)]), "ys": PackedFloat32Array(), "hw": c[0], "oneway": true, "limit": c[1]})
		m._index("lanes", 0, m.lanes[0].center)
		for z in [-20.0, -60.0]:   # 兩支相鄰的測速，中間沒有路口
			m.speed_cams.append({"kind": "fixed", "pos": Vector2(2, z + 15), "y": 0.0, "dir": Vector2.UP, "limit": c[1], "road": "", "a": Vector2(3, z), "b": Vector2(-3, z)})
		var e := RuleEngine.new(rules, m, func(_g): return "G")
		var got := []
		var prev := _snap(Vector2.ZERO, 0.0, 0.0, {"speed": c[2] / 3.6 + 0.01})
		for i in range(1, 100):
			var cur := _snap(Vector2(0, -i), 0.0, i * 0.05, {"speed": c[2] / 3.6 + 0.01})
			got.append_array(e.step(prev, cur))
			prev = cur
		check(got.map(func(v): return v.id) == c[3], "%s 應得 %s，得到 %s" % [c.slice(0, 3), c[3], got.map(func(v): return v.id)])
		if not got.is_empty():
			check(got[0].kmh == c[2] and got[0].limit == int(c[1]), "照片應記下車速與速限")

	var big := LaneMap.load_json("res://maps/taiwan.json")
	check(big.speed_cams.size() >= 15 and big.speed_cams.any(func(c): return c.kind == "police") and big.speed_cams.any(func(c): return c.y > 5.0), "市區、國道都有測速點，也有警察的測速儀，共 %d 處" % big.speed_cams.size())
	for c in big.speed_cams:
		check(not big.in_lane(c.pos, c.y) and not big.in_lane(c.sign.pos, c.sign.y), "測速照相與標誌不能插在車道上：%s %s %s" % [c.road, c.pos, c.sign.pos])
		var d: float = c.pos.distance_to(c.sign.pos)
		check((c.pos - c.sign.pos).dot(c.dir) > 0.0 and (d > 85.0 and d < 310.0 if c.limit < 90.0 else d > 290.0 and d < 1000.0), "測速標誌應在前方，距離 %.0f" % d)


## 輪胎角度顯示：steer 正值是往左
func test_wheel_gauge() -> void:
	for c in [[0.0, "回正"], [0.3, "左 17°"], [-0.3, "右 17°"], [0.001, "回正"]]:
		check(WheelGauge.text_of(c[0]) == c[1], "%s 應顯示 %s" % c)


## 河道會讓車掉下去；橋上與岸上不會，高架國道下方有河也不受影響
func test_river() -> void:
	var m := LaneMap.load_json(BIG_MAP)
	var mid := Vector2(-240, 1332)   # 新店溪
	check(m.height_at(mid, 0.0) < -4.0, "河面上沒有路，應掉到水面（得到 %s）" % m.height_at(mid, 0.0))
	check(m.height_at(mid + Vector2(0, 60), 0.0) == 0.0, "岸上應是平地")
	check(m.height_at(mid, 10.0) == 10.0, "高處不受河道影響")
	# 匯流口：在一條河的水面上，就不能被另一條河的護岸墊高
	check(m.height_at(Vector2(-1292, -1375), 0.0) < -4.0, "匯流口應是水面（得到 %s）" % m.height_at(Vector2(-1292, -1375), 0.0))
	var over := 0
	for l in m.lanes:
		if l.ys.is_empty():
			var c := m._curve(l)
			for k in int(c.get_baked_length() / 5.0):
				over += int(m.height_at(c.sample_baked(k * 5.0), 0.0) < 0.0)
	check(over == 0, "平地道路過河處都應在橋上（%d 點會掉下去）" % over)


## NPC 的行車紀錄器：鏡頭在車頭最前面，不會拍到自己的車廂；被別的車擋住或正在轉彎的不當檢舉者
func test_npc_dashcam(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var lane: int = range(t._lane.size()).filter(func(i): return t._lane[i].alley and t._lane[i].len > 60.0)[0]
	for x in [[false, false], [true, false], [false, true]]:   # 汽車、機車、公車
		t.npcs.clear()
		t._spawn(lane, 20.0, x[0], x[1])
		var n: Dictionary = t.npcs[0]
		var pose := ReplayView._pose_of([null, null, t.poses()], n.id)
		check(pose.size() == 5 and is_equal_approx(pose[3], n.half.y), "鏡頭應在車頭最前面")
		check(pose[4] > 1.45, "鏡頭應高過轎車車頂")
	t.npcs.clear()
	for s in [12.0, 24.0]:
		t._spawn(lane, s, false)
	var back: Dictionary = t.npcs[0]
	var mid: Dictionary = t.npcs[1]
	mid.pos = back.pos + back.dir * 12.0
	mid.dir = back.dir
	var eye: Vector2 = back.pos + back.dir * back.half.y
	check(t._hidden_by_car(eye, back.pos + back.dir * 25.0, back.y, back.id), "中間隔一台車應算被擋住")
	mid.pos += back.dir.orthogonal() * 4.0
	check(not t._hidden_by_car(eye, back.pos + back.dir * 25.0, back.y, back.id), "隔壁車道的車不算擋住")
	back.link = true
	back.turn = 1
	check(Traffic._turning(back), "正在右轉的車不當檢舉者")
	back.turn = 0
	check(not Traffic._turning(back), "直行過路口的車可以當檢舉者")
	t.free()
	sig.free()


## 左轉時相：直行走完才亮左轉箭頭，不和任何方向同時綠燈；左轉車等自己的燈
func test_left_phase(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var n_left := 0
	for s in m.data.signals:
		for h in s.heads:
			if not h.has("left"):
				continue
			n_left += 1
			var key: String = h.left.get_slice(":", 1)
			var main := key.left(1)
			var i: int = range(s.cycle.size()).filter(func(k): return s.cycle[k][key] == "G")[0]
			check(s.cycle.filter(func(c): return c[key] == "G").all(func(c): return c.values().count("G") == 1), "%s 左轉綠燈時其他方向應全紅" % s.id)
			check(s.cycle[i - 3][main] == "G" and s.cycle[i - 2][main] == "Y", "%s 左轉燈應接在同方向直行之後" % s.id)
	check(n_left > 100, "幹道路口應有左轉時相（%d 個方向）" % n_left)
	check(SignalSystem.split_lit("G", "R") == "G" and SignalSystem.split_lit("R", "R") == "R" and SignalSystem.split_lit("R", "G") == "RL" and SignalSystem.split_lit("Y", "R") == "Y", "燈頭應先亮直行箭頭、再亮左轉箭頭")
	var t := Traffic.new()
	t.setup(m, sig)
	var lane: int = range(t._lane.size()).filter(func(i): return t._lane[i].group.ends_with("L") and t._lane[i].turns == "L" and t._lane[i].len > 25.0 and not t._next[i].is_empty())[0]
	var g: String = t._lane[lane].group
	while sig.state(g.left(-1)) != "G":
		sig.clock += 0.1
	t._spawn(lane, t._lane[lane].len - 12.0, false)
	var car: Dictionary = t.npcs[0]
	var me := {"pos": car.pos + Vector2(0, 60), "dir": Vector2(0, 1), "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 50.0}
	var went := ""
	for k in 60 * 60:
		sig.clock += 1.0 / 60
		t.npcs = [car]
		t.step(1.0 / 60, me, PackedVector2Array())
		if car.link:
			went = sig.state(g)
			break
	check(went in ["G", "Y"], "左轉車應等左轉燈亮才走（%s）" % went)
	t.free()
	sig.free()


## 速度感：市區幾乎不變，180 明顯
func test_speed_feel() -> void:
	var v := Vehicle.new()
	v.setup("car")
	v.speed = 50.0 / 3.6
	check(v._rush() < 0.1, "時速 50 不應有明顯的速度特效")
	v.speed = 90.0 / 3.6
	check(v._rush() > 0.5, "時速 90 應明顯感覺比市區快")
	for kmh in [0.0, 50.0, 100.0, 150.0]:
		v.speed = kmh / 3.6
		check(is_zero_approx(v._speed_rumble()), "汽車 150 以下不應因速度自動震動")
	v.speed = 180.0 / 3.6
	check(is_equal_approx(v._rush(), 1.0), "時速 180 特效應全開")
	check(is_equal_approx(v._speed_rumble(), Vehicle.RUMBLE * 0.2), "汽車極速震動應降低至原本兩成")
	v._wind.free()
	v._head.free()
	v.free()


## NPC 互撞：慢慢碰到停住、不穿過去；快的是車禍，機車倒地、騎士摔離機車，過一陣子清走
func test_npc_collision(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	var crowd := Crowd.new()
	t.setup(m, sig)
	t.crowd = crowd
	var lane: int = range(t._lane.size()).filter(func(i): return t._lane[i].alley and t._lane[i].len > 60.0)[0]
	for v in [2.0, 9.0]:
		t.npcs.clear()
		crowd.peds.clear()
		t._spawn(lane, 20.0, false)
		t._spawn(lane, 30.0, true)
		var car: Dictionary = t.npcs[0]
		var bike: Dictionary = t.npcs[1]
		bike.speed = 0.0
		bike.dir = car.dir.orthogonal()   # 橫在前面
		car.near = [bike]
		var hit := false
		for k in 600:
			car.speed = v
			hit = t._blocked(car, 1.0 / 60)
			if hit:
				break
			car.pos += car.dir * v / 60
		check(hit and not Geom.obb_overlap(car.pos, car.dir, car.half, bike.pos, bike.dir, bike.half), "%s m/s：碰到就停，不能穿過去" % v)
		check(bike.crashed == (v > Traffic.CRASH_V) and car.crashed == bike.crashed, "%s m/s：車禍判定不對" % v)
		check(crowd.peds.size() == int(bike.crashed), "倒地的機車應摔出一個騎士")
		if bike.crashed:
			var me := {"pos": car.pos + Vector2(0, 40), "dir": Vector2(0, 1), "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 0.0}
			var rider: Dictionary = crowd.peds[0]
			for k in 120:
				crowd.step(1.0 / 60, me.pos, PackedVector2Array())
				t.step(1.0 / 60, me, PackedVector2Array())
			check(t._kinds[bike.kind].name == "機車" and not t._scooter_kinds.has(bike.kind), "倒地的機車上不應還有人")
			check(rider.pos.distance_to(bike.pos) > 1.0 and rider.fall > 1.5, "騎士應離開機車倒在地上（相距 %.1f m）" % rider.pos.distance_to(bike.pos))
			bike.down = Traffic.CLEAR.x
			t.step(1.0 / 60, me, PackedVector2Array())
			check(not t.npcs.has(bike), "看不到的車禍現場應清走")
	t.npcs.clear()
	t._spawn(lane, 20.0, false)
	var last: Dictionary = t.npcs[0]
	t._player = {"pos": last.pos + last.dir * 9.0, "dir": last.dir, "half": Vector2(0.9, 2.25), "y": 0.0}
	t._still = 0.0
	for k in 300:
		last.speed = 9.0
		if not t._blocked(last, 1.0 / 60):
			last.pos += last.dir * 9.0 / 60
	var gap: float = last.pos.distance_to(t._player.pos) - last.half.y - 2.25
	check(gap < 0.0 and gap > -0.6, "NPC 撞上玩家的車應停在車尾，不能開進車裡（%.2f m）" % gap)
	t.free()
	crowd.free()
	sig.free()


## 汽車衝進一群停著的機車：整群都倒，不是只倒最近的一台；只撞倒一台，它滑出去也會連環撞倒別台
func test_ram_group(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	var crowd := Crowd.new()
	t.setup(m, sig)
	t.crowd = crowd
	t.density = 0.0
	var lane: int = range(t._lane.size()).filter(func(i): return t._lane[i].alley and t._lane[i].len > 60.0)[0]
	for car in [true, false]:
		t.npcs.clear()
		crowd.peds.clear()
		for k in 9:
			t._spawn(lane, 30.0, true)
		var dir: Vector2 = t.npcs[0].dir
		var at: Vector2 = t._lane[lane].ride.sample_baked(30.0)
		for k in 9:   # 三排、每排三台
			var n: Dictionary = t.npcs[k]
			var side := (k % 3 - 1) * 0.8
			n.merge({"s": 30.0 + (k / 3) * 2.0, "side": side, "side0": side, "habit": side, "weave": false, "speed": 0.0, "vmax": 0.0}, true)
			t._place(n)
		var me := {"pos": at - dir * 3.0, "dir": dir, "half": Vector2(0.9, 2.25), "speed": 12.0, "y": 0.0}
		if not car:
			me.speed = 0.0
			t.knock(t.npcs[1], dir * 12.0, me.pos)
		for k in 180:
			me.speed *= t.ram(me)
			t.step(1.0 / 60, me, PackedVector2Array())
			me.speed = move_toward(me.speed, 0.0, 1.2 / 60)
			me.pos += dir * me.speed / 60
		var down: int = t.npcs.filter(func(n): return n.crashed).size()
		print("  撞機車群（%s）：倒 %d 台，剩 %.1f m/s" % ["汽車" if car else "機車", down, me.speed])
		check(down == 9 if car else down >= 3, "撞進機車群應倒一整群，只倒 %d 台" % down)
		check(crowd.peds.size() == down, "每台倒地的機車各摔出一個騎士")
		if car:
			check(me.speed > 0.5 and me.speed < 8.0, "撞開機車應逐台減速但不會當場停住（%.1f m/s）" % me.speed)
			check(t.hit(me.pos, me.dir, me.half).is_empty(), "倒地的機車不應再算一次車禍")
	t.free()
	crowd.free()
	sig.free()


## 倒地滑行的機車：撞倒行人、撞飛三角錐後繼續滑，被護欄擋住；滑得很慢時不會撞倒人
func test_slide_hits(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	var crowd := Crowd.new()
	t.setup(m, sig)
	t.crowd = crowd
	t.density = 0.0
	var lane: int = range(t._lane.size()).filter(func(i): return t._lane[i].alley and t._lane[i].len > 60.0)[0]
	for fast in [true, false]:
		t.npcs.clear()
		crowd.peds.clear()
		t._spawn(lane, 30.0, true)
		var bike: Dictionary = t.npcs[0]
		var dir: Vector2 = bike.dir
		var at: Vector2 = bike.pos
		var far := {"pos": at - dir * 30.0, "dir": dir, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 0.0}
		t.knock(bike, dir * (12.0 if fast else 2.0), at - dir * 3.0)
		crowd.peds.clear()   # 摔出去的騎士不算
		crowd.stand(at + dir * (3.0 if fast else 1.2), dir, 99.0)
		var things := []
		for x in [["cone", 4.5], ["barrier", 6.0]]:
			things.append({"kind": x[0], "pos": at + dir * x[1], "dir": dir, "y": bike.y, "half": Oddities.KINDS[x[0]].half, "block": true, "vel": Vector2.ZERO, "up": 0.0})
		t.blocks = things.map(func(o): return [o.pos, o.half, null, o.y, o])
		for k in 120:
			t.step(1.0 / 30, far, PackedVector2Array())
		var went: float = (bike.pos - at).dot(dir)
		check(crowd.peds[0].has("fall") == fast, "滑行的機車%s撞倒行人" % ("應" if fast else "很慢，不應"))
		check((things[0].vel != Vector2.ZERO) == fast and things[1].vel == Vector2.ZERO, "三角錐應撞飛、護欄不動")
		check(went > 4.0 and went < 5.2 if fast else went < 1.0, "應%s（滑了 %.1f m）" % ["被護欄擋住" if fast else "停在行人前", went])
	t.free()
	crowd.free()
	sig.free()


## 在坡道上被撞的汽車、機車與摔出去的騎士要貼著路面滑，不能水平飛出去或鑽進地裡
func test_slide_slope(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	var crowd := Crowd.new()
	t.setup(m, sig)
	crowd.setup(m, sig)
	t.crowd = crowd
	t.density = 0.0
	crowd.density = 0.0
	crowd._refresh = 1e9
	for up in [true, false]:
		var lane: int = range(t._lane.size()).filter(func(i):
			var ys = t._lane[i].ys
			return not t._lane[i].motorway and t._lane[i].len > 80.0 and ys.size() > 1 and (ys[-1] - ys[0]) * (1.0 if up else -1.0) > t._lane[i].len * 0.08)[0]
		for bike in [true, false]:
			t.npcs.clear()
			crowd.peds.clear()
			t._spawn(lane, 40.0, bike)
			var n: Dictionary = t.npcs[0]
			t._settle(n)
			var y0: float = n.y
			var at: Vector2 = n.pos
			t.knock(n, n.dir * (12.0 if bike else 36.0), at - n.dir * 3.0)
			var far := {"pos": at - n.dir * 30.0, "dir": n.dir, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": y0}
			for k in 90:
				t.step(1.0 / 30, far, PackedVector2Array())
				crowd.step(1.0 / 30, far.pos, PackedVector2Array(), far)
			var what := "%s%s" % ["上坡" if up else "下坡", "機車" if bike else "汽車"]
			check(n.pos.distance_to(at) > 5.0 and (n.y - y0) * (1.0 if up else -1.0) > 0.3, "%s滑行後高度應跟著坡度（%.2f → %.2f）" % [what, y0, n.y])
			check(is_equal_approx(n.y, m.height_at(n.pos, n.y)) and (n.pitch > 0.02) == up, "%s應貼著路面並順著坡度" % what)
			for p in crowd.peds:
				check(p.y != y0 and is_equal_approx(p.y, m.height_at(p.pos, p.y)), "%s的騎士應貼著路面" % what)
	t.free()
	crowd.free()
	sig.free()


## 車與人都是實體：行人繞過停著的車（玩家與 NPC），NPC 不撞停好的玩家，汽車撞到人只慢一點
func test_solid(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	var crowd := Crowd.new()
	t.setup(m, sig)
	t.crowd = crowd
	crowd.traffic = t
	t.density = 0.0
	crowd.density = 0.0
	crowd._refresh = 1e9
	var lane: int = range(t._lane.size()).filter(func(i): return not t._lane[i].alley and not t._lane[i].motorway and t._lane[i].ys.is_empty() and t._lane[i].len > 90.0)[0]
	var c: Curve2D = t._lane[lane].curve
	var at := c.sample_baked(60.0)
	var dir := at.direction_to(c.sample_baked(61.0))
	var side := dir.orthogonal()
	var me := {"pos": at, "dir": dir, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 0.0}
	# 行人過街，玩家的車（或 NPC 的車）停在正中間
	for mine in [true, false]:
		t.npcs.clear()
		crowd.peds.clear()
		if not mine:
			t._spawn(lane, 60.0, false)
			t.npcs[0].vmax = 0.0
		me.pos = at if mine else at + dir * 25.0
		for by_path in [false, true]:
			var ped := crowd._new_ped(at + side * 5.0)
			ped.dir = -side
			ped.target = at - side * 5.0
			ped.xw = {"walk": "", "a": at + side * 5.0, "b": ped.target}
			ped.exit_path = Curve2D.new()
			ped.exit_path.add_point(ped.target)
			ped.exit_path.add_point(ped.target - side * 20.0)
			if by_path:
				ped.path = Curve2D.new()
				ped.path.add_point(at + side * 5.0)
				ped.path.add_point(at - side * 20.0)
				ped.len = 25.0
				ped.s = 0.0
				ped.sign = 1.0
			crowd.peds = [ped]
			var inside := false
			var car: Dictionary = me if mine else t.npcs[0]
			for k in 600:
				t.step(1.0 / 30, me, crowd.positions())
				crowd.step(1.0 / 30, me.pos, PackedVector2Array(), {})
				inside = inside or Geom.obb_overlap(ped.pos, ped.dir, Vector2(0.2, 0.15), car.pos, car.dir, car.half)
			var what := "%s的車%s" % ["玩家" if mine else "NPC", "（沿路線走）" if by_path else ""]
			check(not inside, "行人不應穿過%s" % what)
			check((ped.pos - at).dot(side) < -3.0, "行人應繞過%s走到對面（%.1f）" % [what, (ped.pos - at).dot(side)])
	# 玩家斜停、橫停在車道上
	crowd.peds.clear()
	for turn in [0.0, 0.7, PI / 2]:
		for bike in [true, false]:
			t.npcs.clear()
			t._still = 9.0
			me.pos = at + side * (1.2 if turn == 0.7 else 0.0)
			me.dir = dir.rotated(turn)
			t._spawn(lane, 20.0, bike)
			var n: Dictionary = t.npcs[0]
			n.speed = 14.0
			var hit := false
			for k in 450:
				t.step(1.0 / 30, me, PackedVector2Array())
				hit = hit or Geom.obb_overlap(me.pos, me.dir, me.half, n.pos, n.dir, n.half)
			check(not hit, "%s不應撞上停著的玩家（車身轉 %.1f）" % ["機車" if bike else "汽車", turn])
	# 高速撞到人
	t.npcs.clear()
	me.pos = at + dir * 80.0
	t._spawn(lane, 40.0, false)
	var n: Dictionary = t.npcs[0]
	n.speed = 12.0
	crowd.stand(n.pos + n.dir * (n.half.y + 0.1), n.dir, 99.0)
	n.near_peds = [crowd.peds[0]]
	t._blocked(n, 1.0 / 30)
	check(crowd.peds[0].has("fall") and n.crashed and n.slide.length() > 11.0, "汽車撞到人只應慢一點（剩 %.1f m/s）" % n.slide.length())
	t.free()
	crowd.free()
	sig.free()


## 玩家的行車紀錄器：片段的去留、選項、檢舉成立與駁回；別台車跟玩家用同一套判定
func test_dashcam() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	for id in Dashcam.CHOICES:
		check(data.rules.has(id), "選項 %s 應在規則裡" % id)
	var m := LaneMap.load_json("res://maps/test_intersection.json")
	var cam := Dashcam.new(data, m, func(_g): return "G")
	var t := Traffic.new()
	t._kinds = [{"name": "轎車"}]
	var car := {"kind": 0, "half": Vector2(0.9, 2.2), "bus": false}
	for k in Dashcam.MAX + 1:
		check(cam._save({"id": "red_light", "who": k, "t": k * 10.0}, car, t), "第 %d 段應存下" % k)
		if k == 0:
			cam.clips[0].locked = true
	check(cam.clips.size() == Dashcam.MAX and cam.clips[0].who == 0 and cam.clips[1].who == 2, "存滿時刪最舊、沒鎖定的")
	check(not cam._save({"id": "signal_off_early", "who": Dashcam.MAX, "t": Dashcam.MAX * 10.0 + 1.0}, car, t) and cam.clips[-1].ids.size() == 2, "同一台車接連違規算同一段")
	var v: Dictionary = cam.clips[1]
	var opts := Dashcam.options(v)
	check(opts.size() == 4 and "red_light" in opts and opts == Dashcam.options(v), "四個選項要含拍到的違規，每次打開都一樣")
	cam.report(cam.clips[1], "red_light")   # 對
	cam.report(cam.clips[1], "wrong_way")   # 影片裡沒有
	cam.clips[1].ids = ["box_stop"]
	cam.report(cam.clips[1], "box_stop")    # 有，但民眾不能檢舉
	check(cam.reports.map(func(r): return Dashcam.upheld(r, data.rules)) == [true, false, false], "檢舉成立與駁回")
	check(cam.points() == -Dashcam.POINTS and cam.clips.size() == Dashcam.MAX - 3, "一成立兩駁回應扣一次的分")
	t.free()
	# 直直開過虛線沒打燈：每 0.1 秒看一次也要抓到，並記下是哪台車
	var e := RuleEngine.new(data, m, func(_g): return "G")
	e.who = 7
	var got := []
	var prev := _snap(Vector2(4.95, 120), 0.0, 0.0, {})
	for k in range(1, 71):
		var cur := _snap(Vector2(4.95, 120 - k), 0.0, k * 0.1, {})
		got.append_array(e.step_seen(prev, cur, false))
		prev = cur
	check(got.map(func(x): return [x.id, x.who]) == [["lane_change_no_signal", 7]], "別台車的違規應記下車輛編號，得到 %s" % [got])


## 油門：越快加速越慢，仍開得到極速
func test_gas() -> void:
	for kind in ["car"]:
		var sp: Dictionary = Vehicle.SPECS[kind]
		var v := 0.0
		var t := 0.0
		var last := INF
		while v < sp.max and t < 60.0:
			var a := Vehicle.gas_accel(v, sp)
			check(a > 0.0 and a <= last, "%s 越快加速應越慢" % kind)
			last = a
			v += a / 60.0
			t += 1.0 / 60.0
		check(t < 40.0, "%s 應開得到極速，花了 %.0f 秒" % [kind, t])


## 大地圖每個路口：照 NPC 的合法走法（打對方向燈）不得違規；不打燈轉彎、走車道不允許的方向要違規
func test_turn_rules(path: String) -> void:
	var m := LaneMap.load_json(path)
	var t := Traffic.new()
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	t.setup(m, sig)
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var hits := {"turn_no_signal": 0, "lane_direction": 0}
	var turns := 0
	for i in m.lanes.size():
		if m.lanes[i].turns == "":
			continue
		for o in t._next[i]:
			if o.turn == 2:
				continue
			turns += absi(o.turn)
			var ids := _turn_ids(rules, m, i, o.lane, o.turn)
			check(ids.is_empty(), "%s → %s（%d）合法走法卻被判 %s" % [m.lanes[i].id, m.lanes[o.lane].id, o.turn, ids])
			for id in _turn_ids(rules, m, i, o.lane, 0):
				hits[id] += 1
		for k in m.lanes.size():   # 其他出口：車道不允許的方向
			if m.lanes[k].j0 == m.lanes[i].j1 and m.lanes[i].n >= 2 and not t._next[i].any(func(o): return o.lane == k):
				hits.lane_direction += _turn_ids(rules, m, i, k, 0).count("lane_direction")
	check(hits.turn_no_signal > turns * 0.8 and turns > 500, "轉彎沒打燈應違規（%d／%d 個轉彎）" % [hits.turn_no_signal, turns])
	check(hits.lane_direction > 100, "走車道不允許的方向應違規（%d 筆）" % hits.lane_direction)
	t.free()
	sig.free()


func _turn_ids(rules: Dictionary, m: LaneMap, from: int, to: int, turn: int) -> Array:
	var e := RuleEngine.new(rules, m, func(_g): return "G")
	var out: Array = []
	for l in [m.lanes[from], m.lanes[to]]:
		var p: Vector2 = l.center[-1] if l == m.lanes[from] else l.center[0]
		var d := Geom.dir_at(l.center, p)
		e._check_turn(l, p, d, _snap(p, 0.0, 0.0, {"turn": turn, "turn_age": 3.0}), out)
	return out.map(func(v): return v.id)



## 過街行人在車前 3m 內要讓；還遠、已走過、還在路邊等的不算
func test_yield_pedestrian() -> void:
	var crowd := Crowd.new()
	var x := {"a": Vector2(-10, 0), "b": Vector2(10, 0)}
	for c in [[-3.0, true, true], [-6.0, true, false], [0.0, true, true], [2.0, true, false], [-3.0, false, false]]:   # 行人位置、已起步、應讓
		crowd.peds = [{"xw": x, "pos": Vector2(c[0], 0), "target": x.b, "moving": c[1]}]
		check(crowd.must_yield(Vector2(0, 0.1), Vector2(0, -0.1), 0.9) == c[2], "行人在 %s 應讓＝%s" % [c.slice(0, 2), c[2]])
	crowd.peds[0].moving = true
	check(not crowd.must_yield(Vector2(0, 5), Vector2(0, 4), 0.9), "還沒開進穿越道不算")
	crowd.free()



## 支線道越線：幹線道來車快到了要讓；還遠、停著、同在支線道的不算
func test_yield_major(path: String) -> void:
	var m := LaneMap.load_json(path)
	var t := Traffic.new()
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	t.setup(m, sig)
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var minor := -1
	var major := -1
	for i in t._lane.size():
		if t._lane[i].ctrl == "yield" and t._lane[i].len > 20.0:
			for k in t._lane.size():
				if t._lane[k].j1 == t._lane[i].j1 and t._lane[k].ctrl == "" and t._lane[k].len > 60.0:
					minor = i
					major = k
	check(minor >= 0, "應找得到讓路路口")
	var l: Dictionary = t._lane[minor]
	for c in [[major, 15.0, 10.0, true], [major, 50.0, 10.0, false], [major, 15.0, 0.0, false], [minor, 15.0, 10.0, false]]:   # 車道、離路口、車速、應違規
		t.npcs.clear()
		t._spawn(c[0], t._lane[c[0]].len - c[1], false)
		t.npcs[0].speed = c[2]
		var e := RuleEngine.new(rules, m, func(_g): return "G")
		e.major_coming = t.major_coming
		var d: Vector2 = l.end_dir
		var ids := _drive(e, l.end - d * 8.0, l.end + d * 1.0, atan2(-d.x, -d.y))
		check(("no_yield_major" in ids) == c[3], "%s 應違規＝%s，得到 %s" % [c.slice(1, 3), c[3], ids])
	t.free()
	sig.free()


## 高架橋：同一位置橋上、橋下各查各的車道、標線與高度；橋上的車不會被判橋下的紅燈
func test_levels() -> void:
	var m := LaneMap.load_json("res://maps/test_intersection.json")
	var line := [[4.95, 60, 10.0], [4.95, -60, 10.0]]
	m.lanes.append({"id": "deck", "type": "through", "center": Geom.to_pts(line), "ys": Geom.to_ys(line), "hw": "motorway", "oneway": true})
	m._index("lanes", m.lanes.size() - 1, m.lanes[-1].center, m.lanes[-1].ys)
	m._add_surface({"pts": line, "wl": 5.0, "wr": 5.0})
	m._add_surface({"pts": [[4.95, 160, 0.0], [4.95, 60, 10.0]], "wl": 5.0, "wr": 5.0})
	var p := Vector2(4.95, 40)
	check(m.lane_at(p, 10.0).id == "deck" and m.lane_at(p, 0.0).id != "deck", "橋上、橋下應查到各自的車道")
	check(m.height_at(p, 0.3) == 0.0 and is_equal_approx(m.height_at(p, 9.5), 10.0), "橋上、橋下高度應分開")
	check(is_equal_approx(m.height_at(Vector2(4.95, 110), 4.5), 5.0), "匝道中間應為一半高度")
	check(m.height_at(Vector2(30, 0), 10.0) == 10.0, "橋面外緣查不到路面時應維持高度")
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_signal = "R"
	for y in [0.0, 10.0]:
		var e := RuleEngine.new(rules, m, func(_g): return _signal)
		var a := _snap(Vector2(4.95, 16), 0.0, 0.0, {"pos": Vector3(4.95, y, 16)})
		var b := _snap(Vector2(4.95, 14), 0.0, 0.1, {"pos": Vector3(4.95, y, 14)})
		check(e.step(a, b).any(func(v): return v.id == "red_light") == (y == 0.0), "高度 %d 的紅燈判定錯誤" % y)
	_signal = "G"


func test_signals() -> void:
	var sig := SignalSystem.new()
	sig.setup([{"id": "J9", "offset": 5, "heads": [{"group": "J9:A", "yaw": 0.0, "pole": [5, 0], "head": [0, 0]}],
		"cycle": [{"t": 10, "A": "G", "B": "R"}, {"t": 3, "A": "Y", "B": "R"}, {"t": 7, "A": "R", "B": "G"}]}])
	sig.clock = 0.0
	check(sig.state("J9:A") == "G", "偏移 5 秒時 A 應為綠燈")
	check(not sig.can_cross("J9:B") and not sig.can_cross("unknown"), "缺少車用燈頭仍須依時制等紅燈，未知群組不可通行")
	# 倒數：t=5 時 A 綠燈剩 5 秒；B 紅燈到綠燈還有 5+3 秒；黃燈時 A 到下次綠燈 = 黃燈剩餘 + B 綠燈 7 秒
	check(sig.countdown("J9:A") == ["G", 5.0], "綠燈倒數應為綠燈剩餘秒數")
	check(sig.countdown("J9:B") == ["R", 8.0], "紅燈倒數應算到綠燈亮起")
	sig.clock = 6.0
	check(sig.countdown("J9:A") == ["Y", 9.0], "黃燈時倒數應算到下次綠燈")
	sig.clock = 0.0
	var crowd := Crowd.new()
	var map := LaneMap.new()
	map.data = {"curbs": []}
	crowd.setup(map, sig)
	crowd._refresh = 100.0
	for x in [-3.0, 3.0]:
		var path := PackedVector2Array([Vector2(x, 1), Vector2(x, 30)])
		crowd._near_curbs.append({"pts": path, "path": path, "mid": path[0]})
	check(crowd._spawn_crosser({"a": Vector2(-3,0), "b": Vector2(3,0), "walk": "J9:B"}), "穿越道應銜接人行道")
	var ped: Dictionary = crowd.peds[0]
	var start: Vector2 = ped.pos
	ped.speed = 1.0
	crowd.step(1, Vector2.ZERO)
	check(not ped.moving and ped.pos == start, "紅燈停在路緣")
	sig.clock = 14.0
	crowd.step(1, Vector2.ZERO)
	check(not ped.moving, "綠燈剩一秒時不應起步")
	sig.clock = 8.0
	crowd.step(1, Vector2.ZERO)
	crowd.step(2, Vector2.ZERO)
	check(ped.moving and ped.pos != start, "綠燈起步")
	sig.clock = 0.0
	crowd.step(4, Vector2.ZERO)
	sig.clock = 9.0
	crowd.step(2, Vector2.ZERO)
	check(ped.pos.x == ped.target.x and ped.pos.y > 1, "途中轉紅仍走完，抵達對側後沿人行道走，不折返")
	crowd.free()
	sig.clock = 6.0
	check(sig.state("J9:A") == "Y", "時鐘 6（+5＝11）時 A 應為黃燈")
	sig.override_clock = 9.0
	check(sig.state("J9:A") == "R" and sig.state("J9:B") == "G", "重播時鐘應覆蓋目前時鐘")
	sig.free()


const BIG_MAP := "res://maps/taiwan.json"


func test_city_map(path: String) -> void:
	var m := LaneMap.load_json(path)
	check(m.lanes.size() > 400 and m.lines.size() > 400, "%s 應有足夠的車道與標線" % path)
	var three: int = m.data.signals.filter(func(s): return s.cycle[0].has("C")).size()
	check(three > 0, "%s 應有斜路造成的三時相路口" % path)
	var multi_green := 0
	for sg in m.data.signals:
		for c in sg.cycle:
			if c.values().count("G") > 1:   # 不同方向的車流同時綠燈會互撞
				multi_green += 1
	check(multi_green == 0, "%s 同一時間只能有一個方向綠燈（%d 處）" % [path, multi_green])
	var groups := {}
	for s in m.data.signals:
		for h in s.heads:
			groups[h.group] = true
			groups[h.get("left", h.group)] = true
	var orphan := m.stop_lines.filter(func(s): return not groups.has(s.group) and s.ctrl == "")
	check(orphan.is_empty(), "每條停止線都應對應到號誌群組或無號誌管制（孤兒 %d 條）" % orphan.size())
	# 無號誌路口的每種管制每張圖至少一處
	var ctrls := {}
	for s in m.stop_lines:
		ctrls[s.ctrl] = true
	for c in ["stop", "yield", "flash_red"]:
		check(ctrls.has(c), "%s 應有 %s 管制的無號誌路口" % [path, c])
	var kinds := {}
	for g in m.data.signs:
		kinds[g.kind] = true
	for f in m.data.flashers:
		kinds[f.color] = true
	for k in ["stop", "yield", "Y", "R"]:
		check(kinds.has(k), "%s 應有 %s 的標誌或閃光號誌" % [path, k])
	check(not m.boxes.is_empty() and not m.data.yield_lines.is_empty(), "%s 應有網狀線與讓路線" % path)
	check(m.lines.any(func(l): return l.style == "red"), "%s 應有路口紅線" % path)
	check(m.data.curbs.any(func(c): return c.get("island", false)) and not m.hatches.is_empty(), "%s 應有中央分隔島與槽化線" % path)
	check(not m.waits.is_empty() and m.stop_lines.any(func(l): return l.two_stage), "%s 應有兩段式左轉待轉區" % path)
	# 有號誌、有禁行機車車道又能左轉的進入方向，沒有待轉區的話，機車走的外側車道不能標示可以左轉（盡頭只能左轉的除外）
	var approach := {}
	for lane in m.data.lanes:
		if lane.group != "" and not String(lane.hw).begins_with("motorway"):
			var key := String(lane.id).get_slice("_", 0)
			var a: Dictionary = approach.get_or_add(key, {"ban": false, "left": false, "wait": false, "straight": false})
			a.ban = a.ban or lane.no_scooter
			a.straight = a.straight or "S" in String(lane.get("turns", ""))
			a.left = a.left or not lane.no_scooter and "L" in String(lane.get("turns", ""))
			a.wait = a.wait or lane.has("wait")
	var missing := approach.keys().filter(func(k): return approach[k].ban and approach[k].straight and approach[k].left and not approach[k].wait)
	check(missing.is_empty(), "%s 應劃待轉區的進入方向沒有劃：%s" % [path, missing])
	# 主幹道的快車道全部禁行機車；單向兩車道以上的幹道，沿線路口都有號誌
	var fast: Array = m.data.lanes.filter(func(l): return l.hw in ["primary", "trunk"] and l.i < l.n - 1)
	check(not fast.is_empty() and fast.all(func(l): return l.no_scooter), "%s 主幹道快車道應全部禁行機車" % path)
	var legs := {}
	for l in m.data.lanes:
		if l.i <= 0:
			for j in [l.j0, l.j1]:
				legs.get_or_add(j, {})[String(l.id).get_slice("_", 0).trim_suffix("f").trim_suffix("b")] = true
	var dark: Array = m.data.lanes.filter(func(l): return l.hw in ["primary", "trunk", "secondary"] and l.n >= 2 and l.group == "" and l.j1 != "" and legs.get(l.j1, {}).size() >= 3)
	check(dark.is_empty(), "%s 多線幹道的路口都應有號誌，缺 %s" % [path, dark.map(func(l): return l.id)])
	check(m.data.signs.any(func(g): return g.kind == "two_stage"), "%s 應有遵20 標誌" % path)
	# 出生點：每次隨機、在一般車道上；可以指定座標或路名
	var seen := {}
	for k in 40:
		var sp := m.pick_spawn()
		var on := m.lane_at(Geom.v2(sp.pos), sp.pos.y)
		check(not on.is_empty() and not on.hw.begins_with("motorway") and not on.no_scooter
			and Geom.forward_of(sp.yaw).dot(Geom.dir_at(on.center, Geom.v2(sp.pos))) > 0.9, "%s 出生點應順著一般車道：%s" % [path, sp])
		seen[sp.pos] = true
	check(seen.size() > 25, "%s 出生點應每次不同（40 次只有 %d 處）" % [path, seen.size()])
	check(Geom.v2(m.pick_spawn("-308, -53").pos).distance_to(Vector2(-308, -53)) < 4.0, "應可用座標指定出生點")
	for city in m.towns:
		for k in 5:
			check(Geometry2D.is_point_in_polygon(Geom.v2(m.pick_spawn(city).pos), m.towns[city]), "選「%s」應出生在城市範圍內" % city)
	check(m.towns.size() == 6, "應有 6 個城市可選（%d）" % m.towns.size())
	for road in ["國道1號"]:
		var sp := m.pick_spawn(road)
		check(sp.pos.y > 9.0, "應可用路名指定出生點（%s 高度 %.1f）" % [road, sp.pos.y])
	# 空間索引：附近查詢結果應包含暴力搜尋找到的所有穿越
	var l: Dictionary = m.lines[m.lines.size() / 2]
	var mid: Vector2 = (l.pts[0] + l.pts[1]) / 2
	var n: Vector2 = (l.pts[1] - l.pts[0]).normalized()
	var p1 := mid + Vector2(-n.y, n.x) * 2
	var p2 := mid - Vector2(-n.y, n.x) * 2
	var brute := m.lines.filter(func(x): return Geom.polyline_crossing(x.pts, p1, p2) >= 0).size()
	var indexed := m.near("lines", p1, p2).filter(func(x): return Geom.polyline_crossing(x.pts, p1, p2) >= 0).size()
	check(brute >= 1 and brute == indexed, "空間索引應找到所有穿越的標線（暴力 %d、索引 %d）" % [brute, indexed])


## 人行道、分隔島的路緣壓得過去：偵測得到、島面有高度
func test_curbs(path: String) -> void:
	var m := LaneMap.load_json(path)
	var walk: PackedVector2Array = Geom.to_pts(m.data.curbs.filter(func(c): return c.major and not c.has("kind"))[0].pts)
	var d := walk[0].direction_to(walk[1])
	var mid := (walk[0] + walk[1]) / 2
	var out := Vector2(-d.y, d.x)
	check(m.crosses_curb(mid - out, mid + out) and not m.crosses_curb(mid - out, mid - out * 0.5), "壓過人行道路緣應偵測得到")
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	for kind in ["car"]:
		for up in [true, false]:
			var e := RuleEngine.new(rules, m, func(_g): return "G")
			var a := _snap(mid - out * (0.2 if up else -0.2), 0.0, 0.0, {"kind": kind})
			var b := _snap(mid + out * (0.2 if up else -0.2), 0.0, 0.1, {"kind": kind})
			var ids := e.step(a, b).map(func(v): return v.id)
			check(ids == (["sidewalk"] if up else []), "%s %s人行道，得到 %s" % [kind, "開上" if up else "開下", ids])
	check(m.height_at(mid + out * 2.0, 0.0) == 0.0, "人行道與路面同高")
	var isle: PackedVector2Array = m._islands[0][1]
	var tri := Geometry2D.triangulate_polygon(isle)
	check(is_equal_approx(m.height_at((isle[tri[0]] + isle[tri[1]] + isle[tri[2]]) / 3, 0.0), MapBuilder.CURB_H), "分隔島島面應比路面高")


## 偏心式左轉車道：打左方向燈從內側車道開進去不違規，不打燈要抓得到；NPC 會進去並左轉
func test_left_bays(path: String) -> void:
	var m := LaneMap.load_json(path)
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var bays := m.lanes.filter(func(l): return l.id.ends_with("_bay"))
	check(bays.size() > 80, "幹道號誌路口應有偏心式左轉車道（%d 條）" % bays.size())
	for l in bays:
		for turn in [-1, 0]:
			var e := RuleEngine.new(rules, m, func(_g): return "G")
			var ids := []
			var prev := {}
			for i in l.center.size() - 1:
				var d: Vector2 = l.center[i].direction_to(l.center[i + 1])
				for k in 10:
					var cur := _snap(l.center[i].lerp(l.center[i + 1], k / 10.0), atan2(-d.x, -d.y), (i * 10 + k) * 0.1, {"turn": turn, "turn_age": 5.0})
					if not prev.is_empty():
						ids.append_array(e.step(prev, cur).map(func(v): return v.id))
					prev = cur
			check(ids == ([] if turn else ["lane_change_no_signal"]), "%s 開進左轉車道（方向燈 %d）得到 %s" % [l.id, turn, ids])
	# 扭扭路：沿車道線走不違規；照路段中間的方向直直開，路口前會壓過偏移的車道線
	var twisted: Array = m.data.lanes.filter(func(l): return l.get("twist", false) and l.i == 1)
	check(twisted.size() >= 25, "幹道應有扭扭路（%d 處）" % twisted.size())
	for l in twisted:
		var c := Geom.to_pts(l.center)
		var curve := Curve2D.new()
		for p in c:
			curve.add_point(p)
		var bay_len: float = m.lanes[m.lanes.find_custom(func(x): return x.id == l.id.get_slice("_", 0) + "_bay")].center[0].distance_to(c[-1])
		var from := curve.sample_baked(curve.get_baked_length() - bay_len - 3.0)
		var dir := (from - curve.sample_baked(curve.get_baked_length() - bay_len - 8.0)).normalized()
		var follow := _drive(RuleEngine.new(rules, m, func(_g): return "G"), c[0], c[0], atan2(-dir.x, -dir.y), {}, 0.0, 1)
		var e := RuleEngine.new(rules, m, func(_g): return "G")
		var prev := {}
		for s in range(0, int(curve.get_baked_length()), 1):
			var p := curve.sample_baked(s)
			var cur := _snap(p, atan2(-dir.x, -dir.y), s * 0.1, {})
			if not prev.is_empty():
				follow.append_array(e.step(prev, cur).map(func(v): return v.id))
			prev = cur
		check(follow.is_empty(), "%s 沿扭扭路的車道走不應違規，得到 %s" % [l.id, follow])
		var straight := _drive(RuleEngine.new(rules, m, func(_g): return "G"), from, from + dir * (bay_len - 8.0), atan2(-dir.x, -dir.y))
		check("lane_change_no_signal" in straight, "%s 直直開應判未打方向燈，得到 %s" % [l.id, straight])
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var bay: int = t._ids[bays[0].id]
	check(not t._next[bay].is_empty() and t._next[bay].all(func(o): return o.turn == -1), "左轉車道只能左轉")
	check(not t._next.any(func(opts): return opts.any(func(o): return t._lane[o.lane].i < 0)), "路口不應直接接到對面的左轉車道")
	var inner: int = t._by_slot[t._lane[bay].key + ":0"]
	t._spawn(inner, t._lane[inner].from - 5.0, false)
	var n: Dictionary = t.npcs[0]
	n.bay = true
	var last: Vector2 = n.pos
	var jump := 0.0
	var me := {"pos": n.pos - n.dir * 60.0, "dir": n.dir, "half": Vector2(0.9, 2.25), "speed": 0.0}
	for f in 180:
		t.step(1.0 / 60, me, PackedVector2Array())
		t.npcs = [n]
		jump = maxf(jump, n.pos.distance_to(last))
		last = n.pos
	check(n.lane == bay or n.link or n.turn == -1, "NPC 應開進左轉車道")
	check(jump < 0.6, "NPC 進左轉車道位置要連續（最大一步 %.2fm）" % jump)
	t.free()
	sig.free()


## 快慢車道分隔：分隔島整段連續；快車道不右轉、慢車道不左轉；NPC 只在路口匯出匯入，不壓到分隔島，照著開也不違規
func test_slow_lanes(path: String) -> void:
	var m := LaneMap.load_json(path)
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var seps: Array = m.data.curbs.filter(func(c): return c.get("sep", false)).map(func(c): return Geom.to_pts(c.pts))
	var wrong := 0
	var broken := 0
	var cross := {}   # "起點車道>終點車道" -> 換的方向
	for i in t._lane.size():
		var l: Dictionary = t._lane[i]
		if l.part == "":
			continue
		var bad := 1 if l.part == "fast" else -1
		check(not t._next[i].any(func(o): return o.turn == bad), "%s 不應能往%s轉" % [m.lanes[i].id, "右" if bad == 1 else "左"])
		for k in m.lanes.size():
			if m.lanes[k].j0 == m.lanes[i].j1 and m.lanes[i].j1 != "":
				wrong += _turn_ids(rules, m, i, k, bad).count("fast_slow_turn")
		if l.part == "slow":   # 路段中間每一處的左邊都要有分隔島
			for s in range(4, int(l.len) - 4, 4):
				var p: Vector2 = l.curve.sample_baked(s)
				var d: Vector2 = (l.curve.sample_baked(s + 1.0) - p).normalized()
				var at: Vector2 = p + Vector2(d.y, -d.x) * (1.65 + 1.1)
				broken += 0 if seps.any(func(q): return Geometry2D.is_point_in_polygon(at, q)) else 1
		for j in 30:
			t.npcs.clear()
			t._spawn(i, l.len - 1.0, false)
			if t.npcs[0].cross != 0:
				cross["%d>%d" % [i, t.npcs[0].next]] = t.npcs[0].cross
	check(broken == 0, "快慢車道分隔島中間不應斷開（%d 處）" % broken)
	check(wrong > 50, "快車道右轉、慢車道左轉應違規（%d 筆）" % wrong)
	check(cross.values().count(1) > 20 and cross.values().count(-1) > 20, "NPC 應能在路口匯出、匯入（%d 種）" % cross.size())
	for key in cross:
		var from := int(key.get_slice(">", 0))
		var to := int(key.get_slice(">", 1))
		check(t._lane[from].part != t._lane[to].part, "%s 應換到另一側" % key)
		var c := t._link(from, to, false)
		var ids := []
		var e := RuleEngine.new(rules, m, func(_g): return "G")
		var prev := {}
		for s in range(0, int(c.get_baked_length()) - 1):
			var p := c.sample_baked(s)
			var d := (c.sample_baked(s + 1.0) - p).normalized()
			var body := PackedVector2Array()
			for q in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
				body.append(p + d * 2.25 * q.y + Vector2(-d.y, d.x) * 0.9 * q.x)
			for q in seps:
				if q[0].distance_to(p) < 250.0:
					check(Geometry2D.intersect_polygons(body, q).is_empty(), "NPC 過路口 %s 換車道時壓到分隔島 %s" % [m.lanes[from].id, p])
			var cur := _snap(p, atan2(-d.x, -d.y), s * 0.1, {"turn": cross[key], "turn_age": 5.0})
			if not prev.is_empty():
				ids.append_array(e.step(prev, cur).map(func(v): return v.id))
			prev = cur
		check(ids.is_empty(), "%s 在路口打燈換車道不應違規，得到 %s" % [m.lanes[from].id, ids])
	t.free()
	sig.free()


# ---------- NPC ----------

## 玩家停在車道中：後車閃燈按喇叭後換道繞過；玩家急煞：跟太近的後車追撞，保持距離的不會
func test_rear_traffic(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var lane := -1
	for i in t._lane.size():   # 找一條又長又直、有左側同向車道的最外側車道
		var l: Dictionary = t._lane[i]
		if l.n >= 2 and l.part == "" and l.i == l.n - 1 and l.len > 150.0 and l.start.distance_to(l.end) > l.len - 1.0:
			lane = i
			break
	check(lane >= 0, "應找得到測試用的直線多車道")
	var c: Curve2D = t._lane[lane].curve
	var dir: Vector2 = t._lane[lane].start_dir
	var me := {"pos": c.sample_baked(70.0), "dir": dir, "half": Vector2(0.9, 2.25), "speed": 0.0}
	t._spawn(lane, 40.0, false)
	var n: Dictionary = t.npcs[0]
	n.tailgate = false
	var honked := false
	for f in 1200:   # 20 秒
		t.step(1.0 / 60, me, PackedVector2Array())
		honked = honked or n.flash > 0.0
		t.npcs = t.npcs.filter(func(x): return x.id == n.id)   # 只留這台，避免補進來的車干擾
	check(honked, "被擋住的後車應閃燈按喇叭")
	check(n.lane != lane, "後車應換到隔壁車道繞過")
	check((n.pos - me.pos).dot(dir) > 0.0, "後車換道後應開過玩家（相對位置 %.1f）" % (n.pos - me.pos).dot(dir))
	check(t.take_rear_end().is_empty(), "換道繞過不應追撞")
	for tailgate in [true, false]:
		t.npcs.clear()
		t._lead_hist.clear()
		me.speed = 12.0
		me.pos = c.sample_baked(40.0)
		t._spawn(lane, 30.0, false)
		var b: Dictionary = t.npcs[0]
		b.s = 40.0 - 2.25 - b.half.y - 2.0   # 車型隨機，依車長放在玩家後方 2m
		t._place(b)
		b.tailgate = tailgate
		b.speed = 12.0
		b.vmax = 14.0
		var hit := false
		for f in 300:   # 前 2 秒同速前進，再用玩家的煞車力道（15m/s²）急煞
			if f > 120:
				me.speed = maxf(0.0, me.speed - 15.0 / 60)
			me.pos += dir * me.speed / 60
			t.step(1.0 / 60, me, PackedVector2Array())
			t.npcs = t.npcs.filter(func(x): return x.id == b.id)
			var rear := t.take_rear_end()   # 每幀都要取走，不能放在 or 後面被短路
			hit = hit or not rear.is_empty()
		check(hit == tailgate, "急煞時%s的後車%s追撞" % ["跟太近" if tailgate else "保持距離", "應" if tailgate else "不應"])
	t.free()
	sig.free()


## 路口轉彎前：會打燈的 NPC 打對方向，不打燈的整路不亮
func test_npc_signals(path: String) -> void:
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	var t := Traffic.new()
	t.setup(m, sig)
	for turn in [-1, 1]:
		var lane := -1
		for i in t._lane.size():
			if t._lane[i].len > 60.0 and t._lane[i].ctrl == "" and t._lane[i].n == 1 and t._next[i].any(func(o): return o.turn == turn):
				lane = i
				break
		check(lane >= 0, "應找得到能轉彎的車道")
		for signals in [true, false]:
			t.npcs.clear()
			t._spawn(lane, t._lane[lane].len - 40.0, false)
			var n: Dictionary = t.npcs[0]
			var o: Dictionary = t._next[lane].filter(func(x): return x.turn == turn)[0]
			n.next = o.lane
			n.next_turn = turn
			n.signals = signals
			var lit := false
			var far := {"pos": n.pos - n.dir * 60.0, "dir": n.dir, "half": Vector2(0.9, 2.25), "speed": 0.0}
			for f in 600:
				t.step(1.0 / 60, far, PackedVector2Array())
				t.npcs = [n]
				if n.link:
					break
				lit = lit or n.blink_dir == turn and fmod(n.blink, 0.8) > 0.4
			check(lit == signals, "轉 %d 前%s的 NPC 方向燈亮＝%s" % [turn, "會打燈" if signals else "不打燈", lit])
	t.free()
	sig.free()


## 紅燈排隊：汽車車頭停在停等區後，愛鑽的機車從車縫鑽到停等區，途中不碰到任何車（含停著的玩家）
func test_filtering(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var lane := -1
	for i in t._lane.size():
		var l: Dictionary = t._lane[i]
		if l.n >= 2 and l.i == l.n - 1 and l.part == "" and l.front != l.end and l.len > 90.0 and l.start.distance_to(l.end) > l.len - 0.5 and not t._lane[t._by_slot["%s:%d" % [l.key, l.i - 1]]].no_scooter:
			lane = i
			break
	check(lane >= 0, "應找得到有停等區的直線多車道")
	var l: Dictionary = t._lane[lane]
	var inner: int = t._beside(l, -1)
	var reached := 0
	for try in 5:
		t.npcs.clear()
		for k in 3:
			t._spawn(lane, l.len - 4.0 - k * 9.0, false)
			t._spawn(inner, t._lane[inner].len - 4.0 - k * 9.0, false)
		for n in t.npcs:
			n.wander = INF
			n.bay = false
		t._lane[inner].bay = -1
		var me := {"pos": l.curve.sample_baked(l.len - 33.0), "dir": l.end_dir, "half": Vector2(0.9, 2.25), "speed": 0.0}
		for k in 5:
			t._spawn(lane if k % 2 == 0 else inner, l.len - 45.0 - k * 5.0, true)
		var keep: Array = t.npcs.duplicate()
		for n in keep:
			if n.scooter:
				n.weave = true
				n.wander = INF
			else:
				n.speed = 0.0
		var hits := 0
		while sig.state(l.group) == "R":   # 轉到剛變紅的那一刻
			sig.clock += 0.5
		while sig.state(l.group) != "R":
			sig.clock += 0.5
		var red := sig.clock   # 時鐘停在紅燈，讓所有機車有時間鑽到前面
		for f in 1500:
			sig.clock = red
			t.step(1.0 / 60, me, PackedVector2Array())
			t.npcs = keep.duplicate()
			if f % 6 == 0:
				for a in keep.size():
					hits += int(keep[a].scooter and Geom.obb_overlap(keep[a].pos, keep[a].dir, keep[a].half, me.pos, me.dir, me.half))
					for b in range(a + 1, keep.size()):
						hits += int(Geom.obb_overlap(keep[a].pos, keep[a].dir, keep[a].half, keep[b].pos, keep[b].dir, keep[b].half))
		var over := keep.filter(func(n): return not n.scooter and (n.pos - l.end).dot(l.end_dir) + n.half.y > 0.05).size()
		var front := keep.filter(func(n): return n.scooter and (n.pos - l.end).dot(l.end_dir) > 0.0).size()
		check(over == 0, "汽車車頭不應壓進停等區（%d 台）" % over)
		reached += front
		check(hits == 0, "鑽車縫不應碰到其他車（%d 次）" % hits)
	check(reached >= 13, "過半的機車應鑽到停等區（五輪共 %d／25 台）" % reached)
	t.free()
	sig.free()


## 剛變黃燈、煞得住的距離：搶快的在變紅前通過，其他的停下
func test_rush_yellow(path: String) -> void:
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var lane := -1
	for i in t._lane.size():
		if t._lane[i].group != "" and t._lane[i].len > 60.0 and t._next[i].any(func(o): return o.turn == 0):
			lane = i
			break
	var l: Dictionary = t._lane[lane]
	while sig.state(l.group) == "Y":
		sig.clock += 0.01
	while sig.state(l.group) != "Y":
		sig.clock += 0.01
	var yellow := sig.clock
	check(is_equal_approx(snappedf(sig.phase_left(l.group), 0.1), 3.0), "黃燈剛亮應剩 3 秒（%.2f）" % sig.phase_left(l.group))
	for rush in [true, false]:
		sig.clock = yellow
		t.npcs.clear()
		t._spawn(lane, l.len - 27.0, false)
		var n: Dictionary = t.npcs[0]
		n.rush = rush
		n.runs_red = false   # 郊區車道的駕駛有機率會闖紅燈
		n.vmax = 12.0
		n.speed = 12.0
		n.scan = 0.0
		n.bay = false
		n.wander = INF
		n.next_turn = 0
		n.next = t._next[lane].filter(func(o): return o.turn == 0)[0].lane
		var far := {"pos": n.pos - n.dir * 70.0, "dir": n.dir, "half": Vector2(0.9, 2.25), "speed": 0.0}
		var passed := ""
		for f in 360:
			sig.clock += 1.0 / 60
			t.step(1.0 / 60, far, PackedVector2Array())
			t.npcs = [n]
			if n.link:
				passed = sig.state(l.group)
				break
		check(passed == ("Y" if rush else ""), "%s的 NPC 遇黃燈應%s，得到「%s」" % ["搶快" if rush else "守規矩", "在變紅前通過" if rush else "停下", passed])
	t.free()
	sig.free()


## 市區車多、機車多；郊區車少、汽車比機車多，也比較不守規矩：確認橫向沒車才闖紅燈，市區不闖
func test_areas(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var total := {}
	for at in ["-308,-53", "縣道", "仰德大道"]:
		var s := m.pick_spawn(at)
		var me := {"pos": Geom.v2(s.pos), "dir": Vector2.UP, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": s.pos.y}
		t.npcs.clear()
		t.fill(me.pos, me.y)
		var bikes := t.npcs.filter(func(n): return n.scooter).size()
		total[at] = t.npcs.size()
		check((bikes > total[at] - bikes) == (at == "-308,-53"), "%s 的機車 %d、汽車 %d" % [at, bikes, total[at] - bikes])
	check(total["-308,-53"] > 3 * total["縣道"] and total["縣道"] >= 5, "市區的車應遠多於郊區 %s" % total)
	var lane := {}   # 有號誌、能直行的車道：郊區、市區各一
	for i in t._lane.size():
		var l: Dictionary = t._lane[i]
		if l.group != "" and l.len > 60.0 and l.i >= 0 and t._next[i].any(func(o): return o.turn == 0):
			lane[l.rural] = i
	var over := {}
	for rural in [false, true]:
		var quick := 0
		for k in 200:
			t.npcs.clear()
			t._spawn(lane[rural], 5.0, false)
			quick += int(t.npcs[0].pace > 1.1)
			check(rural or not (t.npcs[0].runs_red or t.npcs[0].rolls), "市區的 NPC 不應闖紅燈或不停車再開")
		over[rural] = quick
	check(over[false] == 0 and over[true] > 50, "郊區才有明顯超速的車 %s" % over)
	var l: Dictionary = t._lane[lane[true]]
	while sig.state(l.group) == "R":
		sig.clock += 0.1
	while sig.state(l.group) != "R":   # 停在剛變紅
		sig.clock += 0.1
	var red := sig.clock
	for busy in [false, true]:   # 橫向有玩家開過來就不闖
		sig.clock = red
		t.npcs.clear()
		t._spawn(lane[true], l.len - 30.0, false)
		var n: Dictionary = t.npcs[0]
		n.runs_red = true
		n.bay = false
		n.next_turn = 0
		n.next = t._next[lane[true]].filter(func(o): return o.turn == 0)[0].lane
		var side := Vector2(-l.end_dir.y, l.end_dir.x)
		var me := {"pos": l.end + side * 40.0 if busy else n.pos - n.dir * 100.0, "dir": -side if busy else n.dir, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": n.y}
		for f in 480:
			t.step(1.0 / 60, me, PackedVector2Array())
			t.npcs = [n]
			if n.link:
				break
		check(n.link != busy, "郊區想闖紅燈的車，橫向%s應%s" % ["有車" if busy else "沒車", "停下" if busy else "通過"])
	t.free()
	sig.free()


## 玩家停在路口出口：從各方向開過來的 NPC，車頭還沒對正也要看得到、煞得住
func test_player_after_junction(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var tried := 0
	var hit := 0
	for i in range(0, t._lane.size(), 9):
		var l: Dictionary = t._lane[i]
		if l.motorway or l.i < 0 or l.len < 40.0 or l.group != "" or l.ctrl != "":
			continue
		var opts: Array = t._next[i].filter(func(o): return o.turn != 2 and t._lane[o.lane].len > 20.0)
		if opts.is_empty():
			continue
		var to: Dictionary = t._lane[opts[0].lane]
		var p: Vector2 = to.curve.sample_baked(10.0)
		var me := {"pos": p, "dir": (to.curve.sample_baked(11.0) - p).normalized(), "half": Vector2(0.9, 2.25), "speed": 0.0, "y": LaneMap.y_on(to.pts, to.ys, p)}
		for scooter in [false, true]:
			if scooter and (l.no_scooter or to.no_scooter):
				continue
			t.npcs.clear()
			t._spawn(i, l.len - 35.0, scooter)
			var n: Dictionary = t.npcs[0]
			n.merge({"next": opts[0].lane, "next_turn": opts[0].turn, "two": 0, "cross": 0, "bay": false, "wander": INF, "tailgate": true, "speed": n.vmax}, true)
			tried += 1
			for f in 480:
				t.step(1.0 / 60, me, PackedVector2Array())
				t.npcs = [n]
				if Geom.obb_overlap(n.pos, n.dir, n.half, me.pos, me.dir, me.half):
					hit += 1
					break
				if f > 60 and n.speed < 0.05:
					break
	check(tried > 50 and hit == 0, "停在路口出口的玩家不應被撞（%d 次中撞到 %d 次）" % [tried, hit])
	t.free()
	sig.free()


## 撞斷號誌桿：車身碰得到、往撞擊方向倒下、其他桿子不受影響；重播倒回撞擊前要是直立的
func test_poles(path: String) -> void:
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	root.add_child(sig)
	sig.setup(m.data.signals, m.data.get("crosswalks", []), m.data.get("flashers", []), m.data.lanes)
	check(sig.poles.size() > 1000, "車用、行人與閃光號誌都要有桿子（%d 支）" % sig.poles.size())
	for thin in [false, true]:
		var i := sig.poles.find_custom(func(p): return p.thin == thin and not p.nodes.is_empty())
		var p: Dictionary = sig.poles[i]
		var dir := Vector2(0.6, 0.8)
		check(sig.pole_hit(p.pos - dir * 6.0, dir, Vector2(0.9, 2.25)) != i, "離桿子 6m 不應碰到")
		check(sig.pole_hit(p.pos - dir * 2.0, dir, Vector2(0.9, 2.25)) >= 0, "車頭壓到桿子應碰到")
		var before := {}
		for st in p.parts:
			before[st] = sig._mesh_of[st].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		sig.clock = 100.0
		sig.break_pole(i, dir)
		for st in p.parts:
			var after: PackedVector3Array = sig._mesh_of[st].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var from: int = p.parts[st][0]
			var n: int = p.parts[st][1]
			for k in range(from, from + n):   # 記下的頂點範圍真的是這支桿子（懸臂最長約 15m）
				check(Vector2(before[st][k].x, before[st][k].z).distance_to(p.pos) < 16.0, "拿錯頂點") if k % 36 == 0 else null
			check(before[st].slice(0, from) == after.slice(0, from) and before[st].slice(from + n) == after.slice(from + n), "其他桿子不應改變")
		var f: Dictionary = sig._fallen[-1]
		for c in [[99.0, false], [110.0, true]]:
			sig.override_clock = c[0]
			sig._pose_fallen()
			var top: Vector3 = f.pivot.basis * Vector3(0, 6, 0)
			check((top.y < 1.0) == c[1] and (Vector2(top.x, top.z).dot(dir) > 5.0) == c[1], "時鐘 %d 時桿子應%s（頂端 %s）" % [c[0], "倒下" if c[1] else "直立", top])
		sig.override_clock = null
		check(sig.pole_hit(p.pos, dir, Vector2(0.01, 0.01)) != i, "倒下的桿子不應再碰到")
	sig.free()


## 市區幹道有公車：到站停靠 8 秒以上再開走，後面的汽車會繞過去；郊區沒有公車
func test_buses(path: String) -> void:
	seed(1)
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	check(m.bus_stops.size() > 30, "市區幹道應有公車站（%d 個）" % m.bus_stops.size())
	for at in ["-308,-53", "縣道"]:
		var s := m.pick_spawn(at)
		var me := {"pos": Geom.v2(s.pos), "dir": Vector2.UP, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": s.pos.y}
		t.npcs.clear()
		t.fill(me.pos, me.y)
		var buses := t.npcs.filter(func(n): return n.bus)
		check(buses.size() > 0 if at == "-308,-53" else buses.is_empty(), "%s 的公車 %d 台" % [at, buses.size()])
		check(buses.all(func(n): return t._lane[n.lane].bus), "公車只在市區幹道最外側車道生成")
	var straight := m.bus_stops.filter(func(b): return m.lanes[b.lane].part == "" and t._lane[b.lane].start.distance_to(t._lane[b.lane].end) > t._lane[b.lane].len - 0.5)
	var b: Dictionary = straight[0]
	t.npcs.clear()
	t._spawn(b.lane, b.s - 35.0, false, true)
	t._spawn(b.lane, b.s - 48.0, false)
	var bus: Dictionary = t.npcs[0]
	var car: Dictionary = t.npcs[1]
	car.wander = INF
	car.bay = false
	var far := {"pos": bus.pos - bus.dir * 80.0, "dir": bus.dir, "half": Vector2(0.9, 2.25), "speed": 0.0}
	var stopped := 0.0
	var at_s := 0.0
	var passed := false
	var hit := 0
	for f in 2400:
		t.step(1.0 / 60, far, PackedVector2Array())
		t.npcs = [bus, car]
		if Traffic._at_stop(bus):
			stopped += 1.0 / 60
			at_s = bus.s
		hit += int(Geom.obb_overlap(bus.pos, bus.dir, bus.half, car.pos, car.dir, car.half))
		passed = passed or car.link or car.lane != bus.lane and car.s > bus.s
		if stopped > 0.0 and bus.stop < 0.0 and bus.speed > 3.0 or bus.link:
			break
	check(stopped > 7.5 and stopped < 16.0 and absf(at_s - b.s) < 1.0, "公車應停在站牌旁 8～15 秒（停 %.1f 秒，離站 %.1fm）" % [stopped, at_s - b.s])
	check(bus.speed > 3.0 and bus.stop < 0.0, "公車靠站後應開走")
	check(passed and hit == 0, "後車應繞過靠站的公車（繞過 %s、重疊 %d）" % [passed, hit])
	t.free()
	sig.free()


## 只有同方向、從車尾撞上才是追撞；對撞、側撞、擦撞、玩家倒車、玩家撞前車都不是
func test_crash_kind() -> void:
	var half := Vector2(0.9, 2.25)
	var up := Vector2(0, -1)
	for c in [["後車撞上來", Vector2(0.3, 4.4), up, 10.0, 5.0, true], ["停住被追撞", Vector2(-0.5, 4.4), up, 8.0, 0.0, true],
			["對撞", Vector2(0, -4.4), -up, 10.0, 10.0, false], ["從左側撞來", Vector2(-3.1, 0), Vector2(1, 0), 10.0, 5.0, false],
			["從右側撞車尾", Vector2(3.1, 1.5), Vector2(-1, 0), 10.0, 5.0, false], ["並行擦撞", Vector2(1.7, 1.0), up, 10.0, 9.0, false],
			["玩家撞前車", Vector2(0, -4.4), up, 3.0, 10.0, false], ["玩家倒車", Vector2(0, 4.4), up, 2.0, -2.0, false]]:
		var n := {"pos": c[1], "dir": c[2], "half": half, "speed": c[3]}
		var me := {"pos": Vector2.ZERO, "dir": up, "half": half, "speed": c[4]}
		check(Geom.obb_overlap(n.pos, n.dir, half, me.pos, up, half), "%s：測試位置應有接觸" % c[0])
		check(Traffic.is_rear_end(n, me) == c[5], "%s 應%s追撞" % [c[0], "判為" if c[5] else "不算"])


## 國道與山路：沿車道走高度連續；國道上的 NPC 維持在橋面、跑得到高速，機車不上國道
func test_highway(path: String) -> void:
	var m := LaneMap.load_json(path)
	var top := 0.0
	for l in m.lanes:
		if l.ys.is_empty():
			continue
		var y: float = l.ys[0]
		for i in l.center.size() - 1:
			for k in range(1, 5):
				var p: Vector2 = l.center[i].lerp(l.center[i + 1], k / 4.0)
				var next := m.height_at(p, y)
				if absf(next - lerpf(l.ys[i], l.ys[i + 1], k / 4.0)) > 0.3:
					check(false, "%s 在 %s 的路面高度 %.1f 應接近 %.1f" % [l.id, p, next, lerpf(l.ys[i], l.ys[i + 1], k / 4.0)])
					return
				y = next
		if l.hw != "motorway":
			top = maxf(top, y)
	# 沿每條國道、匝道、單行道、山路車道的中心線合法行駛，不得有違規（沒停車，停車再開除外）
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	for l in m.lanes:
		if not (l.oneway or l.hw.begins_with("motorway")) and l.ys.is_empty():
			continue
		var e := RuleEngine.new(rules, m, func(_g): return "G")
		var prev := {}
		var clock := 0.0
		for i in l.center.size() - 1:
			var a: Vector2 = l.center[i]
			var b: Vector2 = l.center[i + 1]
			var d := a.direction_to(b)
			for k in maxi(1, int(a.distance_to(b) / 2.0)):
				var u := k * 2.0 / maxf(a.distance_to(b), 2.0)
				var p := a.lerp(b, u)
				var cur := _snap(p, atan2(-d.x, -d.y), clock, {"pos": Vector3(p.x, 0.0 if l.ys.is_empty() else lerpf(l.ys[i], l.ys[i + 1], u), p.y)})
				clock += 0.2
				if not prev.is_empty():
					for v in e.step(prev, cur):
						check(v.id == "stop_sign", "%s 合法行駛卻被判 %s（%s）" % [l.id, v.id, p])
				prev = cur
	check(top > 50.0, "山路應爬到 50m 以上（最高 %.0f）" % top)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var me := {"pos": m.lanes[t._ids["ae0m1f_l1"]].center[0], "dir": Vector2.RIGHT, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 10.0}
	t.fill(me.pos, me.y)
	var fast := 0.0
	var high := 0
	for f in 1200:
		t.step(1.0 / 60, me, PackedVector2Array())
		for n in t.npcs:
			var up: bool = t._lane[n.lane].motorway and not t._lane[n.lane].ys.is_empty()
			if up and not n.link:
				high += 1
				fast = maxf(fast, n.speed)
				check(n.y > 9.9, "國道主線的 NPC 應在橋面（高度 %.1f）" % n.y) if t._lane[n.lane].limit == 100.0 else null
			if n.scooter and t._lane[n.lane].motorway:
				check(false, "NPC 機車不應上國道")
				return
	check(high > 0 and fast > 20.0, "國道應有高速車流（%d 筆、最快 %.0f m/s）" % [high, fast])
	t.free()
	sig.free()


## 停車再開的停止線前停住是正當理由；空曠路段停住不是。機車換道不進禁行機車車道
func test_stop_reason(path: String) -> void:
	var game = load("res://scripts/main.gd").new()
	game.map = LaneMap.load_json(path)
	game.signals = SignalSystem.new()
	game.signals.setup(game.map.data.signals)
	game.traffic = Traffic.new()
	game.traffic.setup(game.map, game.signals)
	game.crowd = Crowd.new()
	var t: Traffic = game.traffic
	var stop := -1
	var open := -1
	var ban := -1
	for i in t._lane.size():
		var l: Dictionary = t._lane[i]
		if l.ctrl == "stop" and l.len > 20.0:
			stop = i
		if l.len > 120.0 and l.ys.is_empty() and l.start.distance_to(l.end) > l.len - 1.0:
			open = i
			var k: int = t._by_slot.get("%s:%d" % [l.key, l.i - 1], -1)
			if l.i == l.n - 1 and k >= 0 and t._lane[k].no_scooter:
				ban = i
	check(stop >= 0 and open >= 0 and ban >= 0, "應找得到測試用車道")
	var s: Dictionary = t._lane[stop]
	check(game._stop_reason({"pos": s.end - s.end_dir * 3.0, "dir": s.end_dir}), "停車再開停止線前停住不應算無故暫停")
	var o: Dictionary = t._lane[open]
	check(not game._stop_reason({"pos": o.curve.sample_baked(o.len / 2), "dir": o.start_dir}), "空曠路段停住應算無故暫停")
	t._player = {"pos": Vector2(1e6, 1e6)}
	for scooter in [true, false]:
		t.npcs.clear()
		t._spawn(ban, 40.0, scooter)
		t._change_lane(t.npcs[0])
		check((t.npcs[0].lane == ban) == scooter, "%s換道到禁行機車車道" % ["機車不應" if scooter else "汽車應可"])
	for x in [game.crowd, game.traffic, game.signals, game._loading, game._stage, game._progress, game]:
		x.free()


## NPC 車身要保留貼圖（車窗、保桿、車燈），烤漆另成一面、逐車上色
func test_car_paint() -> void:
	for model in Traffic.CAR_MODELS:
		var mesh := VehicleVisuals.bake_car(load("res://assets/vehicles/%s.glb" % model), false)
		check(mesh.surface_get_material(0).albedo_texture != null, "%s 的車身應有貼圖" % model)
		check(mesh.surface_get_material(1).vertex_color_use_as_albedo and mesh.surface_get_array_len(1) > 0, "%s 的烤漆應能逐車上色" % model)


func test_traffic(path: String) -> void:
	seed(1)   # 車流是隨機的，固定種子失敗時才能重現
	var m := LaneMap.load_json(path)
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	t.setup(m, sig)
	var bad_left := 0
	var stuck := 0
	for i in t._lane.size():
		var l: Dictionary = t._lane[i]
		if t._next[i].is_empty():
			stuck += 1
		for o in t._next[i]:
			if o.turn == -1 and l.i != 0 and t._next[i].any(func(x): return x.turn == 0):
				bad_left += 1
	check(bad_left == 0, "只有最左車道能左轉（違反 %d 筆）" % bad_left)
	check(stuck == 0, "%s 每條車道都應接得到下一條或能迴轉（%d 條接不到）" % [path, stuck])
	var s := m.pick_spawn("-308,-53")
	var me := {"pos": Geom.v2(s.pos), "dir": Geom.forward_of(s.yaw), "half": Vector2(0.9, 2.25)}
	t.fill(me.pos)
	check(t.npcs.size() >= 60, "開局應在玩家周圍放滿 NPC（得到 %d）" % t.npcs.size())
	var scooters := t.npcs.filter(func(n): return n.scooter).size()
	check(scooters >= 3 * (t.npcs.size() - scooters), "平面道路的機車應是汽車的好幾倍（%d／%d）" % [scooters, t.npcs.size()])
	var red_runs := 0
	var overlaps := 0
	var odo := 0.0
	for f in 1200:   # 20 秒
		sig.clock += 1.0 / 60
		t.step(1.0 / 60, me, PackedVector2Array())
		for n in t.npcs:
			odo += n.speed / 60
		for n in t.npcs:
			var g: String = t._lane[n.lane].group
			# 從待轉區駛出（two == 3）看的是橫向綠燈，所屬車道仍是原方向，不算
			if n.link and n.two != 3 and n.s < n.speed / 60 + 0.01 and g != "" and sig.state(g) == "R":
				red_runs += 1
		if f % 30 == 0:
			for a in t.npcs.size():
				for b in range(a + 1, t.npcs.size()):
					var x: Dictionary = t.npcs[a]
					var y: Dictionary = t.npcs[b]
					if x.lane == y.lane and not x.link and not y.link and Geom.obb_overlap(x.pos, x.dir, x.half, y.pos, y.dir, y.half):
						overlaps += 1
						print("重疊：", f, " ", x.s, "/", y.s, " ghost ", x.ghost, "/", y.ghost, " speed ", x.speed, "/", y.speed, " scooter ", x.scooter, "/", y.scooter)
	var avg := odo / 20.0 / t.npcs.size()
	check(avg > 3.0, "NPC 平均車速應超過 3m/s（得到 %.1f）" % avg)
	check(red_runs <= 1, "NPC 不應闖紅燈（%d 次）" % red_runs)
	check(overlaps == 0, "同車道 NPC 不應重疊（%d 次）" % overlaps)
	t.free()
	sig.free()
	# 行人穿越某條路時，那條路上的車必須是紅燈：行人群組不能等於最近停止線的群組
	var same := 0
	for x in m.data.crosswalks:
		var a := Vector2(x.a[0], x.a[1])
		var b := Vector2(x.b[0], x.b[1])
		var mid := (a + b) / 2
		var best: Dictionary = {}
		var bd := 1e9
		for st in m.near("stops", mid - Vector2.ONE * 15, mid + Vector2.ONE * 15):
			if absf(st.dir.dot((b - a).normalized())) > 0.5:   # 只看會開過這條穿越道的車流
				continue
			var d := mid.distance_to((st.a + st.b) / 2)
			if d < bd:
				bd = d
				best = st
		if not best.is_empty() and bd < 12.0 and best.group == x.walk:
			same += 1
	check(same == 0, "行人綠燈時，被穿越道路的車流不可同時綠燈（%d 處衝突）" % same)


## 巷弄：沒有人行道，行人走在路面上、車來往房子那側讓；車子可以跨到對向車道
func test_alleys() -> void:
	var m := LaneMap.load_json("res://maps/taiwan.json")
	check(m.data.curbs.any(func(c): return c.has("alley")), "地圖有巷弄")
	check(not m.data.curbs.any(func(c): return c.has("alley") and c.major), "主要幹道保留人行道")
	var sig := SignalSystem.new()
	sig.setup([])
	var crowd := Crowd.new()
	crowd.setup(m, sig)
	crowd._refresh = 100.0
	var c: Dictionary = crowd._curbs.filter(func(x): return x.has("sway") and x.sway > 0.4)[0]
	crowd._spawn_walker(c)
	var n: Dictionary = crowd.peds[0]
	n.s = n.len / 2
	crowd.step(0.1, n.pos)
	var road: float = Geom.dist_to_polyline(c.pts, n.pos)
	check(road > 0.3 and road < 1.5, "行人走在巷弄路面上，離路邊 %.2f" % road)
	n.speed = 0.0
	for i in 30:
		crowd.step(0.1, n.pos, PackedVector2Array([n.pos]))
	check(n.dodge > 1.4, "車子靠近時往路邊讓")
	crowd.free()
	sig.free()
	var t := Traffic.new()
	t.setup(m, SignalSystem.new())
	var wide: Array = t._lane.filter(func(l): return l.alley and l.pair)
	check(not wide.is_empty() and wide.all(func(l): return l.lim.x < -2.0), "雙向巷弄可以跨越中線")
	check(t._lane.all(func(l): return l.alley or l.lim.x > -2.0), "其他道路不跨越中線")
	t.free()


## 綠燈箭頭：對向同時綠燈而且可以左轉的方向用圓形綠燈，其他照車道指向畫箭頭
func test_arrow_lamps() -> void:
	var sig := SignalSystem.new()
	var h := {"group": "J1:A", "yaw": 0.0, "head": [0, -10], "pole": [5, -10]}
	for c in [["LSR", true, ""], ["LS", false, "LS"], ["LR", false, "LR"], ["L", true, "L"], ["SR", true, "SR"], ["", false, ""]]:
		sig._lane_turns = {"J1:A": [["J1:A", 0, c[0], Vector2(0, 5), 1]]}
		check(sig._arrows_of(h, c[1]) == c[2], "指向 %s、對向綠燈 %s 應畫「%s」" % c)
	sig.free()


## 怪狀測試用的世界：沒有任何隨機擺放的東西，也不自動補車
func _odd_world(m: LaneMap) -> Dictionary:
	var sig := SignalSystem.new()
	sig.setup(m.data.signals)
	var t := Traffic.new()
	var crowd := Crowd.new()
	t.setup(m, sig)
	crowd.setup(m, sig)
	t.crowd = crowd
	t.density = 0.0
	var odd := Oddities.new()
	odd.setup(m, t, Vector2.ZERO)
	var placed := [odd.items.duplicate(), odd.spots.duplicate()]
	odd.items.clear()
	odd.spots.clear()
	return {"m": m, "sig": sig, "t": t, "crowd": crowd, "odd": odd, "q": Quirks.new(t, odd), "placed": placed}


func _free_world(w: Dictionary) -> void:
	w.t.quirks = null
	for k in ["odd", "t", "crowd", "sig"]:
		w[k].free()


## 找一條屬於 where 的長直車道，回傳 [車道, 中段的位置]
func _odd_lane(w: Dictionary, where: String, length := 140.0) -> Array:
	for i in w.t._ids.size():
		var l: Dictionary = w.t._lane[i]
		if l.len > length and w.odd.area(i, l.len / 2) == where and range(3).all(func(k): return w.odd._straight(i, l.len / 2 - 20.0 + k * 20.0)):
			return [i, l.len / 2]
	return []


## 走 secs 秒；me 沒給就把玩家放在旁邊看不到的地方
func _odd_run(w: Dictionary, secs: float, me: Dictionary, each := Callable()) -> void:
	for f in int(secs * 60):
		w.sig.clock += 1.0 / 60
		w.odd.step(1.0 / 60, me, false)
		w.t.step(1.0 / 60, me, PackedVector2Array())
		if each.is_valid() and each.call():
			return


func _aside(at: Vector2, dir: Vector2) -> Dictionary:
	return {"pos": at + dir.orthogonal() * -45.0, "dir": dir, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 0.0}


## 隨機擺放：市區密度約每 100 公尺一處；擋住整條車道的東西旁邊一定可以合法借道，或等一下就會走
func test_oddity_places(path: String) -> void:
	seed(3)
	var w := _odd_world(LaneMap.load_json(path))
	var items: Array = w.placed[0]
	var spots: Array = w.placed[1]
	for kind in Oddities.KINDS:
		if kind != "door":   # 車門是有人打開才出現
			check(items.any(func(o): return o.kind == kind), "整張地圖都沒有放到「%s」" % kind)
	check(spots.any(func(o): return o.s == 10.0), "應有路口轉角違停")
	for mode in ["stay", "wait", "pullout", "door", "argue"]:
		check(spots.any(func(o): return o.mode == mode), "整張地圖都沒有停車方式「%s」" % mode)
	var trapped := 0
	for s in spots:
		if s.side < 0.9 and s.mode not in ["wait", "backout"] and not w.odd.passable(s.lane, s.s):
			trapped += 1
			print("過不去：", s)
	for o in items.filter(func(x): return x.block and x.kind != "monkey"):
		var on: Dictionary = w.m.lane_at(o.pos, o.y)
		if on.is_empty() or on.hw == "motorway":
			continue
		var i: int = w.t._ids[on.id]
		var s: float = w.t._lane[i].curve.get_closest_offset(o.pos)
		var free: float = 1.65 + (o.pos - w.odd._at(i, s).pos).dot(w.odd._at(i, s).dir.orthogonal() * -1.0) - o.half.x
		if free < 2.0 and not w.odd.passable(i, s):
			trapped += 1
			print("過不去：", o)
	check(trapped == 0, "有 %d 處擋住整條車道又不能合法繞過" % trapped)
	var near := 0
	for o in items + spots:
		near += int(o.pos.length() < 40.0)
	check(near == 0, "出生點附近不應有怪狀（%d 處）" % near)
	_free_world(w)


## NPC 遇到各種占道的東西都要繞得過去，不能撞上，也不能停在後面不走
func test_oddity_passing(path: String) -> void:
	seed(5)
	var w := _odd_world(LaneMap.load_json(path))
	var t: Traffic = w.t
	for c in [["wide", ["double", "load", "row", "place", "vendor", "work", "argue", "corner"], [0, 1, 2]], ["narrow", ["row", "wait", "place", "vendor", "tent", "pole", "corner"], [0, 1]],
			["closed", ["edge"], [0, 1]], ["rural", ["vendor", "pole", "row"], [0, 1]], ["hill", ["rock"], [0, 1]], ["motorway", ["mattress", "pallet"], [0]]]:
		var at := _odd_lane(w, c[0], 90.0 if c[0] == "hill" else 140.0)
		check(not at.is_empty(), "找不到「%s」路段" % c[0])
		if at.is_empty():
			continue
		for what in c[1]:
			for who in c[2]:   # 0 汽車、1 機車、2 公車
				t.npcs.clear()
				w.odd.items.clear()
				w.odd.spots.clear()
				w.odd.put(what, at[0], 10.0 if what == "corner" else at[1])
				var spot: Dictionary = w.odd._at(at[0], at[1])
				var me := _aside(spot.pos, spot.dir)
				me.y = spot.y
				w.odd.look(me.pos)
				t._player = me
				w.q.fill()
				var stay: Array = t.npcs.duplicate()
				t._spawn(at[0], 1.0 if what == "corner" else maxf(at[1] - 55.0, 6.0), who == 1, who == 2)
				var n: Dictionary = t.npcs[-1]
				n.merge({"quirk": "", "weave": false, "wander": INF, "stop": -1.0}, true)
				var goal: Vector2 = spot.pos + spot.dir * 22.0
				var state := {"passed": false, "hit": 0}
				_odd_run(w, 45.0, me, func():
					for o in w.odd._near:
						state.hit += int(o.block and Geom.obb_overlap(n.pos, n.dir, n.half - Vector2.ONE * 0.05, o.pos, o.dir, o.half))
					for o in stay:
						state.hit += int(o.parked > 0.0 and Geom.obb_overlap(n.pos, n.dir, n.half - Vector2.ONE * 0.05, o.pos, o.dir, o.half))
					state.passed = (n.pos - goal).dot(spot.dir) > 0.0 or not t.npcs.has(n) or n.lane != at[0]
					return state.passed)
				var name := "%s／%s／%s" % [c[0], what, ["汽車", "機車", "公車"][who]]
				check(state.passed, "%s：45 秒內沒有繞過去（還差 %.0f m，side %.1f，swing %d）" % [name, (goal - n.pos).dot(spot.dir), n.side, n.swing])
				check(state.hit == 0, "%s：碰到障礙 %d 幀" % [name, state.hit])
	# 兩線路上對向有來車時要等，不能硬切出去
	var at := _odd_lane(w, "narrow")
	t.npcs.clear()
	w.odd.items.clear()
	w.odd.put("tent", at[0], at[1])
	var spot: Dictionary = w.odd._at(at[0], at[1])
	w.odd.look(spot.pos)
	var n := {"side": -0.4}
	t._player = {"pos": w.odd._at(at[0], at[1] + 20.0, -3.3).pos, "dir": -spot.dir, "half": Vector2(0.9, 2.25), "speed": 11.0, "y": 0.0}
	t._spawn(at[0], at[1] - 15.0, false)
	n = t.npcs[-1]
	t._player_obs = 1
	var obs := [[n.pos, n.half, n, 0.0], [t._player.pos, t._player.half, null, 0.0]]
	check(not w.q._strip_clear(n, 0, obs, -2.5, 20.0, 0.0), "對向有來車時不應借道")
	t._player.pos = spot.pos + spot.dir * 220.0
	obs[1][0] = t._player.pos
	check(w.q._strip_clear(n, 0, obs, -2.5, 20.0, 0.0), "對向淨空時應可借道")
	_free_world(w)


## 玩家碰到路上東西的後果，以及狗、猴子、車門
func test_oddity_touch(path: String) -> void:
	seed(7)
	var w := _odd_world(LaneMap.load_json(path))
	var odd: Oddities = w.odd
	var at := _odd_lane(w, "narrow")
	for c in [["car", "cone", 12.0, ""], ["car", "vendor", 12.0, "hit_object"], ["car", "vendor", 3.0, "bump"], ["car", "flags", 12.0, ""],
			["car", "pothole", 20.0, ""], ["car", "rice", 10.0, "", true], ["car", "dog", 12.0, "hit_animal"]]:
		odd.items.clear()
		var o := odd.item(c[1], at[0], at[1], 0.0)
		odd.look(o.pos)
		var v := Vehicle.new()
		v.setup(c[0])
		v.speed = c[2]
		var p: Vector2 = o.pos - o.dir * (o.half.y + v.spec.size.z / 2 - 0.1)
		var snap := {"pos": Vector3(p.x, 0, p.y), "yaw": atan2(-o.dir.x, -o.dir.y), "speed": c[2], "brake": c.size() > 4, "steer": 0.0}
		var got := odd.touch(v, snap, snap, 20.0 / 3.6)
		check(got == c[3], "%s 以 %.0f m/s 碰到 %s 應為「%s」，得到「%s」" % [c[0], c[2], c[1], c[3], got])
		if c[1] == "cone":
			check(o.vel.length() > 3.0 and v._shake > 0.0, "三角錐應撞飛並震動")
		if c[1] == "rice":
			check(v.grip < 1.0, "稻穀上抓地力應變小")
		v.free()
	# 狗竄出時，正常反應的駕駛煞得住
	for v0 in [8.0, 14.0]:
		odd.items.clear()
		var dog := odd.item("dog", at[0], at[1], 2.1)
		var me := {"pos": dog.pos - dog.dir * 60.0 + dog.dir.orthogonal() * 2.1, "dir": dog.dir, "half": Vector2(0.9, 2.25), "speed": v0, "y": 0.0}
		odd.look(me.pos)
		var hit := false
		var since := 0.0
		for f in 900:
			odd.step(1.0 / 60, me, false)
			since += 1.0 / 60 if dog.state != "" else 0.0
			if since > 1.0 and dog.state in ["dash", "pause"]:
				me.speed = maxf(0.0, me.speed - 8.0 / 60)
			me.pos += me.dir * me.speed / 60
			hit = hit or Geom.obb_overlap(me.pos, me.dir, me.half, dog.pos, dog.dir, dog.half)
		check(since > 0.0 and not hit, "%.0f m/s：狗應竄出，1 秒內煞車應避得開（竄出 %s，撞到 %s）" % [v0, since > 0.0, hit])
	odd.items.clear()
	var ape := odd.item("monkey", at[0], at[1], 0.3, true)
	var far := {"pos": ape.pos - ape.dir * 25.0, "dir": ape.dir, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 0.0}
	odd.look(far.pos)
	for f in 120:
		odd.step(1.0 / 60, far, false)
	check(ape.state == "", "猴子離得遠不會走開")
	for f in 240:
		odd.step(1.0 / 60, far, true)
	check(ape.state == "done" and not ape.block, "按喇叭猴子應走開")
	_free_world(w)


## 每種怪習慣都要真的做得出來
func test_quirks(path: String) -> void:
	seed(9)
	var w := _odd_world(LaneMap.load_json(path))
	var t: Traffic = w.t
	var q: Quirks = w.q
	var narrow := _odd_lane(w, "narrow")
	var wide := _odd_lane(w, "wide")
	var start := func(lane: int, s: float, quirk: String, scooter := false) -> Dictionary:
		t.npcs.clear()
		t._spawn(lane, s, scooter)
		var n: Dictionary = t.npcs[-1]
		n.merge({"quirk": quirk, "mood": 0.0, "runs_red": false, "weave": false, "wander": INF, "kind": t._scooter_kinds[0] if scooter else 0, "half": t._kinds[t._scooter_kinds[0] if scooter else 0].half}, true)
		t._choose(n)
		return n
	# 迴轉：換到同一條路的對向車道
	for scooter in [false, true]:
		var n: Dictionary = start.call(narrow[0], 40.0, "uturn", scooter)
		var edge: String = t._lane[narrow[0]].edge
		var dir: Vector2 = n.dir
		var st := {"ok": false}
		_odd_run(w, 15.0, _aside(n.pos, n.dir), func():
			st.ok = not n.link and n.lane != narrow[0] and t._lane[n.lane].edge == edge and n.dir.dot(dir) < -0.9
			return st.ok)
		check(st.ok, "%s應能迴轉到對向車道" % ("機車" if scooter else "汽車"))
	# 滑手機：綠燈了還停著，按喇叭才走
	var lit: int = range(t._ids.size()).filter(func(i): return t._lane[i].group != "" and t._lane[i].i == 0 and t._lane[i].len > 80.0)[0]
	var n: Dictionary = start.call(lit, t._lane[lit].len - 4.0, "phone")
	n.speed = 0.0
	n.mood = 5.0
	while w.sig.state(t._lane[lit].group) != "G":
		w.sig.clock += 0.5
	check(q.speed(n, 9.0) == 0.0, "滑手機的人綠燈不會馬上走")
	t._player = {"pos": n.pos - n.dir * 7.0, "dir": n.dir, "half": Vector2(0.9, 2.25), "speed": 0.0, "y": 0.0}
	q.honked()
	check(q.speed(n, 9.0) == 9.0, "按喇叭後應起步")
	n = start.call(lit, t._lane[lit].len - 12.0, "hesitate")
	n.mood = 3.0
	check(q.speed(n, 9.0) < 2.0, "快到路口應猶豫慢下來")
	# 方向燈沒關、打錯邊
	n = start.call(narrow[0], 40.0, "lamp")
	q.act(n, 0.1)
	check(n.blink > 0.0, "方向燈應一直亮著")
	n = start.call(narrow[0], 40.0, "wrong_lamp")
	n.signals = true
	t._signal(n, 1, 1.0)
	check(n.blink_dir == -1, "應打錯邊")
	# 外側左轉、內側右轉
	var cuts := {"cut_left": 0, "cut_right": 0}
	for i in t._ids.size():
		for c in cuts:
			var l: Dictionary = t._lane[i]
			if l.n > 1 and l.i == (l.n - 1 if c == "cut_left" else 0):
				t.npcs.clear()
				n = start.call(i, l.len / 2, c)
				cuts[c] += int(n.next_turn == (-1 if c == "cut_left" else 1) and not t._next[i].any(func(o): return o.turn == n.next_turn))
	check(cuts.cut_left > 2 and cuts.cut_right > 5, "應有車從錯的車道轉彎（%s）" % cuts)
	# 紅燈右轉
	var right: Array = range(t._ids.size()).filter(func(i): return t._lane[i].group != "" and t._lane[i].len > 60.0 and not t._lane[i].rural and t._next[i].any(func(o): return o.turn == 1))
	n = start.call(right[0], t._lane[right[0]].len - 6.0, "red_right")
	n.next_turn = 1
	n.next = t._next[right[0]].filter(func(o): return o.turn == 1)[0].lane
	while w.sig.state(t._lane[right[0]].group) != "R":
		w.sig.clock += 0.5
	t._player_obs = 1
	t._player = _aside(n.pos, n.dir)
	t._player.pos += n.dir.orthogonal() * -200.0
	t._target_speed(n, 0, [[n.pos, n.half, n, 0.0], [t._player.pos, t._player.half, null, 0.0]])
	check(n.go, "沒車時應紅燈右轉")
	# 占用機車停等區：車頭超過汽車停止線
	var box: int = range(t._ids.size()).filter(func(i): return t._lane[i].ride_len > t._lane[i].len + 2.0 and t._lane[i].group != "" and t._lane[i].len > 60.0)[0]
	for quirk in ["", "in_box"]:
		n = start.call(box, t._lane[box].len - 30.0, quirk)
		w.sig.clock = 0.0
		for state in ["Y", "R"]:   # 等到剛轉紅燈
			while w.sig.state(t._lane[box].group) != state:
				w.sig.clock += 0.5
		_odd_run(w, 10.0, _aside(n.pos, n.dir))
		var over: float = n.s + n.half.y - n.len
		check(over > 1.0 if quirk == "in_box" else over < 0.1, "停等區：習慣「%s」車頭超過停止線 %.1f m" % [quirk, over])
	# 網狀線、切西瓜
	n = start.call(lit, 40.0, "cut_corner")
	n.link = true
	n.grid = 3.0
	n.s = n.len * 0.5
	check(q.speed(n, 9.0) == 0.0, "塞在網狀線裡應停住")
	var left: Array = range(t._ids.size()).filter(func(i): return t._next[i].any(func(o): return o.turn == -1))
	n = start.call(left[0], 10.0, "cut_corner")
	n.next = t._next[left[0]].filter(func(o): return o.turn == -1)[0].lane
	n.turn = -1
	check(q.link(n).get_baked_length() < t._link(n.lane, n.next, false).get_baked_length() - 0.2, "切西瓜的路線應比較短")
	# 靠邊停一下再走
	n = start.call(wide[0], 30.0, "dart")
	n.speed = 9.0
	var st := {"halt": false, "gone": false}
	_odd_run(w, 40.0, _aside(n.pos, n.dir), func():
		st.halt = st.halt or n.speed < 0.2 and n.side > 0.7
		st.gone = st.halt and n.speed > 3.0
		return st.gone)
	check(st.halt and st.gone, "應切到路邊停下再開走 %s" % st)
	# 逼車：貼車、超過去、切回來急煞
	var rage := {"max": 0, "slow": false}
	n = start.call(wide[0], 20.0, "rage")
	n.tailgate = true
	var l: Dictionary = t._lane[wide[0]]
	for f in 1500:
		var ps := 30.0 + f * 7.0 / 60
		if ps > l.len - 1.0:
			break
		var p: Dictionary = w.odd._at(wide[0], ps)
		p.merge({"half": Vector2(0.9, 2.25), "speed": 7.0})
		t.step(1.0 / 60, p, PackedVector2Array())
		rage.max = maxi(rage.max, n.get("rage", 0))
	check(rage.max >= 1, "逼車的人應換道超車（階段 %d）" % rage.max)
	n.rage = 2
	n.link = false
	check(q.speed(n, 12.0) < 5.0, "切到前面後應急煞")
	# 國道出口前硬切
	var mid: int = range(t._ids.size()).filter(func(i): return t._lane[i].hw == "motorway" and t._lane[i].i == 1 and t._beside(t._lane[i], 1) >= 0 and t._next[t._beside(t._lane[i], 1)].size() > 1 and t._lane[i].len > 80.0)[0]
	n = start.call(mid, t._lane[mid].len - 70.0, "exit")
	_odd_run(w, 3.0, _aside(n.pos, n.dir), func(): return n.quirk == "")
	check(n.quirk == "" and not t._lane[n.next].hw == "motorway" or t._lane[n.next].n == 1, "應從中線硬切到出口")
	# 停在路邊的車：開車門、直接切出來、倒車出巷
	for mode in ["door", "pullout", "backout"]:
		t.npcs.clear()
		w.odd.spots.clear()
		w.odd.items.clear()
		var lane: int = narrow[0]
		if mode == "backout":
			w.q.add_backouts()
			check(not w.odd.spots.is_empty(), "應有倒車出巷的車")
			lane = w.odd.spots[0].lane
			w.odd.spots = [w.odd.spots[0]]
		else:
			w.odd._spot(lane, 80.0, 1.1, "", mode)
		n = q.park(w.odd.spots[0])
		var spot: Vector2 = n.pos
		var d: Vector2 = n.dir
		var seen := {"ok": false, "gap": 0.0}
		for f in 600:
			var gap := 60.0 - f * 8.0 / 60
			t._player = {"pos": spot - d * gap - (Vector2(-d.y, d.x) if mode != "backout" else Vector2.ZERO), "dir": d, "half": Vector2(0.9, 2.25), "speed": 8.0, "y": 0.0}
			q.tend(n, 1.0 / 60)
			seen.ok = n.mode == "opened" if mode == "door" else (n.parked == 0.0 if mode == "pullout" else n.mood > 1.0)
			if seen.ok:
				seen.gap = gap
				break
		check(seen.ok and seen.gap > 12.0, "「%s」應在玩家還有 12m 以上時觸發（%.0f m）" % [mode, seen.gap])
	check(w.odd.items.size() == 0 or w.odd.items[0].kind == "door", "開車門應多一扇門")
	# 行人：闖紅燈、慢慢走、滑手機、從車陣中穿越
	w.crowd.odd = true
	check(w.crowd.dart(w.m.lanes[narrow[0]], 60.0), "應能從路中間穿越")
	var ped: Dictionary = w.crowd.peds[-1]
	var from: Vector2 = ped.pos
	for f in 900:
		w.crowd.step(1.0 / 60, from + Vector2(50, 0))
		if not w.crowd.peds.has(ped):
			break
	check(not w.crowd.peds.has(ped) and ped.pos.distance_to(from) > 5.0, "穿越的人應走到對面離開")
	var kinds := {"red": 0, "frail": 0, "phone": 0}
	w.crowd._refresh_near(Geom.v2(w.m.pick_spawn("-308,-53").pos))
	for k in 400:
		for x in w.crowd._near_xwalks.slice(0, 3):
			if w.crowd._spawn_crosser(x):
				for key in kinds:
					kinds[key] += int(w.crowd.peds[-1].has(key))
	check(kinds.values().all(func(v): return v > 5), "過馬路的怪行為都應出現（%s）" % kinds)
	_free_world(w)


## 特殊車輛都找得到地方生成，而且走得動
func test_specials(path: String) -> void:
	seed(11)
	var w := _odd_world(LaneMap.load_json(path))
	var t: Traffic = w.t
	for kind in Quirks.SPECIALS:
		var where: String = Quirks.SPECIALS[kind][0]
		var fit: Array = range(t._ids.size()).filter(func(i): return w.q.fits(i, where) and t._lane[i].len > 120.0)
		check(not fit.is_empty(), "%s 沒有可以走的路" % kind)
		if fit.is_empty():
			continue
		t.npcs.clear()
		var n: Dictionary = w.q.launch(kind, fit[0], t._lane[fit[0]].len - 30.0 if kind.begins_with("rev") else 30.0)
		var st := {"odo": 0.0, "top": 0.0, "halt": false}
		_odd_run(w, 25.0, _aside(n.pos, n.dir), func():
			st.odo += n.speed / 60
			st.top = maxf(st.top, n.speed)
			st.halt = st.halt or Traffic._at_stop(n)
			return not t.npcs.has(n))
		check(st.odo > (12.0 if Quirks.PACE.get(kind, 9.0) < 2.0 else 30.0), "%s 25 秒只走了 %.0f m" % [kind, st.odo])
		check(st.top <= Quirks.PACE.get(kind, 40.0) + 0.5, "%s 太快（%.1f m/s）" % [kind, st.top])
		if kind == "garbage":
			check(st.halt, "垃圾車應沿路停下來收垃圾")
			check(t.npcs.filter(func(o): return o.mode == "chase").size() == 2, "垃圾車後面應有兩台追垃圾的機車")
			check(w.crowd.peds.any(func(o): return o.has("stay")), "垃圾車停下時應有人在路上等")
	_free_world(w)


## 房子的頂點數要有上限：網頁版記憶體最多 4GB，曾因門窗做成方塊（約三千萬頂點）而載入到一半當掉
func test_building_budget(path: String) -> void:
	var m := LaneMap.load_json(path)
	var root3d := Node3D.new()
	load("res://scripts/world/map_builder.gd")._buildings(root3d, m.data.buildings)
	var count := 0
	for c in root3d.get_children():
		if c is MeshInstance3D:
			count += c.mesh.surface_get_array_len(0)
	check(count > 0 and count < 300000, "房子共 %d 個頂點，應少於 30 萬" % count)
	root3d.free()


## 字型只留遊戲用到的字，加了新字要重跑 tools/subset_font.py
func test_font() -> void:
	var font: Font = load("res://fonts/default_font.tres")
	var text := ""
	for dir in ["res://scripts", "res://scripts/core", "res://scripts/world", "res://scripts/ui", "res://scripts/vehicle", "res://scripts/evidence", "res://scripts/rules", "res://maps", "res://data"]:
		for f in DirAccess.get_files_at(dir):
			if f.get_extension() in ["gd", "json"]:
				text += FileAccess.get_file_as_string(dir.path_join(f))
	var lost := {}
	for c in text:
		if c.unicode_at(0) >= 0x4E00 and c.unicode_at(0) <= 0x9FFF and not font.has_char(c.unicode_at(0)):
			lost[c] = true
	check(text.length() > 100000 and lost.is_empty(), "字型缺字：%s" % "".join(lost.keys()))


## 「禁行機車」標字不可壓到指向線（指向線長 5m、標字長 2.5m）
func test_lane_marks(path: String) -> void:
	var m := LaneMap.load_json(path)
	var signs = load("res://scripts/world/road_signs.gd").new()
	var root3d := Node3D.new()
	signs.build(root3d, m)
	var arrows: Array = m.data.arrows.filter(func(a): return not a.has("text"))
	var words := 0
	var bad := 0
	for key in signs.markings:
		if key.split("|")[0] not in ["禁", "機"]:
			continue
		for chunk in signs.markings[key].values():
			for xf in chunk:
				words += 1
				var p := Geom.v2(xf.origin)
				for a in arrows:
					var rel := Vector2(a.pos[0], a.pos[1]) - p
					var d := Vector2(a.dir[0], a.dir[1])
					bad += int(absf(rel.dot(d)) < 3.75 and absf(rel.cross(d)) < 1.5)
	check(words > 200 and bad == 0, "標字 %d 個，其中 %d 個壓到指向線" % [words, bad])
	root3d.free()
