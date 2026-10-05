extends "res://ui/face.gd"
## 03: the skill in hand stays centred; only the surrounding honeycomb pans.
const Hex = preload("res://ui/hex_handle.gd")
const Geometry = preload("res://ui/frame_geometry.gd")
var pan_offset: Vector2 = Vector2.ZERO
var extent: float = 0.0


func build(data: Dictionary) -> void:
	var cells: Array = data.get("cells", [])
	var cu: float = cell_unit()
	extent = (Geometry.honeycomb_shell(maxi(1, cells.size())) * Geometry.honeycomb_pitch() + 26.0) * cu
	pan_offset = pan_offset.clamp(Vector2.ONE * -extent, Vector2.ONE * extent)
	for i in range(cells.size()):
		var row: Dictionary = cells[i]
		var at: Vector2 = size / 2.0 + Geometry.honeycomb_point(i + 1) * cu + pan_offset
		if at.distance_to(size / 2.0) < 51.0 * cu:
			continue
		var h = _handle(at,
			row.get("mode", "dim"), "Allow" if row.get("allow", false) else _word(row.get("name", "")),
			{"do": "learn_allow"} if row.get("allow", false) else {"do": "skill", "row": row})
		if row.get("offer", false):
			h.count = 1
		if row == data.get("chosen", {}):
			h.rim = Kit.HEX_LIT
			if row.get("mode") == "solid":
				h.fill = Kit.HEX_LIT
	var chosen: Dictionary = data.get("chosen", {})
	var centre = _handle(size / 2.0, chosen.get("mode", "outline"), _word(chosen.get("name", "")),
		{"do": "learn_allow"} if chosen.get("allow", false) else {"do": "learn_centre"}, true)
	centre.show_edges = true
	centre.well = true
	if data.get("match") != null and not chosen.get("allow", false):
		centre.level = float(data.match)
		centre.level_color = Kit.HEX_MATCH
	if data.get("glow", false):
		centre.glow = Kit.HEX_GLOW
	for edge in range(int(data.get("lit_edges", 0))):
		centre.lit_edges.append(edge)
	if chosen.get("offer", false):
		centre.count = 1
	if chosen.get("allow", false):
		centre.word = "Allow"
	if cells.is_empty():
		_handle(size / 2.0 + Geometry.honeycomb_point(1) * cu, "empty", "", {"do": "learn_empty"})
	# A blocked cell has a separate Allow handle even when it cannot be selected.
	elif chosen.is_empty() and cells.any(func(c): return c.get("allow", false)):
		centre.word = "Allow"
		hits[-1].action = {"do": "learn_allow"}


func _word(name: String) -> String:
	var words: PackedStringArray = name.replace("\t", " ").replace("\n", " ").split(" ", false)
	return "" if words.is_empty() else words[0].left(8)


func swipe_mode(_p: Vector2) -> String:
	return ""


func pan(r: Dictionary) -> bool:
	var origin: Vector2 = r.get("origin", Vector2.ZERO)
	var radius: float = origin.distance_to(size / 2.0)
	if (view.get("cells", []) as Array).is_empty() or radius < 51.0 * cell_unit() or radius > side() / 2.0:
		return false
	if String(r.get("phase", "")) != "cancel":
		pan_offset = (pan_offset + Vector2(r.get("step", Vector2.ZERO))).clamp(-Vector2.ONE * extent, Vector2.ONE * extent)
		show_view(view, u)
	return true


## The kit draws the planned handles; placement happens only in build.
func _draw() -> void:
	for item in items:
		if item.type == "hex":
			item.handle.draw(self)
		elif item.type == "flare":
			draw_circle(item.c, item.r, Kit.EDGE_LIT)


func _handle(at: Vector2, mode: String, word: String, action: Dictionary, centre: bool = false):
	var h = Hex.new()
	h.centre = at
	h.u = cell_unit()
	h.size = Hex.CENTRE if centre else Hex.CELL
	h.mode = {"solid": Hex.Mode.FILLED, "outline": Hex.Mode.OUTLINED, "dim": Hex.Mode.DIM, "empty": Hex.Mode.DASHED}.get(mode, Hex.Mode.OUTLINED)
	h.fill = Kit.HEX_SOLID_STRONG
	h.word = word
	h.font_px = 7
	var bounds: Rect2 = Rect2(at - h.size * h.u / 2.0, h.size * h.u)
	# Whole cells only: the outer shells become visible as the honeycomb pans.
	for point in [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]:
		if point.distance_to(size / 2.0) > side() / 2.0 - 2.0 * h.u:
			return h
	items.append({"type": "hex", "rect": bounds, "handle": h})
	if not action.is_empty():
		hit(h.touch_rect(), action)
	return h


func cell_unit() -> float:
	return minf(u, side() / 210.0)
