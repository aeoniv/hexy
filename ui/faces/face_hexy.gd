extends "res://ui/face.gd"
## 01 HEXY (states[0].face, kind core), drawn as wireframes card 01: the six
## struts = the six needs, from the core to the vertices of the inner hexagon
## (r 62 of the 196 face), at the add-on angles (interface.addons note: struts
## use the same angles), lit while need i >= 0.5 and dimming as it decays; the
## moving strut pulses; the icosahedron brain is the core (r 9, seen down a
## 3-fold axis). Around them the cell frame of the card (purple hexagon r 70
## with three spokes, svg opacity 0.6). Honesty: the body is drawn only from
## receipts -- with none minted the frame is drawn dashed at 0.3 (a frame, not
## a cell) and the caption under the face says "phase — · no receipt minted
## yet". Needs nothing has fed since launch are the seed fills, not
## measurements: their struts are grey and the face says "needs unfed since
## launch" (or which ones). The pulse is the record's own animation:
## interface.states[0].face.elements[1] "the moving strut pulses
## (|need − 0.5| < δ)" -- the one exception to screen.cube.discrete's
## "nothing animates while idle"; nothing else on the screen moves at rest.
## Dashed struts + "no brain yet — download the pack" while the brain is not
## the connectome pack (tier != real).

const ANGLES: Array[float] = [210.0, 150.0, 90.0, 30.0, 330.0, 270.0]

var _pulse: bool = false


func build(v: Dictionary) -> void:
	var c: Vector2 = f(98, 98)
	var dashed: bool = bool(v.get("dashed", true))
	_pulse = false
	# The cell frame (svg: purple, opacity 0.6, r 70, spokes to 3 vertices).
	var minted: bool = not String(v.get("caption", "")).contains("no receipt")
	var frame_col: Color = Color(Kit.PURPLE, 0.6 if minted else Kit.FAINT)
	var hexv: PackedVector2Array = PackedVector2Array()
	for k in range(6):
		hexv.append(c + Vector2.from_angle(deg_to_rad(30.0 + 60.0 * k)) * 70.0 * w)
	poly(hexv, frame_col, 1.0 * w, not minted)
	for k in [0, 2, 4]:
		line(c, hexv[k], frame_col, 1.0 * w, not minted)
	# The inner hexagon through the strut tips (svg #2b3a52, 1 px).
	var tips: PackedVector2Array = PackedVector2Array()
	for i in range(6):
		tips.append(c + Vector2.from_angle(deg_to_rad(ANGLES[i])) * 62.0 * w)
	for i in range(6):
		line(tips[i], tips[(i + 1) % 6], Kit.EDGE, 1.0 * w)
	var struts: Array = v.get("struts", [])
	for i in range(struts.size()):
		var st: Dictionary = struts[i]
		var tip: Vector2 = tips[i]
		var val: Variant = st["value"]
		var col: Color = Kit.DIM
		if val != null:
			# A seed fill is not a measurement: an unfed need is drawn grey, never lit green.
			var hue: Color = Kit.DIM if bool(st["unfed"]) else (Kit.HEXY if bool(st["lit"]) else Kit.TEXT)
			col = Color(hue, clampf(float(val), 0.2, 1.0))
		if bool(st["moving"]):
			col = Color(Kit.AMBER, col.a)
			_pulse = true
		line(c, tip, col, 3.0 * w, dashed)
		circle(tip, 5.0 * w, col, false, 1.5 * w, dashed)
		if bool(st["moving"]):
			items[items.size() - 1]["pulse"] = true
			items[items.size() - 2]["pulse"] = true
		hit(Rect2(tip - Vector2(12, 12) * w, Vector2(24, 24) * w), {"do": "strut", "i": i})
	# The brain is the core: the icosahedron seen down a 3-fold axis.
	circle(c, 9.0 * w, Kit.PANEL_2, true)
	circle(c, 9.0 * w, Kit.DIM, false, 1.5 * w)
	var ico: PackedVector2Array = PackedVector2Array()
	for k in range(6):
		ico.append(c + Vector2.from_angle(deg_to_rad(30.0 + 60.0 * k)) * 8.0 * w)
	poly(ico, Kit.PURPLE, 0.6 * w)
	poly(PackedVector2Array([ico[1], ico[3], ico[5]]), Kit.PURPLE, 0.6 * w)
	hit(Rect2(c - Vector2(10, 10) * w, Vector2(20, 20) * w), {"do": "centre"})
	# Under the struts: the unfed mark, then the brain line (svg y 282).
	var top: float = f(0, 168).y
	var note: String = String(v.get("unfed_note", ""))
	if note != "":
		var shown: String = "needs " + note if note == "unfed since launch" else note
		var nr: Rect2 = text(Rect2(strip_x(), top, size.x - 2.0 * strip_x(), 0), shown, fs(6.5), Kit.AMBER, true)
		hit(nr, {"do": "say", "text": shown + ": the seed fills, not a measurement"})
		top = nr.end.y
	if String(v.get("line", "")) != "":
		absent_line(v, top)
	# The caption goes under the face (svg y 304), drawn by the cube.
	below = {"text": String(v.get("caption", "")), "color": Kit.PURPLE}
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
