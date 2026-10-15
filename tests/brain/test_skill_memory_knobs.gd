extends SceneTree

## N8 step 7 -- THE FOUR KNOBS THAT WENT INTO THE ENGINE, each with the gate
## the plan asked for:
##   5. prediction error  : Dw = eta * (target - s), so a taught skill stops moving
##   6. opponent readout  : w_plus fed by YES, w_minus by NO, s = clamp(s+ - s-, 0, 1)
##   1. time integration  : 8 x 4 ms per sample instead of 2 x 16 ms
##   7. APL               : one scalar inhibitory current in place of top-k + rate floor
##
## The toy pack (32 KC) runs every check; the real FlyWire pack (498 KC) runs
## the ones whose numbers were quoted from the Fold dumps.

const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const REAL_PACK := "res://packs/ffbrain-flywire-v2"  # The bundled v2 pack; B4 recalibrates its EPG weights and time constants
const C := 6
const T := 64
const GRAVITY_Y := -9.6

## The six motion channel units used by the memory floor map.
static func _motion_manifest() -> Array:
	var channels: Array = []
	for i in 6:
		channels.append({"unit": "m_s2" if i < 3 else "rad_s", "norm_hint": "robust_zscore"})
	return channels


var _failures := 0


func _initialize() -> void:
	_test_consts()
	_run_pack(TOY_PACK, "toy")
	if DirAccess.dir_exists_absolute(REAL_PACK):
		_run_pack(REAL_PACK, "real")
	else:
		print("SKIP real pack absent: ", REAL_PACK)
	quit(0 if _failures == 0 else 1)


func _test_consts() -> void:
	_check(is_equal_approx(FlySkillMemoryScript.ENCODE_DT_MS, 4.0), "knob 1: the twin steps in 4 ms slices")
	_check(FlySkillMemoryScript.FRAMES_PER_SAMPLE == 8, "knob 1: 8 frames per window sample (32 ms, as before)")
	_check(FlySkillMemoryScript.ENGINE == "ffbrain-mb/1", "the engine id is unchanged")
	_check(FlySkillMemoryScript.SKILL_RECORD_VERSION == "hexy/mb-skill/3",
		"the skill record format is versioned 3 (N8 step 10: quantised prototype)")
	_check(FlySkillMemoryScript.SKILL_RECORD_VERSIONS.has("hexy/mb-skill/2"),
		"and a format-2 record, opponent columns and all, still imports")


func _mb(pack: String) -> RefCounted:
	var mb: RefCounted = FlySkillMemoryScript.new()
	_check(mb.load_pack(pack), "pack loads (%s)" % mb.load_error)
	mb.configure(C, T, 8)
	mb.set_sd_floors(FlySkillMemoryScript.sd_floor_from_manifest(_motion_manifest()))
	return mb


## Phone at rest: gravity on y, jitter everywhere.
func _still(rng: RandomNumberGenerator, jitter := 0.08) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(C * T)
	for t in T:
		v[0 * T + t] = rng.randfn(0.0, jitter)
		v[1 * T + t] = GRAVITY_Y + rng.randfn(0.0, jitter)
		v[2 * T + t] = rng.randfn(0.0, jitter)
		for g in 3:
			v[(3 + g) * T + t] = rng.randfn(0.0, jitter * 0.4)
	return v


## A side-to-side wave. `speed` warps it in time, `amp` in amplitude.
func _wave(rng: RandomNumberGenerator, speed := 1.0, amp := 1.0) -> PackedFloat32Array:
	var v := _still(rng)
	for t in T:
		var ph: float = float(t) / float(T) * TAU * 1.5 * speed
		v[0 * T + t] += 3.0 * amp * sin(ph)
		v[2 * T + t] += 1.0 * amp * cos(ph)
		v[5 * T + t] += 1.2 * amp * sin(ph)
	return v


