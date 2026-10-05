extends SceneTree
## THE TWO MAPS OF A CHANNEL MANIFEST, IN Q6 (s1 brain; B6c). Not a frozen
## test: it proves the move made when the last hand-in against the load table
## went.
##
## Frozen scripts/core/iching/oracle_sense.gd (cb18a61, lines ~29-33) computed,
## for a window carrying only a `manifest`,
##     sd_floor = window.get("sd_floor", FlySkillMemory.sd_floor_from_manifest(manifest))
##     circular = window.get("circular", FlySkillMemory.circular_map_from_manifest(manifest))
## The first port cut that call (q6 may not load brain) into a hand-in,
## `OracleSense.manifest_reader`. B6c moved the two pure maps (and their unit
## table) into q6 itself, where the brain, which loads q6, calls them: no
## reader, no hand-in. A manifest-only window must give exactly what the frozen
## code gave, with nothing wired:
##   - the two maps equal the frozen tables (SD_FLOOR_BY_UNIT: m_s2 0.6,
##     rad_s 0.2; robust_zscore with an unknown unit -> no floor; circular_sincos
##     with unit "rad" -> 1.0, any other unit -> TAU);
##   - on the app's real manifest (every adapter's channel declaration, stacked
##     as the rig stacks them) the moved functions give what the code that was
##     moved gave, row for row: OLD below is that code, verbatim, and the brain's
##     FlySkillMemory forwards to the same q6 functions;
##   - cast() on the manifest-only window equals cast() on the same window with
##     those maps spelled out explicitly (the frozen code path).
## A control shows that a window with its maps spelled EMPTY casts differently
## (the old "no reader" window), so the equalities above are not vacuous.

const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const Motion = preload("res://scripts/logic/senses/learning/adapters/motion_adapter.gd")
const Magnetic = preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Light = preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Proximity = preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure = preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")
const Battery = preload("res://scripts/logic/senses/learning/adapters/battery_adapter.gd")
const Context = preload("res://scripts/logic/senses/learning/adapters/context_adapter.gd")
const Vision = preload("res://scripts/logic/senses/learning/sources/vision_source.gd")

const T: int = 10

## The code that was moved, verbatim from scripts/logic/brain/fly_skill_memory.gd
## at fb5a498 (its table and its two static functions).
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

	# The real manifest: old code against the moved code, one check per function.
	var real: Array = _real_manifest()
	var old_sd: Dictionary = _old_sd_floor_from_manifest(real)
	var old_circ: Dictionary = _old_circular_map_from_manifest(real)
	check(real.size() >= 30 and old_sd.size() >= 25 and old_circ.size() == 2,
		"the real manifest is the app's (%d rows, %d floors, %d circular)" % [real.size(), old_sd.size(), old_circ.size()])
	check(_same(old_sd, OracleSenseScript.sd_floor_from_manifest(real))
		and _same(old_sd, FlySkillMemoryScript.sd_floor_from_manifest(real)),
		"real manifest: sd_floor_from_manifest, old == new (q6) == brain's forward, %d rows" % old_sd.size())
	check(_same(old_circ, OracleSenseScript.circular_map_from_manifest(real))
		and _same(old_circ, FlySkillMemoryScript.circular_map_from_manifest(real)),
		"real manifest: circular_map_from_manifest, old == new (q6) == brain's forward, %s" % str(old_circ))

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


## Every adapter's own channel declaration, stacked in the rig's way: what
## OracleSense.cast reads as `manifest` in the app.
func _real_manifest() -> Array:
	var out: Array = []
	out.append_array(Motion.channel_manifest())
	out.append_array(Magnetic.channel_manifest())
	out.append(Light.channel_manifest(false))
	out.append(Light.channel_manifest(true))
	out.append(Proximity.channel_manifest())
	out.append_array(Pressure.channel_manifest())
	out.append(Battery.channel_manifest())
	out.append(Context.tilt_channel())
	out.append(Context.clock_channel())
	out.append_array(Vision.channels())
	return out


static func _old_sd_floor_from_manifest(manifest: Array) -> Dictionary:
	var out: Dictionary = {}
	for c in range(manifest.size()):
		var entry: Variant = manifest[c]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if String((entry as Dictionary).get("norm_hint", "")) != "robust_zscore":
			continue
		var unit := String((entry as Dictionary).get("unit", ""))
		if OLD_SD_FLOOR_BY_UNIT.has(unit):
			out[c] = float(OLD_SD_FLOOR_BY_UNIT[unit])
	return out


static func _old_circular_map_from_manifest(manifest: Array) -> Dictionary:
	var out: Dictionary = {}
	for c in range(manifest.size()):
		var entry: Variant = manifest[c]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var inv: Variant = (entry as Dictionary).get("invariance", [])
		if typeof(inv) == TYPE_ARRAY and (inv as Array).has("circular_sincos"):
			out[c] = 1.0 if String((entry as Dictionary).get("unit", "")) == "rad" else TAU
	return out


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
