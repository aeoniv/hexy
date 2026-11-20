extends SceneTree
const Nudge := preload("res://scripts/logic/rhythm/rhythm_nudge.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

## Light and sound open hours 0..12, body open 14..20, every day.
func _day(d: int, upto: int = 23) -> Array:
	var rows: Array = []
	for h in range(upto + 1):
		var on: float = 0.9 if h <= 12 else 0.1
		var body: float = 0.9 if h >= 14 and h <= 20 else 0.1
		rows.append([d, h, body, on, on, 0.1, 0.1, 0.1])
	return rows

func _initialize() -> void:
	check(Nudge.nudge([]).is_empty(), "no history: no nudge")
	var mine: Array = _day(100) + _day(101) + _day(102, 10)
	var n: Dictionary = Nudge.nudge(mine)
	check(not n.is_empty(), "a stretch forecast exists")
	check(bool(n.dip) and int(n.from_open) == 2 and int(n.to_open) == 1, "dip: two lines open now, one forecast")
	check(int(n.line) == 0 and is_equal_approx(float(n.rise), 0.8), "the line that rose next in history: body")
	check(int(n.end) == 101 * 24 + 10, "most alike window: yesterday at this hour")
	check(String(n.text) == "Last time your days looked like this, more movement followed.", "chat line from history: " + String(n.text))
	check(Nudge.nudge(mine) == n, "deterministic")
	var flat: Array = []
	for d in range(100, 103):
		for h in range(24):
			if d == 102 and h > 10: break
			flat.append([d, h, 0.2, 0.2, 0.2, 0.2, 0.2, 0.2])
	var f: Dictionary = Nudge.nudge(flat)
	check(not bool(f.dip) and int(f.line) == -1 and String(f.text) == "", "nothing rose: no advice")
	quit(1 if failures else 0)
