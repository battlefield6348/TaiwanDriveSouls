class_name SignalSystem
extends Node3D
## 路口號誌：依時制計畫輪替；結算重播時改顯示錄下的燈號（override）。
## 台灣常見橫式燈頭，由左至右紅、黃、綠。

const COLORS := {"R": Color(1, 0.12, 0.1), "Y": Color(1, 0.7, 0.05), "G": Color(0.1, 1, 0.45)}

var plan: Array = []
var phase := 0
var t := 0.0
var override = null          # 重播時為 {group: state}
var _heads: Array = []       # {group, lamps: {R/Y/G: material}}


func setup(signal_plan: Array, heads: Array) -> void:
	plan = signal_plan
	for h in heads:
		_add_head(h)


func state(group: String) -> String:
	if override != null:
		return override.get(group, "R")
	return plan[phase][group]


func snapshot() -> Dictionary:
	return {"NS": state("NS"), "EW": state("EW")}


func _process(delta: float) -> void:
	if override == null:
		t += delta
		if t >= plan[phase].t:
			t = 0.0
			phase = (phase + 1) % plan.size()
	for h in _heads:
		var lit := state(h.group)
		for c in h.lamps:
			MeshUtil.set_lamp(h.lamps[c], c == lit)


func _add_head(h: Dictionary) -> void:
	var pivot := Node3D.new()
	pivot.rotation.y = h.yaw
	add_child(pivot)
	var pole := pivot.to_local(Vector3(h.pole[0], 0, h.pole[1]))
	var head := pivot.to_local(Vector3(h.head[0], 0, h.head[1]))
	var gray := Color(0.3, 0.3, 0.32)
	MeshUtil.box(pivot, Vector3(0.3, 6.6, 0.3), pole + Vector3(0, 3.3, 0), gray)
	var arm_len := pole.x - head.x + 1.6
	MeshUtil.box(pivot, Vector3(arm_len, 0.18, 0.18), Vector3(pole.x - arm_len / 2, 6.3, pole.z), gray)
	MeshUtil.box(pivot, Vector3(3.3, 1.1, 0.5), head + Vector3(0, 5.6, 0), Color(0.08, 0.08, 0.08))
	var lamps := {}
	var x := -1.0
	for c in ["R", "Y", "G"]:
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.36
		sm.height = 0.72
		s.mesh = sm
		var m := MeshUtil.lamp_mat(COLORS[c])
		s.material_override = m
		s.position = head + Vector3(x, 5.6, 0.3)
		pivot.add_child(s)
		lamps[c] = m
		x += 1.0
	_heads.append({"group": h.group, "lamps": lamps})
