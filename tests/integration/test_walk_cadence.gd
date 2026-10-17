extends "res://tests/integration/test_wiring_mesh.gd"
## (sf1) A WALK IS SEEN ON SCREEN. The view's frames feed the step detector, the
## 1 s ring tick reads it, and Share's rhythm asks Actions.together_cadence().
## One real ring under the app's own view code; a synthetic accelerometer
## through the seam's engine door (Input.set_accelerometer): 60 samples a
## second, a 1.8 Hz walk (108 steps a minute), 1.5 m/s^2 above gravity, 10 s.
## Before the fix only the 1 s tick sampled, every gap was over MAX_GAP_MS and
## no step was ever read: "no step cadence on this phone".
const HexyView = preload("res://scripts/integration/hexy_view.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const WALK_HZ: float = 1.8
const FRAME_MS: float = 1000.0 / 60.0
const SECONDS: int = 10

var view = null


func _walk(r: Object, seconds: int, on_frames: bool) -> void:
	var t0: int = clock.ticks_ms()
	var frames: int = int(float(seconds) * 60.0)
	var done_ms: int = 0
	var next_tick_ms: int = 1000
	for i in range(1, frames + 1):
		var at_ms: int = int(round(float(i) * FRAME_MS))
		clock.advance_ms(at_ms - done_ms)
		done_ms = at_ms
		var sec: float = float(at_ms) / 1000.0
		Input.set_accelerometer(Vector3(0, 0, 9.80665 + 1.5 * sin(2.0 * PI * WALK_HZ * sec)))
		if on_frames:
			view._process(0.016)
		if at_ms >= next_tick_ms:
			next_tick_ms += 1000
			view.step()


func run_case() -> void:
	MotionSeam.sample_source = Callable()
	MotionSeam.off_screen = false
	Input.set_accelerometer(Vector3.ZERO)
	var r = new_ring(0)
	r.senses.steps_days_path = dir.path_join("steps_days0.json")
	view = HexyView.new()
	view.ring = r
	view.model = ScreenModel.new()
	view.model.config = r.config
	view.model.ring = r
	# The old path alone: ticks at 1 Hz, no frame feed. No step is read.
	_walk(r, SECONDS, false)
	check(r.actions.together_cadence() == null and r.senses.step_instants_since(-1).is_empty(),
		"the 1 s tick alone reads no step (cadence %s)" % str(r.actions.together_cadence()))
	# The frames feed the detector.
	_walk(r, SECONDS, true)
	var spm: Variant = r.actions.together_cadence()
	check(spm != null and absf(float(spm) - 108.0) <= 6.0, "a 1.8 Hz walk at 60 samples a second: about 108 spm (%s)" % str(spm))
	var steps: int = r.senses.step_instants_since(-1).size()
	check(steps >= 14 and steps <= 22, "the stream holds the steps of the 10 s (%d)" % steps)
	var tick_spm: Variant = r.last_tick.get("steps", {}).get("cadence")
	check(tick_spm != null and absf(float(tick_spm) - 108.0) <= 6.0, "the 1 s tick reads the same cadence (%s)" % str(tick_spm))
	check(view._proof_spm > 0.0 and absf(view._proof_spm - 108.0) <= 6.0, "the proof line was said at the cadence (%s)" % str(view._proof_spm))
	# The ring's own polls never double a frame's instant.
	var before: int = steps
	var again: Variant = r.senses.telemetry_from_input().get("steps_per_min")
	check(r.senses.step_instants_since(-1).size() == before and again != null, "a poll between frames adds no sample and no step")
	# Off screen at the keep service's 1 Hz: the frames feed nothing; the stream is the earlier one.
	MotionSeam.off_screen = true
	view._process(0.016)
	clock.advance_ms(1000)
	view._process(0.016)
	check(r.senses.step_instants_since(-1).size() == before, "off screen the frame feed reads no step")
	MotionSeam.off_screen = false
	Input.set_accelerometer(Vector3.ZERO)
	view.free()
