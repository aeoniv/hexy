class_name LearningInputCatalog
extends RefCounted

## Planned personal-learning inputs with three independent dispositions.
##
## Hardware inventory, a registered capture adapter, and training software are
## different facts.  This catalog never collapses them into `available`, and
## never infers absent hardware from a missing or partial inventory report.

const SENSOR_SCHEMA := "android.sensor-event.v1"
const MOTION_SCHEMA := "motion.temporal.v1"
const MOTION_SENSOR_TYPES: Array[int] = [1, 4, 9]
const MOTION_CHANNELS: Array[String] = [
	"linear_accel_x", "linear_accel_y", "linear_accel_z",
	"gyro_x", "gyro_y", "gyro_z",
	"gravity_unit_x", "gravity_unit_y", "gravity_unit_z",
]

const STANDARD_INPUTS: Array[Dictionary] = [
	{"input_id":"sensor.accelerometer", "type":1, "name":"Accelerometer", "family":"motion", "signal_kind":"continuous", "use":"Raw acceleration used with gravity to derive linear acceleration", "limit":"A component of motion.temporal.v1 only with types 4 and 9"},
	{"input_id":"sensor.magnetic_field", "type":2, "name":"Magnetometer", "family":"orientation", "signal_kind":"continuous", "use":"Orientation context and local field patterns", "limit":"Disturbed fields are not reliable absolute heading"},
	{"input_id":"sensor.orientation", "type":3, "name":"Orientation (deprecated)", "family":"orientation", "signal_kind":"derived", "use":"Legacy derived orientation", "limit":"Deprecated Android type; do not start new learning schemas from it"},
	{"input_id":"sensor.gyroscope", "type":4, "name":"Gyroscope", "family":"motion", "signal_kind":"continuous", "use":"Angular motion component", "limit":"A component of motion.temporal.v1 only with types 1 and 9"},
	{"input_id":"sensor.light", "type":5, "name":"Light", "family":"environment", "signal_kind":"continuous", "use":"Context and changes in surroundings", "limit":"Range and device behavior require measurement"},
	{"input_id":"sensor.pressure", "type":6, "name":"Pressure", "family":"environment", "signal_kind":"continuous", "use":"Relative altitude and pressure-change patterns", "limit":"Device-specific; requires its own schema"},
	{"input_id":"sensor.proximity", "type":8, "name":"Proximity", "family":"environment", "signal_kind":"on_change", "use":"Cover and uncover gestures or context", "limit":"Near/far semantics and range vary by device"},
	{"input_id":"sensor.gravity", "type":9, "name":"Gravity", "family":"motion", "signal_kind":"derived", "use":"Gravity subtraction and normalized-gravity component", "limit":"A component of motion.temporal.v1 only with types 1 and 4"},
	{"input_id":"sensor.linear_acceleration", "type":10, "name":"Linear acceleration", "family":"motion", "signal_kind":"derived", "use":"Standalone Android gravity-removed acceleration source", "limit":"Cannot replace type 1 in motion.temporal.v1, whose builder subtracts type 9 gravity"},
	{"input_id":"sensor.rotation_vector", "type":11, "name":"Rotation vector", "family":"orientation", "signal_kind":"derived", "use":"Device orientation context", "limit":"Not part of motion.temporal.v1 and needs a separate evaluated schema"},
	{"input_id":"sensor.relative_humidity", "type":12, "name":"Relative humidity", "family":"environment", "signal_kind":"continuous", "use":"Environmental context", "limit":"Often absent; no substitute is inferred"},
	{"input_id":"sensor.ambient_temperature", "type":13, "name":"Ambient temperature", "family":"environment", "signal_kind":"continuous", "use":"Room-temperature context when real hardware reports it", "limit":"Battery or device thermal readings are never ambient temperature"},
	{"input_id":"sensor.magnetic_field_uncalibrated", "type":14, "name":"Uncalibrated magnetic field", "family":"orientation", "signal_kind":"continuous", "use":"Raw magnetic pattern experiments", "limit":"Bias and disturbance require explicit calibration"},
	{"input_id":"sensor.game_rotation_vector", "type":15, "name":"Game rotation vector", "family":"orientation", "signal_kind":"derived", "use":"Relative device orientation", "limit":"No absolute north and no current personal-model schema"},
	{"input_id":"sensor.gyroscope_uncalibrated", "type":16, "name":"Uncalibrated gyroscope", "family":"motion", "signal_kind":"continuous", "use":"Raw angular-rate experiments", "limit":"Not interchangeable with type 4 in motion.temporal.v1"},
	{"input_id":"sensor.significant_motion", "type":17, "name":"Significant motion", "family":"activity", "signal_kind":"event", "use":"Session and activity event context", "limit":"Trigger semantics are not independent continuous evidence"},
	{"input_id":"sensor.step_detector", "type":18, "name":"Step detector", "family":"activity", "signal_kind":"event", "use":"Step event sequences and session context", "limit":"Activity permission and event semantics must be verified"},
	{"input_id":"sensor.step_counter", "type":19, "name":"Step counter", "family":"activity", "signal_kind":"derived", "use":"Cumulative activity context", "limit":"Counter deltas need session boundaries and permission"},
	{"input_id":"sensor.geomagnetic_rotation_vector", "type":20, "name":"Geomagnetic rotation vector", "family":"orientation", "signal_kind":"derived", "use":"Low-power orientation context", "limit":"Magnetic disturbance remains a constraint"},
	{"input_id":"sensor.tilt_detector", "type":22, "name":"Tilt detector", "family":"activity", "signal_kind":"event", "use":"Tilt events and session context", "limit":"Do not double-count correlated fused motion channels"},
	{"input_id":"sensor.pick_up_gesture", "type":25, "name":"Pick-up gesture", "family":"activity", "signal_kind":"event", "use":"Explicit device pick-up events", "limit":"System-defined event, not an arbitrary learned gesture"},
	{"input_id":"sensor.device_orientation", "type":27, "name":"Device orientation", "family":"orientation", "signal_kind":"derived", "use":"Coarse device orientation state", "limit":"Not body pose and not part of the fixed motion schema"},
	{"input_id":"sensor.stationary_detect", "type":29, "name":"Stationary detection", "family":"activity", "signal_kind":"event", "use":"Stationary session boundaries and activity context", "limit":"System trigger semantics are not independent gesture evidence"},
	{"input_id":"sensor.motion_detect", "type":30, "name":"Motion detection", "family":"activity", "signal_kind":"event", "use":"Motion-triggered session context", "limit":"System trigger semantics require verification"},
	{"input_id":"sensor.accelerometer_uncalibrated", "type":35, "name":"Uncalibrated accelerometer", "family":"motion", "signal_kind":"continuous", "use":"Raw acceleration experiments", "limit":"Not interchangeable with type 10 in motion.temporal.v1"},
	{"input_id":"sensor.hinge_angle", "type":36, "name":"Hinge angle", "family":"device_form", "signal_kind":"on_change", "use":"Fold-specific gestures and creature interaction", "limit":"Fold-specific and requires a separate schema"},
]

