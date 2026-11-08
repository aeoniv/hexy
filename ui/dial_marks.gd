extends RefCounted
## (lv1) THE RETIRED 64-TICK DIAL'S MARKS, one place (D:/GitHub/hexy scripts/glass/hud3.gd and
## scripts/body_dial_2d.gd, read only): the rim, 64 ticks (every 8th long and bright), the
## figure at the hub as the vector equilibrium (six lines the brain in miniature, the moving line the
## amber strut) and the six readings as a faint band on the rim. ui/dials_band.gd (the gear's
## band) and ui/faces/face_live.gd (Live's three dials inside the disc) both read it, so the
## dial is mounted twice and drawn once. Godot's angles: 0 at 3 o'clock, clockwise.

const Style = preload("res://ui/style.gd")
const Ico = preload("res://ui/ico_glyph.gd")
const UNIT_R: float = 32.0


## Dial `d` (the model's dials_view row) centred on c, `kk` px per unit of its 32-unit radius:
## ops {kind: rim | tick | cord | line | reading, ...}; `accent` tints rim, minor ticks and
## readings, `major` the long ticks.
static func plan(d: Dictionary, c: Vector2, kk: float, hair: float, accent: Color, major: Color) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append({"kind": "rim", "c": c, "r": UNIT_R * kk, "a0": 0.0, "a1": TAU, "n": 48,
		"color": Color(accent, 0.3), "w": maxf(Style.HAIR * hair, Style.HAIR)})
	for t in range(64):
		var a: float = -PI / 2.0 + TAU * float(t) / 64.0
		var is_major: bool = t % 8 == 0
		var r1: float = UNIT_R * kk
		var r0: float = (UNIT_R - (5.0 if is_major else 2.5)) * kk
		out.append({"kind": "tick", "major": is_major, "c": c, "a": c + Vector2(cos(a), sin(a)) * r0, "b": c + Vector2(cos(a), sin(a)) * r1,
			"color": major if is_major else Color(accent, 0.45), "w": maxf(Style.HAIR, (Style.LINE_W if is_major else 0.4) * hair)})
	var fb: Variant = d.get("bits")
	if fb is int or fb is float:
		var mv: int = int(d.get("moving_line", -1))
		var g: Dictionary = Ico.parts(c, 13.0 * kk)
		var lines: Array = Ico.lines_of(int(fb), mv)
		for cd: Array in g["cords"]:
			out.append({"kind": "cord", "c": c, "a": cd[0], "b": cd[1], "color": Ico.CORD, "w": maxf(Style.HAIR, 0.4 * hair)})
		for li in range(6):
			var e: Array = Ico.strut_ends(g["struts"][li], lines[li])
			out.append({"kind": "line", "line": li, "yang": int(lines[li]) != 0, "moving": li == mv, "c": c, "a": e[0], "b": e[1],
				"color": Ico.strut_color(lines[li]), "w": maxf(Style.LINE_W, 1.6 * kk)})
	var segs: Array = d.get("segments", [])
	for s in range(mini(6, segs.size())):
		var v: Variant = segs[s]
		if v is bool:
			v = 1.0 if v else null
		if not (v is float or v is int):
			continue
		var a0: float = -PI / 2.0 + deg_to_rad(60.0 * s + 2.0)
		out.append({"kind": "reading", "s": s, "c": c, "r": 30.5 * kk, "a0": a0, "a1": a0 + deg_to_rad(56.0), "n": 12,
			"color": Color(accent, 0.12 + 0.38 * clampf(float(v), 0.0, 1.0)), "w": 3.0 * kk})
	return out
