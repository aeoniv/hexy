extends "res://ui/face.gd"

const HexHandle = preload("res://ui/hex_handle.gd")

func swipe_mode(p: Vector2) -> String:
	if int(view.get("open_source", -1)) >= 0:
		return "pan"
	return super.swipe_mode(p)

func build(v: Dictionary) -> void:
	var open_source: int = int(v.get("open_source", -1))
	if open_source >= 0:
		_build_honeycomb(v, open_source)
	else:
		_build_hexagon(v)

func _build_hexagon(v: Dictionary) -> void:
	var tiles: Array = v["tiles"]
	var r: float = size.x / 2.0 - 36.0 * u
	
	var download: Dictionary = v.get("download", {})
	var is_downloading: bool = download.get("state") == "downloading"
	
	for i in range(tiles.size()):
		var t: Dictionary = tiles[i]
		var angle: float = float(t["angle"])
		# Polar angle: TS 0 is top, 90 is right. We use sin for x, -cos for y.
		var rad := deg_to_rad(angle)
		var pt := Vector2(sin(rad), -cos(rad)) * r
		
		var h := HexHandle.new()
		h.centre = size / 2.0 + pt
		h.size = HexHandle.CELL
		h.u = u
		
		if not bool(t["has_addon"]):
			h.mode = HexHandle.Mode.DASHED
			h.word = t["title"]
		else:
			h.mode = HexHandle.Mode.FILLED
			h.fill = Color(Kit.ACCENT, 0.66) if float(t["level"]) > 0 else Color(10.0/255.0, 18.0/255.0, 30.0/255.0, 1.0)
			h.rim = Kit.ACCENT if float(t["level"]) > 0 else Color(Kit.ACCENT, 0.28)
			h.level = float(t["level"])
			h.well = true
			h.word = t["title"]
			
		h.draw(self)
		hit(h.touch_rect(), {"do": "source", "i": i})

	# Centre
	var c := HexHandle.new()
	c.centre = size / 2.0
	c.size = HexHandle.CENTRE
	c.u = u
	if is_downloading:
		var got: float = float(download.get("got", 0))
		var total: float = float(download.get("total", 1))
		c.mode = HexHandle.Mode.FILLED
		c.level = got / total if total > 0 else 0.0
		c.word = "Downloading"
	else:
		c.mode = HexHandle.Mode.FILLED
		c.word = "Hexy"
	c.draw(self)
	hit(c.touch_rect(), {"do": "jump", "n": 1})

func _build_honeycomb(v: Dictionary, source_idx: int) -> void:
	var t: Dictionary = v["tiles"][source_idx]
	var pan: Vector2 = v.get("pan", Vector2.ZERO)
	var addons: Array = t.get("addons", [])
	
	var scale: float = 1.85
	
	# Centre cell closes
	var c := HexHandle.new()
	c.centre = size / 2.0 + pan
	c.size = HexHandle.CENTRE
	c.u = u
	c.mode = HexHandle.Mode.FILLED
	c.word = t["title"]
	c.draw(self)
	hit(c.touch_rect(), {"do": "close_source"})
	
	for k in range(addons.size()):
		var a: Dictionary = addons[k]
		var cell_info: Dictionary = _honeycomb_cell(k + 1)
		var h := HexHandle.new()
		h.centre = size / 2.0 + pan + Vector2(cell_info["x"], cell_info["y"]) * scale * u
		h.size = HexHandle.CELL
		h.u = u
		h.mode = HexHandle.Mode.FILLED
		h.fill = Color(Kit.ACCENT, 0.65)
		h.word = String(a.get("id", "addon"))
		h.draw(self)
		hit(h.touch_rect(), {"do": "addon", "name": h.word})

func _honeycomb_cell(k: int) -> Dictionary:
	if k == 0:
		return {"shell": 0, "x": 0.0, "y": 0.0}
	var shell := 1
	var temp := k
	while temp >= shell * 6:
		temp -= shell * 6
		shell += 1
	var q := 0
	var r := 0
	var sector := temp / shell
	var pos := temp % shell
	if sector == 0: q = pos; r = -shell
	elif sector == 1: q = shell; r = -shell + pos
	elif sector == 2: q = shell - pos; r = pos
	elif sector == 3: q = -pos; r = shell
	elif sector == 4: q = -shell; r = shell - pos
	elif sector == 5: q = -shell + pos; r = -pos
	
	var x := 30.0 * float(q)
	var y := 20.0 * sqrt(3.0) * (float(r) + float(q) / 2.0)
	return {"shell": shell, "x": x, "y": y}
