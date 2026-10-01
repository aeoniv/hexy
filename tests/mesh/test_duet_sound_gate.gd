extends SceneTree
## Actual ChirpClock arithmetic with simulated time and acquisition provenance.
## Trusted flags are simulated here; this is not physical sound validation.

const ClockScript := preload("res://scripts/logic/mesh/chirp_clock.gd")
const GateScript := preload("res://scripts/logic/mesh/duet_sound_gate.gd")

var _failures := 0
var _now := 1_000_000


func _init() -> void:
	_test_provenance()
	_test_expiry_and_recovery()
	_test_invalid_evidence()
	print("DONE failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _feed(clock: ChirpClock, real_source: bool) -> void:
	clock.clear()
	for i in range(61):
		var local := _now - 60_000 + i * 1000
		clock.observe(local, local + 500 + i % 3 - 1, real_source)


func _measurement() -> Dictionary:
	return {"latency_ms": 18.5, "skew_ms": -1.0, "measured_at_ms": _now}


func _test_provenance() -> void:
	var clock := ClockScript.new()
	var gate := GateScript.new(clock, func(): return _now)
	for i in range(61):
		var local := _now - 60_000 + i * 1000
		clock.observe(local, local + 500)
	gate.set_measurement(_measurement())
	_check(clock.stable(60.0, 2.0), "synthetic constants pass arithmetic")
	_check(not gate.open() and gate.why().contains("provenance"), "synthetic constants cannot open sound")
	_feed(clock, true)
	_check(gate.open(), "real-source minute within 2 ms opens")
	var snapshot: Array = clock.observations()
	snapshot[0]["real_source"] = false
	_check(gate.open(), "observation accessor cannot mutate clock")
	clock.observe(_now + 1000, _now + 1500)
	_now += 1000
	_check(not gate.open(), "one synthetic point closes a mixed window")
	_feed(clock, true)
	_check(gate.open(), "fresh real evidence recovers")
	clock.clear()
	_check(not gate.open(), "clear revokes clock evidence")
	clock.note(_now + 500, _now)
	_check(not gate.open(), "one-way notes do not establish stability")


func _test_expiry_and_recovery() -> void:
	var clock := ClockScript.new()
	_feed(clock, true)
	var gate := GateScript.new(clock, func(): return _now)
	var transitions: Array[bool] = []
	gate.changed.connect(func(value: bool): transitions.append(value))
	var measurement := _measurement()
	gate.set_measurement(measurement)
	measurement["latency_ms"] = -1
	_check(gate.open(), "caller mutation does not alter stored measurement")
	gate.refresh()
	gate.why()
	_check(transitions == [true], "unchanged queries do not emit")
	_now += 120_000
	_feed(clock, true)
	_check(gate.open(), "measurement exactly 120 seconds old remains valid")
	_now += 1
	_feed(clock, true)
	_check(not gate.open() and gate.why().contains("Output measurement is older"), "stale latency closes with fresh clock")
	_check(transitions == [true, false], "expiry emits one close")
	gate.set_measurement(_measurement())
	_check(gate.open() and transitions == [true, false, true], "new measurement reopens")
	_now += 120_001
	gate.set_measurement(_measurement())
	_check(not gate.open() and gate.why().contains("clock observations are older"), "fresh latency cannot revive stale clock")
	_feed(clock, true)
	gate.refresh()
	_check(gate.open() and transitions == [true, false, true, false, true], "fresh clock recovers and emits")


func _test_invalid_evidence() -> void:
	var clock := ClockScript.new()
	_feed(clock, true)
	var gate := GateScript.new(clock, func(): return _now)
	_check(not gate.open(), "missing measurement closes")
	for bad in [
		{"latency_ms": 10, "measured_at_ms": _now},
		{"latency_ms": "10", "skew_ms": 0, "measured_at_ms": _now},
		{"latency_ms": -1, "skew_ms": 0, "measured_at_ms": _now},
		{"latency_ms": 10, "skew_ms": NAN, "measured_at_ms": _now},
		{"latency_ms": INF, "skew_ms": 0, "measured_at_ms": _now},
		{"latency_ms": 10, "skew_ms": 0, "measured_at_ms": _now + 1},
	]:
		gate.set_measurement(bad)
		_check(not gate.open(), "invalid or future output measurement closes")
	gate.set_measurement(_measurement())
	clock.observe(_now + 1000, _now + 1510, true)
	_now += 1000
	_check(not gate.open(), "unstable real offsets close")
	_feed(clock, true)
	clock.observe(_now + 1000, _now + 1500, true)
	_check(not gate.open(), "future real-source observation closes")
	_feed(clock, true)
	clock.observe(_now, _now + 500, true)
	_check(not gate.open(), "duplicate observation time closes")
	var unwired := GateScript.new()
	unwired.set_measurement(_measurement())
	_check(not unwired.open(), "missing ChirpClock closes")
