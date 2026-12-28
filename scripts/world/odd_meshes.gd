class_name OddMeshes
## 怪狀用的模型，全部用方塊拼成。車頭、正面朝 -z，原點在地面。

const WOOD := Color(0.55, 0.4, 0.25)
const STEEL := Color(0.62, 0.65, 0.68)
const DARK := Color(0.1, 0.1, 0.11)
const RED := Color(0.8, 0.12, 0.12)
const ORANGE := Color(1.0, 0.42, 0.05)
const WHITE := Color(0.93, 0.93, 0.9)
const SKIN := Color(0.87, 0.68, 0.52)
const GLASS := Color(0.08, 0.11, 0.14)


static func item(kind: String) -> ArrayMesh:
	var p: Array = []
	match kind:
		"cone":
			p = [[DARK, Vector3(0, 0.03, 0), Vector3(0.38, 0.06, 0.38)], [ORANGE, Vector3(0, 0.2, 0), Vector3(0.24, 0.3, 0.24)],
				[WHITE, Vector3(0, 0.42, 0), Vector3(0.18, 0.14, 0.18)], [ORANGE, Vector3(0, 0.6, 0), Vector3(0.11, 0.22, 0.11)]]
		"pot":
			p = [[Color(0.6, 0.3, 0.2), Vector3(0, 0.2, 0), Vector3(0.5, 0.4, 0.5)], [Color(0.15, 0.42, 0.16), Vector3(0, 0.75, 0), Vector3(0.6, 0.7, 0.6)]]
		"chair":
			p = [[RED, Vector3(0, 0.45, 0), Vector3(0.42, 0.06, 0.42)], [RED, Vector3(0, 0.75, 0.2), Vector3(0.42, 0.5, 0.05)]]
			for x: float in [-0.18, 0.18]:
				for z: float in [-0.18, 0.18]:
					p.append([RED, Vector3(x, 0.22, z), Vector3(0.05, 0.44, 0.05)])
		"rubble":   # 建材：磚堆與水泥包
			p = [[Color(0.6, 0.3, 0.22), Vector3(0, 0.3, -0.4), Vector3(0.9, 0.6, 0.7)], [Color(0.7, 0.69, 0.64), Vector3(0, 0.2, 0.45), Vector3(0.9, 0.4, 0.8)],
				[Color(0.7, 0.69, 0.64), Vector3(0.05, 0.5, 0.45), Vector3(0.7, 0.2, 0.7)]]
		"cartons":
			p = [[WOOD, Vector3(0, 0.3, 0), Vector3(0.8, 0.6, 0.6)], [Color(0.65, 0.5, 0.33), Vector3(0.1, 0.8, 0), Vector3(0.55, 0.4, 0.5)]]
		"vendor":   # 攤車、遮陽傘與老闆
			p = [[STEEL, Vector3(0, 0.55, 0), Vector3(0.9, 0.7, 1.7)], [Color(0.95, 0.8, 0.2), Vector3(-0.46, 0.55, 0), Vector3(0.02, 0.5, 1.6)],
				[STEEL, Vector3(0, 1.4, 0), Vector3(0.05, 1.7, 0.05)], [RED, Vector3(0, 2.2, 0), Vector3(1.6, 0.08, 2.2)], [WHITE, Vector3(0, 2.26, 0), Vector3(1.0, 0.08, 1.4)]]
			_man(p, Vector3(0.65, 0, 0.2), Color(0.3, 0.5, 0.7))
		"tent":   # 辦桌：紅白棚架、圓桌（方桌代替）、紅椅；側邊是供桌
			for x: float in [-1.4, 1.4]:
				for z: float in [-4.4, 0.0, 4.4]:
					p.append([STEEL, Vector3(x, 1.3, z), Vector3(0.07, 2.6, 0.07)])
			for k in 6:
				p.append([RED if k % 2 == 0 else WHITE, Vector3(0, 2.65, -3.75 + k * 1.5), Vector3(3.0, 0.08, 1.5)])
			for z: float in [-3.0, 0.0, 3.0]:
				p.append([RED, Vector3(0, 0.72, z), Vector3(1.5, 0.08, 1.5)])
				p.append([STEEL, Vector3(0, 0.36, z), Vector3(0.15, 0.7, 0.15)])
				_man(p, Vector3(-1.05, -0.35, z), Color(0.3, 0.45, 0.65))
				_man(p, Vector3(1.05, -0.35, z + 0.3), Color(0.8, 0.7, 0.4))
		"barrier":   # 施工：紐澤西護欄加告示牌
			p = [[ORANGE, Vector3(0, 0.4, 0), Vector3(2.2, 0.8, 0.4)], [WHITE, Vector3(0, 0.45, -0.01), Vector3(2.2, 0.2, 0.42)],
				[Color(1, 0.78, 0.1), Vector3(0, 1.35, 0), Vector3(0.9, 0.9, 0.05)], [DARK, Vector3(0, 1.35, 0.03), Vector3(0.5, 0.12, 0.02)]]
		"pole":
			p = [[Color(0.5, 0.49, 0.46), Vector3(0, 4.0, 0), Vector3(0.3, 8.0, 0.3)], [STEEL, Vector3(0, 7.2, 0), Vector3(1.8, 0.1, 0.1)], [Color(0.4, 0.42, 0.43), Vector3(0.35, 6.3, 0), Vector3(0.45, 0.8, 0.45)]]
			for k in 4:   # 黃黑防撞條
				p.append([Color(1, 0.78, 0.1) if k % 2 == 0 else DARK, Vector3(0, 0.25 + k * 0.4, 0), Vector3(0.33, 0.4, 0.33)])
		"flags":   # 路口一整排廣告旗，擋住看左右的視線
			for k in 5:
				var z := -2.4 + k * 1.2
				p.append([STEEL, Vector3(0, 1.4, z), Vector3(0.04, 2.8, 0.04)])
				p.append([[RED, Color(1, 0.8, 0.1), Color(0.1, 0.5, 0.3)][k % 3], Vector3(0, 1.7, z + 0.4), Vector3(0.03, 1.9, 0.75)])
		"door":   # 打開的左前車門，鉸鏈在 +x 端
			p = [[Color(0.75, 0.75, 0.74), Vector3(0, 0.72, 0), Vector3(0.95, 0.6, 0.08)], [GLASS, Vector3(0, 1.2, 0), Vector3(0.8, 0.4, 0.04)]]
		"mattress":
			p = [[Color(0.85, 0.83, 0.78), Vector3(0, 0.14, 0), Vector3(1.5, 0.28, 1.9)], [Color(0.5, 0.6, 0.8), Vector3(0, 0.15, 0), Vector3(1.52, 0.06, 1.92)]]
		"tire":
			p = [[DARK, Vector3(-0.15, 0.06, 0), Vector3(0.28, 0.12, 1.1), Basis(Vector3.UP, 0.4)], [DARK, Vector3(0.3, 0.05, 0.3), Vector3(0.22, 0.1, 0.6), Basis(Vector3.UP, -0.7)]]
		"pallet":
			for k in 5:
				p.append([WOOD, Vector3(-0.48 + k * 0.24, 0.13, 0), Vector3(0.16, 0.04, 1.2)])
			for z: float in [-0.5, 0.0, 0.5]:
				p.append([WOOD, Vector3(0, 0.06, z), Vector3(1.1, 0.1, 0.1)])
		"rock":
			p = [[Color(0.42, 0.4, 0.37), Vector3(0, 0.25, 0), Vector3(0.7, 0.5, 0.6), Basis(Vector3(0.3, 1, 0.2).normalized(), 0.6)],
				[Color(0.5, 0.48, 0.44), Vector3(-0.4, 0.12, 0.6), Vector3(0.35, 0.25, 0.3), Basis(Vector3.UP, 1.0)]]
		"pothole":
			for k in 4:
				p.append([Color(0.07, 0.065, 0.06), Vector3(0, 0.03, 0), Vector3(0.95, 0.02 + k * 0.002, 0.62), Basis(Vector3.UP, k * PI / 4)])
		"manhole":   # 挖補過的補丁，中間的人孔蓋低一截
			p = [[Color(0.13, 0.13, 0.14), Vector3(0, 0.03, 0), Vector3(1.7, 0.02, 2.6)]]
			for k in 4:
				p.append([Color(0.36, 0.33, 0.3), Vector3(0, 0.035, 0), Vector3(0.75, 0.02 + k * 0.002, 0.31), Basis(Vector3.UP, k * PI / 4)])
		"rice":
			p = [[Color(0.6, 0.45, 0.17), Vector3(0, 0.035, 0), Vector3(1.6, 0.03, 18.0)]]
			for k in 9:
				p.append([Color(0.52, 0.38, 0.13), Vector3(0, 0.05, -8.0 + k * 2.0), Vector3(1.6, 0.02, 0.25)])
		"ghost":   # 沒刮乾淨的舊車道線，斜著穿過新的車道
			for k in 5:
				p.append([Color(0.6, 0.6, 0.6), Vector3(-1.2 + k * 0.6, 0.03, -12.0 + k * 6.0), Vector3(0.12, 0.012, 4.0), Basis(Vector3.UP, 0.1)])
		"dog":
			var fur := Color(0.5, 0.36, 0.22)
			p = [[fur, Vector3(0, 0.45, 0), Vector3(0.2, 0.24, 0.62)], [fur, Vector3(0, 0.66, -0.38), Vector3(0.18, 0.2, 0.26)], [DARK, Vector3(0, 0.62, -0.54), Vector3(0.09, 0.09, 0.1)],
				[fur, Vector3(0, 0.6, 0.38), Vector3(0.06, 0.26, 0.06), Basis(Vector3.RIGHT, 0.5)]]
			for x: float in [-0.07, 0.07]:
				for z: float in [-0.24, 0.24]:
					p.append([fur, Vector3(x, 0.17, z), Vector3(0.06, 0.34, 0.07)])
		"monkey":
			var fur := Color(0.42, 0.37, 0.3)
			p = [[fur, Vector3(0, 0.28, 0), Vector3(0.28, 0.4, 0.26)], [fur, Vector3(0, 0.6, -0.04), Vector3(0.22, 0.22, 0.22)], [Color(0.8, 0.5, 0.45), Vector3(0, 0.59, -0.15), Vector3(0.13, 0.13, 0.03)],
				[fur, Vector3(-0.15, 0.22, -0.14), Vector3(0.07, 0.34, 0.07)], [fur, Vector3(0.15, 0.22, -0.14), Vector3(0.07, 0.34, 0.07)]]
	return VehicleVisuals.boxes(p)


