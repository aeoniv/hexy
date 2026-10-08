extends RefCounted
const Style = preload("res://ui/style.gd")
## SIX LINES OUTSIDE REFLECT = THE ICOSAHEDRON GLYPH (sh1, v8 wireframe): the
## brain in miniature, projected: 12 tips, 6 struts (the 6 lines, bottom to
## top), 24 cords. Yang = a long gold strut, yin = a short blue one, the
## changing line = yellow, an unread line = grey. Hexagram lines are drawn only
## on Reflect (06); everywhere else six lines are this glyph.
const GOLD: Color = Style.BRIGHT
const BLUE: Color = Style.DIM
const MOVING: Color = Style.AMBER
const GREY: Color = Color(Style.DIM, 0.5)
const CORD: Color = Color(Style.LINE, 0.55)


static func _p(c: Vector2, r: float, deg: float) -> Vector2:
	var a: float = deg_to_rad(deg - 90.0)
	return c + Vector2(cos(a), sin(a)) * r


## {tips: 12 points, struts: 6 [a, b], cords: [[a, b] ...]} about `c`, radius `r`.
static func parts(c: Vector2, r: float) -> Dictionary:
	var top: Array[Vector2] = []
	var bot: Array[Vector2] = []
	for i in range(5):
		top.append(_p(c, r * 0.95, i * 72.0 + 10.0))
		bot.append(_p(c, r * 0.95, i * 72.0 + 46.0))
	var n: Vector2 = c + Vector2(0, -r * 0.42)
	var s: Vector2 = c + Vector2(0, r * 0.42)
	var cords: Array = []
	for i in range(5):
		var j: int = (i + 1) % 5
		cords.append_array([[top[i], top[j]], [bot[i], bot[j]], [top[i], bot[i]], [top[j], bot[i]]])
	cords.append_array([[n, top[0]], [n, top[2]], [s, bot[1]], [s, bot[3]]])
	var struts: Array = [[top[0], bot[2]], [top[1], bot[3]], [top[2], bot[4]], [top[3], bot[0]], [top[4], bot[1]], [n, s]]
	var tips: Array[Vector2] = []
	tips.append_array(top)
	tips.append_array(bot)
	tips.append(n)
	tips.append(s)
	return {"tips": tips, "struts": struts, "cords": cords}


## A line's strut colour: 1 yang gold, 0 yin blue, 2 changing yellow, null grey.
static func strut_color(v: Variant) -> Color:
	if v == null:
		return GREY
	return MOVING if int(v) == 2 else (GOLD if int(v) == 1 else BLUE)


## The strut as drawn: yang full length, yin 70%, centred on the strut's middle.
static func strut_ends(strut: Array, v: Variant) -> Array:
	var a: Vector2 = strut[0]
	var b: Vector2 = strut[1]
	var k: float = 0.35 if v != null and int(v) == 0 else 0.5
	var m: Vector2 = (a + b) / 2.0
	return [m - (b - a) * k, m + (b - a) * k]


## Lines from a figure's 6 bits (bit i = line i + 1, bottom first), the
## changing line `moving` (-1 none) as 2.
static func lines_of(bits: int, moving: int = -1) -> Array:
	var out: Array = []
	for i in range(6):
		out.append(2 if i == moving else (bits >> i) & 1)
	return out


## Adds the glyph to `face` (ui/face.gd primitives). `colors` overrides strut colours (the pair state).
static func add_to(face: Object, c: Vector2, r: float, lines: Array, colors: Array = []) -> void:
	var g: Dictionary = parts(c, r)
	for cd: Array in g["cords"]:
		face.line(cd[0], cd[1], CORD, Style.HAIR * face.u)
	for i in range(6):
		var v: Variant = lines[i] if i < lines.size() else null
		var e: Array = strut_ends(g["struts"][i], v)
		var col: Color = colors[i] if i < colors.size() and colors[i] is Color else strut_color(v)
		face.line(e[0], e[1], col, Style.STRUT * face.u)
	for t: Vector2 in g["tips"]:
		face.circle(t, maxf(0.8, r / 16.0), CORD, false, 0.6)


## The pair state colour per line (a bit of mine, b bit of theirs): both yang
## gold, I give amber, they give cyan, both yin dim (dyad.gd line_state).
static func pair_colors(a_bits: int, b_bits: int) -> Array:
	var cols: Array = []
	for i in range(6):
		var st: int = ((a_bits >> i) & 1) * 2 + ((b_bits >> i) & 1)
		cols.append([Style.DIM, Style.LINE, Style.BRIGHT, Style.AMBER][st])
	return cols


## THE EGG'S SHELL: the rhombic dodecahedron, projected (orthographic, turned by
## `yaw` and tipped by `pitch`): 14 vertices (8 cube (+-1,+-1,+-1), 6 octa
## (+-2,0,0)...), 24 edges (each octa vertex to its 4 cube neighbours), 12
## rhombic faces (two octa vertices on axes i < j with signs s, t and the two
## cube vertices between them). {cube: 8 [p, z], octa: 6 [p, z], edges: 24
## [a, b, back], faces: 12 PackedVector2Array}; radius R = the octa vertices.
static func rd_shell(c: Vector2, R: float, yaw: float, pitch: float) -> Dictionary:
	var cube: Array = []
	for x in [-1, 1]:
		for y in [-1, 1]:
			for z in [-1, 1]:
				cube.append(Vector3(x, y, z))
	var octa: Array = [Vector3(2, 0, 0), Vector3(-2, 0, 0), Vector3(0, 2, 0), Vector3(0, -2, 0), Vector3(0, 0, 2), Vector3(0, 0, -2)]
	var rot: Callable = func(v: Vector3) -> Vector3:
		var w: Vector3 = v.rotated(Vector3.UP, yaw).rotated(Vector3.RIGHT, pitch)
		return Vector3(c.x + w.x * R / 2.0, c.y + w.y * R / 2.0, w.z)
	var pc: Array = cube.map(rot)
	var po: Array = octa.map(rot)
	var edges: Array = []
	for a in range(6):
		var o: Vector3 = octa[a]
		var ax: int = 0 if o.x != 0 else (1 if o.y != 0 else 2)
		for k in range(8):
			if cube[k][ax] * 2.0 == o[ax]:
				edges.append([Vector2(po[a].x, po[a].y), Vector2(pc[k].x, pc[k].y), po[a].z + pc[k].z < 0.0])
	var faces: Array = []
	for i in range(3):
		for j in range(i + 1, 3):
			for s in [-1, 1]:
				for t in [-1, 1]:
					var oa: int = octa.find(octa.filter(func(o): return o[i] == 2 * s)[0])
					var ob: int = octa.find(octa.filter(func(o): return o[j] == 2 * t)[0])
					var cs: Array = []
					for k in range(8):
						if cube[k][i] == s and cube[k][j] == t:
							cs.append(k)
					faces.append(PackedVector2Array([Vector2(po[oa].x, po[oa].y), Vector2(pc[cs[0]].x, pc[cs[0]].y),
						Vector2(po[ob].x, po[ob].y), Vector2(pc[cs[1]].x, pc[cs[1]].y)]))
	return {"cube": pc.map(func(p): return Vector2(p.x, p.y)), "octa": po.map(func(p): return Vector2(p.x, p.y)), "edges": edges, "faces": faces}
