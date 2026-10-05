extends "res://ui/face.gd"
## Six readings and one opened source inside the frame's disc.
const Hex = preload("res://ui/hex_handle.gd")
const Frame = preload("res://ui/frame_geometry.gd")
var offset: Vector2 = Vector2.ZERO

func hit_at(p: Vector2) -> Dictionary:
	if p.distance_to(size / 2.0) > side() / 2.0:
		return {}
	return super.hit_at(p)

func swipe_mode(p: Vector2) -> String:
	if int(view.get("open_source", -1)) >= 0 and p.distance_to(size / 2.0) <= side() / 2.0:
		return "pan"
	return super.swipe_mode(p)

func pan(delta: Vector2) -> void:
	var source: int = int(view.get("open_source", -1))
	if source < 0:
		return
	var count: int = (view["tiles"][source]["addons"] as Array).size() + 1
	var reach: float = Frame.honeycomb_pitch() * float(Frame.honeycomb_shell(count)) * u + 24.0 * u
	var limit: float = maxf(0.0, reach - side() / 2.0)
	offset = (offset + delta).clamp(Vector2(-limit, -limit), Vector2(limit, limit))
	show_view(view, u)

func build(v: Dictionary) -> void:
	if int(v.get("open_source", -1)) >= 0:
		_honeycomb(v, int(v["open_source"]))
	else:
		offset = Vector2.ZERO
		_sources(v)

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
		_put(h, {"do": "source", "i": i})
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
			_put(h, {"do": "say", "text": "new add-on: from a Hexy near or from a file"})
			continue
		var a: Dictionary = addons[i]
		h.word = String(a.get("id", ""))
		var missing: Array = a.get("missing", [])
		h.mode = Hex.Mode.FILLED if bool(a.get("on", false)) else (Hex.Mode.DASHED if not missing.is_empty() or String(a.get("why", "")).contains("refused") else Hex.Mode.OUTLINED)
		_put(h, {"do": "addon", "name": h.word})

func _draw() -> void:
	for it: Dictionary in items:
		var h: Variant = it["hex"]
		h.draw(self)
