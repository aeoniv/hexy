extends SceneTree

## N9 section 8 -- VARIABLE SPAN. A gesture that took four seconds and a
## gesture that took one must land on the SAME 64-sample grid, so the rig
## stretches the grid rate instead of the sample count: rate = 64 / span.
## This drives `rig.window(suffix, span)` with a stub source that just answers
## whatever grid rate it is handed, and asserts the rate the rig chose.

const RigScript := preload("res://scripts/logic/senses/learning/sensor_rig.gd")
const MagneticAdapter := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")


## A source that is always available and always clean: the only thing under
## test here is the grid the rig asks for.
class StubSource extends "res://scripts/logic/senses/learning/sources/sensor_source.gd":
	var last_rate := 0.0
	var last_samples := 0

	func id() -> String: return "stub"
	func label() -> String: return "Stub"
	func glyph() -> String: return "*"
	func availability() -> Dictionary: return {"ok": true, "reason": "ok"}
	func level() -> float: return 0.4
	func activity() -> float: return level()

	func part(rate_hz: float, samples: int) -> Dictionary:
		last_rate = rate_hz
		last_samples = samples
		var tensor := PackedFloat32Array()
		var channels: Array = MagneticAdapter.channel_manifest()
		tensor.resize(channels.size() * samples)
		for c in channels.size():
			for t in samples:
				tensor[c * samples + t] = sin(float(t) * 0.1 + float(c))
		return {
			"version": "hexy/skill-window/1",
			"channels": channels,
			"samples": samples,
			"rate_hz": rate_hz,
			"layout": "CT",
			"dtype": "float32",
			"tensor": tensor,
			"status": "ok",
			"status_reason": "",
		}


var _failures := 0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	var rig = RigScript.new()
	root.add_child(rig)
	var source := StubSource.new()
	rig.register(source)
	_check(bool(rig.select(["stub"])["ok"]), "the stub source is selectable")

	# --- a four second gesture -------------------------------------------
	var built: Dictionary = rig.window("span4", 4.0)
	_check(bool(built.get("ok", false)), "a 4 s span builds a window (%s)"
		% String(built.get("reason", "")))
	_check(absf(source.last_rate - 16.0) < 1e-6,
		"the source is asked for 64 / 4 = 16 Hz (%.3f)" % source.last_rate)
	_check(source.last_samples == RigScript.SAMPLES,
		"on the one 64-sample grid (%d)" % source.last_samples)
	var window: Dictionary = built["window"]
	_check(absf(float(window["rate_hz"]) - 16.0) < 1e-6,
		"and the built window states 16 Hz (%.3f)" % float(window["rate_hz"]))
	var values: PackedFloat32Array = built["values"]
	var channels: Array = window["channels"]
	_check(values.size() == channels.size() * RigScript.SAMPLES,
		"64 samples per channel (%d values, %d channels)" % [values.size(), channels.size()])

	# --- a one second gesture, same shape ---------------------------------
	var fast: Dictionary = rig.window("span1", 1.0)
	_check(bool(fast.get("ok", false)), "a 1 s span builds too (%s)"
		% String(fast.get("reason", "")))
	_check(absf(source.last_rate - 64.0) < 1e-6,
		"asked for 64 Hz this time (%.3f)" % source.last_rate)
	_check((fast["values"] as PackedFloat32Array).size() == values.size(),
		"the fast gesture has the SAME shape as the slow one")
	## THE POINT OF THE WHOLE FEATURE: the manifest describes the SET, and the
	## grid rate is a fact about one capture, so a SkillLesson pinned on the
	## slow take accepts the fast one as the same skill.
	_check(String((fast["window"] as Dictionary)["feature_manifest_hash"])
		== String(window["feature_manifest_hash"]),
		"and the same manifest hash, so one lesson takes both")

	# --- no span given keeps the old fixed grid ---------------------------
	var plain: Dictionary = rig.window("plain")
	_check(bool(plain.get("ok", false)), "an omitted span still builds")
	_check(absf(source.last_rate - RigScript.RATE_HZ) < 1e-6,
		"and falls back to the rig's own 32 Hz (%.3f)" % source.last_rate)

	# --- activity() is the max level over the SELECTED sources ------------
	# A stub source without activity() falls back to its level; a real source
	# reports how fast its level CHANGES (sensor_source.activity()).
	_check(absf(float(rig.activity()) - 0.4) < 1e-6,
		"activity() reports the selected source's level (%.3f)" % float(rig.activity()))

	root.remove_child(rig)
	rig.free()
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
