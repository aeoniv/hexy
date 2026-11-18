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
var _camera_told: String = ""
var _active_told: String = "-"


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
	if not cells.is_empty():
		_camera(cells[0])
		_overlay(cells, String(v.get("active", "")))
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
			"control":
				# the active tool's one-tap action: gold, with its own mark and word
				poly(_hex(at, s * 0.9), Color(Kit.GOLD, 0.55), Kit.GOLD, px(2.0))
				if String(cell.get("id", "")) == "room_pin":
					line(at + Vector2(-s * 0.3, 0), at + Vector2(s * 0.3, 0), Kit.INK, px(3.0))
					line(at + Vector2(0, -s * 0.3), at + Vector2(0, s * 0.3), Kit.INK, px(3.0))
				else:
					_arrow(at + Vector2(-s * 0.3, s * 0.2), at + Vector2(s * 0.3, -s * 0.2), Kit.INK, px(3.0), s * 0.18)
				label(at + Vector2(0.0, s * 0.72), String(cell.get("label", "")), maxi(8, int(Style.type_px(Style.SMALL, u) * 0.75)), Kit.INK, true)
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


## (build 147) THE CAMERA IS THE FACE: the newest frame fills the whole disc behind the grid
## (owner: "double the camera, it's too small"); the centre cell is Look's handle on it.
func _camera(cell: Dictionary) -> void:
	var r: Rect2 = pic_rect()
	var on: bool = bool(cell.get("cam", false))
	if on and _cam_tex != null:
		var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		tex_poly(pts, PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]), _cam_tex, Color(1, 1, 1, 0.85))
	var told: String = "%s %d" % [str(r), 1 if on and _cam_tex != null else 0]
	if told != _camera_told:
		_camera_told = told
		print("hexy drawn: teach_camera rect=%s picture=%s" % [str(r), str(on and _cam_tex != null)])


## (build 150, owner: "camera is very slow") ONE CAMERA FRAME, straight to the face: decoded
## into the one ImageTexture (update() in place, no new texture per frame); the caller redraws
## only the face. A frame arriving while the last one was decoded < MIN_FRAME_MS ago is skipped.
const MIN_FRAME_MS: int = 25
var _cam_tex: ImageTexture = null
var _cam_img := Image.new()
var _cam_ms: int = -1000


func camera_frame(jpeg: PackedByteArray) -> bool:
	var now: int = Time.get_ticks_msec()
	if now - _cam_ms < MIN_FRAME_MS:
		return false
	if _cam_img.load_jpg_from_buffer(jpeg) != OK:
		return false
	_cam_ms = now
	if _cam_tex == null or _cam_tex.get_size() != Vector2(_cam_img.get_size()):
		_cam_tex = ImageTexture.create_from_image(_cam_img)
		show_view(view, u)  # the picture's item now has a texture to draw
	else:
		_cam_tex.update(_cam_img)
		queue_redraw()
	return true


## The picture's square in face px (the disc's bounding square).
func pic_rect() -> Rect2:
	var sd: float = side()
	return Rect2(size / 2.0 - Vector2.ONE * sd / 2.0, Vector2.ONE * sd)


func _pic(n: Vector2) -> Vector2:
	var r: Rect2 = pic_rect()
	return r.position + n * r.size


