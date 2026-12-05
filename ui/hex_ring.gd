extends RefCounted
## (b205 A2, mock v7) THE SHELL'S RING: one true hexagonal ring of cells around the cube's
## disc, the same on every face. Axial ring k = RING of a flat-top lattice (6 RING = 42 cells),
## centres  x = 1.5 s q,  y = s sqrt(3) (r + q / 2)  (hex_grid.gd's own lattice), ordered
## clockwise from the top (mock7.html LAT). A cell is drawn only when something fills it; the
## empty ones stay as faint outlines. Pure geometry: no node, no model.
const HexGrid = preload("res://ui/hex_grid.gd")
const Style = preload("res://ui/style.gd")
const Kit = preload("res://ui/kit.gd")

const RING: int = 7
const COUNT: int = 6 * RING
const SQRT3: float = 1.7320508075688772
## The six axial steps around a ring.
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]


## The cell side for a ring whose farthest corner touches a circle of radius `shell`:
## the corner cells' centres sit RING sqrt(3) s out, one side s more to their tips.
static func side_for(shell: float) -> float:
	return maxf(0.0, shell / (float(RING) * SQRT3 + 1.0))


## The cube's disc inside the ring: the nearest cells' centres are 1.5 RING s out (an edge's
## middle of the big hexagon), less one side to their inner edge, less `gap`.
static func disc_for(shell: float, gap: float) -> float:
	var s: float = side_for(shell)
	return maxf(0.0, (1.5 * float(RING) - 1.0) * s - gap)


## The 42 centres relative to the disc's centre, clockwise from the top.
static func centres(side: float) -> Array[Vector2]:
	var raw: Array = []
	var q: int = -RING
	var r: int = RING
	for d in range(6):
		for _k in range(RING):
			var p: Vector2 = Vector2(1.5 * side * float(q), side * SQRT3 * (float(r) + float(q) / 2.0))
			raw.append([fposmod(rad_to_deg(atan2(p.x, -p.y)), 360.0), p])
			q += DIRS[d].x
			r += DIRS[d].y
	raw.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var out: Array[Vector2] = []
	for e: Array in raw:
		out.append(e[1])
	return out


## Cell i's hexagon (flat-top, drawn a hair inside its side so neighbours keep a seam).
static func hexagon(c: Vector2, side: float) -> PackedVector2Array:
	return HexGrid.hexagon(c, side * 0.9)


## The cell under `p` (relative to the disc's centre), -1 none.
static func cell_at(p: Vector2, side: float) -> int:
	if side <= 0.0:
		return -1
	var cs: Array[Vector2] = centres(side)
	for i in range(cs.size()):
		if p.distance_to(cs[i]) <= side * 0.9:
			return i
	return -1


## The ring drawn on the cube view `cv` (b205a2: here, loaded on first layout, off the first frame).
## {outline: [PackedVector2Array], cells: [{pts, at, word, gold}]} in cv's px.
static func plan(cv: Control) -> Dictionary:
	var out: Dictionary = {"outline": [], "cells": []}
	if not cv.call("ring_on"):
		return out
	var side: float = float(cv.call("ring_side"))
	if side <= 0.0:
		return out
	var cs: Array = cv.call("_ring_centres", side)
	var fill: Array = cv.call("ring_cells")
	for i in range(cs.size()):
		var pts: PackedVector2Array = hexagon(Vector2(cv.get("centre")) + Vector2(cs[i]), side)
		if i < fill.size():
			var f: Dictionary = fill[i]
			out.cells.append({"pts": pts, "at": Vector2(cv.get("centre")) + Vector2(cs[i]), "word": String(f.get("word", "")), "gold": bool(f.get("gold", false)), "fill": bool(f.get("fill", true)), "id": String(f.get("id", ""))})
		else:
			out.outline.append(pts)
	return out


static func draw(cv: Control, layer: CanvasItem) -> void:
	var p: Dictionary = plan(cv)
	var w: float = Style.HAIR * float(cv.get("u"))
	for pts: PackedVector2Array in p.outline:
		var loop: PackedVector2Array = pts.duplicate()
		loop.append(pts[0])
		layer.draw_polyline(loop, Color(Style.DIM, 0.5), w, true)
	var fs: int = Style.type_px(Style.TINY, float(cv.get("u"))) - 1
	var floor_px: int = Style.type_px(LABEL_FLOOR_DP, float(cv.get("u")))
	var side: float = float(cv.call("ring_side"))
	for c: Dictionary in p.cells:
		var col: Color = Style.AMBER if bool(c.gold) else Style.LINE
		if bool(c.get("fill", true)):
			layer.draw_colored_polygon(c.pts, Color(col, 0.18))
		var loop2: PackedVector2Array = (c.pts as PackedVector2Array).duplicate()
		loop2.append(loop2[0])
		layer.draw_polyline(loop2, col, (Style.STRUT if bool(c.gold) else Style.LINE_W) * float(cv.get("u")), true)
		if String(c.word) != "":
			var lab: Dictionary = fit_label(String(c.word), side, maxi(1, fs), floor_px, Kit.sans())
			if String(lab.text) != "":
				Kit.text_centre(layer, Vector2(c.at), String(lab.text), int(lab.px), Style.AMBER if bool(c.gold) else Style.BRIGHT, Kit.sans())


# ── (b206) a label inside its cell ───────────────────────────────────────────

## The smallest type a cell label shrinks to (dp) before it takes a short form.
const LABEL_FLOOR_DP: int = 6
## Of the band's width, the share a label may use (the outline's stroke and a hair of air).
const LABEL_USE: float = 0.92
static var _fit_cache: Dictionary = {}


