extends RefCounted
## (b205c, mock v7) THE LIVE THING IN THE DISC of Connect, Share and Reflect, drawn on a face
## (face.gd) from its view's "v7" (scripts/integration/model/social_ring.gd). Loaded lazily by
## face_connect.gd / face_share.gd / face_reflect.gd: off the first frame. Every mark a reading or
## a handle; the faces redraw only when their view changes (one per model tick).
##   connect7  a bond ring on each dot (the match's agreed share; a dim track when none) and a gold
##             line from the centre to the Hexy followed (hot / cold is said in the chat)
##   share7    the live stage (three rings, gold while an act runs and a moment after) and six seats on the rim (me
##             first; filled = in the act; gold rim = the Hexy chosen, named; a seat's tap picks it)
##   reflect7  12 phase arcs (now gold, the next window a faint gold: the forecast), 64 step ticks
##             (done lit), your step gold, the Sun filled, the Moon hollow, three layer rings
##             (codon, centre, nerve), the cast (else your step's hexagram) in the middle, its number

const Style = preload("res://ui/style.gd")
const Kit = preload("res://ui/kit.gd")
const Radar = preload("res://ui/radar_draw.gd")
const FrameGeometry = preload("res://ui/frame_geometry.gd")
const GOLD: Color = Style.AMBER
const LAYERS: PackedStringArray = ["codon", "centre", "nerve"]
## Radii as fractions of the disc's radius (mock7.html, DR 130).
const PHASE_R: float = 0.923
const TICK_OUT: float = 0.83
const TICK_IN: float = 0.785
const DOT_R: float = 0.808
const LAYER_R: Array[float] = [0.69, 0.63, 0.57]
const STAGE_R: Array[float] = [0.46, 0.66, 0.86]
const SEAT_R: float = 0.89
const SEAT_S: float = 0.077


static func _tell(f: Control, key: String, t: String) -> void:
	if String(f.get_meta(key, "")) != t:
		f.set_meta(key, t)
		print("hexy drawn: " + t)


static func connect7(f: Control, v7: Dictionary, at: Dictionary) -> void:
	var c: Vector2 = f.size / 2.0
	var uu: float = Radar.unit(f)
	var r: float = (Radar.MARK_UNITS + 4.0) * uu
	var t: String = String(v7.get("target", ""))
	var dots: Dictionary = v7.get("dots", {}) if v7.get("dots") is Dictionary else {}
	var bonds: PackedStringArray = PackedStringArray()
	if at.has(t) and Vector2(at[t]).distance_to(c) > r:
		var p: Vector2 = at[t]
		f.call("line", c, p - (p - c).normalized() * r, GOLD, f.call("px", Style.STRUT))
	for id: String in at:
		var p2: Vector2 = at[id]
		var b: Variant = (dots.get(id, {}) as Dictionary).get("bond")
		f.call("circle", p2, r, Color(Style.DIM, 0.7), false, f.call("px", Style.LINE_W), f.call("px", 2.0), f.call("px", 3.0))
		if b != null and float(b) > 0.0:
			f.call("arc", p2, r, -PI / 2.0, -PI / 2.0 + TAU * clampf(float(b), 0.0, 1.0), GOLD if id == t else Style.LINE, f.call("px", Style.W_BAR))
		bonds.append("%s:%s" % [id.left(8), str(int(roundf(float(b) * 100.0))) if b != null else "?"])
	_tell(f, "drawn7", "connect7 bonds=%s target=%s" % [",".join(bonds) if not bonds.is_empty() else "none", t.left(8) if at.has(t) else "none"])


## The stage and the seats; returns the seats' places by Hexy id (the transfers' lines end there).
static func share7(f: Control, v7: Dictionary, modal: bool) -> Dictionary:
	var c: Vector2 = f.size / 2.0
	var R: float = float(f.call("side")) / 2.0
	# lit while an act runs and STAGE_HOLD_MS after (social_ring.lit_stage): gold, full and wide
	var lit: String = String(v7.get("stage", ""))
	var on: bool = lit != ""
	for k in range(STAGE_R.size()):
		if on:
			f.call("circle", c, R * STAGE_R[k], Color(GOLD, 1.0 - 0.2 * float(k)), false, f.call("px", 4.0 - float(k)))
		else:
			f.call("circle", c, R * STAGE_R[k], Color(Style.DIM, 0.5), false, f.call("px", Style.HAIR))
	var seats: Array = v7.get("seats", []) if v7.get("seats") is Array else []
	var npos: Dictionary = {}
	var s: float = R * SEAT_S
	var said: PackedStringArray = PackedStringArray()
	for i in range(6):
		var p: Vector2 = c + Vector2.from_angle(deg_to_rad(-90.0 + 60.0 * float(i))) * R * SEAT_R
		if i >= seats.size():
			f.call("circle", p, s, Color(Style.DIM, 0.6), false, f.call("px", Style.LINE_W))
			continue
		var st: Dictionary = seats[i]
		var inside: bool = bool(st.get("in", false))
		f.call("circle", p, s, Style.BRIGHT if inside else Style.GROUND, true)
		f.call("circle", p, s, GOLD if bool(st.get("chosen", false)) else Style.LINE, false, f.call("px", 1.5))
		said.append("%s:%s" % ["me" if bool(st.get("me", false)) else String(st.get("id", "")).left(8), "in" if inside else "out"])
		if bool(st.get("me", false)):
			continue
		npos[String(st.id)] = p
		# (share refactor, owner 2026-11-09: "other phones as named dots") its name, inside the seat ring
		f.call("label", c + (p - c) * 0.84, "hexy-%s" % String(st.id).left(4), Style.type_px(Style.TINY, float(f.get("u"))),
			Kit.INK if bool(st.get("chosen", false)) else Kit.MUTED, true)
		if not modal:
			f.call("hit", Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0),
				{"do": "to", "id": String(st.id), "name": String(st.get("name", "")), "linked": bool(st.get("linked", false))})
	_tell(f, "drawn7", "share7 stage=%s seats=%s" % [lit if on else "none", ",".join(said)])
	return npos


