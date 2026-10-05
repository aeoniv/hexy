extends MainLoop

## ONE FLY BRAIN, STEPPED ONCE, READ BY EVERYONE.
##
## Proves the wiring rather than the neuroscience: that feeding the Character a
## sensory sample moves the one central complex the glass reads, that a startle
## reaches the neuromodulators, that every key of state() is really there, and
## that the glass no longer names a member that does not exist.

const CharacterScript := preload("res://scripts/logic/brain/character.gd")

const STATE_KEYS: Array[String] = [
	"heading_rad", "dominant_trigram", "target_alignment", "coherence",
	"startle", "curl", "is_startled", "pdf", "phase", "solar_hour",
	"habit_bias", "kc_active", "kc_count",
]

## The old bad names hud3.gd used to reach for on subsystems that never had them.
const BANNED_MEMBERS: Array[String] = [
	"simulated_hour", "get_phase_name", "get_active_kc_indices",
	"predict_habit_hexagram", "in_escape_mode",
]

var passes := 0
var failures := 0


func check(condition: bool, msg: String) -> void:
	if condition:
		passes += 1
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)


func _process(_delta: float) -> bool:
	print("HEXY_TEST: Running Fly Brain Wiring Suite...")
	_test_radar()
	_test_heading_integrates()
	_test_startle_reaches_the_needs()
	_test_circadian_phase()
	_test_state_is_complete()
	# PORT SPLIT (s1 brain): _test_glass_names_nothing_that_does_not_exist (6
	# checks) reads scripts/glass/hud3.gd, a UI file of the screen step; it is the
	# deferred part tests/test_fly_brain_wiring_ui.gd in the ledger.
	_test_oracle_cast_not_antenna_odour()

	print("\n=== FLY BRAIN WIRING RESULTS ===")
	print("Passed: %d, Failed: %d" % [passes, failures])
	if failures == 0:
		print("=== ALL PASS === (One Brain, One Step, One Reader)")
	return true


func _senses() -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(16)
	v.fill(0.5)
	return v


func _test_heading_integrates() -> void:
	print("\n• Testing that feed_senses turns the one central complex...")
	var ch: RefCounted = CharacterScript.new()
	check(ch.fly_brain != null, "Character owns exactly one FlyBrain")
	check(ch.mushroom_body != null, "mushroom_body accessor sees the brain's mushroom body")
	check(ch.giant_fiber != null, "giant_fiber accessor sees the brain's giant fiber")
	check(ch.circadian_clock != null, "circadian_clock accessor sees the brain's clock")

	var start_h: float = float(ch.get_fly_state()["heading_rad"])
	var travelled := 0.0
	var prev := start_h
	for i in range(300):
		ch.feed_senses({
			"accel": Vector3(0.0, -9.8, 0.0),
			"gyro_yaw_rate": 1.0,
			"senses": _senses(),
		}, 1.0 / 60.0)
		var now_h: float = float(ch.get_fly_state()["heading_rad"])
		travelled += absf(fposmod(now_h - prev + PI, TAU) - PI)
		prev = now_h
	check(travelled > 0.5, "300 samples of 1.0 rad/s yaw moved the heading (%.3f rad travelled)" % travelled)
	check(int(ch.get_fly_state()["kc_count"]) == 16, "Mushroom body projected the 16 senses into 16 Kenyon cells")


func _test_startle_reaches_the_needs() -> void:
	print("\n• Testing that a freefall sample startles the brain and the needs...")
	var ch: RefCounted = CharacterScript.new()
	var before_oa: Variant = ch.get_fullness(ch.LINE_BREATH)
	ch.feed_senses({"accel": Vector3.ZERO}, 1.0 / 60.0)
	var st: Dictionary = ch.get_fly_state()
	check(is_equal_approx(float(st["startle"]), 1.0), "Freefall drives startle to 1.0 (got %.2f)" % float(st["startle"]))
	check(bool(st["is_startled"]), "Brain reports is_startled after freefall")
	check(is_equal_approx(float(st["curl"]), 1.0), "Curl factor follows the startle")
	var after_oa: Variant = ch.get_fullness(ch.LINE_BREATH)
	check(before_oa == null and after_oa == null, "sketch has no arousal population: level stays absent")
	check(not st.has("octopamine"), "no fabricated chemical level in sketch state")