const APP_INPUTS: Array[Dictionary] = [
	{"input_id":"microphone", "name":"Microphone", "family":"audio", "signal_kind":"continuous", "use":"Personal cues, rhythms, and environmental event sequences", "limit":"Capture exists, but a robust learning representation is not established", "current_path":"IxMnn microphone service and Watcher acoustic path"},
	{"input_id":"camera", "name":"Camera", "family":"vision", "signal_kind":"continuous", "use":"Object cues and body, hand, or face landmark sequences", "limit":"Face support does not establish body or hand learning", "current_path":"Existing camera add-on boundaries; registered learning surface still required"},
	{"input_id":"touch", "name":"Touch", "family":"interaction", "signal_kind":"interaction", "use":"Demonstrations, correction, and direct play", "limit":"Explicit user interaction, not inferred sensor recognition", "current_path":"Godot input and teaching controls"},
	{"input_id":"telemetry.battery", "name":"Battery level", "family":"telemetry", "signal_kind":"telemetry", "use":"Context and adaptive workload", "limit":"Device telemetry, not environmental sensing", "current_path":"Watcher battery source and device facts"},
	{"input_id":"telemetry.charging", "name":"Charging state", "family":"telemetry", "signal_kind":"event", "use":"Workload and session context", "limit":"Device power state, not a learned physical label", "current_path":"Device telemetry path"},
	{"input_id":"telemetry.thermal", "name":"Device thermal state", "family":"telemetry", "signal_kind":"telemetry", "use":"Training and capture workload gating", "limit":"Device temperature is not ambient temperature", "current_path":"Machine thermal and device telemetry path"},
	{"input_id":"location", "name":"Location", "family":"spatial", "signal_kind":"continuous", "use":"Permission-scoped spatial context", "limit":"Capability, permission, precision, and retention must be explicit", "current_path":"IxLoc plugin boundary; registered learning surface still required"},
	{"input_id":"ar_pose", "name":"AR pose", "family":"spatial", "signal_kind":"derived", "use":"Tracking-quality-aware spatial roles and reconstruction guidance", "limit":"No pose readiness follows from a location or camera path", "current_path":"Planned AR boundary; registered learning surface required"},
	{"input_id":"peers_radio", "name":"Peers and radio", "family":"social", "signal_kind":"event", "use":"Co-presence, cooperative patterns, and role readiness", "limit":"Proximity is not precise position; Wi-Fi proxy is not raw CSI", "current_path":"WMN peer transport and bounded proximity metadata"},
]


