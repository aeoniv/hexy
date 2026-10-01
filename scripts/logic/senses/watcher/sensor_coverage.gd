class_name WatcherSensorCoverage
extends RefCounted

## Inventory is supplied by the native SensorManager adapter. Presence is
## never reported as validated capture or learned behavior.
const LEARNING_SOURCES := {1: "motion", 2: "magnetic", 4: "motion", 5: "light", 8: "proximity", 9: "motion"}
const NAMES := {1: "Accelerometer", 2: "Magnetometer", 3: "Orientation", 4: "Gyroscope", 5: "Light", 6: "Pressure", 8: "Proximity", 9: "Gravity", 10: "Linear acceleration", 11: "Rotation vector", 12: "Humidity", 13: "Ambient temperature", 14: "Uncalibrated magnetic field", 15: "Game rotation", 16: "Uncalibrated gyroscope", 17: "Significant motion", 18: "Step detector", 19: "Step counter", 20: "Geomagnetic rotation", 22: "Tilt", 25: "Pick-up gesture", 27: "Device orientation", 30: "Motion detection", 35: "Uncalibrated accelerometer", 36: "Hinge angle"}

static func summarize(inventory: Array) -> Array:
	var rows: Array = []
	var seen: Dictionary = {}
	for item in inventory:
		if not item is Dictionary:
			continue
		var type_id: int = int(item.get("type", -1))
		if type_id < 0:
			continue
		seen[type_id] = true
		var source: String = String(LEARNING_SOURCES.get(type_id, ""))
		var reason: String = "Live adapter exists; capture and skill require verification" if source != "" else "Present; no learning adapter in the current v3 contract"
		if type_id >= 65536:
			reason = "Vendor-specific sensor; semantics and app access not verified"
		if type_id in [18, 19]:
			reason = "Present; activity permission and event-learning adapter required"
		rows.append({"name": String(item.get("name", NAMES.get(type_id, "Sensor %d" % type_id))),
			"type": type_id, "learning_source": source, "status": "adapter_available" if source != "" else "unsupported",
			"reason": reason})
	for type_id in [1, 2, 4, 5, 6, 8, 9, 12, 13, 36]:
		if not seen.has(type_id):
			rows.append({"name": NAMES[type_id], "type": type_id, "learning_source": "",
				"status": "not_exposed", "reason": "Not exposed in this app's sensor inventory"})
	return rows