## The width a line `px` tall keeps inside a cell of side `side`: the flat-top hexagon drawn at
## 0.9 side is 2a wide at its waist and loses 2/sqrt3 of width per unit of height off it, so a
## line of height h centred on the waist keeps 2a - h/sqrt3.
static func label_room(side: float, px: int, f: Font) -> float:
	var a: float = side * 0.9
	var h: float = f.get_ascent(px) + f.get_descent(px)
	return maxf(0.0, (2.0 * a - h / SQRT3) * LABEL_USE)


## A word without its inner vowels (the first letter of each word stays): thumb -> thmb.
static func _consonants(word: String) -> String:
	var out: String = ""
	var start: bool = true
	for ch: String in word:
		if ch == " ":
			start = true
			out += ch
			continue
		if start or not "aeiouAEIOU".contains(ch):
			out += ch
		start = false
	return out


## The forms a label may take, longest first: the word, then without inner vowels, then the
## leading letters of that (never an ellipsis: no mark is added to a cell).
static func short_forms(word: String) -> PackedStringArray:
	var w: String = word.strip_edges()
	var out := PackedStringArray([w])
	var c: String = _consonants(w)
	if c != w:
		out.append(c)
	for n in range(c.length() - 1, 0, -1):
		var t: String = c.left(n).strip_edges()
		if t != "" and not out.has(t):
			out.append(t)
	return out


## `word` fitted inside a cell of side `side`: {text, px}. The type shrinks from `px` down to
## `floor_px`; when the word still does not fit there, the first short form that does, at
## `floor_px`. Cached (the ring redraws on every frame).
static func fit_label(word: String, side: float, px: int, floor_px: int, f: Font) -> Dictionary:
	var key: String = "%s|%.2f|%d|%d|%d" % [word, side, px, floor_px, f.get_instance_id()]
	if _fit_cache.has(key):
		return _fit_cache[key]
	var lo: int = mini(maxi(1, floor_px), maxi(1, px))
	var out: Dictionary = {}
	var w: String = word.strip_edges()
	for size in range(maxi(1, px), lo - 1, -1):
		if f.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= label_room(side, size, f):
			out = {"text": w, "px": size}
			break
	if out.is_empty():
		out = {"text": "", "px": lo}
		for t: String in short_forms(w):
			if f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, lo).x <= label_room(side, lo, f):
				out = {"text": t, "px": lo}
				break
	if _fit_cache.size() > 512:
		_fit_cache.clear()
	_fit_cache[key] = out
	return out


## (b205a2, mock v7) Hexy's length on `cv` (head to tail, px): riding the chest on Live, a short
## swimmer on the S elsewhere.
static func hexy_len(cv: Control) -> float:
	var inner: float = float(cv.get("inner"))
	var m: Object = cv.get("model")
	if m != null and int(m.get("state")) == 2:
		return inner * 0.55
	# (b205b) each thing learned grows Hexy a step (learned_count, practice_ring.gd), up to 12
	var grow: float = 1.0 + 0.04 * minf(float(m.get_meta("learned_count", 0)) if m != null else 0.0, 12.0)
	return clampf(float(cv.call("sky_r")) * 1.6 * grow, inner * 0.5, inner * 0.8 * grow)


## On Live Hexy rides the chest (live_glass.gd hands cv.creature_offset: the chest, else the disc's
## centre) inside the disc, no keep-out; true when it did.
static func live_target(cv: Control) -> bool:
	var m: Object = cv.get("model")
	var stage: Object = cv.get("creature_stage")
	if fly_to_dot(cv, m, stage):
		return true
	if m == null or int(m.get("state")) != 2 or stage == null:
		return false
	var c: Vector2 = cv.get("centre")
	if stage.has_method("set_cube_keepout"):
		stage.call("set_cube_keepout", c, 0.0)
	if stage.has_method("set_target"):
		var at: Vector2 = c + Vector2(cv.get("creature_offset"))
		var lim: float = maxf(0.0, float(cv.get("inner")) - hexy_len(cv) * 0.5)
		if at.distance_to(c) > lim:
			at = c + (at - c).normalized() * lim
		stage.call("set_target", at)
	return true


## (b205c, mock v7) Another face waits (the menu cube's gold dot: a command found, an ask from
## another phone): Hexy flies toward the dot, around the cube's disc. The dot is the dials band's
## (ui/dials_band.gd waiting_dot), carried into the cube view's px. True when it flies.
static func fly_to_dot(cv: Control, m: Object, stage: Object) -> bool:
	var on: bool = m != null and stage != null and m.has_method("waiting_elsewhere") and bool(m.call("waiting_elsewhere"))
	if m != null and on != bool(m.get_meta("hexy_fly", false)):
		m.set_meta("hexy_fly", on)
		print("hexy proof: hexy_fly to=%s" % ("gold_dot" if on else "path"))
	if not on:
		return false
	var dials: Object = cv.get_parent().get("dials") if cv.get_parent() != null else null
	var wd: Dictionary = dials.call("waiting_dot") if dials is Control and (dials as Control).has_method("waiting_dot") else {}
	if wd.is_empty():
		return false
	var at: Vector2 = cv.get_global_transform().affine_inverse() * ((dials as Control).get_global_transform() * Vector2(wd.c))
	if stage.has_method("set_cube_keepout"):
		stage.call("set_cube_keepout", Vector2(cv.get("centre")), float(cv.call("hexy_keep_r")))
	if stage.has_method("set_target"):
		stage.call("set_target", at)
	return true
