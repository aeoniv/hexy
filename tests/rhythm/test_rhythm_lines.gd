extends SceneTree
const Lines := preload("res://scripts/logic/rhythm/rhythm_lines.gd")
const KW := preload("res://scripts/logic/q6/king_wen.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	var l = Lines.new()
	check(l.missing().size() == 6, "nothing fed: all six missing")
	l.feed(99, 23, {"sleep": 0.8})
	l.feed(100, 3, {"sleep": 0.9})
	l.feed(100, 5, {"sleep": 0.4})
	var got: Dictionary = {}
	for i in range(60):
		got = l.feed(100, 10, {"moving": i < 15, "lux": 10000.0, "sound": 0.7, "away": i % 2 == 0, "people": 1, "sleep": 0.0})
	check(got.is_empty(), "hour open until a later hour")
	var closed: Dictionary = l.feed(100, 11, {})
	check(l.has_closed() and int(closed.get("t", -1)) == 100 * 24 + 10, "a later hour closes the hour")
	var v: Array = closed.levels
	check(is_equal_approx(v[0], 1.0), "body: 15 min moving fills the line")
	check(v[1] > 0.99, "light: daylight lux fills the line")
	check(is_equal_approx(v[2], 0.7), "sound: mean mic level")
	check(is_equal_approx(v[3], 0.5), "place: fraction away")
	check(is_equal_approx(v[4], 1.0), "people: fraction with a peer")
	check(is_equal_approx(v[5], 0.9), "rest: best score of the last night, held by day")
	check(int(closed.hex) == 63 and int(closed.number) == KW.number(63) and String(closed.name) == KW.name(63), "all six yang: King Wen name of figure 63")
	var p: String = Lines.proof(closed)
	check(p.begins_with("rhythm lines=1.00,") and p.contains(" hex=%d name=" % KW.number(63)), "proof line: " + p)
	check(l.levels() == v, "levels() is the last closed hour")
	var l2 = Lines.new()
	l2.feed(100, 12, {"lux": 300.0})
	var c2: Dictionary = l2.feed(100, 13, {})
	check(c2.levels[0] == 0.0 and c2.levels[2] == 0.0 and c2.levels[1] < 0.5, "no reading is yin; indoor lux is yin")
	quit(1 if failures else 0)
