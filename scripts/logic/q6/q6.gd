extends RefCounted
## THE Q6 FACADE the ring calls: judge. H (human, six add-on lines) and X
## (Hexy, six need lines) are vertices of Q6 or absent (null); nothing here
## turns an absent figure into a vertex.
##   d          Hamming(X, H), 0..6            (absent unless both exist)
##   geodesic   Q6Lattice.geodesic(X, H)        (absent unless both exist)
##   becoming   Q6Lattice.becoming(X, moving)   (absent without X)
##   name/number  King Wen (king_wen.gd), for X and for H when it exists

const Lattice = preload("res://scripts/logic/q6/q6_lattice.gd")
const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")


func vertex(lines: int) -> Dictionary:
	if lines < 0 or lines > 63:
		return {}
	return {"lines": lines, "dimension": 6}


static func _is_vertex(v: Variant) -> bool:
	return v is int and int(v) >= 0 and int(v) <= 63


func distance(a: Variant, b: Variant) -> Variant:
	if not (_is_vertex(a) and _is_vertex(b)):
		return null
	return Lattice.popcount(int(a) ^ int(b))


func judge(human: Variant, hexy: Variant, k: int = 0, moving: int = 0) -> Dictionary:
	var h_ok: bool = _is_vertex(human)
	var x_ok: bool = _is_vertex(hexy)
	return {
		"H": human if h_ok else null,
		"X": hexy if x_ok else null,
		"d": distance(human, hexy),
		"k": k if x_ok else 0,
		"moving": (moving & 63) if x_ok else 0,
		"geodesic": Lattice.geodesic(int(hexy), int(human)) if (h_ok and x_ok) else null,
		"becoming": Lattice.becoming(int(hexy), moving) if x_ok else null,
		"name_X": KingWenScript.name(int(hexy)) if x_ok else null,
		"number_X": KingWenScript.number(int(hexy)) if x_ok else null,
		"name_H": KingWenScript.name(int(human)) if h_ok else null,
		"number_H": KingWenScript.number(int(human)) if h_ok else null,
	}
