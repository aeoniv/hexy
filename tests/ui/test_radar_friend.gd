extends SceneTree
## (b190, owner: no neighbour ever showed on the radar) the friend's dot stands past the creature
## (0..10 m onto 0.40..0.76 of the radius, rings with it); a stale range fades; no measured bearing
## draws the dot hollow; the range is re-measured every 30 s while linked.
const Connect = preload("res://scripts/integration/model/connect.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	check(absf(Connect.metric_frac(0.0) - 0.40) < 1e-6 and absf(Connect.metric_frac(10.0) - 0.76) < 1e-6
		and Connect.metric_frac(0.2) > 0.35, "0 m at 0.40, 10 m at 0.76, 0.2 m past the creature (%.2f)" % Connect.metric_frac(0.2))
	check(Connect.metric_frac(1.0) < Connect.metric_frac(3.0) and Connect.metric_frac(3.0) < Connect.metric_frac(10.0), "the rings keep their order")
	var shown: Array = [{"id": "p1", "angle": 30.0}]
	var now: int = 1_000_000
	var fresh: Dictionary = Connect.metric(shown, {"p1": {"m": 0.2, "at_ms": now - 1000}}, null, {}, {}, now)
	var m1: Dictionary = fresh.marks.p1
	check(bool(m1.hollow) and not bool(m1.stale) and float(m1.frac) > 0.35, "a fresh range with no bearing: hollow, not faded, past the creature")
	check(absf(float(fresh.rings[0].frac) - Connect.metric_frac(1.0)) < 1e-6, "the 1 m ring moves with the map")
	var old: Dictionary = Connect.metric(shown, {"p1": {"m": 2.0, "at_ms": now - Connect.RANGE_STALE_MS - 1}}, null, {}, {}, now)
	check(bool(old.marks.p1.stale), "a range older than the stale time fades")
	var aimed: Dictionary = Connect.metric(shown, {"p1": {"m": 2.0, "at_ms": now}}, 10.0, {}, {"p1": {"deg": 90.0, "src": "gps"}}, now)
	check(not bool(aimed.marks.p1.hollow), "a measured bearing fills the dot")
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/together.gd")
	check(src.contains("const RANGE_REMEASURE_MS: int = 30000") and src.contains("_meet_send(peer, \"remeasure\")"), "the range is asked again every 30 s while linked")
	quit(1 if failed else 0)
