extends SceneTree

const EventAdapter := preload("res://scripts/logic/senses/learning/adapters/event_adapter.gd")

var _failures: int = 0
var _checks: int = 0

const START_NS := 1_000_000_000


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("PASS %s" % label)
	else:
		_failures += 1
		print("FAIL %s" % label)


func _base(overrides: Dictionary = {}) -> Dictionary:
	var request := {
		"sensor_input_id": "sensor.step_detector",
		"samples": 4,
		"rate_hz": 1.0,
		"window_start_ns": START_NS,
		"clock_domain": "elapsed_realtime",
		"registration": "registered_validated",
		"consent_open": {"body": true, "activity_recognition": true},
		"consent_close": {"body": true, "activity_recognition": true},
		"permission_open": "granted",
		"permission_close": "granted",
		"events": [],
	}
	for key in overrides:
		request[key] = overrides[key]
	return request


func _at(seconds: float) -> Dictionary:
	return {"sensor_timestamp_ns": str(START_NS + int(seconds * 1_000_000_000.0))}


func _init() -> void:
	_test_rate_is_count_over_bin_duration()
	_test_schema_shape()
	_test_manifest()
	_test_no_interpolation_between_bins()
	_test_half_second_bins()
	_test_events_outside_window_ignored()
	_test_clock_domain_and_consent_gates()
	_test_activity_score_is_event_count()
	print("checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_rate_is_count_over_bin_duration() -> void:
	# bin 0 -> 2 events, bin 1 -> 0, bin 2 -> 1, bin 3 -> 0, at 1 Hz bins.
	var events := [_at(0.1), _at(0.6), _at(2.5)]
	var window := EventAdapter.build_window(_base({"events": events}))
	_check("rate ok status", String(window["status"]) == "ok")
	var tensor: PackedFloat32Array = window["tensor"]
	_check("rate tensor length", tensor.size() == 4)
	_check("rate bin0 = 2 ev/s", is_equal_approx(tensor[0], 2.0))
	_check("rate bin1 = 0 ev/s", is_equal_approx(tensor[1], 0.0))
	_check("rate bin2 = 1 ev/s", is_equal_approx(tensor[2], 1.0))
	_check("rate bin3 = 0 ev/s", is_equal_approx(tensor[3], 0.0))
	_check("rate sample_count", int(window["sample_count"]) == 3)


func _test_schema_shape() -> void:
	var window := EventAdapter.build_window(_base())
	_check("schema version", String(window["version"]) == "hexy/skill-window/1")
	_check("schema layout CT", String(window["layout"]) == "CT")
	_check("schema dtype float32", String(window["dtype"]) == "float32")
	_check("schema samples", int(window["samples"]) == 4)
	_check("schema rate_hz", is_equal_approx(float(window["rate_hz"]), 1.0))
	_check("schema tensor type", typeof(window["tensor"]) == TYPE_PACKED_FLOAT32_ARRAY)
	_check("schema channels C=1", (window["channels"] as Array).size() == 1)
	_check("schema status_reason empty", String(window["status_reason"]) == "")
	_check("schema clock domain", String(window["clock_domain"]) == "elapsed_realtime")


func _test_manifest() -> void:
	var expected := {
		"sensor.step_detector": 18,
		"sensor.significant_motion": 17,
		"sensor.tilt_detector": 22,
		"sensor.stationary_detect": 29,
		"sensor.motion_detect": 30,
	}
	_check("members count", EventAdapter.members().size() == 5)
	for sensor_id in expected:
		var manifest := EventAdapter.channel_manifest(String(sensor_id))
		_check("manifest family %s" % sensor_id, String(manifest["family"]) == "event")
		_check("manifest type %s" % sensor_id,
			int(manifest["android_sensor_type"]) == int(expected[sensor_id]))
		_check("manifest unit %s" % sensor_id, String(manifest["unit"]) == "events_per_second")
		_check("manifest native rate %s" % sensor_id,
			is_equal_approx(float(manifest["native_rate_hz"]), 0.0))
		_check("manifest not age channel %s" % sensor_id, not bool(manifest["age_channel"]))
	_check("step consent needs activity_recognition",
		EventAdapter.required_consent("sensor.step_detector") == ["body", "activity_recognition"])
	_check("tilt consent is body only",
		EventAdapter.required_consent("sensor.tilt_detector") == ["body"])
	_check("unsupported sensor rejected",
		String(EventAdapter.build_window(_base({"sensor_input_id": "sensor.light"}))["status_reason"])
			== "unsupported_event_sensor")


func _test_no_interpolation_between_bins() -> void:
	# A single event in bin 0 must not bleed into neighbouring bins: every other
	# bin stays exactly 0.0, never a held or interpolated value.
	var window := EventAdapter.build_window(_base({"samples": 8, "events": [_at(0.5)]}))
	var tensor: PackedFloat32Array = window["tensor"]
	_check("no-interp bin0 = 1", is_equal_approx(tensor[0], 1.0))
	var rest_zero := true
	for i in range(1, tensor.size()):
		if tensor[i] != 0.0:
			rest_zero = false
	_check("no-interp all other bins exactly zero", rest_zero)


func _test_half_second_bins() -> void:
	# 2 Hz grid -> 0.5 s bins; one event in a bin is a rate of 2 events/s.
	var window := EventAdapter.build_window(
		_base({"rate_hz": 2.0, "samples": 4, "events": [_at(0.25), _at(1.1), _at(1.4)]}))
	var tensor: PackedFloat32Array = window["tensor"]
	_check("2Hz bin duration", is_equal_approx(float(window["bin_duration_s"]), 0.5))
	_check("2Hz bin0 = 2 ev/s", is_equal_approx(tensor[0], 2.0))
	_check("2Hz bin1 = 0 ev/s", is_equal_approx(tensor[1], 0.0))
	_check("2Hz bin2 = 4 ev/s", is_equal_approx(tensor[2], 4.0))
	_check("2Hz bin3 = 0 ev/s", is_equal_approx(tensor[3], 0.0))


func _test_events_outside_window_ignored() -> void:
	var before := {"sensor_timestamp_ns": str(START_NS - 5_000_000)}
	var after := {"sensor_timestamp_ns": str(START_NS + 10_000_000_000)}
	var window := EventAdapter.build_window(_base({"events": [before, _at(1.5), after]}))
	var tensor: PackedFloat32Array = window["tensor"]
	_check("out-of-window count", int(window["sample_count"]) == 1)
	_check("out-of-window not folded into bin0", is_equal_approx(tensor[0], 0.0))
	_check("out-of-window not folded into last bin", is_equal_approx(tensor[3], 0.0))
	_check("out-of-window in-window bin kept", is_equal_approx(tensor[1], 1.0))
	var backwards := EventAdapter.build_window(_base({"events": [_at(2.0), _at(1.0)]}))
	_check("non-monotonic rejected",
		String(backwards["status_reason"]) == "non_monotonic_event")


func _test_clock_domain_and_consent_gates() -> void:
	_check("godot_poll refused",
		String(EventAdapter.build_window(_base({"clock_domain": "godot_poll"}))["status_reason"])
			== "clock_domain_mismatch")
	var no_ar := _base({"consent_open": {"body": true, "activity_recognition": false},
		"consent_close": {"body": true, "activity_recognition": false}})
	_check("missing ACTIVITY_RECOGNITION refused",
		String(EventAdapter.build_window(no_ar)["status_reason"]) == "sensor_consent_required")
	var no_body := _base({"sensor_input_id": "sensor.tilt_detector",
		"consent_open": {"body": false}, "consent_close": {"body": false}})
	_check("missing BODY refused",
		String(EventAdapter.build_window(no_body)["status_reason"]) == "sensor_consent_required")
	var revoked := _base({"consent_close": {"body": true, "activity_recognition": false}})
	_check("mid-window revocation voids window",
		String(EventAdapter.build_window(revoked)["status_reason"]) == "consent_revoked_mid_window")
	_check("permission denied refused",
		String(EventAdapter.build_window(_base({"permission_open": "denied"}))["status_reason"])
			== "sensor_permission_required")
	_check("permission revoked at close refused",
		String(EventAdapter.build_window(_base({"permission_close": "denied"}))["status_reason"])
			== "permission_revoked_mid_window")
	_check("bad rate refused",
		String(EventAdapter.build_window(_base({"rate_hz": 0.0}))["status_reason"])
			== "invalid_window_request")
	_check("bad samples refused",
		String(EventAdapter.build_window(_base({"samples": 0}))["status_reason"])
			== "invalid_window_request")
	_check("bad event payload refused",
		String(EventAdapter.build_window(_base({"events": [{"nope": 1}]}))["status_reason"])
			== "invalid_event_stream")


func _test_activity_score_is_event_count() -> void:
	var window := EventAdapter.build_window(
		_base({"samples": 6, "events": [_at(0.1), _at(0.2), _at(3.5), _at(4.5)]}))
	_check("activity full span", is_equal_approx(EventAdapter.activity_score(window, 0, 6), 4.0))
	_check("activity early span", is_equal_approx(EventAdapter.activity_score(window, 0, 2), 2.0))
	_check("activity quiet span", is_equal_approx(EventAdapter.activity_score(window, 1, 2), 0.0))
	var rejected := EventAdapter.build_window(_base({"registration": "unregistered"}))
	_check("activity of rejected window is zero",
		is_equal_approx(EventAdapter.activity_score(rejected, 0, 4), 0.0))
