extends SceneTree

## N8 step 7, knob 4 -- PLASTICITY BEYOND THE COLUMN. No FFB2 KC->MBON
## primitive exists on the connectome, so `step_plastic(skill_id, code, sign)`
## keeps a minimal per-skill delta dict instead (`scripts/brain/fly_skill_memory.gd`),
## additive, hash-gated on `pack_hash`, exported under key "plastic" only when
## non-empty. The CSR pack itself is never written -- that stays a non-goal.
##
## Gate: the toy AND real packs still learn wave/tap with the column frozen --
## `w_plus` / `w_minus` are untouched by `step_plastic`, only the plastic
## deltas move.

const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const REAL_PACK := "res://packs/ffbrain-flywire-v2"  # The bundled v2 pack; B4 recalibrates its EPG weights and time constants
const C := 2
const T := 32

var _failures := 0


func _initialize() -> void:
	_run_pack(TOY_PACK, "toy")
	if DirAccess.dir_exists_absolute(REAL_PACK):
		_run_pack(REAL_PACK, "real")
	else:
		print("SKIP real pack absent: ", REAL_PACK)
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


func _window(shape: String, rng: RandomNumberGenerator, noise: float) -> PackedFloat32Array:
	var v: PackedFloat32Array = PackedFloat32Array()
	v.resize(C * T)
	for t in range(T):
		var x: float = float(t) / float(T - 1)
		var a: float = 0.0
		var b: float = 0.0
		match shape:
			"wave":
				a = sin(x * TAU)
				b = cos(x * TAU) * 0.5
			"tap":
				a = 1.0 if (t > 10 and t < 14) else 0.0
				b = -1.0 if (t > 20 and t < 24) else 0.0
		v[t] = a + rng.randfn(0.0, noise)
		v[T + t] = b + rng.randfn(0.0, noise)
	return v


func _column_sum(a: PackedFloat32Array) -> float:
	var s: float = 0.0
	for x in a:
		s += x
	return s


func _run_pack(pack_dir: String, label: String) -> void:
	var mb: FlySkillMemoryScript = FlySkillMemoryScript.new()
	var ok: bool = mb.load_pack(pack_dir)
	_check(ok, "%s: pack loads" % label)
	if not ok:
		return
	mb.configure(C, T, 8)
	_check(mb.ready(), "%s: mb is ready after configure" % label)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7

	# Teach wave and tap normally first -- the column (w_plus/w_minus) is what
	# recognition rides on, and step_plastic must leave that untouched.
	for _i in range(4):
		mb.teach("wave", _window("wave", rng, 0.05), "yes")
	for _i in range(4):
		mb.teach("tap", _window("tap", rng, 0.05), "yes")

	var wave_sk: Dictionary = mb._skills["wave"]
	var tap_sk: Dictionary = mb._skills["tap"]
	var w_plus_before: PackedFloat32Array = (wave_sk["w_plus"] as PackedFloat32Array).duplicate()
	var w_minus_before: PackedFloat32Array = (wave_sk["w_minus"] as PackedFloat32Array).duplicate()
	var tap_plus_before: PackedFloat32Array = (tap_sk["w_plus"] as PackedFloat32Array).duplicate()

	var wave_probe: PackedFloat32Array = _window("wave", rng, 0.02)
	var tap_probe: PackedFloat32Array = _window("tap", rng, 0.02)
	var wave_score_before: Dictionary = mb.score("wave", wave_probe)
	var tap_score_before: Dictionary = mb.score("tap", tap_probe)
	_check(String(wave_score_before.get("verdict", "")) == "recognized", "%s: wave recognized before step_plastic" % label)
	_check(String(tap_score_before.get("verdict", "")) == "recognized", "%s: tap recognized before step_plastic" % label)

	# Now call step_plastic a few times on wave's own active code.
	var code: PackedInt32Array = wave_score_before.get("code", PackedInt32Array())
	_check(not code.is_empty(), "%s: wave's code is non-empty" % label)
	for _i in range(3):
		mb.step_plastic("wave", code, 1.0)
	mb.step_plastic("tap", tap_score_before.get("code", PackedInt32Array()), -1.0)

	var wave_sk_after: Dictionary = mb._skills["wave"]
	var tap_sk_after: Dictionary = mb._skills["tap"]

	_check(_column_sum(wave_sk_after["w_plus"]) == _column_sum(w_plus_before),
		"%s: step_plastic leaves wave's w_plus untouched" % label)
	_check(_column_sum(wave_sk_after["w_minus"]) == _column_sum(w_minus_before),
		"%s: step_plastic leaves wave's w_minus untouched" % label)
	_check(_column_sum(tap_sk_after["w_plus"]) == _column_sum(tap_plus_before),
		"%s: step_plastic leaves tap's w_plus untouched" % label)

	_check(wave_sk_after.has("plastic") and not (wave_sk_after["plastic"] as Dictionary).is_empty(),
		"%s: wave picked up a non-empty plastic delta dict" % label)
	_check(tap_sk_after.has("plastic") and not (tap_sk_after["plastic"] as Dictionary).is_empty(),
		"%s: tap picked up a non-empty plastic delta dict" % label)

	var wave_score_after: Dictionary = mb.score("wave", wave_probe)
	var tap_score_after: Dictionary = mb.score("tap", tap_probe)
	_check(String(wave_score_after.get("verdict", "")) == "recognized",
		"%s: wave still recognized after step_plastic (column frozen)" % label)
	_check(String(tap_score_after.get("verdict", "")) == "recognized",
		"%s: tap still recognized after step_plastic (column frozen)" % label)
	_check(is_equal_approx(float(wave_score_after.get("s", -1.0)), float(wave_score_before.get("s", -2.0))),
		"%s: wave's s is bit-for-bit unmoved by step_plastic (score() never reads \"plastic\")" % label)

	# export_skill carries "plastic" only when non-empty, hash-gated.
	var rec: Dictionary = mb.export_skill("wave")
	_check(rec.has("plastic") and not (rec["plastic"] as Dictionary).is_empty(),
		"%s: export_skill includes a non-empty plastic dict" % label)
	# A skill nobody called step_plastic on exports with no "plastic" key at all.
	mb.teach("still", _window("wave", rng, 0.0), "no")
	var rec_no_plastic: Dictionary = mb.export_skill("still")
	_check(not rec_no_plastic.has("plastic"),
		"%s: export_skill omits \"plastic\" entirely for a skill with no step_plastic calls" % label)
