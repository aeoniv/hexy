extends "res://ui/face.gd"
## 03 TEACH (gd6, owner-approved redesign): ALL vision on ONE hexagonal grid, a data
## visualisation. No menus, no rectangles: geometry only, every mark a reading or a handle.
##   look     the centre cell: the newest camera frame, its outline gold while the lens is open
##   skill    ring 1 around look: Hexy's camera vision skills (find, person, motion = fly optic flow arrow, loom = fly LPLC2 ring, room = ARCore pins); the centre is Look, its rim the camera's health
##            the arc = level; Room dashed (pending); empty skill slots faint dashed
##   find     one cell per detected thing: its word, and an arc filled to its confidence
##   gallery  one cell per photo / clip taken (the shot store; Share no longer shows them):
##            a photo drawn in its cell, a clip a dashed outline (its poster when one exists)
##   anchor   AR room anchors, only when a feed has them (no ARCore yet: none)
## Gestures: a swipe pans (when the grid is larger than the disc), a pinch zooms
## (ui/teach_grid.gd ZOOMS), one click on a cell is that cell's tap (teach_cell): Hexy says it
## in the chat; a gallery cell opens the take full in the disc, one click closes it.

const TeachGrid = preload("res://ui/teach_grid.gd")

## A cell's side, as a fraction of the disc radius at zoom 1 (two rings fit the disc).
const CELL_FRAC: float = 0.17

var zoom: float = 1.0
var offset: Vector2 = Vector2.ZERO
var _tex: Dictionary = {}
var _look_key: int = 0
var _look_tex: Texture2D = null


func hit_at(p: Vector2) -> Dictionary:
	if p.distance_to(size / 2.0) > side() / 2.0:
		return {}
	return super.hit_at(p)


## Drags are the grid's pan (or the cube's turn when there is nothing to pan).
func swipe_mode(_p: Vector2) -> String:
	return ""


func _cells() -> Array:
	return view.get("grid", []) if view.get("grid") is Array else []


func _side() -> float:
	return side() / 2.0 * CELL_FRAC


func pan(r: Dictionary) -> bool:
	var origin: Vector2 = r.get("origin", Vector2.ZERO)
	if origin.distance_to(size / 2.0) > side() / 2.0 or String(view.get("open_take", "")) != "":
		return false
	if TeachGrid.pan_limit(_cells().size(), _side(), zoom, side() / 2.0) <= 0.0:
		return false
	if String(r.get("phase", "")) != "cancel":
		offset = TeachGrid.clamp_pan(offset + Vector2(r.get("step", Vector2.ZERO)), _cells().size(), _side(), zoom, side() / 2.0)
		show_view(view, u)
	return true


## A pinch on the face: one zoom step ("out" bigger, "in" smaller). True: the face took it.
func zoom_step(dir: String) -> bool:
	var z: float = TeachGrid.step_zoom(zoom, dir)
	if z == zoom:
		return true
	zoom = z
	offset = TeachGrid.clamp_pan(offset, _cells().size(), _side(), zoom, side() / 2.0)
	print("hexy proof: teach_zoom zoom=%.2f" % zoom)
	show_view(view, u)
	return true


func build(v: Dictionary) -> void:
	var open: String = String(v.get("open_take", ""))
	if open != "":
		_open_take(open)
		return
	var cells: Array = _cells()
	var s: float = _side() * zoom
	var c0: Vector2 = size / 2.0 + offset
	var rd: float = side() / 2.0
	var lay: Array[Dictionary] = TeachGrid.layout(cells.size(), s)
	for i in range(cells.size()):
		var cell: Dictionary = cells[i]
		var at: Vector2 = c0 + Vector2(lay[i]["at"])
		if at.distance_to(size / 2.0) > rd + s:
			continue
		match String(cell.get("kind", "")):
			"look":
				_look(cell, at, s)
			"skill":
				_skill(cell, at, s)
			"slot":
				poly(_hex(at, s * 0.92), Style.NONE, Color(Style.LINE, 0.35), px(1.0), px(2.0), px(4.0))
			"find":
				_find(cell, at, s)
			"gallery":
				_take(cell, at, s)
			"anchor":
				poly(_hex(at, s * 0.92), Style.NONE, Color(Style.LINE, 0.7), px(1.0), px(2.0), px(3.0))
		if at.distance_to(size / 2.0) <= rd:
			hit(Rect2(at - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6),
				{"do": "teach_cell", "kind": String(cell.get("kind", "")), "id": String(cell.get("id", ""))})