## The version the ixmnn plugin answers (IxMnn.kt PLUGIN_VERSION, the one
## `scripts/logic/voice/mnn_runtime.gd` REQUIRES and fly_connectome.gd pins).
## Senses may not load voice, so it is named here once; the stray "ixmnn/8"
## this file accepted until step B2 refused every real inventory report.
## tests/android/test_plugin_versions.gd holds every copy to the Kotlin.
const SENSOR_PLUGIN_VERSION: String = "ixmnn/10"

## `sensor_capabilities` is the ixmnn `sensor_capture_capabilities` envelope.
## `surface_reports` is keyed by APP_INPUTS id or `motion.temporal.v1` and must
## contain an actual registration/validation disposition. `learning_capabilities`
## describes training software support; it never proves a trained personal model.
static func build(sensor_capabilities: Dictionary = {}, surface_reports: Dictionary = {},
		learning_capabilities: Dictionary = {}) -> Array[Dictionary]:
	var report_complete := _valid_complete_sensor_report(sensor_capabilities)
	var discovered := _discovered_by_type(sensor_capabilities if report_complete else {})
	var standards := _standard_by_type(sensor_capabilities if report_complete else {})
	var rows: Array[Dictionary] = []
	for definition in STANDARD_INPUTS:
		rows.append(_standard_row(definition, report_complete, discovered, standards))
	rows.append(_motion_row(rows, surface_reports.get(MOTION_SCHEMA, {}), learning_capabilities))
	for definition in APP_INPUTS:
		rows.append(_app_row(definition, surface_reports.get(String(definition["input_id"]), {})))
	rows.append_array(_private_rows(sensor_capabilities if report_complete else {}))
	rows.append_array(_unplanned_standard_rows(sensor_capabilities if report_complete else {}))
	return rows


static func find(rows: Array, input_id: String) -> Dictionary:
	for value in rows:
		if value is Dictionary and String((value as Dictionary).get("input_id", "")) == input_id:
			return (value as Dictionary).duplicate(true)
	return {}


static func _base(definition: Dictionary) -> Dictionary:
	return {
		"input_id": String(definition["input_id"]),
		"name": String(definition["name"]),
		"family": String(definition["family"]),
		"signal_kind": String(definition["signal_kind"]),
		"planned_use": String(definition["use"]),
		"limit": String(definition["limit"]),
		"current_path": String(definition.get("current_path", "Android SensorManager / " + SENSOR_PLUGIN_VERSION)),
		"hardware_status": "unknown",
		"hardware_reason": "No complete hardware inventory report was supplied",
		"capture_status": "unknown",
		"capture_reason": "No registered capture surface report was supplied",
		"learning_model_status": "not_ready",
		"learning_model_reason": "No compatible evaluated personal-model path is established",
	}