## A slow drift: a long ramp, no ripple. Neither still nor the skill.
func _drift(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var v := _still(rng)
	for t in T:
		var x: float = float(t) / float(T)
		v[0 * T + t] += 2.0 * x
		v[1 * T + t] += 1.5 * x
		v[4 * T + t] += 0.8 * x
	return v


func _run_pack(pack: String, label: String) -> void:
	_knob5(pack, label)
	_knob6(pack, label)
	_knob1(pack, label)
	_knob7(pack, label)


## KNOB 5. The step is eta * (target - s): recognition arrives inside four YES
## and a seventh YES barely moves the score, because the error is nearly zero.
func _knob5(pack: String, label: String) -> void:
	var mb: RefCounted = _mb(pack)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var first_rec: int = -1
	var probe: PackedFloat32Array = _wave(rng)
	var scores: PackedFloat32Array = PackedFloat32Array()
	for i in range(7):
		mb.teach("wave", _wave(rng), "yes")
		var s: float = float(mb.score("wave", probe)["s"])
		scores.append(s)
		if first_rec < 0 and s >= mb.recognize_at:
			first_rec = i + 1
	var seventh: float = absf(scores[6] - scores[5])
	print("[%s] knob5 s after each YES: %.2f %.2f %.2f %.2f %.2f %.2f %.2f" % [label,
		scores[0], scores[1], scores[2], scores[3], scores[4], scores[5], scores[6]])
	_check(first_rec > 0 and first_rec <= 4,
		"[%s] knob5: a wave is recognized within 4 YES (took %d)" % [label, first_rec])
	_check(seventh < 0.05,
		"[%s] knob5: a 7th YES moves s by less than 0.05 (%.3f)" % [label, seventh])
	_check(mb.teach("wave", _wave(rng), "yes")["dan"] < mb.eta,
		"[%s] knob5: the step on a known skill is smaller than eta" % label)
	var fresh: RefCounted = _mb(pack)
	_check(is_equal_approx(float(fresh.teach("wave", _wave(rng), "yes")["dan"]), fresh.eta),
		"[%s] knob5: the FIRST step on an unknown skill is a full eta" % label)


## KNOB 6. Two columns. A drift window that sat between the thresholds falls
## under 0.1 after two NO, while the wave it was confused with stays recognized.
func _knob6(pack: String, label: String) -> void:
	var mb: RefCounted = _mb(pack)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for _i in range(4):
		mb.teach("wave", _wave(rng), "yes")
	var before: Dictionary = mb.score("wave", _drift(rng))
	_check(before.has("s_plus") and before.has("s_minus") and before.has("raw"),
		"[%s] knob6: score() exposes s_plus / s_minus / raw" % label)
	_check(float(before["s"]) >= 0.0 and float(before["s"]) <= 1.0,
		"[%s] knob6: the public s stays in [0,1] (%.2f)" % [label, float(before["s"])])
	mb.teach("wave", _drift(rng), "no")
	mb.teach("wave", _drift(rng), "no")
	var after: Dictionary = mb.score("wave", _drift(rng))
	var wave_after: Dictionary = mb.score("wave", _wave(rng))
	print("[%s] knob6 drift s %.2f -> %.2f (s+=%.2f s-=%.2f) | wave s=%.2f %s" % [label,
		float(before["s"]), float(after["s"]), float(after["s_plus"]), float(after["s_minus"]),
		float(wave_after["s"]), wave_after["verdict"]])
	_check(float(after["s"]) <= 0.1 and String(after["verdict"]) == "background",
		"[%s] knob6: drift falls to background after two NO (%.2f)" % [label, float(after["s"])])
	_check(float(after["s_minus"]) > 0.0, "[%s] knob6: the avoid column carries the NO" % label)
	_check(String(wave_after["verdict"]) == "recognized",
		"[%s] knob6: the wave is still recognized after the NOs (%.2f)" % [label, float(wave_after["s"])])
	# a record made before the avoid column existed still imports
	var rec: Dictionary = mb.export_skill("wave")
	_check(rec.has("kc_index_minus"), "[%s] knob6: the export carries the avoid column" % label)
	var old_rec: Dictionary = rec.duplicate(true)
	old_rec["version"] = "hexy/mb-skill/1"
	old_rec.erase("format")
	old_rec.erase("kc_index_minus")
	old_rec.erase("kc_weight_minus")
	var pupil: RefCounted = _mb(pack)
	var imp: Dictionary = pupil.import_skill(old_rec)
	_check(bool(imp.get("ok", false)), "[%s] knob6: a format-1 record still imports (%s)" % [label, imp.get("error", "")])
	var p_drift: Dictionary = pupil.score("wave", _drift(rng))
	_check(float(p_drift["s_minus"]) == 0.0,
		"[%s] knob6: and lands with an empty avoid column" % label)
	var bad: Dictionary = rec.duplicate(true)
	bad["version"] = "hexy/mb-skill/9"
	_check(String(pupil.import_skill(bad).get("error", "")) == "version_unsupported",
		"[%s] knob6: an unknown record version is refused" % label)


## KNOB 1. Finer time steps: a wave played 1.4x faster or 0.7x slower is still
## the same skill, not merely "not background".
func _knob1(pack: String, label: String) -> void:
	var mb: RefCounted = _mb(pack)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for _i in range(4):
		mb.teach("wave", _wave(rng), "yes")
	var fast: Dictionary = mb.score("wave", _wave(rng, 1.4))
	var slow: Dictionary = mb.score("wave", _wave(rng, 0.7))
	print("[%s] knob1 wave x1.4 s=%.2f %s | x0.7 s=%.2f %s" % [label, float(fast["s"]),
		fast["verdict"], float(slow["s"]), slow["verdict"]])
	if mb.streaming:
		# only the streaming path plays a window sample by sample, which is what
		# knob 1 changed; the 32-KC toy falls back to the pooled single code.
		_check(String(fast["verdict"]) == "recognized",
			"[%s] knob1: a wave 1.4x faster is recognized (%.2f)" % [label, float(fast["s"])])
		_check(String(slow["verdict"]) == "recognized",
			"[%s] knob1: a wave 0.7x slower is recognized (%.2f)" % [label, float(slow["s"])])
	else:
		_check(float(fast["s"]) > 0.0 and float(slow["s"]) > 0.0,
			"[%s] knob1: the pooled path still answers on a speed-warped wave" % label)


## KNOB 7. One inhibitory scalar sets the sparsity: the bag stays in a narrow
## band across a decade of amplitude, and a still window still reads quiet.
func _knob7(pack: String, label: String) -> void:
	var mb: RefCounted = _mb(pack)
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	_check(FlySkillMemoryScript.USE_APL, "APL is the live sparsity rule (top-k is the fallback const)")
	var lo: int = 1 << 30
	var hi: int = 0
	var line: String = ""
	var quiet_at_floor: int = -1
	for step in range(10):
		var amp: float = 0.1 + 0.1 * float(step)
		var bag: Dictionary = mb._encode_bag(_wave(rng, 1.0, amp))
		line += "%d " % bag.size()
		if amp < 0.15:
			# 0.1 x a 3 m/s^2 wave is 0.3 m/s^2, under the accel sd floor: the
			# window is meant to read quiet, not merely sparse.
			quiet_at_floor = bag.size()
			continue
		lo = mini(lo, bag.size())
		hi = maxi(hi, bag.size())
	print("[%s] knob7 bag across gain 0.1..1.0: %s(gain 0.1 -> %d)" % [label, line, quiet_at_floor])
	if mb.kc_count() >= 128:
		_check(lo >= 8 and hi <= 26,
			"[%s] knob7: the bag stays in a narrow band (%d..%d over gain 0.2-1.0)" % [label, lo, hi])
	else:
		_check(lo >= 2 and hi <= 16,
			"[%s] knob7: the 32-KC toy stays sparse too (%d..%d)" % [label, lo, hi])
	if mb.kc_count() >= 128:
		_check(quiet_at_floor == 0, "[%s] knob7: under the sd floor the code is empty, not sparse" % label)
	else:
		# the 32-KC toy has no room for a code to empty out gracefully; it only
		# has to collapse well below the full-amplitude bag.
		_check(quiet_at_floor * 2 <= lo, "[%s] knob7: the toy's code collapses under the floor (%d vs %d)" % [label, quiet_at_floor, lo])
	var still: Dictionary = mb.score("wave", _still(rng))
	_check(String(still["verdict"]) == "background" and bool(still.get("quiet", false)),
		"[%s] knob7: a still window is still quiet, not merely sparse" % label)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