## THE ACTIVE SKILL'S OVERLAY, on the picture (one at a time).
func _overlay(cells: Array, active: String) -> void:
	var look: Dictionary = cells[0] if not cells.is_empty() else {}
	var sk: Dictionary = {}
	for c: Variant in cells:
		if c is Dictionary and String((c as Dictionary).get("kind", "")) == "skill" and String((c as Dictionary).id) == active:
			sk = c
	var c0: Vector2 = size / 2.0
	var R: float = side() / 2.0
	match active:
		"":
			# nothing chosen: the detector's boxes, thin corners
			for b: Variant in look.get("boxes", []):
				if b is Dictionary and float((b as Dictionary).get("score", 0.0)) >= 0.4:
					_box_marks(b, Color(Kit.GOLD, 0.6), px(1.0))
		"find":
			var bx: Dictionary = sk.get("box", {})
			if not bx.is_empty():
				_box_marks(bx, Kit.GOLD, px(3.0))
				var tgt: Vector2 = _pic(Vector2(float(bx.x) + float(bx.w) / 2.0, float(bx.y) + float(bx.h) / 2.0))
				_arrow(c0, tgt, Kit.GOLD, px(3.0), R * 0.08)
				label(tgt + Vector2(0, -R * 0.06), String(sk.get("target", "")), Style.type_px(Style.SMALL, u), Kit.GOLD, true)
		"person":
			var pb: Dictionary = sk.get("box", {})
			if not pb.is_empty():
				var top: Vector2 = _pic(Vector2(float(pb.x) + float(pb.w) / 2.0, float(pb.y)))
				var hgt: float = float(pb.h) * pic_rect().size.y
				var wid: float = float(pb.w) * pic_rect().size.x
				circle(top + Vector2(0, hgt * 0.1), hgt * 0.09, Kit.GOLD, false, px(3.0))
				var body := PackedVector2Array([top + Vector2(-wid * 0.35, hgt * 0.25), top + Vector2(wid * 0.35, hgt * 0.25),
					top + Vector2(wid * 0.25, hgt * 0.98), top + Vector2(-wid * 0.25, hgt * 0.98), top + Vector2(-wid * 0.35, hgt * 0.25)])
				polyline(body, Kit.GOLD, px(3.0))
				label(top + Vector2(0, hgt + R * 0.08), "near" if float(pb.h) > 0.6 else ("mid" if float(pb.h) > 0.3 else "far"),
					Style.type_px(Style.SMALL, u), Kit.GOLD, true)
		"motion":
			var f: Vector2 = Vector2(float(sk.get("vx", 0.0)), float(sk.get("vy", 0.0)))
			for gy in range(3):
				for gx in range(4):
					var at: Vector2 = _pic(Vector2((float(gx) + 0.5) / 4.0, (float(gy) + 0.5) / 3.0))
					if f.length() > 0.02:
						_arrow(at, at + f.normalized() * R * (0.06 + 0.18 * clampf(f.length() * 3.0, 0.0, 1.0)), Kit.GOLD, px(2.5), R * 0.04)
					else:
						circle(at, R * 0.012, Color(Kit.GOLD, 0.6), true)
		"loom":
			var lm: float = clampf(float(sk.get("looming", 0.0)), 0.0, 1.0)
			var hot: bool = float(sk.get("startle", 0.0)) > 0.0
			if hot:
				circle(c0, R * 0.95, Color(FAIL_C, 0.25), true)
			for k in range(3):
				circle(c0, R * (0.1 + 0.8 * lm) * (1.0 - 0.25 * float(k)), FAIL_C if hot else Kit.GOLD, false, px(3.0 - float(k)))
		"room":
			for p: Variant in sk.get("pins", []):
				if not p is Dictionary:
					continue
				var bdeg: float = float((p as Dictionary).get("bearing", 0.0))
				var dist: float = float((p as Dictionary).get("distance", 1.0))
				var foot: Vector2 = _pic(Vector2(0.5 + clampf(bdeg / 70.0, -0.5, 0.5), clampf(1.0 - 0.35 / maxf(dist, 0.3), 0.55, 0.95)))
				line(foot, foot + Vector2(0, -R * 0.12), Kit.GOLD, px(2.5))
				circle(foot + Vector2(0, -R * 0.14), R * 0.03, Kit.GOLD, true)
				label(foot + Vector2(0, R * 0.06), "%.1f m" % dist, Style.type_px(Style.SMALL, u), Kit.GOLD, true)
	if active != _active_told:
		_active_told = active
		print("hexy drawn: teach_overlay %s" % (active if active != "" else "boxes"))


## A detection box's four corners only (not a rectangle): eight short strokes.
func _box_marks(b: Dictionary, col: Color, w: float) -> void:
	var p0: Vector2 = _pic(Vector2(float(b.get("x", 0.0)), float(b.get("y", 0.0))))
	var p1: Vector2 = _pic(Vector2(float(b.get("x", 0.0)) + float(b.get("w", 0.0)), float(b.get("y", 0.0)) + float(b.get("h", 0.0))))
	var k: float = minf(p1.x - p0.x, p1.y - p0.y) * 0.25
	for c: Array in [[p0, 1.0, 1.0], [Vector2(p1.x, p0.y), -1.0, 1.0], [p1, -1.0, -1.0], [Vector2(p0.x, p1.y), 1.0, -1.0]]:
		var q: Vector2 = c[0]
		polyline(PackedVector2Array([q + Vector2(k * float(c[1]), 0), q, q + Vector2(0, k * float(c[2]))]), col, w)


func _arrow(a: Vector2, b: Vector2, col: Color, w: float, head: float) -> void:
	var d: Vector2 = (b - a).normalized()
	if d == Vector2.ZERO:
		return
	line(a, b, col, w)
	polyline(PackedVector2Array([b - d.rotated(0.5) * head, b, b - d.rotated(-0.5) * head]), col, w)