func _hex(at: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in range(6):
		pts.append(at + Vector2.from_angle(deg_to_rad(60.0 * k)) * s)
	return pts


func _uv(pts: PackedVector2Array, at: Vector2, s: float) -> PackedVector2Array:
	var uv := PackedVector2Array()
	for p: Vector2 in pts:
		uv.append((p - (at - Vector2.ONE * s)) / (s * 2.0))
	return uv


func _look(cell: Dictionary, at: Vector2, s: float) -> void:
	var pts: PackedVector2Array = _hex(at, s * 0.94)
	var jpeg: PackedByteArray = cell.get("jpeg", PackedByteArray())
	if not jpeg.is_empty():
		var key: int = hash(jpeg)
		if key != _look_key:
			_look_key = key
			var img := Image.new()
			_look_tex = ImageTexture.create_from_image(img) if img.load_jpg_from_buffer(jpeg) == OK else null
		if _look_tex != null:
			tex_poly(pts, _uv(pts, at, s * 0.94), _look_tex, Style.TINT)
	# (build 144) the detected boxes over the frame, in the cell's square
	if _look_tex != null:
		var half: float = s * 0.94 * 0.8
		for b: Variant in cell.get("boxes", []):
			if b is Dictionary and float((b as Dictionary).get("score", 0.0)) >= 0.4:
				var bd: Dictionary = b
				var p0: Vector2 = at + Vector2(float(bd.x) * 2.0 - 1.0, float(bd.y) * 2.0 - 1.0) * half
				var p1: Vector2 = at + Vector2((float(bd.x) + float(bd.w)) * 2.0 - 1.0, (float(bd.y) + float(bd.h)) * 2.0 - 1.0) * half
				polyline(PackedVector2Array([p0, Vector2(p1.x, p0.y), p1, Vector2(p0.x, p1.y), p0]), Kit.GOLD, px(1.5))
	var lit: bool = bool(cell.get("lens", false)) or bool(cell.get("armed", false))
	# (build 145) camera health: a green rim when the self-test passed, red when it failed or off
	var health: String = String(cell.get("health", ""))
	if health == "pass" or health == "fail" or health == "off":
		poly(_hex(at, s * 1.0), Style.NONE, PASS_C if health == "pass" else FAIL_C, px(2.0))
	poly(pts, Color(Kit.ACCENT, 0.10) if _look_tex == null else Style.NONE, Kit.GOLD if lit else Color(Style.LINE, 0.8), px(2.0 if lit else 1.0))


## (build 142/144) A vision skill in the ring: its level arc, its word, and its RESULT drawn in
## the cell: Find = an arrow on the bearing to the thing + its word; Person = a person mark lit
## when seen, its bearing, a ring as big as it is near; Check = a green ring (pass) or a red
## cross (fail) with fps. While it works a gold arc turns. Room (pending) is dashed.
const PASS_C: Color = Color("#22c55e")
const FAIL_C: Color = Color("#ef4444")


func _skill(cell: Dictionary, at: Vector2, s: float) -> void:
	var ready: bool = bool(cell.get("ready", true))
	var lvl: float = clampf(float(cell.get("level", 0.0)), 0.0, 1.0)
	poly(_hex(at, s * 0.94), Color(Kit.ACCENT, 0.18) if ready else Style.NONE, Kit.GOLD if ready else Color(Style.LINE, 0.6),
		px(1.5), 0.0 if ready else px(3.0), px(3.0))
	var r: float = s * 0.78
	arc(at, r, 0.0, TAU, Color(Style.LINE, 0.25), px(1.0))
	if lvl > 0.0:
		arc(at, r, -PI / 2.0, -PI / 2.0 + TAU * lvl, Kit.GOLD, px(2.0))
	if bool(cell.get("working", false)):
		var a0: float = float(Time.get_ticks_msec() % 1200) / 1200.0 * TAU
		arc(at, s * 0.62, a0, a0 + PI * 0.6, Kit.GOLD, px(3.0))
	var fs: int = maxi(8, int(Style.type_px(Style.SMALL, u) * 0.8 * minf(zoom, 1.5)))
	var word: String = String(cell.get("label", ""))
	match String(cell.get("id", "")):
		"find":
			if cell.has("target"):
				word = String(cell.target)
				_bearing(at, s, cell.get("bearing"))
		"person":
			var lit: bool = bool(cell.get("lit", false))
			var col: Color = Kit.GOLD if lit else Color(Style.LINE, 0.5)
			circle(at + Vector2(0, -s * 0.22), s * 0.11, col, lit, px(1.5))
			line(at + Vector2(0, -s * 0.10), at + Vector2(0, s * 0.12), col, px(1.5))
			line(at + Vector2(-s * 0.14, s * 0.0), at + Vector2(s * 0.14, s * 0.0), col, px(1.5))
			if lit:
				_bearing(at, s, cell.get("bearing"))
				circle(at, s * (0.3 + 0.4 * clampf(float(cell.get("near", 0.0)), 0.0, 1.0)), Color(Kit.GOLD, 0.6), false, px(1.0))
			word = ""
		"room":
			if bool(cell.get("ready", false)):
				var n: int = int(cell.get("anchors", 0))
				for k in range(mini(n, 6)):
					circle(at + Vector2.from_angle(TAU * float(k) / 6.0 - PI / 2.0) * s * 0.42, s * 0.06, Kit.GOLD, true)
				if cell.has("distance"):
					_bearing(at, s, cell.get("bearing"))
					word = "%d · %.1f m" % [n, float(cell.distance)]
				else:
					word = "%d" % n if n > 0 else word
		"motion":
			# T4/T5: the optic flow as an arrow, its length the flow's strength
			var f: Vector2 = Vector2(float(cell.get("vx", 0.0)), float(cell.get("vy", 0.0)))
			if int(cell.get("frames", 0)) > 0 and f.length() > 0.02:
				var tip: Vector2 = at + f.normalized() * s * (0.15 + 0.4 * clampf(f.length() * 3.0, 0.0, 1.0))
				line(at, tip, Kit.GOLD, px(2.5))
				var d: Vector2 = f.normalized()
				polyline(PackedVector2Array([tip - d.rotated(0.5) * s * 0.15, tip, tip - d.rotated(-0.5) * s * 0.15]), Kit.GOLD, px(2.5))
			else:
				circle(at, s * 0.06, Color(Style.LINE, 0.6), true)
		"loom":
			# LPLC2: a ring as big as the looming; red while the escape (startle) drives
			var lm: float = clampf(float(cell.get("looming", 0.0)), 0.0, 1.0)
			var hot: bool = float(cell.get("startle", 0.0)) > 0.0
			circle(at, s * (0.08 + 0.5 * lm), FAIL_C if hot else Kit.GOLD, hot, px(2.0))
	if word != "":
		label(at + Vector2(0.0, s * 0.55), word, fs, Kit.INK, true)


## An arrow from the cell's centre on the bearing (deg, 0 = straight ahead = up; null = none).
func _bearing(at: Vector2, s: float, deg: Variant) -> void:
	if deg == null:
		return
	var dir: Vector2 = Vector2.from_angle(deg_to_rad(float(deg)) - PI / 2.0)
	var tip: Vector2 = at + dir * s * 0.5
	line(at, tip, Kit.GOLD, px(2.5))
	polyline(PackedVector2Array([tip - dir.rotated(0.5) * s * 0.18, tip, tip - dir.rotated(-0.5) * s * 0.18]), Kit.GOLD, px(2.5))


func _find(cell: Dictionary, at: Vector2, s: float) -> void:
	var conf: float = clampf(float(cell.get("conf", 0.0)), 0.0, 1.0)
	poly(_hex(at, s * 0.94), Color(Kit.ACCENT, 0.08 + 0.22 * conf), Color(Style.LINE, 0.8), px(1.0))
	var top: float = -PI / 2.0
	arc(at, s * 0.62, top, top + TAU * conf, Kit.GOLD, px(2.0))
	label(at + Vector2(0.0, Style.type_px(Style.SMALL, u) * 0.35), String(cell.get("label", "")),
		maxi(8, int(Style.type_px(Style.SMALL, u) * 0.8 * minf(zoom, 1.5))), Kit.INK, true)


func _take(cell: Dictionary, at: Vector2, s: float) -> void:
	var pts: PackedVector2Array = _hex(at, s * 0.94)
	var t: Texture2D = _texture(String(cell.get("path", "")))
	if t != null:
		tex_poly(pts, _uv(pts, at, s * 0.94), t, Style.TINT)
	if bool(cell.get("clip", false)):
		poly(pts, Style.NONE, Kit.GOLD, px(1.0), px(4.0), px(3.0))
	else:
		poly(pts, Color(Kit.ACCENT, 0.12) if t == null else Style.NONE, Kit.GOLD, px(1.0))


## A photo's image, or a clip's poster (the same name as .jpg), cached; null when none.
func _texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex.has(path):
		return _tex[path]
	var src: String = path if path.get_extension().to_lower() == "jpg" else path.get_basename() + ".jpg"
	var tex: Texture2D = null
	if FileAccess.file_exists(src):
		var img: Image = Image.load_from_file(src)
		if img != null:
			tex = ImageTexture.create_from_image(img)
	_tex[path] = tex
	return tex


## The take opened full: one big hexagon over the disc; one click anywhere closes it.
func _open_take(path: String) -> void:
	var c: Vector2 = size / 2.0
	var s: float = side() / 2.0 * 0.92
	var pts: PackedVector2Array = _hex(c, s)
	var t: Texture2D = _texture(path)
	if t != null:
		tex_poly(pts, _uv(pts, c, s), t, Style.TINT)
	poly(pts, Style.NONE, Kit.GOLD, px(2.0), px(4.0) if path.get_extension().to_lower() == "mp4" else 0.0, px(3.0))
	hit(Rect2(c - Vector2.ONE * s, Vector2.ONE * s * 2.0), {"do": "teach_close"})