## A phase's touch point on its arc (degrees clockwise from the top): its middle, else the end
## farthest from the ring of 8 parts' seats (the cube's own targets keep their place on Reflect).
static func _clear_of_seats(mid: float) -> float:
	var best: float = mid
	var best_d: float = -1.0
	for cand: float in [mid, mid - 14.0, mid + 14.0]:
		var a: float = deg_to_rad(cand - 90.0)
		var d: float = INF
		for seat in FrameGeometry.SEAT_ORDER:
			var sp: Vector2 = FrameGeometry.seat_point(seat, 1.0)
			if sp.is_finite():
				d = minf(d, absf(angle_difference(a, sp.angle())))
		if d > best_d + 0.05:
			best_d = d
			best = cand
	return best


static func _bits_lines(bits: int) -> Array:
	var out: Array = []
	for j in range(6):
		out.append((bits >> j) & 1 == 1)
	return out


static func reflect7(f: Control, v7: Dictionary) -> void:
	var c: Vector2 = f.size / 2.0
	var R: float = float(f.call("side")) / 2.0
	var ph: int = int(v7.get("phase", 0))
	var nxt: int = int(v7.get("next", 0))
	var at := func(fr: float, deg: float) -> Vector2: return c + Vector2.from_angle(deg_to_rad(deg - 90.0)) * R * fr
	# the 12 phases: the clock's now gold, the next window (the forecast) faint gold
	for i in range(12):
		var p: int = i + 1
		var mid: float = 30.0 * float(i)
		var col: Color = GOLD if p == ph else (Color(GOLD, 0.45) if p == nxt else Style.DIM)
		f.call("arc", c, R * PHASE_R, deg_to_rad(mid - 14.0 - 90.0), deg_to_rad(mid + 14.0 - 90.0), col, f.call("px", 6.0 if p == ph else 4.0))
		var hp: Vector2 = at.call(PHASE_R, _clear_of_seats(mid))
		var hw: float = R * 0.06
		f.call("hit", Rect2(hp - Vector2(hw, hw), Vector2(hw, hw) * 2.0), {"do": "rf7_phase", "i": p})
	# the 64 steps in Rave-wheel order: done lit
	var done: Array = v7.get("done", []) if v7.get("done") is Array else []
	for i in range(64):
		var deg: float = 360.0 * float(i) / 64.0
		f.call("line", at.call(TICK_OUT, deg), at.call(TICK_IN, deg), Style.LINE if done.has(i) else Style.DIM, f.call("px", Style.W_LIGHT))
	# you, the Sun, the Moon on the 64
	var you: int = int(v7.get("you", -1))
	var sun: int = int(v7.get("sun", -1))
	var moon: int = int(v7.get("moon", -1))
	if you >= 0:
		f.call("circle", at.call(DOT_R, 360.0 * float(you) / 64.0), R * 0.046, GOLD, true)
	if sun >= 0:
		f.call("circle", at.call(DOT_R, 360.0 * float(sun) / 64.0), R * 0.038, Style.BRIGHT, true)
	if moon >= 0:
		f.call("circle", at.call(DOT_R, 360.0 * float(moon) / 64.0), R * 0.038, Style.BRIGHT, false, f.call("px", 2.0))
	# the layer rings: a tap says the layer of your step
	var layer: String = String(v7.get("layer", ""))
	for k in range(LAYERS.size()):
		var lit: bool = LAYERS[k] == layer
		f.call("circle", c, R * LAYER_R[k], Color(Style.LINE, 0.8 if lit else 0.4), false, f.call("px", 1.5 if lit else 1.0), f.call("px", 2.0), f.call("px", 4.0))
		f.call("hit_ring", c, R * LAYER_R[k], R * 0.05, {"do": "rf7_layer", "k": LAYERS[k]})
	# the middle: the cast (building or kept), else your step's hexagram; its tap casts
	var cast: Dictionary = v7.get("cast", {}) if v7.get("cast") is Dictionary else {}
	var hat: Vector2 = c + Vector2(0.0, -R * 0.27)
	var w: float = R * 0.31
	var step: Dictionary = v7.get("step", {}) if v7.get("step") is Dictionary else {}
	if not cast.is_empty():
		f.call("hexagram", hat, w, cast.get("lines", []), cast.get("moving", []), 2.4)
	elif int(v7.get("bits", -1)) >= 0:
		f.call("hexagram", hat, w, _bits_lines(int(v7.bits)), [], 2.4)
	f.call("hit", Rect2(hat - Vector2(w, w) * 0.6, Vector2(w, w) * 1.2), {"do": "rf_line"})
	var fs: int = Style.type_px(Style.SMALL, float(f.get("u")))
	# (mock v7) under it the step: "31 Influence", then its phase "phase 7 · approach to the cave"
	if not step.is_empty():
		var name: String = String(v7.get("step_name", "")) if String(v7.get("step_name", "")) != "" else str(int(step.hex))
		f.call("label", c + Vector2(0.0, R * 0.13), name, fs, Style.BRIGHT, true)
		if String(v7.get("step_phase", "")) != "":
			f.call("label", c + Vector2(0.0, R * 0.13 + float(fs) * 1.35), String(v7.step_phase), fs, Style.LINE, true)
	_tell(f, "drawn7", "reflect7 you=%d sun=%d moon=%d phase=%d next=%d done=%d cast=%d" % [you, sun, moon, ph, nxt, done.size(), int(cast.get("number", 0))])