func _look(cell: Dictionary, at: Vector2, s: float) -> void:
	var pts: PackedVector2Array = _hex(at, s * 0.94)
	var health: String = String(cell.get("health", ""))
	if health == "pass" or health == "fail" or health == "off":
		poly(_hex(at, s * 1.0), Style.NONE, PASS_C if health == "pass" else FAIL_C, px(2.5))
	var lit: bool = bool(cell.get("lens", false)) or bool(cell.get("armed", false))
	poly(pts, Style.NONE, Kit.GOLD if lit else Color(Style.LINE, 0.8), px(2.0 if lit else 1.0))
	# (build 149) while a tool runs the centre is its STOP: a red square, one tap ends it
	if String(cell.get("running", "")) != "":
		poly(pts, Color(FAIL_C, 0.35), FAIL_C, px(2.5))
		var q: float = s * 0.26
		poly(PackedVector2Array([at + Vector2(-q, -q), at + Vector2(q, -q), at + Vector2(q, q), at + Vector2(-q, q)]), FAIL_C, FAIL_C, px(1.0))
	# the camera's switch: an eye, open (pupil filled, gold) when on, shut (a line) when off
	elif bool(cell.get("cam", false)):
		circle(at, s * 0.34, Kit.GOLD, false, px(2.5))
		circle(at, s * 0.14, Kit.GOLD, true)
	else:
		circle(at, s * 0.34, Color(Style.LINE, 0.8), false, px(1.5))
		line(at + Vector2(-s * 0.34, 0), at + Vector2(s * 0.34, 0), Color(Style.LINE, 0.8), px(1.5))


const PASS_C: Color = Color("#22c55e")
const FAIL_C: Color = Color("#ef4444")


## (build 147) A vision skill cell: a distinct glyph per skill, its level arc, gold-filled while
## it is the active one (its overlay is on the picture). Room unsupported is dashed.
func _skill(cell: Dictionary, at: Vector2, s: float) -> void:
	var ready: bool = bool(cell.get("ready", true))
	var on: bool = String(view.get("active", "")) == String(cell.get("id", ""))
	var lvl: float = clampf(float(cell.get("level", 0.0)), 0.0, 1.0)
	poly(_hex(at, s * 0.94), Color(Kit.GOLD, 0.45) if on else Color(0, 0, 0, 0.55),
		Kit.GOLD if ready else Color(Style.LINE, 0.6), px(3.0 if on else 1.5), 0.0 if ready else px(3.0), px(3.0))
	if lvl > 0.0:
		arc(at, s * 0.8, -PI / 2.0, -PI / 2.0 + TAU * lvl, Kit.GOLD, px(2.0))
	if bool(cell.get("working", false)):
		var a0: float = float(Time.get_ticks_msec() % 1200) / 1200.0 * TAU
		arc(at, s * 0.66, a0, a0 + PI * 0.6, Kit.GOLD, px(3.0))
	var g: float = s * 0.36
	var ink: Color = Kit.INK
	var wd: float = px(2.0)
	match String(cell.get("id", "")):
		"find":
			circle(at, g * 0.7, ink, false, wd)
			line(at + Vector2(-g, 0), at + Vector2(g, 0), ink, wd)
			line(at + Vector2(0, -g), at + Vector2(0, g), ink, wd)
		"person":
			circle(at + Vector2(0, -g * 0.6), g * 0.3, ink, false, wd)
			polyline(PackedVector2Array([at + Vector2(-g * 0.55, g * 0.9), at + Vector2(-g * 0.4, -g * 0.15),
				at + Vector2(g * 0.4, -g * 0.15), at + Vector2(g * 0.55, g * 0.9)]), ink, wd)
		"motion":
			for k in range(3):
				var y: float = (float(k) - 1.0) * g * 0.6
				_arrow(at + Vector2(-g, y), at + Vector2(g, y), ink, wd, g * 0.35)
		"loom":
			for k in range(3):
				circle(at, g * (0.3 + 0.35 * float(k)), ink, false, wd)
		"gallery":
			# a picture: a frame-hexagon with a mountain and a sun
			poly(_hex(at, g * 1.05), Style.NONE, ink, wd)
			polyline(PackedVector2Array([at + Vector2(-g * 0.8, g * 0.5), at + Vector2(-g * 0.2, -g * 0.2),
				at + Vector2(g * 0.2, g * 0.2), at + Vector2(g * 0.5, -g * 0.05), at + Vector2(g * 0.85, g * 0.45)]), ink, wd)
			circle(at + Vector2(g * 0.35, -g * 0.5), g * 0.15, ink, true)
		"room":
			circle(at + Vector2(0, -g * 0.35), g * 0.4, ink, false, wd)
			line(at + Vector2(0, g * 0.05), at + Vector2(0, g), ink, wd)
			line(at + Vector2(-g * 0.6, g), at + Vector2(g * 0.6, g), ink, wd)
	label(at + Vector2(0.0, s * 0.78), String(cell.get("label", "")), maxi(8, int(Style.type_px(Style.SMALL, u) * 0.75)), Kit.INK, true)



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