static func _standard_row(definition: Dictionary, complete: bool,
		discovered: Dictionary, standards: Dictionary) -> Dictionary:
	var row := _base(definition)
	var type_id := int(definition["type"])
	row["sensor_type"] = type_id
	row["sensor_schema_id"] = SENSOR_SCHEMA
	var sensors: Array = discovered.get(type_id, [])
	var standard: Dictionary = standards.get(type_id, {})
	if not sensors.is_empty() or bool(standard.get("present", false)):
		row["hardware_status"] = "present"
		row["hardware_reason"] = "Reported by the complete Android sensor inventory"
	elif complete:
		row["hardware_status"] = "absent"
		row["hardware_reason"] = "Not present in the complete Android sensor inventory"
	if not sensors.is_empty():
		var capture := _sensor_capture_disposition(sensors)
		row["capture_status"] = capture["status"]
		row["capture_reason"] = capture["reason"]
		row["native_input_ids"] = capture["native_input_ids"]
		row["capture_value_schemas"] = capture["value_schemas"]
	elif complete and row["hardware_status"] == "absent":
		row["capture_status"] = "not_applicable"
		row["capture_reason"] = "Hardware is absent from the complete inventory"
	if type_id == 3:
		row["learning_model_status"] = "unsupported"
		row["learning_model_reason"] = "Deprecated Android orientation is not a learning input"
	return row


static func _motion_row(standard_rows: Array[Dictionary], raw_surface: Variant,
		learning_capabilities: Dictionary) -> Dictionary:
	var row := _base({"input_id":MOTION_SCHEMA, "name":"Personal temporal motion",
		"family":"motion", "signal_kind":"derived",
		"use":"Chest gesture windows from synchronized linear acceleration, gyroscope, and gravity",
		"limit":"Fixed builder requires Android types 1, 4, and 9; it derives linear acceleration as accelerometer minus gravity",
		"current_path":"LearningMotionCapture and native ixmnn motion surface"})
	row["required_sensor_types"] = MOTION_SENSOR_TYPES.duplicate()
	row["derivation"] = "accelerometer_minus_gravity"
	row["required_tensor"] = _motion_tensor()
	var hardware_states: Array[String] = []
	for type_id in MOTION_SENSOR_TYPES:
		for standard in standard_rows:
			if int(standard.get("sensor_type", -1)) == type_id:
				hardware_states.append(String(standard["hardware_status"]))
	if hardware_states.size() == 3 and hardware_states.all(func(value: String) -> bool: return value == "present"):
		row["hardware_status"] = "present"
		row["hardware_reason"] = "Complete inventory reports required types 1, 4, and 9"
	elif hardware_states.has("absent"):
		row["hardware_status"] = "absent"
		row["hardware_reason"] = "At least one required type among 1, 4, and 9 is absent"
	var surface: Dictionary = raw_surface if raw_surface is Dictionary else {}
	var surface_error := _motion_surface_error(surface)
	if surface_error == "":
		var capture := _motion_surface_disposition(surface)
		row["capture_status"] = capture["status"]
		row["capture_reason"] = capture["reason"]
	elif not surface.is_empty():
		row["capture_status"] = "invalid_contract"
		row["capture_reason"] = surface_error
	if _trainer_supports_motion(learning_capabilities):
		row["learning_model_status"] = "training_software_available"
		row["learning_model_reason"] = "Native training software declares the fixed motion schema; no trained or physically accepted model is implied"
	return row


