extends "res://ui/face.gd"
## (cl1) 02 LIVE: the creature fills the disc, the ORIGINAL tensegrity (the cube's 3D
## stage, scripts/creature/creature_ball_original.gd), not a 2D glyph. (sh1, retired) the
## tensegrity vector equilibrium (ui/ico_glyph.gd), its 6 struts the 6 lines of the
## brain's figure (tick X; yang long gold, yin short blue), the moving line
## (the judgement's k) the yellow strut, its 12 tips and 24 cords; the heading
## as a gold needle. On day one (growth phase 1, EGG, or no phase yet) the
## egg: the rhombic dodecahedron shell around the brain, one rhombic face lit
## for each held habit. A touch on a strut opens that line's source and its
## add-ons (the honeycomb below); the centre says the figure.
## (before sh1) Six readings and one opened source inside the frame's disc. Each source
## hexagon's six edges are its line's habit (view.habits, D61): floor(6 x the
## run's fraction of the threshold) edges lit clockwise from the top, all six
## when the habit is held; an absent measure is the edge ring dashed.
const Hex = preload("res://ui/hex_handle.gd")
const Frame = preload("res://ui/frame_geometry.gd")
const Ico = preload("res://ui/ico_glyph.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const DialMarks = preload("res://ui/dial_marks.gd")
var offset: Vector2 = Vector2.ZERO

func hit_at(p: Vector2) -> Dictionary:
	if p.distance_to(size / 2.0) > side() / 2.0:
		return {}
	return super.hit_at(p)

func swipe_mode(_p: Vector2) -> String:
	return ""

func pan(r: Dictionary) -> bool:
	var source: int = int(view.get("open_source", -1))
	var origin: Vector2 = r.get("origin", Vector2.ZERO)
	if source < 0 or origin.distance_to(size / 2.0) > side() / 2.0:
		return false
	var addons: Array = view["tiles"][source]["addons"]
	var reach: float = Frame.honeycomb_pitch() * float(Frame.honeycomb_shell(addons.size() + 1)) * u + 24.0 * u
	var limit: float = maxf(0.0, reach - side() / 2.0)
	if addons.is_empty() or limit <= 0.0:
		return false
	if String(r.get("phase", "")) != "cancel":
		offset = (offset + Vector2(r.get("step", Vector2.ZERO))).clamp(-Vector2.ONE * limit, Vector2.ONE * limit)
		show_view(view, u)
	return true

func build(v: Dictionary) -> void:
	if int(v.get("open_source", -1)) >= 0:
		_honeycomb(v, int(v["open_source"]))
	else:
		# (gd6 live cleanup, owner: "hexy and dial overlapping with skeleton") the skeleton owns
		# Live's disc (live_glass.gd): no dial, no growth station, no near Hexy's ring, no word.
		# _brain / _dials / _body stay for the faces that reuse them (Connect's triangle).
		offset = Vector2.ZERO
		_drawn_body = ""
		_drawn_peer = ""


## (gd6) Whether any dial mark or dial touch is on this face now (the live_layout proof).
func dials_drawn() -> bool:
	for it: Dictionary in items:
		if it.has("dial"):
			return true
	for h: Dictionary in hits:
		if String((h["action"] as Dictionary).get("do", "")) == "dial":
			return true
	return false

func _put(h: RefCounted, action: Dictionary) -> void:
	for p: Vector2 in h.points():
		if p.distance_to(size / 2.0) > side() / 2.0 + 0.01:
			return
	items.append({"type": "hex", "rect": h.touch_rect(), "hex": h, "mode": h.mode, "level": h.level, "word": h.word})
	if not action.is_empty():
		hit(h.touch_rect(), action)

func _sources(v: Dictionary) -> void:
	var r: float = side() / 2.0 - 36.0
	for i in range(6):
		var t: Dictionary = v["tiles"][i]
		var a: float = deg_to_rad(float(t["angle"]))
		var h := Hex.new()
		h.centre = size / 2.0 + Vector2(sin(a), -cos(a)) * r
		h.size = Hex.CELL
		h.u = u
		h.word = String(t["title"])
		h.well = true
		if t.get("value") == null and float(t.get("level", 0.0)) <= 0.0:
			h.mode = Hex.Mode.DASHED
		else:
			h.mode = Hex.Mode.OUTLINED
			h.level = float(t["level"])
		var habits: Array = v.get("habits", [])
		var habit: Variant = habits[i] if i < habits.size() else null
		if habit != null:
			h.show_edges = true
			h.lit_edges.assign(range(floori(6.0 * clampf(float(habit), 0.0, 1.0) + 0.0001)))
		_put(h, {"do": "source", "i": i})
		if not items.is_empty() and items[-1]["hex"] == h:
			items[-1]["habit"] = habit
	var c := Hex.new()
	c.centre = size / 2.0
	c.size = Hex.CENTRE
	c.u = u
	c.mode = Hex.Mode.OUTLINED
	var d: Dictionary = v.get("download", {})
	if String(d.get("state", "")) in ["downloading", "verifying"] and d.get("got") != null and d.get("total") != null and int(d["total"]) > 0:
		c.level = clampf(float(d["got"]) / float(d["total"]), 0.0, 1.0)
	_put(c, {"do": "jump", "n": 1})

func _honeycomb(v: Dictionary, source: int) -> void:
	var t: Dictionary = v["tiles"][source]
	var addons: Array = t["addons"]
	var limit: float = maxf(0.0, (Frame.honeycomb_pitch() * Frame.honeycomb_shell(addons.size() + 1) + 24.0) * u - side() / 2.0)
	offset = Vector2.ZERO if addons.is_empty() else offset.clamp(-Vector2.ONE * limit, Vector2.ONE * limit)
	var c := Hex.new()
	c.centre = size / 2.0 + offset
	c.size = Hex.CENTRE
	c.u = u
	c.mode = Hex.Mode.FILLED
	c.word = String(t["title"])
	_put(c, {"do": "close_source"})
	for i in range(addons.size() + 1):
		var h := Hex.new()
		h.centre = size / 2.0 + offset + Frame.honeycomb_point(i + 1) * u
		h.size = Hex.CELL
		h.u = u
		if i == addons.size():
			h.mode = Hex.Mode.DASHED
			_put(h, {"do": "addon_file"})
			continue
		var a: Dictionary = addons[i]
		h.word = String(a.get("id", ""))
		var missing: Array = a.get("missing", [])
		h.mode = Hex.Mode.FILLED if bool(a.get("on", false)) else (Hex.Mode.DASHED if not missing.is_empty() or String(a.get("why", "")).contains("refused") else Hex.Mode.OUTLINED)
		if bool(a.get("offer", false)):
			# (ad2) Offered by a Hexy near, not here yet: outlined, one mark to take.
			h.mode = Hex.Mode.OUTLINED
			h.count = 1
		_put(h, {"do": "addon", "name": h.word})

func _draw() -> void:
	super._draw()
	for it: Dictionary in items:
		if not it.has("hex"):
			continue
		var h: Variant = it["hex"]
		# (sh1) the opened source's honeycomb as regular flat-top cells of ui/hex_grid.gd,
		# edge to edge at the honeycomb's pitch (side = pitch / sqrt 3), no 40 x 46 handle
		var sd: float = Frame.honeycomb_pitch() * u / sqrt(3.0) - 1.0 * u
		var pts: PackedVector2Array = HexGrid.hexagon(h.centre, sd)
		var mode: int = int(it["mode"])
		if mode == Hex.Mode.FILLED:
			draw_colored_polygon(pts, Kit.HEX_SOLID_STRONG)
		elif mode == Hex.Mode.DIM:
			draw_colored_polygon(pts, Kit.HEX_DIM)
		var dash: float = 4.0 * u if mode == Hex.Mode.DASHED else 0.0
		Kit.outline(self, pts, Kit.ACCENT, Kit.W_HEX * u, dash, 3.0 * u if dash > 0.0 else -1.0)
		if String(it.get("word", "")) != "":
			Kit.text_centre(self, h.centre, String(it["word"]).left(8), Style.type_px(Style.SMALL, u), Kit.HEX_TEXT_DARK if mode == Hex.Mode.FILLED else Kit.HEX_TEXT)
		if int(h.count) > 0:
			draw_circle(h.centre + Vector2(0, -sd * 0.6), 2.0 * u, Kit.HEX_LIT)


## (cl1) The brain is the original tensegrity, drawn over the whole disc by the cube's
## stage (vector equilibrium, or on day one the rhombic dodecahedron egg); a strut's touch opens
## its line's source (the stage answers it). The face keeps only the growth stations,
## five marks on the rim's upper arc, the reached ones filled.
func _brain(v: Dictionary) -> void:
	var c: Vector2 = size / 2.0
	var R: float = side() / 2.0
	var b: Dictionary = v.get("brain", {})
	var phase: Variant = b.get("phase")
	var ph: int = int(phase) if phase != null else 0
	for k in range(5):
		var a: float = deg_to_rad(-90.0 + (float(k) - 2.0) * 10.0)  # (cl1) the upper arc: the lower one holds the cube's six marks
		circle(c + Vector2(cos(a), sin(a)) * (R - 6.0 * u), 2.5 * u, Kit.ACCENT, k < ph, Style.LINE_W * u)


## (lv1) The three dials inside the disc, the retired 64-tick dial (ui/dial_marks.gd) in the
## model's order: human at 10 o'clock, world at 2, hexy at 6, each DIAL_R of the disc's radius
## at DIAL_AT of it from the centre. view["dials"] holds only the dials the app really reads
## (screen_model.live_dials); a dial without a reading is absent here, never drawn empty.
## Drawn through ui/style.gd: dim rim and minor ticks, bright long ticks, the figure's struts.
const DIAL_R: float = 0.11
const DIAL_AT: float = 0.86
const DIAL_DEG: Array[float] = [-150.0, -30.0, 90.0]

func dial_centre(index: int) -> Vector2:
	var a: float = deg_to_rad(DIAL_DEG[clampi(index, 0, 2)])
	return size / 2.0 + Vector2(cos(a), sin(a)) * DIAL_AT * side() / 2.0

func _dials(v: Dictionary) -> void:
	var rad: float = DIAL_R * side() / 2.0
	for d: Dictionary in v.get("dials", []):
		var c: Vector2 = dial_centre(int(d["index"]))
		for op: Dictionary in DialMarks.plan(d, c, rad / DialMarks.UNIT_R, u, Style.LINE, Style.BRIGHT):
			var tag: Dictionary = {"dial": String(d["name"]), "source": String(d["source"])}
			match String(op["kind"]):
				"rim":
					circle(c, float(op["r"]), op["color"], false, float(op["w"]))
				"tick", "cord", "line":
					line(op["a"], op["b"], op["color"], float(op["w"]))
				"reading":
					arc(c, float(op["r"]), float(op["a0"]), float(op["a1"]), op["color"], float(op["w"]))
			items[-1].merge(tag)
		hit(Rect2(c - Vector2(rad, rad), Vector2(rad, rad) * 2.0), {"do": "dial", "i": int(d["index"])})


## (lb1) 02 LIVE = BODY (owner 2026-10-17: "Hexy watches your face/body pose
## through the front camera and reads your posture and mood as a sense"). Two
## rings in the two free sixths of the dials' hexagon (8 and 4 o'clock), BODY_R
## of the disc's radius at BODY_AT of it:
##   8 o'clock  this phone's body, THE HANDLE (do body_sense): dashed while the
##              sense is off; a solid ring while on; while it reads, the camera's
##              own landmarks as a few thin lines (view.body.lines: shoulders,
##              ears through the eyes, the mouth, the neck to the nose, in a
##              mirror's frame) and the two words under them: posture, then mood
##              (the face's expression; "unseen" for a part not seen).
##   4 o'clock  the near Hexy's last summary (words only cross: its lines are the
##              posture word's schematic); absent while nothing fresh was heard
##              (never drawn empty).
## Each reading is logged once when first drawn: "hexy drawn: live body ...".
const BODY_R: float = 0.24
const BODY_AT: float = 0.70
const BODY_DEG: Array[float] = [150.0, 30.0]
var _drawn_body: String = ""
var _drawn_peer: String = ""

func body_centre(index: int) -> Vector2:
	var a: float = deg_to_rad(BODY_DEG[clampi(index, 0, 1)])
	return size / 2.0 + Vector2(cos(a), sin(a)) * BODY_AT * side() / 2.0

func _body(v: Dictionary) -> void:
	var b: Dictionary = v.get("body", {}) if v.get("body") is Dictionary else {}
	var rr: float = BODY_R * side() / 2.0
	# (gd6, owner: "this small circle is flaw") no own ring at 8 o'clock: the body sense is
	# on while Live is in front and its skeleton is drawn large behind Hexy (live_glass.gd).
	_drawn_body = ""
	var peer: Dictionary = b.get("peer", {}) if b.get("peer") is Dictionary else {}
	if peer.is_empty() or not peer.has("posture"):
		_drawn_peer = ""
		return
	var pc: Vector2 = body_centre(1)
	circle(pc, rr, Style.DIM, false, Style.LINE_W * u)
	items[-1]["body"] = "peer"
	if peer.get("lines") is Array:
		_figure(pc, rr, peer["lines"], Style.DIM)
	_words(pc, rr, String(peer["posture"]), String(peer.get("mood", "")))
	var pkey: String = "peer %s posture=%s mood=%s" % [String(peer.get("id8", "-")), String(peer["posture"]), String(peer.get("mood", ""))]
	if pkey != _drawn_peer:
		_drawn_peer = pkey
		print("hexy drawn: live body " + pkey)


## The lines ([[x, y], [x, y]] in shoulder widths, origin the shoulder midpoint,
## y down) inside a ring of radius rr: the shoulder line a little below the
## centre, one shoulder width 0.8 rr; a point beyond 0.9 rr is held on that
## circle, so nothing leaves its ring.
func _figure(c: Vector2, rr: float, lines: Array, col: Color) -> void:
	for seg: Variant in lines:
		if not (seg is Array) or (seg as Array).size() != 2:
			continue
		var ends: Array[Vector2] = []
		for q: Variant in (seg as Array):
			if q is Array and (q as Array).size() == 2:
				ends.append(c + (Vector2(float(q[0]), float(q[1])) * 0.8 * rr + Vector2(0.0, 0.05 * rr)).limit_length(0.9 * rr))
		if ends.size() == 2:
			line(ends[0], ends[1], col, Style.LINE_W * u)


## Posture over mood, small, in the ring's lower part.
func _words(c: Vector2, rr: float, posture: String, mood: String) -> void:
	var fs: int = Style.type_px(Style.TINY, u)
	label(c + Vector2(0.0, 0.50 * rr), posture.replace("_", " "), fs, Style.BRIGHT)
	if mood != "":
		label(c + Vector2(0.0, 0.80 * rr), mood.replace("_", " "), fs, Style.LINE)
