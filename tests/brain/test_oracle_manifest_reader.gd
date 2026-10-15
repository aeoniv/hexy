extends SceneTree
## The live skill memory and oracle read the same channel manifest maps.
## A manifest-only cast must match the same cast with explicit maps. An empty
## map is the control: it must change the reading.

const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")

const T: int = 10
const OLD_SD_FLOOR_BY_UNIT: Dictionary = {"m_s2": 0.6, "rad_s": 0.2, "uT": 0.5, "hPa": 0.05,
	"indicator": 0.05, "normalized": 0.05, "frame_fraction": 0.02}

var failed: bool = false


func _initialize() -> void:
	var manifest: Array = [
		{"name": "accel", "norm_hint": "robust_zscore", "unit": "m_s2"},
		{"name": "gyro", "norm_hint": "robust_zscore", "unit": "rad_s"},
		{"name": "tilt_heading", "invariance": ["circular_sincos"], "unit": "rad"},
		{"name": "clock_phase", "invariance": ["circular_sincos"], "unit": "day_fraction"},
		{"name": "odd_unit", "norm_hint": "robust_zscore", "unit": "furlongs"},
		{"name": "plain", "norm_hint": "zscore", "unit": "m_s2"},
	]
	var want_sd: Dictionary = {0: 0.6, 1: 0.2}
	var want_circ: Dictionary = {2: 1.0, 3: TAU}
	var values: PackedFloat32Array = _values()
	var prev: PackedFloat32Array = _prev()

	# Nothing is wired and nothing needs to be: q6 holds the two maps.
	var sd: Dictionary = OracleSenseScript.sd_floor_from_manifest(manifest)
	var circ: Dictionary = OracleSenseScript.circular_map_from_manifest(manifest)
	check(not FileAccess.get_file_as_string("res://scripts/logic/q6/oracle_sense.gd").contains("manifest_reader"),
		"q6 has no manifest reader to be handed")
	check(_same(sd, want_sd), "sd_floor from the manifest = frozen table %s (got %s)" % [want_sd, sd])
	check(_same(circ, want_circ), "circular from the manifest = frozen rule %s (got %s)" % [want_circ, circ])
	check(_same(sd, FlySkillMemoryScript.sd_floor_from_manifest(manifest))
		and _same(circ, FlySkillMemoryScript.circular_map_from_manifest(manifest)),
		"the brain's FlySkillMemory answers what q6 answers")
	check(FlySkillMemoryScript.SD_FLOOR_BY_UNIT == OracleSenseScript.SD_FLOOR_BY_UNIT
		and OracleSenseScript.SD_FLOOR_BY_UNIT == OLD_SD_FLOOR_BY_UNIT,
		"the unit table is the one table, equal to the frozen one")

	var bare: Dictionary = OracleSenseScript.cast(
		{"length": T, "channels": manifest.size(), "sd_floor": {}, "circular": {}}, values, prev, {})
	var via_manifest: Dictionary = OracleSenseScript.cast({"length": T, "manifest": manifest}, values, prev, {})
	var frozen_path: Dictionary = OracleSenseScript.cast(
		{"length": T, "channels": manifest.size(), "sd_floor": want_sd, "circular": want_circ},
		values, prev, {})
	check(via_manifest == frozen_path, "manifest-only cast == cast with the frozen maps spelled out (%s)" % via_manifest)
	check(bare != via_manifest, "control: with the maps spelled empty the same window casts differently (%s vs %s)" % [bare, via_manifest])
	# Channel 0 sits 2.0 off its prev: DTW (euclidean) / T = sqrt(10 * 4) / 10
	# = 0.63, over 2 x the default floor 0.1 (moving) and under 2 x the m_s2
	# floor 0.6 (still).
	check((int(bare.moving) & 1) == 1 and (int(via_manifest.moving) & 1) == 0,
		"accel row: moving without a floor, still under the m_s2 floor")
	# Channels 2 and 3 are angles that sit close on the circle and far on the
	# line: only the circular map keeps them still.
	check((int(bare.moving) & 0b1100) == 0b1100 and (int(via_manifest.moving) & 0b1100) == 0,
		"circular rows: moving read linearly, still read on the circle")
	# A window that carries its own maps never reads the manifest for them.
	var own: Dictionary = OracleSenseScript.cast(
		{"length": T, "manifest": manifest, "sd_floor": {}, "circular": {}}, values, prev, {})
	check(own == bare, "a window with its own sd_floor/circular reads those, not the manifest")

	quit(1 if failed else 0)


## Six channels, channel-major. Channel 0 sits at 0 (prev at 2.0); channel 2
## is an angle near +pi whose prev sits near -pi (close on the circle, far on
## the line).
func _values() -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(6 * T)
	for t in T:
		v[0 * T + t] = 0.0
		v[1 * T + t] = 0.1 * float(t)
		v[2 * T + t] = 3.0
		v[3 * T + t] = 0.98
		v[4 * T + t] = 1.0
		v[5 * T + t] = -1.0
	return v


func _prev() -> PackedFloat32Array:
	var p := PackedFloat32Array()
	p.resize(6 * T)
	for t in T:
		p[0 * T + t] = 2.0
		p[1 * T + t] = 0.1 * float(t)
		p[2 * T + t] = -3.0
		p[3 * T + t] = 0.02
		p[4 * T + t] = 1.0
		p[5 * T + t] = -1.0
	return p


func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k) or not is_equal_approx(float(a[k]), float(b[k])):
			return false
	return true


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
