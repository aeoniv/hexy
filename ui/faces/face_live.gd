extends "res://ui/face.gd"
## (sh1) 02 LIVE: THE ONLY FACE THAT DRAWS HEXY. The brain fills the disc: the
## tensegrity icosahedron (ui/ico_glyph.gd), its 6 struts the 6 lines of the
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
		offset = Vector2.ZERO
		_brain(v)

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


## (sh1) The brain, and on day one the egg around it.
func _brain(v: Dictionary) -> void:
	var c: Vector2 = size / 2.0
	var R: float = side() / 2.0
	var b: Dictionary = v.get("brain", {})
	var fig: Variant = b.get("figure")
	var mv: int = int(b.get("moving", -1))
	var lines: Array = Ico.lines_of(int(fig), mv) if fig is int else [null, null, null, null, null, null]
	var phase: Variant = b.get("phase")
	var egg: bool = phase == null or int(phase) <= 1
	var r: float = R * (0.5 if egg else 0.78)
	if egg:
		var habits: Array = v.get("habits", [])
		var shell: Dictionary = Ico.rd_shell(c, R * 0.92, 0.5, 0.42)
		for f in range(12):
			var held: bool = f < habits.size() and habits[f] != null and float(habits[f]) >= 1.0
			if held:
				poly(shell["faces"][f], Color(Style.LINE, 0.18))
		for e: Array in shell["edges"]:
			line(e[0], e[1], Color(Style.DIM, 0.45 if e[2] else 0.9), Style.HAIR * u, 3.0 * u if e[2] else 0.0, 3.0 * u if e[2] else 0.0)
		for p: Vector2 in shell["cube"]:
			circle(p, 3.0 * u, Color(Style.DIM, 0.9), false, 0.7 * u)
		for p: Vector2 in shell["octa"]:
			circle(p, 4.0 * u, Ico.CORD, false, 0.8 * u)
	# (L6) the breath ring, dashed, just outside the brain
	circle(c, r * 1.06, Color(Style.DIM, 0.5), false, 0.6 * u, 3.0 * u, 4.0 * u)
	# (E4) the growth stations EGG .. ELDER: five marks on the rim's lower arc, the reached ones filled
	var ph: int = int(phase) if phase != null else 0
	for k in range(5):
		var a: float = deg_to_rad(90.0 + (float(k) - 2.0) * 22.0)
		circle(c + Vector2(cos(a), sin(a)) * R * 0.95, 2.5 * u, Ico.CORD, k < ph, 0.7 * u)
	Ico.add_to(self, c, r, lines)
	var g: Dictionary = Ico.parts(c, r)
	for i in range(6):
		var st: Array = g["struts"][i]
		# the touch sits on the strut's upper end, where the six are apart
		var m: Vector2 = (st[0] as Vector2).lerp(st[1], 0.2)
		hit(Rect2(m - Vector2.ONE * 12.0 * u, Vector2.ONE * 24.0 * u), {"do": "source", "i": i})
	# (L8) the reading line, small type in the port's font, words only where they read
	# something: the figure's number and name, the moving line, the heading, the phase
	var parts: PackedStringArray = PackedStringArray()
	if b.get("number") != null:
		parts.append("#%s %s" % [str(b["number"]), String(b.get("name", ""))])
	if mv >= 0:
		parts.append("line %d" % (mv + 1))
	if b.get("heading") is float or b.get("heading") is int:
		parts.append("%d°" % int(round(float(b["heading"]))))
	if phase != null:
		parts.append(["EGG", "HATCHLING", "PUP", "COMPANION", "ELDER"][clampi(int(phase) - 1, 0, 4)])
	if not parts.is_empty():
		var fs: int = Style.type_px(Style.SMALL, u)
		var at: Vector2 = c + Vector2(0, R * 0.8)
		text(Rect2(at - Vector2(R * 0.55, 0), Vector2(R * 1.1, fs * 1.4)), " · ".join(parts), fs, Kit.MUTED, true, 1)
	var hd: Variant = b.get("heading")
	if hd is float or hd is int:
		var a: float = deg_to_rad(float(hd)) - PI / 2.0
		line(c, c + Vector2(cos(a), sin(a)) * R * 0.95, Ico.GOLD, Style.STRUT * u)
