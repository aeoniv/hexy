extends SceneTree

## (b176) The chirp sits at 18-20 kHz (near-ultrasonic) and a refused round is tried again
## on one schedule on both phones, the try in the round's id.

const Together = preload("res://scripts/integration/together.gd")
const ChirpClock = preload("res://scripts/logic/mesh/chirp_clock.gd")
const AirRound = preload("res://scripts/logic/mesh/air_round.gd")
var failed := false


func check(ok: bool, msg: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + msg)
	failed = failed or not ok


func _init() -> void:
	check(ChirpClock.F0 == 18000.0 and ChirpClock.F1 == 20000.0, "the sweep runs 18 to 20 kHz")
	var kt: String = FileAccess.get_file_as_string("res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/ChirpMatch.kt")
	check(kt.contains("const val F0 = 18000.0") and kt.contains("const val F1 = 20000.0"), "the native matcher has the same band")
	var p: Dictionary = {"at": 1000.0, "round": "rhythm:a:b", "up": true}
	var r1: Dictionary = Together.retry_plan(p, 1)
	var r2: Dictionary = Together.retry_plan(p, 2)
	check(r1.round == "rhythm:a:b#1" and r2.round == "rhythm:a:b#2" and p.round == "rhythm:a:b", "each try has its own round id")
	check(float(r1.at) - 1000.0 >= float(AirRound.WINDOW_MS + AirRound.ANSWER_MS + AirRound.PEER_MS), "a try starts after the slower phone has failed the last")
	check(float(r2.at) - float(r1.at) == float(Together.RETRY_STEP_MS), "both phones derive the same instants")
	# a clean 18-20 kHz chirp in noise is still found by the alternated decimation
	var c: RefCounted = ChirpClock.new()
	var ref: PackedFloat32Array = c.sweep()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var w := PackedFloat32Array()
	w.resize(12000)
	for i in w.size():
		w[i] = rng.randfn(0.0, 0.05) + 0.2 * sin(TAU * 300.0 * float(i) / 48000.0)  # noise + loud music bass
	for i in ref.size():
		w[5000 + i] += ref[i] * 0.3
	var got: Dictionary = c.locate_samples(w)
	check(bool(got.ok) and absi(int(got.index) - 5000) <= 2, "found under loud low music (%s)" % str(got))
	quit(1 if failed else 0)
