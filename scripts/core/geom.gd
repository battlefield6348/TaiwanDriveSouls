class_name Geom
## 俯視平面幾何（Vector2 = 遊戲座標 (x, z)；+x 東、-z 北）。


static func v2(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


static func forward_of(yaw: float) -> Vector2:
	# Godot 前方為 -basis.z；basis.z = (sin yaw, 0, cos yaw)
	return Vector2(-sin(yaw), -cos(yaw))


## 點 p 在有向線段 a→b 的哪一側：< 0 左側、> 0 右側（以行進方向為準）
static func side(a: Vector2, b: Vector2, p: Vector2) -> float:
	var d := b - a
	var v := p - a
	return d.x * v.y - d.y * v.x


## 線段 p1→p2 是否穿越線段 q1→q2。0 視為正側，避免多段線頂點重複計算。
static func crosses(p1: Vector2, p2: Vector2, q1: Vector2, q2: Vector2) -> bool:
	var a := side(q1, q2, p1) < 0
	var b := side(q1, q2, p2) < 0
	var c := side(p1, p2, q1) < 0
	var d := side(p1, p2, q2) < 0
	return a != b and c != d


## 回傳 p1→p2 穿越的多段線線段索引；沒有則 -1
static func polyline_crossing(pts: PackedVector2Array, p1: Vector2, p2: Vector2) -> int:
	for i in pts.size() - 1:
		if crosses(p1, p2, pts[i], pts[i + 1]):
			return i
	return -1


static func dist_to_polyline(pts: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in pts.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])))
	return best


static func to_pts(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in arr:
		out.append(Vector2(p[0], p[1]))
	return out


## 點的第三個值是高度（選填）；全部在地面（0）時回傳空陣列
static func to_ys(arr: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in arr:
		out.append(p[2] if p.size() > 2 else 0.0)
	for y in out:
		if y != 0.0:
			return out
	return PackedFloat32Array()


## 兩個有方向的矩形（中心、車頭方向、半寬半長）是否重疊：分離軸檢查四個軸
static func obb_overlap(c1: Vector2, f1: Vector2, h1: Vector2, c2: Vector2, f2: Vector2, h2: Vector2) -> bool:
	var d := c2 - c1
	for axis in [f1, Vector2(-f1.y, f1.x), f2, Vector2(-f2.y, f2.x)]:
		var r1 := h1.x * absf(axis.dot(Vector2(-f1.y, f1.x))) + h1.y * absf(axis.dot(f1))
		var r2 := h2.x * absf(axis.dot(Vector2(-f2.y, f2.x))) + h2.y * absf(axis.dot(f2))
		if absf(d.dot(axis)) > r1 + r2:
			return false
	return true


## 多段線上離 p 最近那一段的方向
static func dir_at(pts: PackedVector2Array, p: Vector2) -> Vector2:
	var best := Vector2.ZERO
	var best_d := INF
	for i in pts.size() - 1:
		var d := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_squared_to(p)
		if d < best_d and pts[i] != pts[i + 1]:
			best_d = d
			best = pts[i].direction_to(pts[i + 1])
	return best
