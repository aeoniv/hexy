extends SceneTree

const DyadScript := preload("res://scripts/logic/q6/dyad.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	check(DyadScript.hypergram_index(0, 0) == 0, "zero pair index")
	check(DyadScript.hypergram_index(63, 63) == 4095, "full pair index")
	var valid: bool = true
	for a in 64:
		for b in 64:
			var index: int = DyadScript.hypergram_index(a, b)
			valid = valid and (index >> 6) == a and (index & 63) == b
	check(valid, "all 4096 pair indices round trip")
	quit(1 if failures > 0 else 0)
