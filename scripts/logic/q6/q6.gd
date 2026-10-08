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
const PacingScript = preload("res://scripts/logic/q6/pacing.gd")

## (lg1) PACING CHOOSES THE FLIP. One walk of X toward H, carried judgement to
## judgement: when both figures exist and differ, the moving line k is the
## line Pacing's cube turns next (1..6). Otherwise k is the caller's rule
## (the brain's changing line) unchanged.
var pacing: RefCounted = PacingScript.new()


func vertex(lines: int) -> Dictionary:
	if lines < 0 or lines > 63:
		return {}
	return {"lines": lines, "dimension": 6}


static func _is_vertex(v: Variant) -> bool:
	return v is int and int(v) >= 0 and int(v) <= 63


## (s7) k IS AN INDEX, becoming TAKES A MASK (design review C02). One moving
## line k (1..6) is the mask 1 << (k - 1) -- line 1 = bit 0 (q6.json
## bitOrder); k = 0 (no moving line) is the mask 0. Index 3 is mask 4, never
## mask 3 (which would flip lines 1 and 2). Anything else is refused (-1).
static func line_mask(k: int) -> int:
	if k == 0:
		return 0
	if k < 1 or k > 6:
		return -1
	return 1 << (k - 1)


func distance(a: Variant, b: Variant) -> Variant:
	if not (_is_vertex(a) and _is_vertex(b)):
		return null
	return Lattice.popcount(int(a) ^ int(b))


## k, moving and becoming belong to X: absent (null) when X is not a vertex,
## never 0 ("no moving line" is only said about a figure that exists).
func judge(human: Variant, hexy: Variant, k: Variant = null, moving: Variant = null) -> Dictionary:
	var h_ok: bool = _is_vertex(human)
	var x_ok: bool = _is_vertex(hexy)
	var km_ok: bool = x_ok and k is int and moving is int
	var paced: int = pacing.choose(int(hexy), int(human)) if (h_ok and x_ok) else -1
	if km_ok and paced >= 0:
		k = paced + 1
	return {
		"H": human if h_ok else null,
		"X": hexy if x_ok else null,
		"d": distance(human, hexy),
		"k": k if km_ok else null,
		"moving": (int(moving) & 63) if km_ok else null,
		"geodesic": Lattice.geodesic(int(hexy), int(human)) if (h_ok and x_ok) else null,
		"becoming": Lattice.becoming(int(hexy), int(moving)) if km_ok else null,
		"name_X": KingWenScript.name(int(hexy)) if x_ok else null,
		"number_X": KingWenScript.number(int(hexy)) if x_ok else null,
		"name_H": KingWenScript.name(int(human)) if h_ok else null,
		"number_H": KingWenScript.number(int(human)) if h_ok else null,
	}
