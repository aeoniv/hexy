extends SceneTree

const Coverage := preload("res://scripts/logic/senses/watcher/sensor_coverage.gd")

func _initialize() -> void:
	# Pure inventory-contract checks, never physical-sensor test evidence.
	var rows: Array = Coverage.summarize([
		{"type": 5, "name": "Light"}, {"type": 6, "name": "Pressure"},
		{"type": 65686, "name": "Private folding angle"}])
	var failures := 0
	if rows[0].status != "adapter_available" or rows[0].learning_source != "light": failures += 1
	if rows[1].status != "unsupported" or rows[1].learning_source != "": failures += 1
	if rows[2].status != "unsupported" or rows[2].learning_source != "": failures += 1
	var hinge_absent := false
	for row in rows:
		if row.type == 36 and row.status == "not_exposed": hinge_absent = true
	if not hinge_absent: failures += 1
	if Coverage.summarize([null, "bad", {"type": -1}]).size() != 10: failures += 1
	print("Sensor coverage: 5 checks, failures=", failures)
	quit(0 if failures == 0 else 1)
