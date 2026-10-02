extends "res://ui/face.gd"
## 01 HEXY (states[0].face, kind core): the six struts = the six needs, at the
## add-on angles (interface.addons note: struts use the same angles), lit while
## need i >= 0.5 and dimming as it decays; the moving strut pulses; the
## icosahedron brain is the core. Dashed struts + "no brain yet — download the
## pack" while the brain is not the connectome pack (tier != real). The body
## (phase cells) is drawn only from receipts: none minted -> no cell, and the
## caption says so.

const ANGLES: Array[float] = [210.0, 150.0, 90.0, 30.0, 330.0, 270.0]

var _pulse: bool = false


func build(v: Dictionary) -> void:
	var s: float = size.x
	var c: Vector2 = Vector2(s / 2.0, size.y * 0.40)
	var reach: float = minf(s, size.y) * 0.27
	var dashed: bool = bool(v.get("dashed", true))
	_pulse = false
	var struts: Array = v.get("struts", [])
	for i in range(struts.size()):
		var st: Dictionary = struts[i]
		var dir: Vector2 = Vector2.from_angle(deg_to_rad(ANGLES[i]))
		var tip: Vector2 = c + dir * reach
		var val: Variant = st["value"]
		var col: Color = Kit.DIM
		if val != null:
			col = Color(Kit.HEXY if bool(st["lit"]) else Kit.TEXT, clampf(float(val), 0.2, 1.0))
		if bool(st["moving"]):
			col = Color(Kit.AMBER, col.a)
			_pulse = true
		line(c, tip, col, 3.0 * u, dashed)
		circle(tip, 5.0 * u, col, false, 1.5 * u, dashed)
		if bool(st["moving"]):
			items[items.size() - 1]["pulse"] = true
			items[items.size() - 2]["pulse"] = true
		hit(Rect2(tip - Vector2(12, 12) * u, Vector2(24, 24) * u), {"do": "strut", "i": i})
	# The brain is the core: the icosahedron seen down a 3-fold axis.
	circle(c, 9.0 * u, Kit.DIM, false, 1.5 * u)
	var hex: Array[Vector2] = []
	for k in range(6):
		hex.append(c + Vector2.from_angle(deg_to_rad(30.0 + 60.0 * k)) * 7.0 * u)
	for k in range(6):
		line(hex[k], hex[(k + 1) % 6], Kit.PURPLE, 0.6 * u)
	hit(Rect2(c - Vector2(10, 10) * u, Vector2(20, 20) * u), {"do": "centre"})
	var y: float = size.y * 0.72
	var cap: Rect2 = text(Rect2(0, y, s, 0), String(v.get("caption", "")), fs(10), Kit.PURPLE, true)
	if String(v.get("line", "")) != "":
		absent_line(v, cap.end.y + 4.0 * u)
	set_process(_pulse)


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	var t: float = float(Time.get_ticks_msec() % 1200) / 1200.0
	var k: float = 0.55 + 0.45 * sin(TAU * t)
	for it in items:
		if it.get("pulse", false):
			it["color"] = Color(it["color"], k)
	super._draw()
