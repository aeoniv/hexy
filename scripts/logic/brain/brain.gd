extends RefCounted
## The shell hands sensed acts in and reads the cells after they step.
const LinesScript = preload("res://scripts/logic/brain/lines.gd")
var character: Object = null

func ask(sensed: Dictionary, frame: Variant = null) -> Dictionary:
	var readout: RefCounted = character.readout() if character != null else LinesScript.new()
	return readout.ask(sensed, frame)

func _init(p_character: Object = null) -> void:
	character = p_character

func feed(line: int, act: String, source: String, _now_ms: int) -> Dictionary:
	if character == null or act.is_empty():
		return {"ok": false, "reason": "no character or sensed act"}
	return character.stimulate(line, source)

func step(sample: Dictionary, dt: float = -1.0) -> Dictionary:
	var now_ms: Variant = sample.get("time_ms")
	if character == null or not (now_ms is int):
		return {"time_ms": now_ms, "levels": [null, null, null, null, null, null], "needs": [null, null, null, null, null, null], "open": [null, null, null, null, null, null], "moving": null, "k": null, "X": null, "tier": null, "heading_rad": null, "radar": null, "fed": [false, false, false, false, false, false], "lowest_line": null, "line_tiles": []}
	if not bool(sample.get("compass_present", true)) and character.fly_brain.has_method("clear_compass"):
		character.fly_brain.clear_compass()
	character.bus_tick(int(now_ms), dt, sample.get("halteres", []) as Array)
	var readout: RefCounted = character.readout()
	var heading: Variant = character.get_fly_state().get("heading_rad") if bool(sample.get("compass_present", false)) else null
	var moving: Variant = 0 if readout.figure() != null else null
	var fed: Array = []
	for i in range(6):
		fed.append(character.fed(i))
		if moving != null and readout.levels[i] != null and absf(float(readout.levels[i]) - 0.5) < 0.15:
			moving |= 1 << i
	return {"time_ms": now_ms, "levels": readout.levels.duplicate(), "needs": readout.levels.duplicate(), "open": readout.opened(), "fed": fed, "X": readout.figure(), "k": character.changing_line(int(now_ms)), "moving": moving, "tier": character.ffbrain_tier(), "heading_rad": heading, "radar": radar_of(character.get_fly_state().get("cx_activity")), "lowest_line": readout.lowest(), "line_tiles": readout.tiles()}


## Both tiers use the same bounded activity scale: max(1, largest sector).
## Zero stays zero; absent or malformed activity stays absent.
static func radar_of(activity: Variant) -> Variant:
	if not activity is Array or activity.size() != 8:
		return null
	var scale: float = 1.0
	for value: Variant in activity:
		if not (value is float or value is int) or not is_finite(float(value)):
			return null
		scale = maxf(scale, float(value))
	var out: Array = []
	for value: Variant in activity:
		out.append(clampf(float(value) / scale, 0.0, 1.0))
	return out
