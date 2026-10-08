extends SceneTree
## (lg1) PACING CHOOSES THE JUDGEMENT'S MOVING LINE. With X and H both on Q6
## and apart, k is the line Pacing's cube turns next; otherwise the caller's k.

const Q6Script = preload("res://scripts/logic/q6/q6.gd")
const PacingScript = preload("res://scripts/logic/q6/pacing.gd")

var _fail := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		_fail += 1

func _initialize() -> void:
	var q: RefCounted = Q6Script.new()
	# X = 0, H = 0b101000: the cube turns a line H holds and X lacks.
	var j: Dictionary = q.judge(0b101000, 0, 1, 0)
	var k: int = int(j.k)
	check(k == 4 or k == 6, "k is a line on the way from X to H (got %d)" % k)
	var p: RefCounted = PacingScript.new()
	check(k == p.choose(0, 0b101000) + 1, "k equals a fresh Pacing's choice for the same pair")
	check(int(j.moving) == 0, "the moving mask is the caller's, unchanged")
	check(int(j.becoming) == 0, "becoming reads the caller's mask, unchanged")
	# Same figures: Pacing has no choice, the caller's k stands.
	check(int(q.judge(9, 9, 2, 2).k) == 2, "X == H: the caller's k stands")
	# No human figure: the caller's k stands.
	check(int(q.judge(null, 9, 3, 4).k) == 3, "no H: the caller's k stands")
	# No X: k absent as before.
	check(q.judge(9, null, 3, 4).k == null, "no X: k stays absent")
	# A large beta is the owner's rule: lowest differing line.
	var big: RefCounted = PacingScript.new()
	big.beta = 200.0
	check(big.choose(0b000100, 0b110001) == PacingScript.lowest_differing_bit(0b000100, 0b110001),
		"at a large beta the choice is the lowest differing line")
	check(big.choose(5, 5) == -1, "no difference: no choice")
	print("pacing_judge: %s" % ("OK" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
