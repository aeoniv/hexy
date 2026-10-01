extends SceneTree
## THE MANIFEST READER HAND-IN (s1 brain). Not a frozen test: it proves the
## cut made when Q6 went pure.
##
## Frozen scripts/core/iching/oracle_sense.gd (cb18a61, lines ~29-33) computed,
## for a window carrying only a `manifest`,
##     sd_floor = window.get("sd_floor", FlySkillMemory.sd_floor_from_manifest(manifest))
##     circular = window.get("circular", FlySkillMemory.circular_map_from_manifest(manifest))
## Ported q6 asks `OracleSense.manifest_reader` instead; the shell
## (scripts/integration/hand_ins.gd, run when the ring is built) hands it the
## brain's FlySkillMemory. With that real reader, a manifest-only window must
## give exactly what the frozen code gave:
##   - the two maps equal the frozen tables (SD_FLOOR_BY_UNIT: m_s2 0.6,
##     rad_s 0.2; robust_zscore with an unknown unit -> no floor; circular_sincos
##     with unit "rad" -> 1.0, any other unit -> TAU), and
##   - cast() on the manifest-only window equals cast() on the same window with
##     those maps spelled out explicitly (the frozen code path).
## A control shows that with no reader the manifest-only window casts
## differently, so the equalities above are not vacuous.

const Ring = preload("res://scripts/integration/ring.gd")
const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")

const T: int = 10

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

	# Control: nothing handed in yet -> the q6 default, {} for both maps.
	OracleSenseScript.manifest_reader = null
	var bare_sd: Dictionary = OracleSenseScript._from_manifest("sd_floor_from_manifest", manifest)
	var bare_circ: Dictionary = OracleSenseScript._from_manifest("circular_map_from_manifest", manifest)
	check(bare_sd.is_empty() and bare_circ.is_empty(), "control: no reader -> {} for sd_floor and circular")
	var values: PackedFloat32Array = _values()
	var prev: PackedFloat32Array = _prev()
	var bare: Dictionary = OracleSenseScript.cast({"length": T, "manifest": manifest}, values, prev, {})

	# The shell wires the reader when the ring is built.
	var _ring = Ring.new()
	check(OracleSenseScript.manifest_reader == FlySkillMemoryScript,
		"building the ring hands OracleSense the brain's FlySkillMemory")

	var sd: Dictionary = OracleSenseScript._from_manifest("sd_floor_from_manifest", manifest)
	var circ: Dictionary = OracleSenseScript._from_manifest("circular_map_from_manifest", manifest)
	check(_same(sd, want_sd), "sd_floor from the manifest = frozen table %s (got %s)" % [want_sd, sd])
	check(_same(circ, want_circ), "circular from the manifest = frozen rule %s (got %s)" % [want_circ, circ])
	check(_same(sd, FlySkillMemoryScript.sd_floor_from_manifest(manifest))
		and _same(circ, FlySkillMemoryScript.circular_map_from_manifest(manifest)),
		"the reader answers what FlySkillMemory answers directly")

	var via_reader: Dictionary = OracleSenseScript.cast({"length": T, "manifest": manifest}, values, prev, {})
	var frozen_path: Dictionary = OracleSenseScript.cast(
		{"length": T, "channels": manifest.size(), "sd_floor": want_sd, "circular": want_circ},
		values, prev, {})
	check(via_reader == frozen_path, "manifest-only cast == cast with the frozen maps spelled out (%s)" % via_reader)
	check(bare != via_reader, "control: without the reader the same window casts differently (%s vs %s)" % [bare, via_reader])
	# Channel 0 sits 2.0 off its prev: DTW (euclidean) / T = sqrt(10 * 4) / 10
	# = 0.63, over 2 x the default floor 0.1 (moving) and under 2 x the m_s2
	# floor 0.6 (still).
	check((int(bare.moving) & 1) == 1 and (int(via_reader.moving) & 1) == 0,
		"accel row: moving without a floor, still under the m_s2 floor")
	# Channels 2 and 3 are angles that sit close on the circle and far on the
	# line: only the circular map keeps them still.
	check((int(bare.moving) & 0b1100) == 0b1100 and (int(via_reader.moving) & 0b1100) == 0,
		"circular rows: moving read linearly, still read on the circle")
	# A window that carries its own maps never asks the reader.
	var own: Dictionary = OracleSenseScript.cast(
		{"length": T, "manifest": manifest, "sd_floor": {}, "circular": {}}, values, prev, {})
	check(own == bare, "a window with its own sd_floor/circular ignores the reader")

	OracleSenseScript.manifest_reader = null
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
