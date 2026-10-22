extends SceneTree
## OWN TEST (gd6 fix, Fold build 694: every wave on the motion card rejected, "it was
## changing before the press" / "it did not settle or come back"): THE GESTURE TRY on the
## real ring and skill engine (toy pack), motion rows at 16 Hz from a synthetic phone:
##   tap+wave   the press shakes the phone (0.3 s), then a 1 s wave: accepted, the card's
##              words "peak <v> m/s² · <d> s", the window closed soon after the wave (no wait
##              for the try's 6 s)
##   big wave   4 s of shaking that never settles: accepted, trimmed to 3 s
##   nothing    a still phone: "no movement seen"
##   pure       the baseline is the median of the 1.5 s before the press without its last 0.3 s
##   watch      the three tries saved as "Wave": a later wave is recognised by the watcher
##              ("skill_seen motion Wave"), a still phone is not
const Ring = preload("res://scripts/integration/ring.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_gtry_receipts.json"

var failed: bool = false
var _iso: Array = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0
var _mode: String = "still"
var _from: int = 0


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_iso = Isolate.paths("gtry")
	for p in _iso + [RECEIPTS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(String(p)))
	_rng.seed = 7
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	_pure()
	var ring = Ring.new(RECEIPTS, Clock.fake(60_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	_t = 60_000_000
	ring.tick(_t)
	_tries(ring)
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _motion() -> Dictionary:
	var j: float = 0.08
	var accel: Vector3 = Vector3(_rng.randfn(0.0, j), -9.6 + _rng.randfn(0.0, j), _rng.randfn(0.0, j))
	var gyro: Vector3 = Vector3(_rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4))
	var s: float = float(_t - _from) / 1000.0
	match _mode:
		"tap":
			accel += Vector3(_rng.randfn(0.0, 1.2), _rng.randfn(0.0, 1.2), _rng.randfn(0.0, 1.2))
		"wave":
			var p: float = clampf(s, 0.0, 1.0)
			accel += Vector3(12.0 * sin(PI * p), 0.0, 0.0)
			gyro.z += 3.0 * sin(TAU * p)
		"shake":
			accel += Vector3(10.0 * sin(TAU * 1.5 * s) + 6.0, 0.0, 4.0 * cos(TAU * 1.5 * s))
			gyro.z += 2.0 * sin(TAU * 1.5 * s)
	return {"accel": accel, "gyro": gyro}


func _run(ring: Object, seconds: float, mode: String) -> void:
	_mode = mode
	_from = _t
	var end: int = _t + int(seconds * 1000.0)
	var next_tick: int = _t + 1000
	while _t < end:
		_t += 63
		Clock.the().advance_ms(63)
		ring.actions.live.poll(_t)
		if _t >= next_tick:
			ring.tick(_t)
			next_tick += 1000
	ring.tick(_t)


## The tries said since the last call, and the draft's tries.
func _last_try(ring: Object) -> Dictionary:
	var tries: Array = ring.actions.practice._draft.get("tries", [])
	return tries[-1] if not tries.is_empty() else {}


func _press(ring: Object) -> bool:
	ring.tick(_t)
	return bool(ring.act("learn_try", {}).get("ok", false))


func _pure() -> void:
	var ring: Array = []
	for k in range(40):
		var t: int = 1000 + k * 63
		var extra: float = 9.0 if t > 3000 - 300 else (0.3 if k % 2 == 0 else 0.1)  # the finger on the glass at the end
		ring.append({"row": {"t_ms": t, "motion": [0.0, -(PracticeScript.GRAVITY + extra), 0.0, 0.0, 0.0, 0.0]}, "level": 0.0})
	var b: Dictionary = PracticeScript.try_baseline(ring, 3000, "body")
	check(absf(float(b.base) - 0.2) < 0.11 and float(b.line) >= 1.5, "pure: the baseline is the room before the press, the touch's last 0.3 s left out (%s)" % str(b))


func _tries(ring: Object) -> void:
	_run(ring, 2.0, "still")
	check(bool(ring.act("learn_record_start", {"senses": ["body"], "auto": true, "input": "motion", "explicit": true}).ok), "the motion card's draft starts (explicit)")
	_run(ring, 2.0, "still")
	# 1: the tap shakes the phone, then the wave
	ProofScript.tail.clear()
	check(_press(ring), "Do it now arms a try")
	var pressed: int = _t
	_run(ring, 0.3, "tap")
	_run(ring, 0.5, "still")
	_run(ring, 1.0, "wave")
	var closed_at: int = -1
	for i in range(40):
		_run(ring, 0.1, "still")
		if int(ring.actions.practice._draft.get("armed_until", -1)) < 0:
			closed_at = _t
			break
	var tr: Dictionary = _last_try(ring)
	check(bool(tr.get("ok", false)) and int(tr.get("n", 0)) == 1, "tap shake + wave: accepted %s" % str(tr))
	check(closed_at > 0 and closed_at - pressed < 3500, "the window closed %d ms after the press (not the try's 6 s)" % (closed_at - pressed))
	var words: String = Sense.try_words(tr)
	check(words.begins_with("peak ") and words.contains("m/s²") and words.ends_with(" s"), "the card says '%s'" % words)
	check(float(tr.get("peak", 0.0)) >= 1.5 and int(tr.get("dur_ms", 0)) >= 200 and int(tr.get("dur_ms", 0)) <= 3000, "peak and duration (%s, %d ms)" % [str(tr.get("peak")), int(tr.get("dur_ms", 0))])
	_run(ring, 1.5, "still")
	# 2: a big wave that never settles inside the window
	check(_press(ring), "a second try")
	_run(ring, 0.8, "still")
	_run(ring, 4.0, "shake")
	_run(ring, 0.5, "still")
	tr = _last_try(ring)
	check(bool(tr.get("ok", false)) and int(tr.get("n", 0)) == 2 and int(tr.get("dur_ms", 0)) <= PracticeScript.TRY_MAX_MS, "a big wave that does not settle: accepted, trimmed %s" % str(tr))
	_run(ring, 2.0, "still")
	# 3: nothing
	check(_press(ring), "a third try")
	_run(ring, 7.0, "still")
	tr = _last_try(ring)
	check(not bool(tr.get("ok", true)) and String(tr.get("why", "")) == "no movement seen", "a still phone: 'no movement seen' %s" % str(tr))
	check(not ring.actions.practice._draft.tries.any(func(x): return String(x.get("why", "")) == "it was changing before the press"), "never 'changing before the press' on motion")
	# 4: one more wave right after the press
	check(_press(ring), "a fourth try")
	_run(ring, 0.75, "still")
	_run(ring, 1.0, "wave")
	_run(ring, 1.5, "still")
	tr = _last_try(ring)
	check(bool(tr.get("ok", false)), "a wave: accepted %s" % str(tr))
	check((ring.actions.practice._draft.examples as Array).size() == 3, "three examples caught")
	var said: Array = ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: rule_try motion"))
	check(said.size() >= 4, "each try said as rule_try %s" % str(said.slice(0, 2)))
	var saved: Dictionary = ring.act("learn_record_save", {"name": "Wave"})
	check(bool(saved.ok), "saved as Wave (%s)" % String(saved.reason))
	var bound: Dictionary = ring.act("skill_bind", {"name": "Wave", "then": "rhythm"})
	check(bool(bound.ok), "Wave → rhythm (%s)" % String(bound.reason))
	ProofScript.tail.clear()
	_run(ring, 3.0, "still")
	check(ProofScript.tail.has("hexy proof: watch_set Wave:body"), "(tg2) the watch set is said: 'watch_set Wave:body' %s" % str(ProofScript.tail.filter(func(l): return String(l).contains("watch_"))))
	# the watcher recognises later waves from these examples
	var hits: int = 0
	for k in range(3):
		ProofScript.tail.clear()
		_run(ring, 1.0, "wave")
		_run(ring, 5.5, "still")
		if not ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: skill_seen motion Wave")).is_empty():
			hits += 1
	check(hits >= 2, "the watcher recognises later waves (%d of 3)" % hits)
	ProofScript.tail.clear()
	_run(ring, 6.0, "still")
	check(ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: skill_seen")).is_empty(), "a still phone is not recognised")