static func _app_row(definition: Dictionary, raw_surface: Variant) -> Dictionary:
	var row := _base(definition)
	row["hardware_reason"] = "Not covered by the Android SensorManager inventory"
	if String(definition["input_id"]) == "touch":
		row["learning_model_status"] = "not_applicable"
		row["learning_model_reason"] = "Touch supplies explicit teaching input rather than an inferred recognition model"
	var surface: Dictionary = raw_surface if raw_surface is Dictionary else {}
	if not surface.is_empty():
		var capture := _surface_disposition(surface)
		row["capture_status"] = capture["status"]
		row["capture_reason"] = capture["reason"]
		if String(surface.get("hardware_status", "")) in ["present", "absent", "unknown", "not_applicable"]:
			row["hardware_status"] = String(surface["hardware_status"])
			row["hardware_reason"] = String(surface.get("hardware_reason", "Reported by the registered surface owner"))
	return row


static func _surface_disposition(surface: Dictionary) -> Dictionary:
	var permission := String(surface.get("permission_status", "unknown"))
	if permission == "denied":
		return {"status":"permission_denied", "reason":"The surface reports denied permission"}
	if String(surface.get("registration_status", "")) != "registered":
		return {"status":"unregistered", "reason":"The surface reports no registered capture adapter"}
	if String(surface.get("validation_status", "")) == "validated":
		return {"status":"registered_validated", "reason":"The registered surface reports capture validation"}
	return {"status":"registered_unvalidated", "reason":"A surface is registered, but capture is not validated"}


static func _sensor_capture_disposition(sensors: Array) -> Dictionary:
	var ids: Array[String] = []
	var value_schemas: Array[Dictionary] = []
	var registered := false
	var validated := false
	var denied := false
	var supported := false
	for value in sensors:
		if not value is Dictionary:
			continue
		var sensor: Dictionary = value
		ids.append(String(sensor.get("input_id", "")))
		if sensor.get("value_schema", null) is Dictionary:
			value_schemas.append((sensor["value_schema"] as Dictionary).duplicate(true))
		if String(sensor.get("permission_status", "")) == "denied": denied = true
		if String(sensor.get("disposition", "")) == "supported": supported = true
		if String(sensor.get("registration_status", "")) == "registered": registered = true
		if String(sensor.get("validation_status", "")) == "validated": validated = true
	if denied:
		return {"status":"permission_denied", "reason":"Sensor permission is denied", "native_input_ids":ids, "value_schemas":value_schemas}
	if registered and validated:
		return {"status":"registered_validated", "reason":"Native sensor capture is registered and validated", "native_input_ids":ids, "value_schemas":value_schemas}
	if registered:
		return {"status":"registered_unvalidated", "reason":"Native sensor capture is registered but unvalidated", "native_input_ids":ids, "value_schemas":value_schemas}
	if supported:
		return {"status":"unregistered", "reason":"Native adapter supports the sensor but has not registered capture", "native_input_ids":ids, "value_schemas":value_schemas}
	return {"status":"unsupported", "reason":"Native disposition does not support capture", "native_input_ids":ids, "value_schemas":value_schemas}


static func _motion_surface_error(surface: Dictionary) -> String:
	if surface.is_empty(): return "missing motion capture surface report"
	if String(surface.get("schema_id", "")) != MOTION_SCHEMA: return "motion schema_id mismatch"
	if String(surface.get("linear_acceleration_derivation", "")) != "accelerometer_minus_gravity":
		return "motion linear-acceleration derivation mismatch"
	var types: Variant = surface.get("required_sensor_types", surface.get("sensor_types", null))
	if types is Array:
		if (types as Array).size() != 3: return "motion sensor types must be exactly 1, 4, and 9"
		for index in 3:
			if not _json_int((types as Array)[index]) or int((types as Array)[index]) != MOTION_SENSOR_TYPES[index]:
				return "motion sensor types must be ordered exactly as 1, 4, and 9"
	else:
		var sensors: Variant = surface.get("sensors", null)
		if not sensors is Dictionary:
			return "motion sensor types must be explicitly reported"
		for key in ["accelerometer", "gyroscope", "gravity"]:
			if not (sensors as Dictionary).get(key, null) is Dictionary:
				return "motion sensor identities are incomplete"
		var expected := {"accelerometer":1, "gyroscope":4, "gravity":9}
		for key in expected:
			var sensor: Dictionary = (sensors as Dictionary)[key]
			if not bool(sensor.get("available", false)) or not _json_int(sensor.get("type", null)) \
					or int(sensor["type"]) != int(expected[key]):
				return "motion sensor identities must be accelerometer type 1, gyroscope type 4, and gravity type 9"
	if not surface.get("tensor", null) is Dictionary or not _valid_motion_tensor(surface["tensor"]):
		return "motion tensor contract mismatch"
	return ""


