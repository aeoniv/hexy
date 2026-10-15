extends SceneTree

## Fold motion gate, 2026-09-22: on real accel+gyro the mushroom body scored a
## STILL window above every wave. Per-window z-scoring had blown a resting
## sensor's jitter up to unit variance. Rows declared `robust_zscore` now carry
## a physical sd floor per unit: a still window drives almost nothing, a wave
## drives a code. Amplitude is identity for motion.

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
	_test_floor_map()
	_run_pack(TOY_PACK, "toy")
	if DirAccess.dir_exists_absolute(REAL_PACK):
		_run_pack(REAL_PACK, "real")
	else:
		print("SKIP real pack absent: ", REAL_PACK)
	quit(0 if _failures == 0 else 1)


func _test_floor_map() -> void:
	var map: Dictionary = FlySkillMemoryScript.sd_floor_from_manifest(_motion_manifest())
	_check(map.size() == 6, "all six motion rows get a floor (%d)" % map.size())
	_check(float(map.get(0, 0.0)) > float(map.get(3, 0.0)), "accel floor is above gyro floor")
	var none: Dictionary = FlySkillMemoryScript.sd_floor_from_manifest(
		[{"channel_id": "x", "unit": "m_s2", "norm_hint": "zscore"}])
	_check(none.is_empty(), "a plain zscore row keeps per-window scaling")


## Phone at rest on a table: gravity on y, jitter everywhere.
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


## A side-to-side wave: ~3 m/s^2 ripple on x, gyro z swings, gravity stays.
func _wave(rng: RandomNumberGenerator, speed := 1.0) -> PackedFloat32Array:
	var v := _still(rng)
	for t in T:
		var ph: float = float(t) / float(T) * TAU * 1.5 * speed
		v[0 * T + t] += 3.0 * sin(ph)
		v[2 * T + t] += 1.0 * cos(ph)
		v[5 * T + t] += 1.2 * sin(ph)
	return v


func _run_pack(pack: String, label: String) -> void:
	var mb: RefCounted = FlySkillMemoryScript.new()
	_check(mb.load_pack(pack), "[%s] pack loads (%s)" % [label, mb.load_error])
	mb.configure(C, T, 8)
	mb.set_sd_floors(FlySkillMemoryScript.sd_floor_from_manifest(_motion_manifest()))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# knob 5: three YES is now past the point where the step has flattened.
	for i in 3:
		mb.teach("wave", _wave(rng), "yes")
	var wave_s: float = float(mb.score("wave", _wave(rng))["s"])
	var still: Dictionary = mb.score("wave", _still(rng))
	var still_s: float = float(still["s"])
	print("[%s] wave s=%.2f  still s=%.2f verdict=%s matched=%d" % [label, wave_s, still_s,
		still["verdict"], int(still["matched"])])
	_check(wave_s >= mb.recognize_at, "[%s] a fresh wave scores as the skill (s=%.2f)" % [label, wave_s])
	_check(still_s <= mb.reject_at, "[%s] a still window with no NO yet is background (s=%.2f)" % [label, still_s])
	_check(String(still["verdict"]) == "background" and bool(still.get("quiet", false)),
		"[%s] a quiet window is background, flagged quiet" % label)
	_check(wave_s - still_s >= 0.4, "[%s] wave/still margin >= 0.4 (%.2f)" % [label, wave_s - still_s])
	var explain: Dictionary = mb.explain("wave", _still(rng))
	_check(int((explain.get("hit", []) as Array).size()) <= int((explain.get("miss", []) as Array).size()),
		"[%s] a still window hits fewer wave cells than it misses" % label)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
