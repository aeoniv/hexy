extends SceneTree

## P5: for the `event` family, "no events" is not "no data". Once the sensor is
## confirmed registered, an empty window is a valid all-zero rate channel. Before
## registration is confirmed, there is no window at all: `no_sample_yet`.

const EventAdapter := preload("res://scripts/logic/senses/learning/adapters/event_adapter.gd")

var _failures: int = 0
var _checks: int = 0

const START_NS := 42_000_000_000


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("PASS %s" % label)
	else:
		_failures += 1
		print("FAIL %s" % label)


func _base(overrides: Dictionary = {}) -> Dictionary:
	var request := {
		"sensor_input_id": "sensor.motion_detect",
		"samples": 5,
		"rate_hz": 1.0,
		"window_start_ns": START_NS,
		"clock_domain": "elapsed_realtime",
		"registration": "registered",
		"consent_open": {"body": true},
		"consent_close": {"body": true},
		"permission_open": "not_applicable",
		"permission_close": "not_applicable",
		"events": [],
	}
	for key in overrides:
		request[key] = overrides[key]
	return request


func _init() -> void:
	_test_zero_events_is_a_valid_window()
	_test_unregistered_is_rejected_no_sample_yet()
	_test_registration_dictionary_form()
	_test_zero_rate_is_not_a_sentinel()
	_test_all_members_accept_zero()
	print("checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_zero_events_is_a_valid_window() -> void:
	var window := EventAdapter.build_window(_base())
	_check("zero events -> ok", String(window["status"]) == "ok")
	_check("zero events -> no status_reason", String(window["status_reason"]) == "")
	_check("zero events -> sample_count 0", int(window["sample_count"]) == 0)
	var tensor: PackedFloat32Array = window["tensor"]
	_check("zero events -> full length tensor", tensor.size() == 5)
	var all_zero := true
	for i in range(tensor.size()):
		if tensor[i] != 0.0:
			all_zero = false
	_check("zero events -> every bin exactly 0.0 ev/s", all_zero)


func _test_unregistered_is_rejected_no_sample_yet() -> void:
	for registration in ["", "unregistered", "pending", "unavailable", "registering"]:
		var window := EventAdapter.build_window(_base({"registration": registration}))
		_check("registration '%s' -> rejected" % registration,
			String(window["status"]) == "rejected")
		_check("registration '%s' -> no_sample_yet" % registration,
			String(window["status_reason"]) == "no_sample_yet")
		_check("registration '%s' -> empty tensor" % registration,
			(window["tensor"] as PackedFloat32Array).size() == 0)
	# Even events that did arrive cannot rescue an unconfirmed registration.
	var with_events := EventAdapter.build_window(_base({
		"registration": "unregistered",
		"events": [{"sensor_timestamp_ns": str(START_NS + 100)}]}))
	_check("unregistered with events still no_sample_yet",
		String(with_events["status_reason"]) == "no_sample_yet")


func _test_registration_dictionary_form() -> void:
	var ok := EventAdapter.build_window(
		_base({"registration": {"status": "registered_validated"}}))
	_check("registration dict confirmed -> ok", String(ok["status"]) == "ok")
	_check("registration echoed", String(ok["registration"]) == "registered_validated")
	var bad := EventAdapter.build_window(_base({"registration": {"status": "denied"}}))
	_check("registration dict denied -> no_sample_yet",
		String(bad["status_reason"]) == "no_sample_yet")


func _test_zero_rate_is_not_a_sentinel() -> void:
	# A zero window and a one-event window differ only in the affected bin; the
	# zero window carries no sentinel, no NaN and no negative fill.
	var quiet := EventAdapter.build_window(_base())
	var busy := EventAdapter.build_window(
		_base({"events": [{"sensor_timestamp_ns": str(START_NS + 2_500_000_000)}]}))
	var quiet_tensor: PackedFloat32Array = quiet["tensor"]
	var busy_tensor: PackedFloat32Array = busy["tensor"]
	var clean := true
	for i in range(quiet_tensor.size()):
		if is_nan(quiet_tensor[i]) or quiet_tensor[i] < 0.0:
			clean = false
	_check("zero window has no NaN / negative sentinel", clean)
	var only_bin2_differs := busy_tensor[2] > 0.0
	for i in range(busy_tensor.size()):
		if i != 2 and busy_tensor[i] != quiet_tensor[i]:
			only_bin2_differs = false
	_check("quiet and busy windows share the same zero baseline", only_bin2_differs)
	_check("quiet sample_count 0 but status ok",
		int(quiet["sample_count"]) == 0 and String(quiet["status"]) == "ok")
	_check("busy sample_count 1", int(busy["sample_count"]) == 1)


func _test_all_members_accept_zero() -> void:
	for sensor_id in EventAdapter.members():
		var consent := {"body": true, "activity_recognition": true}
		var window := EventAdapter.build_window(_base({
			"sensor_input_id": sensor_id,
			"consent_open": consent, "consent_close": consent}))
		_check("%s zero window ok" % sensor_id, String(window["status"]) == "ok")
		_check("%s zero window counted" % sensor_id, int(window["sample_count"]) == 0)
		var unregistered := EventAdapter.build_window(_base({
			"sensor_input_id": sensor_id, "registration": "unregistered",
			"consent_open": consent, "consent_close": consent}))
		_check("%s unregistered -> no_sample_yet" % sensor_id,
			String(unregistered["status_reason"]) == "no_sample_yet")