static func _motion_surface_disposition(surface: Dictionary) -> Dictionary:
	if surface.has("registration_status"):
		return _surface_disposition(surface)
	if bool(surface.get("available", false)):
		return {"status":"registered_unvalidated",
			"reason":"Native motion surface is available, but no physical capture validation is reported"}
	return {"status":"unregistered", "reason":"Native motion capture surface is unavailable"}


static func _motion_tensor() -> Dictionary:
	return {"dtype":"float32_le", "shape":[9, 100, 1], "layout":"CT1",
		"sample_count":100, "target_hz":50,
		"required_sensor_types":MOTION_SENSOR_TYPES.duplicate(),
		"linear_acceleration_derivation":"accelerometer_minus_gravity",
		"channels":MOTION_CHANNELS.duplicate()}


static func _valid_motion_tensor(tensor: Dictionary) -> bool:
	return tensor.get("shape", null) == [9, 100, 1] \
		and tensor.get("channels", null) == MOTION_CHANNELS \
		and tensor.get("required_sensor_types", null) == MOTION_SENSOR_TYPES \
		and String(tensor.get("linear_acceleration_derivation", "")) == "accelerometer_minus_gravity" \
		and String(tensor.get("dtype", "")) == "float32_le" \
		and String(tensor.get("layout", "")) == "CT1" \
		and _json_int(tensor.get("sample_count", null)) and int(tensor["sample_count"]) == 100 \
		and _json_int(tensor.get("target_hz", null)) and int(tensor["target_hz"]) == 50


static func _trainer_supports_motion(capabilities: Dictionary) -> bool:
	if not (bool(capabilities.get("available", false)) or String(capabilities.get("status", "")) == "available"):
		return false
	var schemas: Variant = capabilities.get("schemas", capabilities.get("supported_schemas", []))
	if not schemas is Array: return false
	var schema_supported := false
	for value in schemas:
		if value is String and String(value) == MOTION_SCHEMA: schema_supported = true
		if value is Dictionary and String((value as Dictionary).get("schema_id", "")) == MOTION_SCHEMA: schema_supported = true
	var architectures: Variant = capabilities.get("architectures", [])
	return schema_supported and architectures is Array \
		and (architectures as Array).has("ix64.temporal-cnn.v1")


