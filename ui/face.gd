extends Control
## ONE FACE'S CONTENT (s6 screen), the base of ui/faces/*: what extras.ts
## FACES draws inside the active face's .face-content. THE CONTRACT (face-f):
## the scene host (ui/cube_view.gd) hands a face a square (`size`) and the
## scale `u`: on 01..06 the disc inside the innermost ring (232 at 412 x 840,
## 180 at 360 x 740), shown masked to its circle (radius size / 2: nothing a
## face draws beyond it is seen); 07 a square of side min(388, w - 24),
## unmasked. Place everything from the centre of the square and scale with
## it. A face may add `func pan(r: Dictionary) -> bool`: a drag that starts on
## it (ui/gestures.gd's drag / swipe result, positions in the face's own px)
## is offered at its start; true takes it (the cube does not turn) and the
## rest of the drag comes to it too. Frames:
##   v(x, y)  the drawings' svg viewBox "-50 -50 100 100" over 100 cqmin
##            (interface.css .radar / .fc-art: width / height 100cqmin)
##   cq(n)    n cqmin = n % of the content's side
##   px(n)    a CSS px of the prototype = n x u (ui/screen.gd)
## A face is laid out in build() from the model's face view -- never in
## _draw -- into two lists:
##   items  what is drawn, each with the rect it covers (the fit tests)
##   hits   tap targets {rect, action}; a tap lands on the nearest one, every
##          target at least 40 px (interface.screen.cube hit)
## The face takes no input (it is drawn into the cube's SubViewport); the
## cube reads every gesture and asks hit_at() what a tap landed on.

const Kit = preload("res://ui/kit.gd")

var items: Array[Dictionary] = []
var hits: Array[Dictionary] = []
## CSS px -> px (ui/screen.gd u).
var u: float = 1.0
var view: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


## Lay the face out for `v` (the model's face view) at the current size.
func show_view(v: Dictionary, unit: float) -> void:
	view = v
	u = unit
	items.clear()
	hits.clear()
	build(v)
	queue_redraw()


## Overridden by each face.
func build(_v: Dictionary) -> void:
	pass


## The action under `p` (face-local), or {}.
func hit_at(p: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for h in hits:
		var d: float = INF
		if h.has("ring"):
			# A circle's stroke (svg .fc-hit stroke-width 9): hit within the band.
			var off: float = absf(p.distance_to(h["c"]) - float(h["ring"]))
			if off <= maxf(float(h["band"]), 20.0 * u) / 2.0:
				d = off
		else:
			var r: Rect2 = h["rect"]
			var grown: Rect2 = r.grow(maxf(0.0, (40.0 * u - minf(r.size.x, r.size.y)) / 2.0))
			if grown.has_point(p):
				d = p.distance_to(r.get_center())
		if d < best_d:
			best_d = d
			best = h["action"]
	return best


## Where a swipe that starts at p goes (engine.ts pointerdown `ignore`): on a
## button or tap target it is ignored; on a scrolling area it scrolls; else
## the cube moves ("").
func swipe_mode(p: Vector2) -> String:
	for h in hits:
		if not h.has("ring") and (h["rect"] as Rect2).has_point(p):
			return "ignore"
	return ""


func hit_ring(c: Vector2, r: float, band: float, action: Dictionary) -> void:
	hits.append({"rect": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), "c": c, "ring": r, "band": band, "action": action})


# --- frames ------------------------------------------------------------------------

func side() -> float:
	return minf(size.x, size.y)


## svg viewBox -50..50 -> px, centred.
func v(x: float, y: float) -> Vector2:
	return size / 2.0 + Vector2(x, y) * side() / 100.0


func vl(n: float) -> float:
	return n * side() / 100.0


func cq(n: float) -> float:
	return n * side() / 100.0


func px(n: float) -> float:
	return n * u


func fpx(n: float) -> int:
	return maxi(6, int(round(n * u)))


## An svg font size (user units) -> px.
func vfs(n: float) -> int:
	return maxi(6, int(round(vl(n))))


# --- primitives --------------------------------------------------------------------