static func _man(p: Array, at: Vector3, shirt: Color) -> void:
	p.append_array([[Color(0.15, 0.17, 0.25), at + Vector3(0, 0.42, 0), Vector3(0.26, 0.84, 0.18)], [shirt, at + Vector3(0, 1.1, 0), Vector3(0.42, 0.58, 0.22)],
		[SKIN, at + Vector3(0, 1.55, 0), Vector3(0.19, 0.24, 0.2)], [DARK, at + Vector3(0, 1.67, 0.02), Vector3(0.21, 0.08, 0.22)]])


static func _wheels(p: Array, x: float, r: float, zs: Array) -> void:
	for sx: float in [-x, x]:
		for z: float in zs:
			for k in 2:
				p.append([DARK, Vector3(sx, r, z), Vector3(0.18, r * 1.6, r * 1.6), Basis(Vector3.RIGHT, k * PI / 4)])


## 特殊車輛（不含公車與機車底盤的車）
static func vehicle(kind: String) -> ArrayMesh:
	var p: Array = []
	match kind:
		"garbage":
			var y := Color(0.95, 0.75, 0.08)
			p = [[y, Vector3(0, 1.25, -2.5), Vector3(2.1, 1.7, 1.4)], [GLASS, Vector3(0, 1.65, -3.21), Vector3(1.9, 0.75, 0.04)], [y, Vector3(0, 1.6, 0.6), Vector3(2.2, 2.2, 4.6)],
				[Color(0.1, 0.45, 0.25), Vector3(0, 1.5, 0.6), Vector3(2.24, 0.35, 4.62)], [DARK, Vector3(0, 1.1, 2.95), Vector3(1.9, 1.1, 0.3)], [Color(1, 0.6, 0.1), Vector3(0, 2.8, -2.4), Vector3(1.0, 0.16, 0.2)]]
			_wheels(p, 0.98, 0.45, [-2.3, 1.7])
		"gravel":   # 砂石車
			var c := Color(0.15, 0.35, 0.6)
			p = [[c, Vector3(0, 1.6, -3.7), Vector3(2.4, 2.3, 1.7)], [GLASS, Vector3(0, 2.1, -4.56), Vector3(2.2, 0.9, 0.04)], [Color(0.5, 0.15, 0.12), Vector3(0, 1.75, 0.9), Vector3(2.5, 1.7, 7.0)],
				[Color(0.6, 0.55, 0.45), Vector3(0, 2.7, 0.9), Vector3(2.2, 0.3, 6.6)], [DARK, Vector3(0, 0.7, 0), Vector3(1.2, 0.3, 8.6)]]
			_wheels(p, 1.1, 0.52, [-3.4, 1.6, 2.9])
		"trike":   # 回收三輪車
			p = [[Color(0.2, 0.35, 0.6), Vector3(0, 0.5, 0.5), Vector3(1.1, 0.25, 1.5)], [Color(0.65, 0.5, 0.33), Vector3(0, 1.1, 0.5), Vector3(1.25, 0.95, 1.5)], [Color(0.8, 0.8, 0.85), Vector3(0.2, 1.75, 0.6), Vector3(0.7, 0.4, 0.9)],
				[STEEL, Vector3(0, 0.7, -0.75), Vector3(0.08, 0.8, 0.9)]]
			_wheels(p, 0.55, 0.32, [0.8])
			_wheels(p, 0.0, 0.32, [-1.2])
			_man(p, Vector3(0, 0.25, -0.55), Color(0.5, 0.55, 0.4))
		"farm":   # 農用搬運車
			p = [[Color(0.75, 0.15, 0.1), Vector3(0, 0.6, -1.2), Vector3(0.7, 0.6, 0.9)], [Color(0.3, 0.45, 0.3), Vector3(0, 0.75, 0.5), Vector3(1.5, 0.35, 2.2)], [Color(0.35, 0.6, 0.2), Vector3(0, 1.15, 0.6), Vector3(1.3, 0.5, 1.8)]]
			_wheels(p, 0.65, 0.35, [-1.3, 0.9])
			_man(p, Vector3(0, 0.45, -0.75), Color(0.8, 0.78, 0.7))
			p.append([Color(0.85, 0.75, 0.45), Vector3(0, 2.18, -0.75), Vector3(0.6, 0.08, 0.6)])   # 斗笠
		"campaign":   # 宣傳車：看板與旗子，不寫任何真實人名
			p = [[WHITE, Vector3(0, 1.0, -1.6), Vector3(1.6, 1.3, 1.2)], [GLASS, Vector3(0, 1.3, -2.21), Vector3(1.4, 0.5, 0.04)], [DARK, Vector3(0, 0.6, 0.4), Vector3(1.6, 0.2, 3.2)], [Color(0.95, 0.55, 0.7), Vector3(0, 1.7, 0.6), Vector3(1.5, 1.9, 2.6)],
				[Color(1, 0.95, 0.5), Vector3(0, 1.7, 0.6), Vector3(1.54, 0.7, 2.2)], [STEEL, Vector3(0, 2.8, -1.4), Vector3(0.9, 0.3, 0.4)]]
			for x: float in [-0.75, 0.75]:
				p.append([RED, Vector3(x, 2.9, 1.7), Vector3(0.03, 0.6, 0.8)])
			_wheels(p, 0.7, 0.34, [-1.5, 1.3])
		"procession":   # 遶境：開路旗、神轎、隨香的人
			for z: float in [-7.2, -6.0, -4.8]:
				for x: float in [-0.8, 0.8]:
					_man(p, Vector3(x, 0, z), Color(1.0, 0.85, 0.2))
					p.append([WOOD, Vector3(x * 1.2, 1.6, z - 0.2), Vector3(0.04, 2.6, 0.04)])
					p.append([RED, Vector3(x * 1.2, 2.5, z + 0.1), Vector3(0.03, 0.8, 0.6)])
			p.append_array([[RED, Vector3(0, 1.35, -1.5), Vector3(1.1, 1.2, 1.3)], [Color(0.95, 0.7, 0.1), Vector3(0, 2.05, -1.5), Vector3(1.5, 0.2, 1.7)], [Color(0.95, 0.7, 0.1), Vector3(0, 2.3, -1.5), Vector3(0.8, 0.3, 0.9)]])
			for x: float in [-0.7, 0.7]:
				p.append([WOOD, Vector3(x, 1.35, -1.5), Vector3(0.09, 0.09, 4.4)])
				for z: float in [-3.4, -2.8, -0.2, 0.4]:
					_man(p, Vector3(x, 0, z), Color(0.95, 0.5, 0.1))
			for k in 8:
				_man(p, Vector3([-0.7, 0.5, -0.2, 0.8][k % 4], 0, 1.8 + k * 0.75), [Color(0.95, 0.5, 0.1), Color(0.3, 0.45, 0.7), WHITE][k % 3])
		"chair", "chair_empty":   # 電動代步車
			p = [[Color(0.7, 0.1, 0.12), Vector3(0, 0.3, 0), Vector3(0.55, 0.25, 1.1)], [DARK, Vector3(0, 0.6, 0.2), Vector3(0.5, 0.12, 0.5)], [DARK, Vector3(0, 0.95, 0.45), Vector3(0.48, 0.6, 0.1)], [STEEL, Vector3(0, 0.7, -0.45), Vector3(0.06, 0.7, 0.06)], [DARK, Vector3(0, 1.02, -0.42), Vector3(0.5, 0.05, 0.05)]]
			_wheels(p, 0.25, 0.16, [-0.4, 0.4])
			if kind == "chair":
				p.append_array([[Color(0.5, 0.4, 0.5), Vector3(0, 1.0, 0.25), Vector3(0.42, 0.65, 0.25)], [SKIN, Vector3(0, 1.45, 0.22), Vector3(0.19, 0.24, 0.2)], [Color(0.8, 0.8, 0.8), Vector3(0, 1.57, 0.24), Vector3(0.21, 0.08, 0.22)],
					[Color(0.2, 0.2, 0.3), Vector3(0, 0.62, -0.1), Vector3(0.36, 0.16, 0.5)]])
	return VehicleVisuals.boxes(p)


## 機車另外載的東西
static func cargo(kind: String) -> Array:
	if kind == "courier":   # 外送保溫箱
		return [[Color(0.1, 0.65, 0.55), Vector3(0, 1.1, 0.72), Vector3(0.5, 0.5, 0.45)], [WHITE, Vector3(0, 1.1, 0.95), Vector3(0.3, 0.2, 0.01)]]
	return [[WOOD, Vector3(0, 0.98, 0.72), Vector3(1.5, 0.35, 0.45)], [Color(0.65, 0.5, 0.33), Vector3(0, 1.35, 0.72), Vector3(1.2, 0.4, 0.45)]]   # 超寬貨物
