extends SceneTree
## (cl2) The ui loads no logic (tests/test_layers.gd); the few tables it keeps of the
## logic's are held equal to their sources here.
const Reflect = preload("res://ui/faces/face_reflect.gd")
const Share = preload("res://ui/faces/face_share.gd")
const Comb = preload("res://ui/pattern_comb.gd")
const Wedge = preload("res://scripts/logic/q6/wedge_trigram.gd")
const Graph = preload("res://scripts/logic/q6/graph.gd")
const Learn = preload("res://scripts/integration/model/learn.gd")
const CombModel = preload("res://scripts/integration/model/comb.gd")
var failed: bool = false


func _initialize() -> void:
	check(Reflect.WEDGE_TRIGRAM == Wedge.TRIGRAM, "Reflect's trigram ring is wedge_trigram.gd's")
	var ok: bool = true
	for n in range(64):
		ok = ok and Share.WHEEL_HEAD[n] == Graph.wheel_index(n, "head")
	check(ok, "Share's board is graph.gd's head wheel")
	check(is_equal_approx(Comb.MATCH_PASS, Learn.MATCH_PASS), "the match pass is learn.gd's")
	check(Comb.DOORS == CombModel.DOORS and Comb.SENSE_DOOR == CombModel.SENSE_DOOR, "the doors and their senses are comb.gd's")
	for senses in [["sound"], ["Body", "sight"], ["place"], []]:
		check(Comb.door_of(senses) == CombModel.door_of(senses), "door_of %s" % str(senses))
	# (cl2, A22: "vision" read twice) no input shares a door's word.
	var both: Array = Array(CombModel.INPUTS).filter(func(n): return CombModel.DOORS.has(n))
	check(both.is_empty(), "no input reads like a door (%s)" % str(both))
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
