extends SceneTree
const Mood := preload("res://scripts/logic/rhythm/dragon_mood.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	var t: Dictionary = Mood.targets([1.0, 0.0, 1.0, 0.0, 1.0, 0.0])
	check(t.gait == 1.0 and t.glow == 0.0 and t.breath == 1.0 and t.gaze == 0.0 and t.tail == 1.0 and t.head == 0.0, "six lines map to six moods")
	check(Mood.targets(null) == Mood.neutral() and Mood.targets([NAN, 0, 0, 0, 0, 0]).gait == 0.5, "missing levels stay neutral")
	var m: Dictionary = Mood.neutral()
	var one: Dictionary = Mood.step(m, t, 1.0 / 60.0)
	check(absf(float(one.gait) - 0.5) < 0.001, "one frame barely moves: never flickers")
	for i in range(600):
		m = Mood.step(m, t, 1.0)
	check(float(m.gait) > 0.99 and float(m.glow) < 0.01, "ten minutes reach the rhythm")
	var a: Dictionary = Mood.neutral()
	for i in range(60):
		a = Mood.step(a, t, 1.0)
	check(float(a.gait) > 0.6 and float(a.gait) < 0.75, "one minute: part way (slow layer)")
	var p: Dictionary = Mood.pose(Mood.targets([1, 1, 1, 1, 1, 1]))
	var q: Dictionary = Mood.pose(Mood.targets([0, 0, 0, 0, 0, 0]))
	check(p.clock > q.clock and p.gait > q.gait and p.glow > q.glow and p.head < q.head and p.tail > q.tail, "springy/bright/quick/up/open vs heavy/dim/slow/low/curled")
	check(Mood.proof(t).begins_with("dragon_mood gait=1.00 glow=0.00"), "proof line")
	var mo: Dictionary = Mood.moments({"peers": [{"d": 1}], "rhythm": {"nudge": {"dip": true, "end": 77}}, "together": {"go": true, "period_ms": 500}})
	check(mo.friend == 1.0 and mo.dip == 77 and is_equal_approx(mo.bpm, 120.0), "moments: friend in tune, dip, shared act tempo")
	var none: Dictionary = Mood.moments({"peers": [{"d": 3}, {"d": null}], "rhythm": {"nudge": {"dip": false, "end": 9}}, "together": {"go": false}})
	check(none.friend == 0.0 and none.dip == -1 and none.bpm == 0.0, "no moment: far peer, no dip, no act")
	quit(1 if failures else 0)