static func _discovered_by_type(report: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if not report.get("sensors", null) is Array: return out
	for value in report["sensors"]:
		if not value is Dictionary or not _json_int((value as Dictionary).get("type", null)): continue
		var type_id := int((value as Dictionary)["type"])
		if not out.has(type_id): out[type_id] = []
		(out[type_id] as Array).append((value as Dictionary).duplicate(true))
	return out


static func _standard_by_type(report: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if not report.get("standard_types", null) is Array: return out
	for value in report["standard_types"]:
		if value is Dictionary and _json_int((value as Dictionary).get("type", null)):
			out[int((value as Dictionary)["type"])] = (value as Dictionary).duplicate(true)
	return out


static func _private_rows(report: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not report.get("sensors", null) is Array: return rows
	var ordinal := 0
	for value in report["sensors"]:
		if not value is Dictionary: continue
		var sensor: Dictionary = value
		if String(sensor.get("disposition", "")) != "unsupported_private": continue
		ordinal += 1
		rows.append({
			"input_id":"sensor.private.%d" % ordinal,
			"name":String(sensor.get("name", "Private sensor")),
			"family":"vendor", "signal_kind":"unknown",
			"planned_use":"None until accessible semantics are documented",
			"limit":"Vendor-private or privileged semantics remain unsupported",
			"current_path":"Android inventory only",
			"sensor_type":int(sensor.get("type", -1)),
			"native_input_ids":[String(sensor.get("input_id", ""))],
			"hardware_status":"present",
			"hardware_reason":"Reported by the complete Android sensor inventory",
			"capture_status":"unsupported",
			"capture_reason":"Native disposition is unsupported_private",
			"learning_model_status":"unsupported",
			"learning_model_reason":"Private sensor semantics are not an accepted learning contract",
		})
	return rows


## Future or platform-specific standard types stay visible even when this
## planned catalog has no semantic/model contract for them yet.
static func _unplanned_standard_rows(report: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not report.get("sensors", null) is Array: return rows
	var planned: Dictionary = {}
	for definition in STANDARD_INPUTS:
		planned[int(definition["type"])] = true
	var grouped: Dictionary = {}
	for value in report["sensors"]:
		if not value is Dictionary or not _json_int((value as Dictionary).get("type", null)): continue
		var sensor: Dictionary = value
		var type_id := int(sensor["type"])
		if planned.has(type_id) or String(sensor.get("disposition", "")) == "unsupported_private": continue
		if not grouped.has(type_id): grouped[type_id] = []
		(grouped[type_id] as Array).append(sensor)
	var type_ids: Array = grouped.keys()
	type_ids.sort()
	for type_value in type_ids:
		var type_id := int(type_value)
		var sensors: Array = grouped[type_id]
		var first: Dictionary = sensors[0]
		var capture := _sensor_capture_disposition(sensors)
		rows.append({
			"input_id":"sensor.unplanned_type.%d" % type_id,
			"name":String(first.get("type_name", first.get("name", "Android sensor type %d" % type_id))),
			"family":"unplanned_standard", "signal_kind":String(first.get("reporting_mode", "unknown")),
			"planned_use":"No personal-learning use is assigned",
			"limit":"Discovered standard type has no reviewed learning semantics in this catalog",
			"current_path":"Android SensorManager / %s inventory" % SENSOR_PLUGIN_VERSION,
			"sensor_type":type_id, "native_input_ids":capture["native_input_ids"],
			"hardware_status":"present",
			"hardware_reason":"Reported by the complete Android sensor inventory",
			"capture_status":capture["status"], "capture_reason":capture["reason"],
			"learning_model_status":"unsupported",
			"learning_model_reason":"No reviewed schema or personal model supports this type",
		})
	return rows


static func _valid_complete_sensor_report(report: Dictionary) -> bool:
	if String(report.get("status", "")) != "complete" \
			or String(report.get("provider", "")) != "android_sensor_manager" \
			or String(report.get("plugin_version", "")) != SENSOR_PLUGIN_VERSION \
			or not report.get("available", null) is bool or not bool(report["available"]) \
			or not _json_int(report.get("schema_version", null)) or int(report["schema_version"]) != 1 \
			or String(report.get("schema_id", "")) != SENSOR_SCHEMA \
			or not report.get("sensors", null) is Array \
			or not report.get("standard_types", null) is Array \
			or not report.get("foreground_only", null) is bool \
			or not report.get("limits", null) is Dictionary:
		return false
	var limits: Dictionary = report["limits"]
	if not (_json_int(limits.get("max_samples", null)) \
		and _json_int(limits.get("max_duration_ms", null)) \
		and _json_int(limits.get("max_rate_hz", null))):
		return false
	var seen_types: Dictionary = {}
	for value in report["standard_types"]:
		if not value is Dictionary:
			return false
		var standard: Dictionary = value
		if not _json_int(standard.get("type", null)) \
				or not standard.get("present", null) is bool \
				or not standard.get("sensor_ids", null) is Array \
				or not standard.get("disposition", null) is String:
			return false
		seen_types[int(standard["type"])] = true
	for type_id in range(1, 43):
		if not seen_types.has(type_id):
			return false
	return true


static func _json_int(value: Variant) -> bool:
	if value is int: return true
	if not value is float: return false
	return is_finite(float(value)) and floor(float(value)) == float(value)
