extends RefCounted
## (b175, owner's final map 2026-11-21) THE THREE BODIES' RINGS, geometry only, on every page.
## Pure: data in, layers and draw ops out (ui/cube_view.gd gathers the data and draws).
##
##   SUN (bottom) / human   centre the NOW hexagram (tick.rhythm.hex, the six senses)
##                          ring human dial (readings.gd dial 0: steps, cadence, calm, sleep,
##                               stillness, light)
##                          ring steadiness (tick.rhythm.steady.lines: a line steady today lit)
##   EARTH = the cube       ring world dial (dial 1: hour, lux, Hexys near, battery, charging,
##                               room clock)
##                          ring radar: the friend near or the explore goal, a mark at its bearing (clockwise from
##                               12), longer the nearer; absent with no peer near
##   MOON (top) / Hexy      centre the NEXT hexagram (tick.forecast_today.figure, DTW)
##                          ring hexy dial (dial 2: arousal, reward, calm, energy, growth, company)
##                          ring forecast: the lines the forecast says will change from now
##                          ring divination cast: its changing lines (Reflect only)
##                          ring rhythm dip (rhythm_nudge.gd, the DTW dip ahead): one arc,
##                               brighter as the dip nears; absent with no dip
##                          ring matchmaking: only with a peer near; my Design Moon line, the
##                               friend's, and the span |a - b| between (the kind, Companionship
##                               .. Karmic)
## Every ring is six arcs, line 1 at 6 o'clock, clockwise; the cross rings twelve (two gates x six
## lines, yang whole, yin split, the active line bright). A dial arc fills by its value, its live
## arc (the most changed, readings.gd live_arc) bright; an absent reading is a dashed arc. A
## ring with no reading at all is drawn absent (dashed); the cross rings are hidden without a
## stamped birth, the cast ring off Reflect, the match ring without a peer near.

const Style = preload("res://ui/style.gd")

const ARC_DEG: float = 50.0


static func _bits(v: Variant) -> Variant:
	return int(v) & 63 if (v is int or v is float) and int(v) >= 0 else null


static func _six(v: Variant) -> Variant:
	if not (v is Array) or (v as Array).size() != 6:
		return null
	return v


## (b186) The match's tone as a colour: harmonic green, neutral the line's blue, challenging amber.
static func tone_color(tone: String) -> Color:
	match tone:
		"harmonic": return Style.PASS
		"challenging": return Style.AMBER
	return Style.LINE


## The layers per body: {"sun": {"centre": bits|null, "rings": [...]}, "earth": {...}, "moon": {...}}.
## A ring: {"key", "kind": "lit"|"dial"|"cross"|"match", ...}.
static func layers(d: Dictionary) -> Dictionary:
	var dials: Array = d.get("dials", [null, null, null]) if d.get("dials") is Array else [null, null, null]
	var needles: Array = d.get("needles", [null, null, null]) if d.get("needles") is Array else [null, null, null]
	var sun: Array = [_dial("human", dials[0], needles[0])]
	var steady: Variant = _six(d.get("steady"))
	sun.append({"key": "steady", "kind": "lit", "lit": steady})
	# (game, owner 2026-11-21) the birth-gate (cross) rings are off the screen: they serve no move
	var earth: Array = [_dial("world", dials[1], needles[1])]
	var g: Variant = d.get("radar")
	if g is Dictionary and (g as Dictionary).get("deg") != null:
		earth.append({"key": "radar", "kind": "radar", "deg": float(g["deg"]), "m": g.get("m")})
	var moon: Array = [_dial("hexy", dials[2], needles[2])]
	var nx: Variant = _bits(d.get("next"))
	var nf: Variant = _bits(d.get("next_from"))
	var change: Variant = null
	if nx != null and nf != null:
		change = []
		for i in range(6):
			change.append(((int(nx) ^ int(nf)) >> i) & 1 == 1)
	moon.append({"key": "forecast", "kind": "lit", "lit": change})
	var cast: Variant = d.get("cast")
	if cast is Dictionary:
		var mv: Variant = _bits((cast as Dictionary).get("moving"))
		var lit: Array = []
		for i in range(6):
			lit.append(mv != null and ((int(mv) >> i) & 1) == 1)
		moon.append({"key": "cast", "kind": "lit", "lit": lit})
	var dip: Variant = d.get("dip")
	if dip is float or dip is int:
		moon.append({"key": "dip", "kind": "dip", "near": clampf(float(dip), 0.0, 1.0)})
	var m: Variant = d.get("match")
	if m is Dictionary and (m as Dictionary).get("theirs") is Dictionary:
		var mine: Variant = (m as Dictionary).get("mine")
		moon.append({"key": "match", "kind": "match", "theirs": int((m as Dictionary)["theirs"].get("line", 0)),
			"mine": int((mine as Dictionary).get("line", 0)) if mine is Dictionary else 0,
			"rel": String((m as Dictionary).get("rel", "")), "tone": String((m as Dictionary).get("tone", "")),
			"apart": int((m as Dictionary).get("kind", -1))})
	return {"sun": {"centre": _bits(d.get("now")), "rings": sun},
		"earth": {"centre": null, "rings": earth},
		"moon": {"centre": nx, "rings": moon}}