func _test_circadian_phase() -> void:
	print("\n• Testing that the solar hour reaches the clock...")
	var ch: RefCounted = CharacterScript.new()
	ch.feed_senses({"solar_hour": 6.5, "senses": _senses()}, 1.0 / 60.0)
	var st: Dictionary = ch.get_fly_state()
	check(is_equal_approx(float(st["solar_hour"]), 6.5), "solar_hour 6.5 reached the clock (got %.2f)" % float(st["solar_hour"]))
	var phase: String = String(st["phase"])
	check(phase.contains("Dawn") or phase.contains("Morning"),
		"06:30 reads as a dawn/morning phase (got '%s')" % phase)
	check(float(st["pdf"]) > 0.5, "PDF is elevated at the morning peak (got %.2f)" % float(st["pdf"]))


func _test_state_is_complete() -> void:
	print("\n• Testing that every state() key is present and non-null...")
	var ch: RefCounted = CharacterScript.new()
	ch.feed_senses({"senses": _senses()}, 1.0 / 60.0)
	var st: Dictionary = ch.get_fly_state()
	for key in STATE_KEYS:
		check(st.has(key) and st[key] != null, "state() carries a non-null '%s'" % key)
	check((st["habit_bias"] as Array).size() == 6, "habit_bias is a 6-element vector")
	check(String(st["dominant_trigram"]).length() > 0, "dominant_trigram is a readable name")


## Finding 4 (opus review 2026-09-24): an oracle cast (app.gd _on_oracle_cast,
## organ "antenna" door "oracle") is derived output, not a sensed measurement
## -- HEXY.md:102 says the oracle READS a sensed window. Routed through
## unfiltered it would pin the ring to wedge 0 (inject_stimulus([bits,0,...],
## 0.35)) as though something had been smelled. Proves the sketch path (via
## Character.route_sense -> FlyBrain.route_sense, the same router the native
## connectome tier delegates to) drops it: SLOT_ANTENNA and the ring stay put.
func _test_oracle_cast_not_antenna_odour() -> void:
	print("\n• Testing that an oracle cast never reaches FlyBrain as antenna odour...")
	var ch: RefCounted = CharacterScript.new()
	ch.feed_senses({"senses": _senses()}, 1.0 / 60.0)  # settle once so _pending exists
	var before_heading: float = float(ch.fly_brain.central_complex.heading_angle())
	var before_pending: PackedFloat32Array = ch.fly_brain._pending.duplicate()

	var meta: Dictionary = {"bits": 999, "derived": true}
	var msg: Dictionary = {"kind": "sense", "organ": "antenna", "door": "oracle",
		"t_ns": 0, "value": 999, "meta": meta}
	var route: String = String(ch.route_sense(msg))
	check(route == "", "a derived oracle antenna message routes nowhere")
	check(ch.fly_brain._pending == before_pending, "SLOT_ANTENNA is untouched by the cast")
	check(is_equal_approx(float(ch.fly_brain.central_complex.heading_angle()), before_heading),
		"the ring is not pinned to wedge 0 by the cast")

	## Same message but without the door/meta tag would have gone through --
	## confirms the guard is what is stopping it, not some other rejection.
	var untagged: Dictionary = {"kind": "sense", "organ": "antenna", "door": "wifi",
		"t_ns": 0, "value": 999, "meta": {}}
	var route2: String = String(ch.route_sense(untagged))
	check(route2 == "antenna", "an untagged antenna message still routes (guard is door/meta-specific)")


func _test_radar() -> void:
	var facade = load("res://scripts/logic/brain/brain.gd")
	check(facade.radar_of(null) == null and facade.new().step({"time_ms": 0}).radar == null, "absent brain has absent radar")
	check(facade.radar_of([0, 0, 0, 0, 0, 0, 0, 0]) == [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], "zero activity stays zero")
	check(facade.radar_of([2, 1, -1, 0, 0.5, 0, 0, 0]) == [1.0, 0.5, 0.0, 0.0, 0.25, 0.0, 0.0, 0.0], "both tiers use max-one-or-peak normalization")
	check(facade.radar_of([0.5, 0, 0, 0, 0, 0, 0, 0])[0] == 0.5, "weak activity is not inflated")
