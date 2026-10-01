extends SceneTree

## P8 device gate: on a phone without a barometer (A22) the adapter must say
## so and produce nothing. No fabricated, defaulted or substituted stream.

const PressureAdapter := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

var _failures := 0

## A22-shaped inventory: light and proximity exist, type 6 does not.
const A22_INVENTORY := [
	{"input_id": "sensor.light", "type": 5, "disposition": "supported",
		"registration_status": "registered"},
	{"input_id": "sensor.proximity", "type": 8, "disposition": "supported",
		"registration_status": "registered"},
	{"input_id": "sensor.accelerometer", "type": 1, "disposition": "supported",
		"registration_status": "registered"},
]
## Fold-shaped inventory: the barometer is present and registered.
const FOLD_INVENTORY := [
	{"input_id": "sensor.light", "type": 5, "disposition": "supported",
		"registration_status": "registered"},
	{"input_id": "sensor.pressure", "type": 6, "disposition": "supported",
		"registration_status": "registered"},
]


func _init() -> void:
	_test_absent_type_six()
	_test_present_but_unusable()
	_test_inventoried_but_unregistered()
	_test_available_device_still_resamples()
	quit(1 if _failures > 0 else 0)


func _test_absent_type_six() -> void:
	var disposition := PressureAdapter.inventory_disposition(A22_INVENTORY)
	_check(not bool(disposition["available"]), "A22 inventory reports the barometer unavailable")
	_check(String(disposition["disposition"]) == "not_exposed",
		"a missing type 6 row is reported as not_exposed")
	_check(int(disposition["android_sensor_type"]) == 6,
		"the disposition names the Android type it looked for")
	_check(not String(disposition["reason"]).is_empty(), "the refusal carries a human reason")
	# Even with a perfectly good sample stream in hand, the device gate wins.
	var window: Dictionary = PressureAdapter.build_window_for_device(A22_INVENTORY,
		_stream(), {"rate_hz": 5.0, "samples": 11})
	_check(String(window["status"]) == "rejected", "no barometer means no window")
	_check(String(window["status_reason"]) == "not_exposed",
		"the window status reason is the honest not_exposed")
	_check((window["tensor"] as PackedFloat32Array).is_empty(),
		"no synthetic pressure tensor is fabricated for a device without a barometer")
	_check(String((window["disposition"] as Dictionary)["disposition"]) == "not_exposed",
		"the window carries the device disposition for the UI to show")


func _test_present_but_unusable() -> void:
	var rows := [{"input_id": "sensor.pressure", "type": 6,
		"disposition": "unsupported_private", "registration_status": "registered"}]
	var disposition := PressureAdapter.inventory_disposition(rows)
	_check(not bool(disposition["available"]) and String(disposition["disposition"]) == "not_exposed",
		"an inventoried barometer with no public adapter is not_exposed")


func _test_inventoried_but_unregistered() -> void:
	var rows := [{"input_id": "sensor.pressure", "type": 6,
		"disposition": "supported", "registration_status": "unregistered"}]
	var disposition := PressureAdapter.inventory_disposition(rows)
	_check(String(disposition["disposition"]) == "sensor_not_registered",
		"an unregistered barometer is reported distinctly, not as absent")
	var window: Dictionary = PressureAdapter.build_window_for_device(rows, _stream(),
		{"rate_hz": 5.0, "samples": 11})
	_check(String(window["status_reason"]) == "sensor_not_registered",
		"an unregistered barometer still yields no window")


func _test_available_device_still_resamples() -> void:
	var disposition := PressureAdapter.inventory_disposition(FOLD_INVENTORY)
	_check(bool(disposition["available"]) and String(disposition["disposition"]) == "available",
		"a Fold-shaped inventory reports the barometer available")
	var window: Dictionary = PressureAdapter.build_window_for_device(FOLD_INVENTORY,
		_stream(), {"rate_hz": 5.0, "samples": 11, "native_rate_hz": 10.0})
	_check(String(window["status"]) == "ok", "with a real barometer the window builds")
	_check((window["tensor"] as PackedFloat32Array).size() == 11,
		"the built window carries a [1,11] tensor")
	var empty: Dictionary = PressureAdapter.build_window_for_device(FOLD_INVENTORY, [],
		{"rate_hz": 5.0, "samples": 11})
	_check(String(empty["status_reason"]) == "no_sample_yet",
		"an exposed barometer with no callback yet is no_sample_yet, not not_exposed")


func _stream() -> Array:
	var samples: Array = []
	for i in 41:
		var t := float(i) * 0.1
		samples.append({"sensor_timestamp_ns": str(int(round(t * 1_000_000_000.0))),
			"values": [1013.0 - 0.05 * t]})
	return samples


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
