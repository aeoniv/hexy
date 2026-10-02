extends "res://ui/face.gd"
## 02 LIVE · ADD-ONS (states[1].face, kind hexagon): six tiles at
## 210/150/90/30/330/270 degrees, one per human line, each with what it feels
## now (the ring's signal for that line) and the need it serves. A line with
## no signal draws its tile dashed with "—"; the face line says why.


func build(v: Dictionary) -> void:
	var s: float = size.x
	var c: Vector2 = Vector2(s / 2.0, size.y * 0.40)
	var rad: float = minf(s, size.y) * 0.30
	var tw: float = s * 0.27
	var th: float = size.y * 0.20
	var tiles: Array = v.get("tiles", [])
	for i in range(tiles.size()):
		var t: Dictionary = tiles[i]
		var p: Vector2 = c + Vector2.from_angle(deg_to_rad(float(t["angle"]))) * rad
		var r: Rect2 = Rect2(p - Vector2(tw, th) / 2.0, Vector2(tw, th))
		var has: bool = t["reading"] != null
		box(r, Kit.ACCENT if has else Kit.DIM, false, 1.0 * u, not has)
		var inner: Rect2 = r.grow(-3.0 * u)
		text(Rect2(inner.position, Vector2(inner.size.x, 0)), "%s %s" % [t["icon"], t["title"]], fs(9), Kit.TEXT, true)
		var reading: String = "—" if not has else "%.2f" % float(t["reading"])
		text(Rect2(inner.position + Vector2(0, inner.size.y * 0.55), Vector2(inner.size.x, 0)),
			"%s → %s" % [reading, t["need"]], fs(9), Kit.TEXT if has else Kit.DIM, true)
		hit(r, {"do": "tile", "i": i})
	if bool(v.get("absent", false)):
		absent_line(v, size.y * 0.82)