## Rows of text fitted to `box` (width), from its top; centred or left.
## Returns the rect the rows cover.
func text(box: Rect2, s: String, fsize: int, color: Color, centred: bool = false, max_rows: int = 1, f: Font = null, line_h: float = -1.0) -> Rect2:
	var fo: Font = Kit.font() if f == null else f
	var rows: PackedStringArray = Kit.fit(s, fsize, box.size.x, max_rows, fo)
	var lh: float = fo.get_height(fsize) if line_h <= 0.0 else line_h
	var covered: Rect2 = Rect2(box.position, Vector2.ZERO)
	for i in range(rows.size()):
		var tw: float = Kit.width_of(rows[i], fsize, fo)
		var x: float = box.position.x + ((box.size.x - tw) / 2.0 if centred else 0.0)
		var r: Rect2 = Rect2(Vector2(x, box.position.y + i * lh), Vector2(tw, lh))
		items.append({"type": "text", "rect": r, "text": rows[i], "size": fsize, "color": color, "font": fo,
			"base": r.position.y + (lh - fo.get_height(fsize)) / 2.0 + fo.get_ascent(fsize)})
		covered = r if i == 0 else covered.merge(r)
	return covered


## One row with its baseline at `at` (svg text, text-anchor middle / start).
func label(at: Vector2, s: String, fsize: int, color: Color, anchor_mid: bool = true, f: Font = null) -> Rect2:
	var fo: Font = Kit.font() if f == null else f
	var tw: float = Kit.width_of(s, fsize, fo)
	var x: float = at.x - tw / 2.0 if anchor_mid else at.x
	var r: Rect2 = Rect2(Vector2(x, at.y - fo.get_ascent(fsize)), Vector2(tw, fo.get_height(fsize)))
	items.append({"type": "text", "rect": r, "text": s, "size": fsize, "color": color, "font": fo, "base": at.y})
	return r


func line(a: Vector2, b: Vector2, color: Color, width: float = 1.0, dash: float = 0.0, gap: float = 0.0) -> void:
	var r: Rect2 = Rect2(a, Vector2.ZERO).expand(b).grow(width / 2.0)
	items.append({"type": "line", "rect": r, "a": a, "b": b, "color": color, "width": width, "dash": dash, "gap": gap})


func polyline(pts: PackedVector2Array, color: Color, width: float = 1.0, dash: float = 0.0, gap: float = 0.0) -> void:
	var r: Rect2 = Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	items.append({"type": "polyline", "rect": r.grow(width / 2.0), "pts": pts, "color": color, "width": width, "dash": dash, "gap": gap})


func circle(c: Vector2, r: float, color: Color, filled: bool = false, width: float = 1.0, dash: float = 0.0, gap: float = 0.0) -> void:
	items.append({"type": "circle", "rect": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0).grow(0.0 if filled else width / 2.0),
		"c": c, "r": r, "color": color, "filled": filled, "width": width, "dash": dash, "gap": gap})


func arc(c: Vector2, r: float, a0: float, a1: float, color: Color, width: float) -> void:
	items.append({"type": "arc", "rect": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0).grow(width / 2.0),
		"c": c, "r": r, "a0": a0, "a1": a1, "color": color, "width": width})


## A rect (CSS box): fill and / or border, radius, dashed border.
func box(r: Rect2, fill: Color, stroke: Color = Color(0, 0, 0, 0), width: float = 1.0, radius: float = 0.0, dash: float = 0.0, gap: float = -1.0) -> void:
	items.append({"type": "rect", "rect": r, "fill": fill, "stroke": stroke, "width": width, "radius": radius, "dash": dash, "gap": gap})


func poly(pts: PackedVector2Array, fill: Color, stroke: Color = Color(0, 0, 0, 0), width: float = 1.0, dash: float = 0.0, gap: float = 0.0) -> void:
	var r: Rect2 = Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	items.append({"type": "poly", "rect": r.grow(width / 2.0), "pts": pts, "fill": fill, "stroke": stroke, "width": width, "dash": dash, "gap": gap})


func hit(r: Rect2, action: Dictionary) -> void:
	hits.append({"rect": r, "action": action})


