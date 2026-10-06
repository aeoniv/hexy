extends SceneTree

const Catalog := preload("res://scripts/logic/senses/learning/input_catalog.gd")

var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func sensor(type_id: int, input_id: String, registration := "registered",
		validation := "unvalidated", disposition := "supported") -> Dictionary:
	return {"input_id":input_id, "type":type_id, "name":"Sensor %d" % type_id,
		"present":true, "disposition":disposition,
		"registration_status":registration, "validation_status":validation,
		"permission_status":"not_applicable"}


func complete_report(sensors: Array, standard_types: Array) -> Dictionary:
	var complete_standard: Array = []
	var supplied: Dictionary = {}
	for value in standard_types:
		supplied[int((value as Dictionary)["type"])] = value
	for type_id in range(1, 43):
		var row: Dictionary = (supplied.get(type_id, {"type":type_id, "present":false}) as Dictionary).duplicate(true)
		row["sensor_ids"] = row.get("sensor_ids", [])
		row["disposition"] = row.get("disposition", "supported")
		complete_standard.append(row)
	return {"schema_version":1, "provider":"android_sensor_manager",
		"plugin_version":"ixmnn/10", "status":"complete", "available":true,
		"schema_id":"android.sensor-event.v1",
		"foreground_only":true,
		"limits":{"max_samples":2048, "max_duration_ms":120000, "max_rate_hz":100},
		"sensors":sensors, "standard_types":complete_standard}


func motion_surface(types: Array = [1, 4, 9], validation := "validated") -> Dictionary:
	return {"schema_id":"motion.temporal.v1", "required_sensor_types":types,
		"linear_acceleration_derivation":"accelerometer_minus_gravity", "available":true,
		"registration_status":"registered", "validation_status":validation,
		"permission_status":"granted", "sensors":{
			"accelerometer":{"available":true, "type":types[0]},
			"gyroscope":{"available":true, "type":types[1]},
			"gravity":{"available":true, "type":types[2]}}, "tensor":{
			"dtype":"float32_le", "shape":[9, 100, 1], "layout":"CT1",
			"sample_count":100, "target_hz":50, "required_sensor_types":types,
			"linear_acceleration_derivation":"accelerometer_minus_gravity",
			"channels":Catalog.MOTION_CHANNELS.duplicate()}}


func _initialize() -> void:
	print("\n--- TEST CORE LEARNING INPUT CATALOG ---")
	_test_unknown_is_not_absent()
	_test_complete_inventory_and_private_sensor()
	_test_invalid_envelope_and_unplanned_types()
	_test_capture_and_model_are_separate()
	_test_fixed_motion_contract()
	_test_non_sensor_paths()
	print("Input catalog checks: failures=", failures)
	quit(0 if failures == 0 else 1)


func _test_unknown_is_not_absent() -> void:
	var rows := Catalog.build()
	var pressure := Catalog.find(rows, "sensor.pressure")
	check(pressure.hardware_status == "unknown", "missing inventory leaves hardware unknown")
	check(pressure.capture_status == "unknown", "missing surface report leaves capture unknown")
	check(not pressure.has("available"), "catalog exposes no conflated available boolean")
	var ambient := Catalog.find(rows, "sensor.ambient_temperature")
	check(String(ambient.limit).contains("never ambient temperature"),
		"ambient temperature is never synthesized from device telemetry")


func _test_complete_inventory_and_private_sensor() -> void:
	var report := complete_report([
		sensor(5, "android-5"),
		sensor(65686, "vendor-fold", "unregistered", "unvalidated", "unsupported_private"),
	], [{"type":5, "present":true}, {"type":6, "present":false}])
	var rows := Catalog.build(report)
	var light := Catalog.find(rows, "sensor.light")
	var pressure := Catalog.find(rows, "sensor.pressure")
	check(light.hardware_status == "present" and light.capture_status == "registered_unvalidated",
		"complete native report separates present light from unvalidated capture")
	check(pressure.hardware_status == "absent" and pressure.capture_status == "not_applicable",
		"only a complete inventory can mark pressure absent")
	var private_rows := rows.filter(func(row: Dictionary) -> bool: return row.family == "vendor")
	check(private_rows.size() == 1 and private_rows[0].capture_status == "unsupported",
		"private sensor remains explicitly unsupported")
	check(not Catalog.find(rows, "sensor.stationary_detect").is_empty(),
		"stationary detector type 29 has a planned catalog row")


