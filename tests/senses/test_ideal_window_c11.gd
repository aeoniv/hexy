extends SceneTree

## P11: motion 6 + mic 4 + light 1 assembled into ONE [11,64] window at 32 Hz
## via SkillWindow.concat + SkillWindow.build. One grid, no padding.

const MotionAdapter := preload("res://scripts/logic/senses/learning/adapters/motion_adapter.gd")
const MicBandAdapter := preload("res://scripts/logic/senses/learning/adapters/mic_band_adapter.gd")
const LightAdapter := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const SkillWindow := preload("res://scripts/logic/brain/learning/skill_window.gd")
const SkillContracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")

const RATE := 32.0
const T := 64
const END_S := 4.0
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0


func _init() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	var motion := _motion()
	var mic := _mic()
	var light := _light()
	_check(String(motion["status"]) == "ok", "motion part ok")
	_check(String(mic["status"]) == "ok", "mic part ok: %s" % str(mic.get("status_reason", "")))
	_check(bool(light.get("ok", false)), "light part ok: %s" % str(light.get("status_reason", "")))

	var stacked: Dictionary = SkillWindow.concat([motion, mic, light])
	_check(bool(stacked.get("ok", false)),
		"concat accepts three parts on one grid: %s" % str(stacked.get("error", "")))
	if bool(stacked.get("ok", false)):
		_check((stacked["channels"] as Array).size() == 11, "C = 11")
		_check(int(stacked["samples"]) == T, "T = 64")
		_check(float(stacked["rate_hz"]) == RATE, "rate 32 Hz")
		_check((stacked["values"] as PackedFloat32Array).size() == 11 * T, "values are [11,64]")
		var ids: Array = []
		for c in stacked["channels"] as Array:
			ids.append(String((c as Dictionary)["channel_id"]))
		_check(ids == ["accel.x", "accel.y", "accel.z", "gyro.x", "gyro.y", "gyro.z",
			"mic.band0", "mic.band1", "mic.band2", "mic.band3", "light.log_lux"],
			"channel order is motion, mic, light")
		var built: Dictionary = SkillWindow.build({
			"window_id": "w1", "session_id": "s1", "trial_id": "t1", "recording_group_id": "g1",
			"channels": stacked["channels"], "values": stacked["values"], "rate_hz": RATE,
			"provenance": "fixture", "tensor_ref": "user://ideal_c11.f32",
		})
		_check(bool(built.get("ok", false)),
			"build validates the [11,64] window: %s" % str(built.get("error", "")))
		if bool(built.get("ok", false)):
			var w: Dictionary = built["window"]
			_check(SkillContracts.validate_window(w) == "", "window passes skill-window/1 validation")
			var contract := SkillWindow.window_contract(w)
			_check(int(contract["C"]) == 11 and int(contract["T"]) == 64, "contract pins [11,64]")
			var vals: PackedFloat32Array = built["values"]
			_check(absf(vals[10 * T] - log(1.0 + 250.0) / log(10.0)) < 1e-4,
				"light row (last) carries log10(1+lux)")

	# Mismatched grids are refused, never resampled here.
	var slow: Dictionary = MotionAdapter.build_window(_stream(0.0, END_S), _stream(0.0, END_S),
		{"rate_hz": 25.0, "samples": 50})
	var bad: Dictionary = SkillWindow.concat([slow, mic, light])
	_check(not bool(bad.get("ok", false)), "a 25 Hz part cannot join a 32 Hz window")
	var voided: Dictionary = SkillWindow.concat([MotionAdapter.build_window([], [], {}), mic])
	_check(not bool(voided.get("ok", false))
		and String((voided["error"] as Dictionary)["code"]).contains("no_sample_yet"),
		"a rejected part voids the whole window and names the reason")
	quit(1 if _failures > 0 else 0)


func _motion() -> Dictionary:
	return MotionAdapter.build_window(_stream(0.0, END_S), _stream(0.0, END_S),
		{"rate_hz": RATE, "samples": T})


func _mic() -> Dictionary:
	var adapter = MicBandAdapter.new()
	adapter.open(true, true)
	var n := int(END_S * 32.0)
	for i in n + 1:
		var t := float(i) / 32.0
		adapter.ingest_bands(t, [0.1, 0.2, 0.3, 0.4])
	var start := _grid_start()
	return adapter.window(T, RATE, start + float(T - 1) / RATE, true, true)


func _light() -> Dictionary:
	var samples: Array = []
	for i in 41:
		samples.append({"t": float(i) * 0.1, "lux": 250.0})
	return LightAdapter.build_window({
		"window_id": "l1", "session_id": "s1", "trial_id": "t1", "recording_group_id": "g1",
		"samples": samples, "start_s": _grid_start(), "rate_hz": RATE, "sample_count": T,
		"provenance": "fixture", "tensor_ref": "user://ideal_light.f32",
	})


func _grid_start() -> float:
	return END_S - float(T - 1) / RATE


func _stream(from_s: float, to_s: float) -> Array:
	var out: Array = []
	var n := int(round((to_s - from_s) * 50.0))
	for i in n + 1:
		var t := from_s + float(i) / 50.0
		out.append({"sensor_timestamp_ns": str(int(round(t * 1e9))), "values": [t, 1.0, -t]})
	return out


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
