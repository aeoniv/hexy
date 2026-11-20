extends SceneTree
const Nudge := preload("res://scripts/logic/rhythm/rhythm_nudge.gd")
const Gates := preload("res://scripts/logic/q6/growth_gates.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _day(d: int, v: float) -> Array:
	var rows: Array = []
	for h in range(24):
		var x: float = v if h < 12 else 1.0 - v
		rows.append([d, h, x, x, 1.0 - x, x, 0.1, 0.9])
	return rows

func _initialize() -> void:
	var s: Dictionary = Nudge.steadiness([])
	check(int(s.steady_days) == 0 and int(s.phase) == 0, "no history: phase 0")
	var mine: Array = []
	for d in range(100, 105):
		mine += _day(d, 0.8)
	s = Nudge.steadiness(mine)
	check(int(s.steady_days) == 4 and int(s.phase) == 2, "four steady days: phase 2")
	var broken: Array = mine + _day(105, 0.2)
	s = Nudge.steadiness(broken)
	check(int(s.steady_days) == 0 and int(s.phase) == 0 and bool(s.broke), "a broken day: phase falls to 0")
	var gap: Array = mine.slice(0, 48) + _day(103, 0.8) + _day(104, 0.8)
	check(int(Nudge.steadiness(gap).steady_days) == 1, "a missing day breaks the run")
	var g: Dictionary = Gates.with_rhythm({}, 2, 4)
	check(int(g.phase) == 3 and int(g.cells) == 9 and String(g.by) == "rhythm", "growth by rhythm: phase 3 draws the pup body, 9 cells")
	check(int(Gates.with_rhythm({}, 5).phase) == 6 and int(Gates.with_rhythm({}, 5).cells) == 16, "phase 6 is the ELDER body, 16 cells")
	check(int(Gates.with_rhythm({"mock": true}, 5).phase) == 1, "mock evidence holds the egg")
	check(Gates.with_rhythm({}, 0).gates.has("skills"), "gates still reported")
	quit(1 if failures else 0)
