extends SceneTree

## P12: tilt-heading is a device-frame direction, never north.
## Yawing the phone about gravity leaves it unchanged; the magnetometer is
## never an input; a flat start is refused, a flat middle is carried by gyro z.

const ContextAdapter := preload("res://scripts/logic/senses/learning/adapters/context_adapter.gd")
const SkillContracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")

var _failures := 0


func _init() -> void:
	_test_manifest()
	_test_tilt_direction()
	_test_yaw_invariant()
	_test_flat_start_refused_flat_middle_carried()
	_test_wraps_and_validates()
	quit(1 if _failures > 0 else 0)


func _test_manifest() -> void:
	var ch := ContextAdapter.tilt_channel(50.0)
	_check(SkillContracts.validate_channel(ch) == "", "tilt channel is a valid channel-manifest/1")
	_check(int(ch["android_sensor_type"]) == 9, "tilt input is gravity, type 9")
	_check((ch["invariance"] as Array).has("circular_sincos"), "tilt is declared circular")
	var serialized := JSON.stringify(ch).to_lower()
	_check(not serialized.contains("north") and not serialized.contains("azimuth")
		and not serialized.contains("magnet") and not serialized.contains("bearing"),
		"manifest names no north, azimuth, bearing or magnetometer")


func _test_tilt_direction() -> void:
	# Gravity pointing along +x of the device: heading 0. Along +y: pi/2.
	var w0 := ContextAdapter.build_tilt_window(_const([9.8, 0.0, 0.0]), _const([0.0, 0.0, 0.0]),
		{"rate_hz": 32.0, "samples": 64})
	_check(String(w0["status"]) == "ok", "tilted phone builds a heading window")
	_check(absf(float((w0["tensor"] as PackedFloat32Array)[10])) < 1e-5, "gravity on +x -> 0 rad")
	var w1 := ContextAdapter.build_tilt_window(_const([0.0, 9.8, 0.0]), _const([0.0, 0.0, 0.0]),
		{"rate_hz": 32.0, "samples": 64})
	_check(absf(float((w1["tensor"] as PackedFloat32Array)[10]) - PI / 2.0) < 1e-5,
		"gravity on +y -> pi/2 rad")
	_check((w0["tensor"] as PackedFloat32Array).size() == 64, "tilt window is [1,64]")


func _test_yaw_invariant() -> void:
	# Same gravity vector in the device frame, any world yaw: identical output.
	# (A yaw about gravity does not change the gravity vector in the device
	# frame at all, so the only thing that could differ is a north reference,
	# and there is none.)
	var g := _const([4.0, 3.0, 8.0])
	var still := _const([0.0, 0.0, 0.0])
	var spinning := _const([0.0, 0.0, 2.0]) # 2 rad/s yaw about z
	var a := ContextAdapter.build_tilt_window(g, still, {"rate_hz": 32.0, "samples": 64})
	var b := ContextAdapter.build_tilt_window(g, spinning, {"rate_hz": 32.0, "samples": 64})
	var ta: PackedFloat32Array = a["tensor"]
	var tb: PackedFloat32Array = b["tensor"]
	var same := true
	for t in 64:
		same = same and absf(ta[t] - tb[t]) < 1e-6
	_check(same, "yaw rate does not move a defined tilt-heading (no north to drift from)")
	_check(absf(ta[0] - atan2(3.0, 4.0)) < 1e-5, "heading is atan2(g.y, g.x) in the device frame")


func _test_flat_start_refused_flat_middle_carried() -> void:
	# Flat for the whole window: undefined, refused, not defaulted.
	var flat := ContextAdapter.build_tilt_window(_const([0.0, 0.0, 9.8]), _const([0.0, 0.0, 0.0]),
		{"rate_hz": 32.0, "samples": 64})
	_check(String(flat["status"]) == "rejected" and String(flat["status_reason"]) == "tilt_undefined",
		"a flat window has no heading and is refused")
	# Tilted for the first second, then flat with a 1 rad/s yaw: the gyro
	# carries the heading forward inside the window.
	var gravity: Array = []
	var gyro: Array = []
	for i in 151:
		var t := float(i) / 50.0
		gravity.append(_s(t, [9.8, 0.0, 0.0] if t < 1.0 else [0.0, 0.0, 9.8]))
		gyro.append(_s(t, [0.0, 0.0, 0.0] if t < 1.0 else [0.0, 0.0, 1.0]))
	var carried := ContextAdapter.build_tilt_window(gravity, gyro, {"rate_hz": 32.0, "samples": 96})
	_check(String(carried["status"]) == "ok", "tilt then flat builds")
	var tensor: PackedFloat32Array = carried["tensor"]
	var start := float(carried["grid_start_s"])
	# Grid covers 0.03..3.0 s; flat from t=1.0. Last point ~2 s of integration.
	var expected_last := 1.0 * (3.0 - 1.0)
	_check(absf(tensor[95] - expected_last) < 0.15,
		"gyro z integrates the heading while flat (got %.3f, expected ~%.3f)" % [tensor[95], expected_last])
	_check(absf(tensor[0]) < 1e-5 and start < 1.0, "heading defined from the tilted start")


func _test_wraps_and_validates() -> void:
	var w := ContextAdapter.build_tilt_window(_const([-9.8, -0.001, 0.0]), _const([0.0, 0.0, 0.0]),
		{"rate_hz": 32.0, "samples": 8})
	var v := float((w["tensor"] as PackedFloat32Array)[0])
	_check(v >= -PI and v <= PI, "heading stays in [-pi, pi]")


func _const(values: Array, seconds: float = 3.0) -> Array:
	var out: Array = []
	for i in int(seconds * 50.0) + 1:
		out.append(_s(float(i) / 50.0, values))
	return out


func _s(t: float, values: Array) -> Dictionary:
	return {"sensor_timestamp_ns": str(int(round(t * 1e9))), "values": values}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