## extras.ts empty(): the absent drawing behind (drawn by the caller), then
## .fc-missing (600 11px/1.3 mono, muted, max 70 %) and the .fc-act button
## (min-height 30, padding 0 12, radius 10, accent border, 600 11px mono),
## gap 6, centred in the face (.fc-empty padding 10 %). Returns the button
## rect (Rect2() when none).
func missing(line_text: String, button: String, action: Dictionary, area: Rect2 = Rect2()) -> Rect2:
	var a: Rect2 = Rect2(Vector2.ZERO, size) if area.size == Vector2.ZERO else area
	var inner_w: float = a.size.x * 0.8
	var max_w: float = inner_w * 0.7
	var fs: int = fpx(11)
	var lh: float = 1.3 * 11.0 * u
	var rows: PackedStringArray = Kit.fit(line_text, fs, max_w, 4, Kit.bold())
	var btn_h: float = 30.0 * u
	var btn_w: float = Kit.width_of(button, fs, Kit.bold()) + 24.0 * u + 2.0 * u
	var total: float = rows.size() * lh + (6.0 * u + btn_h if button != "" else 0.0)
	var top: float = a.position.y + (a.size.y - total) / 2.0
	var cx: float = a.get_center().x
	for i in range(rows.size()):
		var tw: float = Kit.width_of(rows[i], fs, Kit.bold())
		var r: Rect2 = Rect2(Vector2(cx - tw / 2.0, top + i * lh), Vector2(tw, lh))
		items.append({"type": "text", "rect": r, "text": rows[i], "size": fs, "color": Kit.MUTED, "font": Kit.bold(),
			"base": r.position.y + (lh - Kit.bold().get_height(fs)) / 2.0 + Kit.bold().get_ascent(fs)})
	if button == "":
		return Rect2()
	var br: Rect2 = Rect2(Vector2(cx - btn_w / 2.0, top + rows.size() * lh + 6.0 * u), Vector2(btn_w, btn_h))
	button_at(br, button, action)
	return br


## A .fc-act button: transparent, accent border 1 px, radius 10, accent text.
func button_at(br: Rect2, label_text: String, action: Dictionary) -> void:
	box(br, Color(0, 0, 0, 0), Kit.ACCENT, 1.0 * u, 10.0 * u)
	var fs: int = fpx(11)
	items.append({"type": "text", "rect": br, "text": label_text, "size": fs, "color": Kit.ACCENT, "font": Kit.bold(),
		"base": br.get_center().y + (Kit.bold().get_ascent(fs) - Kit.bold().get_descent(fs)) / 2.0,
		"x": br.get_center().x - Kit.width_of(label_text, fs, Kit.bold()) / 2.0})
	hit(br, action)


# --- drawing -------------------------------------------------------------------------

func _draw() -> void:
	for it in items:
		var col: Color = it["color"] if it.has("color") else Color.WHITE
		match String(it["type"]):
			"text":
				var r: Rect2 = it["rect"]
				var fo: Font = it["font"]
				var x: float = float(it.get("x", r.position.x))
				draw_string(fo, Vector2(x, float(it["base"])), String(it["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(it["size"]), col)
			"line":
				if float(it["dash"]) > 0.0:
					Kit.dash_line(self, it["a"], it["b"], col, float(it["width"]), float(it["dash"]), float(it["gap"]))
				else:
					draw_line(it["a"], it["b"], col, float(it["width"]), true)
			"polyline":
				var pts: PackedVector2Array = it["pts"]
				if float(it["dash"]) > 0.0:
					for i in range(pts.size() - 1):
						Kit.dash_line(self, pts[i], pts[i + 1], col, float(it["width"]), float(it["dash"]), float(it["gap"]))
				else:
					draw_polyline(pts, col, float(it["width"]), true)
			"circle":
				if bool(it["filled"]):
					draw_circle(it["c"], float(it["r"]), col)
				elif float(it["dash"]) > 0.0:
					Kit.dash_circle(self, it["c"], float(it["r"]), col, float(it["width"]), float(it["dash"]), float(it["gap"]))
				else:
					draw_arc(it["c"], float(it["r"]), 0.0, TAU, 64, col, float(it["width"]), true)
			"arc":
				draw_arc(it["c"], float(it["r"]), float(it["a0"]), float(it["a1"]), 32, col, float(it["width"]), true)
			"rect":
				Kit.round_rect(self, it["rect"], float(it["radius"]), it["fill"], it["stroke"], float(it["width"]), float(it["dash"]), float(it["gap"]))
			"poly":
				var pp: PackedVector2Array = it["pts"]
				var fill: Color = it["fill"]
				if fill.a > 0.0:
					draw_colored_polygon(pp, fill)
				var st: Color = it["stroke"]
				if st.a > 0.0:
					Kit.outline(self, pp, st, float(it["width"]), float(it["dash"]), float(it["gap"]))
