extends "res://ui/face.gd"
## 02 LIVE · ADD-ONS (states[1].face, kind hexagon), drawn as wireframes card
## 02: six tiles (rx 3) on a dashed hexagon in the content group, at
## 210/150/90/30/330/270 degrees, one per human line. Each tile shows what it
## feels now -- the ring's signal for that line, "—" with none -- beside its
## add-on's icon, and under it the need it serves. A line with no signal
## draws its tile dashed; the face line says why.

## The card draws 24 x 18 tiles on r 34; 30 x 18 on r 35 keeps them apart
## and gives the need its whole word at the 12 px floor of the type.
const TILE: Vector2 = Vector2(30.0, 18.0)
const RING: float = 35.0


func build(v: Dictionary) -> void:
	var hexv: PackedVector2Array = PackedVector2Array()
	for k in range(6):
		hexv.append(g(50, 50) + Vector2.from_angle(deg_to_rad(30.0 + 60.0 * k)) * gl(RING))
	poly(hexv, Kit.EDGE, 1.0 * w, true)
	var tiles: Array = v.get("tiles", [])
	for i in range(tiles.size()):
		var t: Dictionary = tiles[i]
		var p: Vector2 = g(50, 50) + Vector2.from_angle(deg_to_rad(float(t["angle"]))) * gl(RING)
		var r: Rect2 = Rect2(p - Vector2(gl(TILE.x), gl(TILE.y)) / 2.0, Vector2(gl(TILE.x), gl(TILE.y)))
		var has: bool = t["reading"] != null
		box(r, Kit.PANEL_2, true, 0.0, false, gl(3))
		box(r, Kit.ACCENT if has else Kit.DIM, false, 1.0 * w, not has, gl(3))
		var inner: Rect2 = r.grow(-gl(1.5))
		var reading: String = "—" if not has else "%.2f" % float(t["reading"])
		var top_sz: int = gfs(7)
		text(Rect2(inner.position, Vector2(inner.size.x, 0)), "%s %s" % [t["icon"], reading], top_sz,
			Kit.TEXT if has else Kit.DIM, true)
		# The need under it: the largest size (svg 6, never under ~10 px at
		# the design) that shows the whole word.
		var need: String = String(t["need"])
		var nsz: int = gfs(5.5)
		while nsz > int(round(10.0 * size.x / DESIGN_FRONT)) and Kit.width_of(need, nsz) > inner.size.x:
			nsz -= 1
		var nh: float = Kit.font().get_height(nsz)
		text(Rect2(Vector2(inner.position.x, inner.end.y - nh), Vector2(inner.size.x, 0)), need, nsz,
			Kit.TEXT if has else Kit.DIM, true)
		if nsz < gfs(5.5):
			items[items.size() - 1]["fitted"] = true
		hit(r, {"do": "tile", "i": i})
	if bool(v.get("absent", false)):
		absent_line(v)
