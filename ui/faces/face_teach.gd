extends "res://ui/face.gd"
## 04: six sources, a recording centre, then two unlabelled review handles.
const Hex = preload("res://ui/hex_handle.gd")
const Geometry = preload("res://ui/frame_geometry.gd")
var pan_offset: Vector2 = Vector2.ZERO
var extent: float = 0.0


func build(data: Dictionary) -> void:
	var cu: float = cell_unit()
	extent = Geometry.honeycomb_pitch() * cu
	pan_offset = pan_offset.clamp(-Vector2.ONE * extent, Vector2.ONE * extent)
	var sources: Array = data.get("sources", [])
	var slots: Array[int] = [4, 3, 2, 1, 6, 5]
	for i in range(sources.size()):
		var src: Dictionary = sources[i]
		_handle(size / 2.0 + Geometry.honeycomb_point(slots[i]) * cu + pan_offset, src.mode, src.name,
			{"do": "chip", "sense": src.key})
	var phase: String = data.get("phase", "idle")
	var review: bool = phase in ["captured", "saving"] or (phase == "failed" and data.get("state") == "finished")
	var centre
	if review:
		_handle(size / 2.0 + Vector2(-24.0, 0) * cu, "dim", "",
			{} if phase == "saving" else {"do": "teach_discard"})
		centre = _handle(size / 2.0 + Vector2(24.0, 0) * cu, "outline" if phase == "failed" else "solid", "",
			{} if phase == "saving" else {"do": "teach_keep"})
	else:
		centre = _handle(size / 2.0, "solid" if phase in ["recording", "saved"] else "outline", "",
			{"do": "rec"}, true)
		if phase == "recording":
			centre.fill = Kit.HEX_REC
		if phase == "saved":
			centre.fill = Kit.HEX_LIT
		if phase == "idle" and data.get("allow", false) and not sources.any(func(s): return s.available):
			centre.word = "Allow"
			hits[-1].action = {"do": "teach_allow"}
	centre.show_edges = true
	if phase == "failed":
		centre.rim = Kit.RED
	if phase == "recording":
		centre.run_edge = int(float(data.get("elapsed", 0.0))) % 6
	elif phase == "saving":
		centre.run_edge = int(data.get("pulse", 0))
	var steps: int = mini(6, int(data.get("steps", 0)))
	for edge in range(steps):
		centre.lit_edges.append(edge)
		var point: Vector2 = centre.points()[edge]
		items.append({"type": "flare", "c": point, "r": 2.5 * cu,
			"rect": Rect2(point - Vector2.ONE * 2.5 * cu, Vector2.ONE * 5.0 * cu)})


func swipe_mode(_p: Vector2) -> String:
	return ""


func pan(r: Dictionary) -> bool:
	var origin: Vector2 = r.get("origin", Vector2.ZERO)
	var radius: float = origin.distance_to(size / 2.0)
	if (view.get("sources", []) as Array).is_empty() or radius < 51.0 * cell_unit() or radius > side() / 2.0:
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
