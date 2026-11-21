extends Control
const Style = preload("res://ui/style.gd")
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

const HexHandle = preload("res://ui/hex_handle.gd")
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
	return _hit_best(p).get("action", {})


## (ly1) The touch rect of the handle under `p` (face-local), or an empty Rect2:
## the press mark is drawn on it and a tap released off it cancels. A ring's
## band gives the touch square about `p`.
func hit_rect_at(p: Vector2) -> Rect2:
	var h: Dictionary = _hit_best(p)
	return h.get("touch", Rect2())


func _hit_best(p: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for h in hits:
		var d: float = INF
		var touch: Rect2 = Rect2()
		if h.has("ring"):
			# A circle's stroke (svg .fc-hit stroke-width 9): hit within the band.
			var off: float = absf(p.distance_to(h["c"]) - float(h["ring"]))
			if off <= maxf(float(h["band"]), 20.0 * u) / 2.0:
				d = off
				touch = Kit.touch_rect(Rect2(p, Vector2.ZERO))
		else:
			var r: Rect2 = h["rect"]
			var grown: Rect2 = r.grow(maxf(0.0, (maxf(40.0 * u, Kit.touch_px()) - minf(r.size.x, r.size.y)) / 2.0))  # (ly1) 48 dp at least
			if grown.has_point(p):
				d = p.distance_to(r.get_center())
				touch = grown
		if d < best_d:
			best_d = d
			best = {"action": h["action"], "touch": touch}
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


func line(a: Vector2, b: Vector2, color: Color, width: float = Style.LINE_W, dash: float = 0.0, gap: float = 0.0) -> void:
	var r: Rect2 = Rect2(a, Vector2.ZERO).expand(b).grow(width / 2.0)
	items.append({"type": "line", "rect": r, "a": a, "b": b, "color": color, "width": width, "dash": dash, "gap": gap})


func polyline(pts: PackedVector2Array, color: Color, width: float = Style.LINE_W, dash: float = 0.0, gap: float = 0.0) -> void:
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
func box(r: Rect2, fill: Color, stroke: Color = Style.NONE, width: float = Style.LINE_W, radius: float = 0.0, dash: float = 0.0, gap: float = -1.0) -> void:
	items.append({"type": "rect", "rect": r, "fill": fill, "stroke": stroke, "width": width, "radius": radius, "dash": dash, "gap": gap})


func poly(pts: PackedVector2Array, fill: Color, stroke: Color = Style.NONE, width: float = Style.LINE_W, dash: float = 0.0, gap: float = 0.0) -> void:
	var r: Rect2 = Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	items.append({"type": "poly", "rect": r.grow(width / 2.0), "pts": pts, "fill": fill, "stroke": stroke, "width": width, "dash": dash, "gap": gap})
	_cube_cell(pts, fill, stroke, width)


## (b176, owner: "replace the hexagonal menu with a cubic one") EVERY MENU CELL IS A SMALL CUBE.
## A cube seen along its diagonal is a regular hexagon: the cell's outline is kept (its touch
## target and the native Share style unchanged) and its three inner edges and lit top face are
## drawn, so each cell reads as a cube. The cells live on the cube's face (its texture), so they
## turn with the main cube; `cube_turn` (0 / 1) flips the small cubes' corner per face, as the
## main cube shows each face from its own side.
var cube_turn: int = 0
const CUBE_CELL_MAX: float = 0.2


static func is_cell_hexagon(pts: PackedVector2Array, face_side: float) -> bool:
	if pts.size() != 6:
		return false
	var c: Vector2 = Vector2.ZERO
	for p in pts:
		c += p
	c /= 6.0
	var r0: float = pts[0].distance_to(c)
	if r0 <= 0.5 or (face_side > 0.0 and r0 > face_side * CUBE_CELL_MAX):
		return false
	for p in pts:
		if absf(p.distance_to(c) - r0) > r0 * 0.03:
			return false
	return true


## The cube's three inner edges from the centre to alternate corners, its three visible faces
## (rhombi c, p[o+2k], p[o+2k+1], p[o+2k+2]) and its top: the face whose centroid is highest
## on screen (b178: lit, the other two shaded left / right so the cell reads as a solid cube).
static func cube_lines(pts: PackedVector2Array, turn: int) -> Dictionary:
	var c: Vector2 = Vector2.ZERO
	for p in pts:
		c += p
	c /= 6.0
	var o: int = turn % 2
	var edges: Array = []
	var faces: Array = []
	for j in range(3):
		edges.append([c, pts[(o + 2 * j) % 6]])
		faces.append(PackedVector2Array([c, pts[(o + 2 * j) % 6], pts[(o + 2 * j + 1) % 6], pts[(o + 2 * j + 2) % 6]]))
	var ti: int = 0
	for j in range(3):
		if _centroid(faces[j]).y < _centroid(faces[ti]).y:
			ti = j
	var top: PackedVector2Array = faces[ti]
	var a: PackedVector2Array = faces[(ti + 1) % 3]
	var b: PackedVector2Array = faces[(ti + 2) % 3]
	var left: PackedVector2Array = a if _centroid(a).x <= _centroid(b).x else b
	var right: PackedVector2Array = b if left == a else a
	return {"c": c, "edges": edges, "top": top, "left": left, "right": right}


static func _centroid(q: PackedVector2Array) -> Vector2:
	var s: Vector2 = Vector2.ZERO
	for p in q:
		s += p
	return s / float(maxi(q.size(), 1))


func _cube_cell(pts: PackedVector2Array, fill: Color, stroke: Color, width: float) -> void:
	var ink: Color = stroke if stroke.a > 0.0 else fill
	if ink.a <= 0.0 or not is_cell_hexagon(pts, minf(size.x, size.y)):
		return
	var cl: Dictionary = cube_lines(pts, cube_turn)
	var k: float = ink.a
	items.append({"type": "cube_cell", "rect": Rect2(cl.c, Vector2.ZERO), "top": cl.top, "left": cl.left, "right": cl.right,
		"edges": cl.edges, "fill": Style.a(Style.BRIGHT, 0.34 * k), "left_fill": Style.a(Style.LINE, 0.16 * k),
		"right_fill": Style.a(Style.GROUND, 0.55 * k), "color": Style.a(Style.BRIGHT, 0.75 * k),
		"width": maxf(1.0, width * 0.8)})


## A textured polygon (a shot's frame), drawn in _draw like every other item.
func tex_poly(pts: PackedVector2Array, uv: PackedVector2Array, texture: Texture2D, tint: Color) -> void:
	var r: Rect2 = Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	items.append({"type": "tex_poly", "rect": r, "pts": pts, "uv": uv, "texture": texture, "color": tint})


func hit(r: Rect2, action: Dictionary) -> void:
	hits.append({"rect": r, "action": action})


## An absent face may offer a handle; its explanation belongs in the chat.
func missing(_line_text: String, button: String, action: Dictionary, area: Rect2 = Rect2()) -> Rect2:
	if button == "":
		return Rect2()
	var a: Rect2 = Rect2(Vector2.ZERO, size) if area.size == Vector2.ZERO else area
	var br := Rect2(a.get_center() - HexHandle.HANDLE * u / 2.0, HexHandle.HANDLE * u)
	button_at(br, "", action)
	return br


## A hexagon action handle.
func button_at(br: Rect2, label_text: String, action: Dictionary) -> void:
	poly(HexHandle.shape(br.get_center(), br.size.x, br.size.y), Style.NONE, Kit.ACCENT, Style.LINE_W * u)
	var fs: int = Style.type_px(Style.SMALL, u)
	items.append({"type": "text", "rect": br, "text": label_text, "size": fs, "color": Kit.ACCENT, "font": Kit.bold(),
		"base": br.get_center().y + (Kit.bold().get_ascent(fs) - Kit.bold().get_descent(fs)) / 2.0,
		"x": br.get_center().x - Kit.width_of(label_text, fs, Kit.bold()) / 2.0})
	hit(br, action)


## Share's native act cell (ui/faces/face_share.gd _doors): a flat-top hexagon of side s, ready =
## cyan wash + 1 px cyan rim, not ready = bare 0.7 px rim; its word (INK, MUTED when dim); an
## optional action word in bold GOLD; an optional 3 px progress bar; picked = an inner GOLD rim.
func act_cell(at: Vector2, s: float, ready: bool, picked: bool, word: String, button: String = "", frac: Variant = null, dashed: bool = false) -> void:
	var pts: PackedVector2Array = Frame6.hexagon_points(at, s, true)
	poly(pts, Color(Kit.ACCENT, 0.16) if ready else Style.NONE, Kit.ACCENT if ready else Color(Style.LINE, 0.6),
		px(1.0 if ready else 0.7), px(3.0) if dashed else 0.0, px(3.0) if dashed else 0.0)
	var fs: int = Style.type_px(Style.SMALL, u)
	var two: bool = word != "" and button != ""
	if word != "":
		label(at + Vector2(0, -fs * 0.55 if two else fs * 0.35), word, fs, Kit.INK if ready else Kit.MUTED, true)
	if button != "":
		label(at + Vector2(0, fs * 0.55 if two else fs * 0.35), button, fs, Kit.GOLD if ready else Kit.MUTED, true, Kit.bold())
	if frac is float:
		var bw: float = s * 1.2
		var by: float = at.y + s * 0.55
		line(Vector2(at.x - bw / 2.0, by), Vector2(at.x + bw / 2.0, by), Color(Style.LINE, 0.5), px(Style.W_HEAVY))
		line(Vector2(at.x - bw / 2.0, by), Vector2(at.x - bw / 2.0 + bw * clampf(float(frac), 0.0, 1.0), by), Kit.GOLD, px(Style.W_HEAVY))
	if picked:
		poly(Frame6.hexagon_points(at, s * 0.92, true), Style.NONE, Kit.GOLD, px(1.6))


## Share's peer dot: radius 5 units, GOLD filled when chosen, else a hollow MARK ring.
func peer_dot(at: Vector2, chosen: bool) -> void:
	var r: float = 5.0 * side() / 200.0
	if chosen:
		circle(at, r, Kit.GOLD, true)
	else:
		circle(at, r, Style.BRIGHT, false, px(1.4))

const Frame6 = preload("res://ui/frame_geometry.gd")


# --- drawing -------------------------------------------------------------------------

func _draw() -> void:
	for it in items:
		var col: Color = it["color"] if it.has("color") else Style.BRIGHT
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
			"tex_poly":
				draw_polygon(it["pts"], PackedColorArray([col]), it["uv"], it["texture"])
			"arc":
				draw_arc(it["c"], float(it["r"]), float(it["a0"]), float(it["a1"]), 32, col, float(it["width"]), true)
			"rect":
				Kit.round_rect(self, it["rect"], float(it["radius"]), it["fill"], it["stroke"], float(it["width"]), float(it["dash"]), float(it["gap"]))
			"cube_cell":
				draw_colored_polygon(it["right"], it["right_fill"])
				draw_colored_polygon(it["left"], it["left_fill"])
				draw_colored_polygon(it["top"], it["fill"])
				for e: Array in it["edges"]:
					draw_line(e[0], e[1], it["color"], float(it["width"]), true)
			"poly":
				var pp: PackedVector2Array = it["pts"]
				var fill: Color = it["fill"]
				if fill.a > 0.0:
					draw_colored_polygon(pp, fill)
				var st: Color = it["stroke"]
				if st.a > 0.0:
					Kit.outline(self, pp, st, float(it["width"]), float(it["dash"]), float(it["gap"]))
