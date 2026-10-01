extends SceneTree

## N8 step 7, knob 3 -- MODULATOR GAIN. `teach()` takes an optional
## `reward_gain` that scales eta for one call only, clamped to [0.25, 2.0]
## (`FlySkillMemory.teach`, `scripts/brain/fly_skill_memory.gd`). The mapping
## from the living brain's `dan_drive()` to that gain is
## `FlyConnectome.reward_gain_for_dan` (pure, static): `gain = clamp(1.0 + dan, 0.25, 2.0)`,
## so rest (`dan == 0.0`) is exactly 1.0, the unscaled step a lesson already used.
##
## This proves two things, both from `skill_lesson.gd`'s side of the fence
## (which this task may not edit -- the lesson-side hook that reads
## `dan_drive()` at teach time is a one-line follow-up, documented in the plan):
##   a. under reward_gain 1.5 the toy wave is recognized in FEWER "yes" than
##      under 1.0 (a bigger step per teach, same shape).
##   b. gain never changes the verdict thresholds themselves -- `recognize_at`
##      / `reject_at` are read straight off the instance either way, and an
##      untaught skill still reads "unsure" regardless of what gain a caller
##      might pass.

const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")
const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const C := 2
const T := 32

var _failures := 0


func _initialize() -> void:
	_test_pure_mapping()
	_test_fewer_yes_under_higher_gain()
	_test_thresholds_unchanged()
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


func _window(rng: RandomNumberGenerator, noise: float) -> PackedFloat32Array:
	var v: PackedFloat32Array = PackedFloat32Array()
	v.resize(C * T)
	for t in range(T):
		var x: float = float(t) / float(T - 1)
		var a: float = sin(x * TAU)
		var b: float = cos(x * TAU) * 0.5
		v[t] = a + rng.randfn(0.0, noise)
		v[T + t] = b + rng.randfn(0.0, noise)
	return v


func _new_mb() -> FlySkillMemoryScript:
	var mb: FlySkillMemoryScript = FlySkillMemoryScript.new()
	mb.load_pack(TOY_PACK)
	mb.configure(C, T, 8)
	# A smaller eta than the shipped 0.7 so recognition takes more than one
	# YES either way -- that is what makes "fewer YES under a bigger gain"
	# an observable difference rather than both landing on the first try.
	mb.eta = 0.15
	return mb


func _teach_until_recognized(mb: FlySkillMemoryScript, rng: RandomNumberGenerator, gain: float, cap: int) -> int:
	var count: int = 0
	for _i in range(cap):
		var w: PackedFloat32Array = _window(rng, 0.05)
		mb.teach("wave", w, "yes", gain)
		count += 1
		var s: Dictionary = mb.score("wave", _window(rng, 0.02))
		if String(s.get("verdict", "")) == "recognized":
			return count
	return cap + 1  # never recognized within the cap


func _test_pure_mapping() -> void:
	_check(is_equal_approx(FlyConnectomeScript.reward_gain_for_dan(0.0), 1.0), "knob 3: rest (dan=0) maps to gain 1.0")
	_check(is_equal_approx(FlyConnectomeScript.reward_gain_for_dan(1.0), 2.0), "knob 3: dan=+1 maps to gain 2.0")
	_check(is_equal_approx(FlyConnectomeScript.reward_gain_for_dan(-1.0), 0.25), "knob 3: dan=-1 clamps to gain 0.25")
	_check(is_equal_approx(FlyConnectomeScript.reward_gain_for_dan(5.0), 2.0), "knob 3: a runaway drive still clamps to 2.0")
	_check(is_equal_approx(FlyConnectomeScript.reward_gain_for_dan(-5.0), 0.25), "knob 3: a runaway negative drive still clamps to 0.25")


func _test_fewer_yes_under_higher_gain() -> void:
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 1001
	var mb_a: FlySkillMemoryScript = _new_mb()
	var yes_a: int = _teach_until_recognized(mb_a, rng_a, 1.0, 12)

	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 1001
	var mb_b: FlySkillMemoryScript = _new_mb()
	var yes_b: int = _teach_until_recognized(mb_b, rng_b, 1.5, 12)

	_check(yes_a <= 12, "knob 3: gain 1.0 reaches recognized within the cap (got %d)" % yes_a)
	_check(yes_b <= 12, "knob 3: gain 1.5 reaches recognized within the cap (got %d)" % yes_b)
	_check(yes_b < yes_a, "knob 3: reward_gain 1.5 recognizes the toy wave in fewer YES than 1.0 (1.5 -> %d, 1.0 -> %d)" % [yes_b, yes_a])


func _test_thresholds_unchanged() -> void:
	var mb: FlySkillMemoryScript = _new_mb()
	var recognize_before: float = mb.recognize_at
	var reject_before: float = mb.reject_at
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	# An untaught skill must read "unsure" no matter what gain a caller passes
	# to score() -- score() does not even take a gain, but the thresholds it
	# reads must be identical before and after some other skill was taught
	# with a boosted gain.
	var s_before: Dictionary = mb.score("untaught", _window(rng, 0.02))
	mb.teach("wave", _window(rng, 0.05), "yes", 2.0)
	mb.teach("wave", _window(rng, 0.05), "yes", 2.0)
	var s_after: Dictionary = mb.score("untaught", _window(rng, 0.02))
	_check(String(s_before.get("verdict", "")) == "unsure", "knob 3: untaught skill reads unsure before any teach elsewhere")
	_check(String(s_after.get("verdict", "")) == "unsure", "knob 3: untaught skill still reads unsure after a differently-gained teach on another skill")
	_check(is_equal_approx(mb.recognize_at, recognize_before), "knob 3: recognize_at is untouched by reward_gain")
	_check(is_equal_approx(mb.reject_at, reject_before), "knob 3: reject_at is untouched by reward_gain")