static func _dial(key: String, values: Variant, needle: Variant) -> Dictionary:
	return {"key": key, "kind": "dial", "values": _six(values), "needle": int(needle) if (needle is int or needle is float) else -1}


## One line: "sun=now,human,steady,cross_sun earth=world,cross_earth moon=next,hexy,forecast".
static func proof(l: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for b: String in ["sun", "earth", "moon"]:
		var ks: PackedStringArray = PackedStringArray()
		if (l[b] as Dictionary)["centre"] != null:
			ks.append("now" if b == "sun" else "next")
		for r: Dictionary in (l[b] as Dictionary)["rings"]:
			ks.append(String(r["key"]))
		parts.append("%s=%s" % [b, ",".join(ks)])
	return " ".join(parts)


static func _a(line: int) -> float:
	return PI / 2.0 + TAU * float(line) / 6.0


static func _arc(out: Array, c: Vector2, r: float, a0: float, a1: float, col: Color, w: float, dash: bool = false) -> void:
	out.append({"op": "arc", "c": c, "r": r, "a0": a0, "a1": a1, "color": col, "w": w, "dash": dash})


## The draw ops of one body: {c, r} its circle (r: the body's own radius, the rings outside it),
## `gap` px between rings, u the dp unit. The centre hexagram sits inside r.
static func ops(body: Dictionary, c: Vector2, r: float, gap: float, u: float) -> Array:
	var out: Array = []
	var w: float = Style.LINE_W * u
	var half: float = deg_to_rad(ARC_DEG) / 2.0
	var cen: Variant = body.get("centre")
	if cen != null and r > 4.0 * u:
		var bw: float = r * 0.9
		var pitch: float = r * 1.2 / 6.0
		for i in range(6):
			var y: float = c.y + pitch * 2.5 - pitch * float(i)
			var x0: float = c.x - bw / 2.0
			if ((int(cen) >> i) & 1) == 1:
				out.append({"op": "line", "a": Vector2(x0, y), "b": Vector2(x0 + bw, y), "color": Style.LINE, "w": 2.0 * w})
			else:
				out.append({"op": "line", "a": Vector2(x0, y), "b": Vector2(x0 + bw * 0.4, y), "color": Style.LINE, "w": 2.0 * w})
				out.append({"op": "line", "a": Vector2(x0 + bw * 0.6, y), "b": Vector2(x0 + bw, y), "color": Style.LINE, "w": 2.0 * w})
	var k: int = 0
	for ring: Dictionary in body.get("rings", []):
		k += 1
		var rr: float = r + gap * float(k)
		match String(ring["kind"]):
			"dial":
				var vals: Variant = ring["values"]
				for i in range(6):
					var a0: float = _a(i) - half
					var a1: float = _a(i) + half
					var v: Variant = (vals as Array)[i] if vals != null else null
					if v == null:
						_arc(out, c, rr, a0, a1, Style.DIM, w, true)
						continue
					_arc(out, c, rr, a0, a1, Style.DIM, w)
					var hi: bool = i == int(ring["needle"])
					if float(v) > 0.0:
						_arc(out, c, rr, a0, a0 + (a1 - a0) * clampf(float(v), 0.0, 1.0), Style.BRIGHT if hi else Style.LINE, (2.0 if hi else 1.5) * w)
			"lit":
				var lit: Variant = ring["lit"]
				for i in range(6):
					if lit == null:
						_arc(out, c, rr, _a(i) - half, _a(i) + half, Style.DIM, w, true)
					elif bool((lit as Array)[i]):
						_arc(out, c, rr, _a(i) - half, _a(i) + half, Style.BRIGHT, 2.0 * w)
					else:
						_arc(out, c, rr, _a(i) - half, _a(i) + half, Style.DIM, w)
			"cross":
				var slot: float = TAU / 12.0
				var hs: float = slot * 0.4
				for g in range(2):
					var gv: Variant = (ring["gates"] as Array)[g]
					for i in range(6):
						var mid: float = PI / 2.0 + slot * float(g * 6 + i)
						if not (gv is Dictionary):
							_arc(out, c, rr, mid - hs, mid + hs, Style.DIM, w, true)
							continue
						var bright: bool = int((gv as Dictionary).get("line", 0)) == i + 1
						var col: Color = Style.BRIGHT if bright else Style.LINE
						var ww: float = (2.0 if bright else 1.0) * w
						if ((int((gv as Dictionary).get("bits", 0)) >> i) & 1) == 1:
							_arc(out, c, rr, mid - hs, mid + hs, col, ww)
						else:
							_arc(out, c, rr, mid - hs, mid - hs * 0.25, col, ww)
							_arc(out, c, rr, mid + hs * 0.25, mid + hs, col, ww)
			"dip":
				var nr: float = float(ring["near"])
				_arc(out, c, rr, 0.0, TAU, Color(Style.AMBER, 0.25 + 0.75 * nr), (1.0 + nr) * w)
			"radar":
				out.append({"op": "arc", "c": c, "r": rr, "a0": 0.0, "a1": TAU, "color": Color(Style.DIM, 0.5), "w": w, "dash": false})
				var mm: Variant = ring["m"]
				var near: float = 1.0 if mm == null else clampf(1.0 - (float(mm) - 1.0) / 9.0, 0.0, 1.0)
				var span: float = deg_to_rad(lerpf(6.0, 30.0, near))
				var at: float = deg_to_rad(float(ring["deg"])) - PI / 2.0
				_arc(out, c, rr, at - span / 2.0, at + span / 2.0, Style.BRIGHT, 2.0 * w)
			"match":
				var lo: int = mini(int(ring["mine"]), int(ring["theirs"]))
				var hi2: int = maxi(int(ring["mine"]), int(ring["theirs"]))
				for i in range(6):
					var line: int = i + 1
					var col2: Color = Style.DIM
					var w2: float = w
					if line == int(ring["theirs"]):
						col2 = Style.BRIGHT
						w2 = 2.0 * w
					elif line == int(ring["mine"]):
						col2 = Style.LINE
						w2 = 2.0 * w
					elif line > lo and line < hi2:
						col2 = tone_color(String(ring.get("tone", "")))
					_arc(out, c, rr, _a(i) - half, _a(i) + half, col2, w2)
				# (b186, b185 duo: the Moon ring showed the blip, not the match) the kind (0 .. 5 lines
				# apart, Companionship .. Karmic) is a second, outer arc of kind + 1 segments in its tone
				var kd: int = int(ring.get("apart", -1))
				if kd >= 0:
					for j in range(kd + 1):
						_arc(out, c, rr + 3.0 * w, _a(j) - half, _a(j) + half, tone_color(String(ring.get("tone", ""))), 2.0 * w)
	return out