func _test_invalid_envelope_and_unplanned_types() -> void:
	var wrong := complete_report([sensor(5, "android-5")], [{"type":5, "present":true}])
	wrong["provider"] = "untrusted_inventory"
	var light := Catalog.find(Catalog.build(wrong), "sensor.light")
	check(light.hardware_status == "unknown",
		"a complete-looking report with the wrong provider cannot infer hardware")
	var missing_available := complete_report([sensor(5, "android-5")], [{"type":5, "present":true}])
	missing_available.erase("available")
	check(Catalog.find(Catalog.build(missing_available), "sensor.light").hardware_status == "unknown",
		"a complete-looking report without explicit availability cannot infer hardware")
	var report := complete_report([sensor(42, "heading-42", "unregistered")],
		[{"type":42, "present":true}])
	report["sensors"][0]["type_name"] = "Heading"
	report["sensors"][0]["reporting_mode"] = "continuous"
	var discovered := Catalog.find(Catalog.build(report), "sensor.unplanned_type.42")
	check(not discovered.is_empty() and discovered.hardware_status == "present" \
		and discovered.learning_model_status == "unsupported",
		"unplanned discovered standard types remain visible and model-unsupported")


func _test_capture_and_model_are_separate() -> void:
	var report := complete_report([sensor(5, "android-5", "registered", "validated")],
		[{"type":5, "present":true}])
	var light := Catalog.find(Catalog.build(report), "sensor.light")
	check(light.capture_status == "registered_validated" and light.learning_model_status == "not_ready",
		"validated capture alone does not make a learning model ready")
	var camera := Catalog.find(Catalog.build({}, {"camera":{
		"registration_status":"registered", "validation_status":"validated",
		"permission_status":"granted", "hardware_status":"present"}}), "camera")
	check(camera.capture_status == "registered_validated" and camera.learning_model_status == "not_ready",
		"camera capture does not claim a camera learning model")


func _test_fixed_motion_contract() -> void:
	var report := complete_report([
		sensor(1, "accel"), sensor(4, "gyro"), sensor(9, "gravity"), sensor(10, "linear")],
		[{"type":1,"present":true}, {"type":4,"present":true},
		 {"type":9,"present":true}, {"type":10,"present":true}])
	var trainer := {"available":true, "schemas":[{"schema_id":"motion.temporal.v1"}],
		"architectures":["ix64.temporal-cnn.v1"],
		"runtime":{"trainer_version":"ix64.temporal-cnn.v1/native-1"}}
	var rows := Catalog.build(report, {"motion.temporal.v1":motion_surface()}, trainer)
	var motion := Catalog.find(rows, "motion.temporal.v1")
	check(motion.hardware_status == "present" and motion.capture_status == "registered_validated",
		"exact 1, 4, 9 surface validates the derived motion capture contract")
	check(motion.derivation == "accelerometer_minus_gravity",
		"motion row exposes the builder's accelerometer-minus-gravity derivation")
	check(motion.learning_model_status == "training_software_available",
		"trainer support is named as software availability, not a learned model")
	var wrong := Catalog.find(Catalog.build(report,
		{"motion.temporal.v1":motion_surface([10, 4, 9])}, trainer), "motion.temporal.v1")
	check(wrong.capture_status == "invalid_contract",
		"standalone linear-acceleration type 10 cannot replace the builder's type 1 input")
	check(not String(motion.learning_model_status).contains("accepted"),
		"catalog makes no physical or accepted-model claim")


func _test_non_sensor_paths() -> void:
	var rows := Catalog.build()
	for input_id in ["microphone", "camera", "touch", "telemetry.battery",
			"telemetry.charging", "telemetry.thermal", "location", "ar_pose", "peers_radio"]:
		var row := Catalog.find(rows, input_id)
		check(not row.is_empty() and row.capture_status == "unknown",
			"%s is separate and awaits a registered surface report" % input_id)
	check(String(Catalog.find(rows, "telemetry.thermal").limit).contains("not ambient"),
		"device thermal telemetry is explicitly not ambient temperature")
