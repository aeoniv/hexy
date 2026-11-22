extends SceneTree
## (b175, owner's final map) the bodies' rings: Sun (human), Earth (the cube, world), Moon (Hexy).

const SR = preload("res://ui/sky_rings.gd")
const Nudge = preload("res://scripts/logic/rhythm/rhythm_nudge.gd")
const Lung = preload("res://scripts/creature/lung.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _keys(l: Dictionary, b: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for r: Dictionary in l[b]["rings"]:
		out.append(String(r["key"]))
	return out


func _initialize() -> void:
	# nothing held: the three dials and the two lit rings drawn absent; no cross, cast, match
	var l: Dictionary = SR.layers({})
	check(_keys(l, "sun") == PackedStringArray(["human", "steady"]) and l.sun.centre == null, "Sun bare: human dial and steadiness, absent; no now")
	check(_keys(l, "earth") == PackedStringArray(["world"]), "Earth bare: the world dial")
	check(_keys(l, "moon") == PackedStringArray(["hexy", "forecast"]) and l.moon.centre == null, "Moon bare: hexy dial and forecast; no next")
	var dash: bool = true
	for op: Dictionary in SR.ops(l.sun, Vector2(100, 100), 20.0, 5.0, 1.0):
		dash = dash and bool(op.get("dash", false))
	check(dash, "absent readings drawn absent (dashed)")
	check(SR.proof(l) == "sun=human,steady earth=world moon=hexy,forecast", "proof line (%s)" % SR.proof(l))

	# everything held
	var cross: Dictionary = {"p_sun": {"bits": 63, "line": 2}, "d_sun": {"bits": 0, "line": 5}, "p_earth": {"bits": 1, "line": 1}, "d_earth": {"bits": 2, "line": 6}}
	var d: Dictionary = {"now": 0b101010, "next": 0b101011, "next_from": 0b101010,
		"dials": [[0.5, null, 1.0, 0.0, 0.2, 0.3], [1, 1, 1, 1, 1, 1], [0, 0, 0, 0, 0, 0]], "needles": [2, 0, null],
		"steady": [true, false, true, false, false, false], "cross": cross,
		"cast": {"moving": 0b000101, "figure": 7}, "match": {"mine": {"line": 2}, "theirs": {"line": 5}, "rel": "x"}}
	d["dip"] = 0.5
	d["radar"] = {"deg": 90.0, "m": 2.0}
	l = SR.layers(d)
	check(l.sun.centre == 0b101010 and l.moon.centre == 0b101011, "the Sun's centre is NOW, the Moon's NEXT")
	check(_keys(l, "sun") == PackedStringArray(["human", "steady"]), "(game) Sun: human, steadiness; no birth-gate ring")
	check(_keys(l, "earth") == PackedStringArray(["world", "radar"]), "(game) Earth: world, radar; no birth-gate ring")
	check(_keys(l, "moon") == PackedStringArray(["hexy", "forecast", "cast", "dip", "match"]), "Moon: hexy, forecast, cast, dip, match")
	check(l.moon.rings[1].lit == [true, false, false, false, false, false], "forecast: the lines that change from now lit")
	check(l.moon.rings[2].lit == [true, false, true, false, false, false], "cast: its changing lines lit")
	var ops: Array = SR.ops(l.sun, Vector2(100, 100), 20.0, 5.0, 1.0)
	var bars: int = 0
	var bright: int = 0
	for op: Dictionary in ops:
		bars += 1 if op.op == "line" else 0
		bright += 1 if op.op == "arc" and op.color == SR.Style.BRIGHT else 0
	check(bars == 3 + 3 * 2, "now: three yang bars whole, three yin split")
	check(bright >= 2 + 1, "the live arc and the steady lines bright (%d)" % bright)
	var dn: Array = SR.ops({"centre": null, "rings": [{"key": "dip", "kind": "dip", "near": 0.1}]}, Vector2.ZERO, 10.0, 5.0, 1.0)
	var df: Array = SR.ops({"centre": null, "rings": [{"key": "dip", "kind": "dip", "near": 0.9}]}, Vector2.ZERO, 10.0, 5.0, 1.0)
	check(df[0].color.a > dn[0].color.a, "the dip ring brightens as the dip nears")
	var rn: Array = SR.ops({"centre": null, "rings": [{"key": "radar", "kind": "radar", "deg": 90.0, "m": 1.0}]}, Vector2.ZERO, 10.0, 5.0, 1.0)
	var rf: Array = SR.ops({"centre": null, "rings": [{"key": "radar", "kind": "radar", "deg": 90.0, "m": 10.0}]}, Vector2.ZERO, 10.0, 5.0, 1.0)
	check(absf((rn[1].a0 + rn[1].a1) / 2.0) < 0.01 and (rn[1].a1 - rn[1].a0) > (rf[1].a1 - rf[1].a0), "radar: the friend at 90 deg marked at 3 o'clock, longer when nearer")
	var mo: Array = SR.ops({"centre": null, "rings": [l.moon.rings[4]]}, Vector2.ZERO, 10.0, 5.0, 1.0)
	check(mo.size() == 6 and mo[4].color == SR.Style.BRIGHT and mo[1].color == SR.Style.LINE and mo[2].color == SR.Style.LINE and mo[0].color == SR.Style.DIM,
		"match: the friend's line bright, mine and the span between (the kind) lit")
	# (b186) with a peer near the Moon ring shows the match result: the kind, in its tone
	var mk: Array = SR.ops({"centre": null, "rings": [{"key": "match", "kind": "match", "mine": 2, "theirs": 5, "rel": "Adventurous", "tone": "challenging", "apart": 3}]}, Vector2.ZERO, 10.0, 5.0, 1.0)
	check(mk.size() == 6 + 4 and mk[3].color == SR.Style.AMBER and mk.slice(6).all(func(o): return o.color == SR.Style.AMBER),
		"match: the kind (3 lines apart) drawn as four outer arcs in its tone (%d)" % mk.size())
	d.erase("match")
	d.erase("dip")
	d.erase("radar")
	d.erase("cast")
	d["cross"] = {}
	check(_keys(SR.layers(d), "moon") == PackedStringArray(["hexy", "forecast"]) and _keys(SR.layers(d), "earth") == PackedStringArray(["world"]) and not _keys(SR.layers(d), "sun").has("cross_sun"), "no peer: no match or radar ring; no dip: no dip ring; no birth: no cross; off Reflect: no cast")

	# steadiness per line: today vs yesterday, hour by hour
	var rows: Array = []
	for h in range(14):
		rows.append([10, h, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0])
		rows.append([11, h, 1.0, 0.0, 1.0 if h < 10 else 0.0, 1.0, 1.0, 0.0])
	var s: Dictionary = Nudge.steadiness(rows)
	check(s.get("lines") is Array and (s.lines as Array).size() == 6, "steadiness carries six line bools")
	check(s.lines[0] and s.lines[1] and s.lines[2] and not s.lines[3] and s.lines[5], "a line matching yesterday steady; a flipped one not (%s)" % str(s.lines))
	check(Nudge.steadiness([[11, 1, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0]]).lines == [false, false, false, false, false, false], "one day only: none steady")

	# seven parts
	check(Lung.visible_nodes(0, 0).size() == 8 and Lung.visible_nodes(0, 0) == Lung.visible_nodes(5, 0), "Hexy: head and six lines at every growth phase")
	quit(1 if failed else 0)
