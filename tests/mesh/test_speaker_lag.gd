extends SceneTree
const Lag := preload("res://scripts/logic/mesh/speaker_lag.gd")
const DeckPart := preload("res://scripts/logic/mesh/deck.gd")
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	if not ok:
		failures += 1
		printerr("FAIL: ", label)

func _initialize() -> void:
	var follower := Lag.new(246000000)
	var correction := follower.correction_for(203000000)
	check(correction.corrected and correction.ns == -43000000, "203 minus 246 is 43 ms early")
	check(Lag.new(0).self_lag() == 0 and Lag.new(500000000).self_lag() == 500000000, "inclusive lag bounds")
	check(Lag.new(1.25).correction_for(2.75).ns == 1.5, "fractional nanoseconds preserved")
	for invalid in [null, NAN, INF, -INF, -1, 500000001, "203000000", "bad", [], {}, true, Vector2.ZERO]:
		var a := follower.correction_for(invalid)
		var unknown := Lag.new(invalid)
		var b := unknown.correction_for(203000000)
		check(not a.corrected and a.ns == null and "unknown" in a.reason, "invalid starter unknown before any arithmetic")
		check(unknown.self_lag() == null and not b.corrected and b.ns == null and "unknown" in b.reason, "invalid own lag unknown")
	exchange(203000000, 246000000, 9957.0, true)
	exchange(null, 246000000, 10000.0, false)
	exchange(203000000, null, 10000.0, false)
	exchange(500000001, 246000000, 10000.0, false)
	exchange(203000000, 500000001, 10000.0, false)
	# Malformed starter measurements at the wire boundary must also be safe.
	var receiver := DeckPart.new("b", 246000000)
	for bad in ["203000000", [], {}, true]:
		var result := receiver.on_event("a", {"m": "song_cue", "track": "song", "length_ms": 60000,
			"instant_ms": 10000, "lag_ns": bad}, 7000, ["a", "b"])
		check(result.ok and result.due_ms == 10000 and not result.lag.corrected and "unknown" in result.lag.reason, "malformed wire lag does not shift cue")
	print("TOTAL speaker_lag: %d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)

## Pass the actual addressed cue through JSON, then tick both stand-in phones.
func exchange(starter_lag: Variant, follower_lag: Variant, due: float, corrected: bool) -> void:
	var a := DeckPart.new("a", starter_lag)
	var b := DeckPart.new("b", follower_lag)
	var sent := a.start("song", 60000, 10000, 7000, ["a", "b"])
	check(sent.send.size() == 1 and sent.send[0].to == "b", "lag example addressed to joined follower")
	var msg: Dictionary = JSON.parse_string(JSON.stringify(sent.send[0].msg))
	var received := b.on_event("a", msg, 7100, ["a", "b"])
	check(received.due_ms == due and received.lag.corrected == corrected, "cue applies known pair or leaves unknown unchanged")
	if not corrected:
		check(received.lag.ns == null and "unknown" in received.lag.reason, "uncorrected exchange says unknown")
	check(b.tick(due - 1).action == "wait" and b.tick(due).seek_ms == 0, "follower ticks at corrected instant")
	check(a.tick(9999).action == "wait" and a.tick(10000).seek_ms == 0, "starter schedules plainly")
	if corrected:
		check(due + float(follower_lag) / 1000000.0 == 10000 + float(starter_lag) / 1000000.0, "both speakers sound at same room instant")
