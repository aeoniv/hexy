extends SceneTree
## (rk1) THE PHONE'S LIGHT AND BATTERY (scripts/logic/senses/adapters/ixmnn_adapter.gd):
##   none      off Android (no node): lux null, battery {}; the senses' reading all null
##   lux       on screen the light door's value; before its first event (startup
##             default, -1: no light sensor) absent; off screen the keep row's lux
##   battery   {pct, charging} from the sticky battery door, polled once a minute;
##             no level: {}
##   tick      the senses' machine_reading carries lux, battery_pct, charging

const Adapter = preload("res://scripts/logic/senses/adapters/ixmnn_adapter.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")

var failed: bool = false


class FakeMnn:
	extends RefCounted
	var lux: String = '{"value": -1.0, "startup_default": true}'
	var batt: String = '{"value": 64.0, "plugged": true, "startup_default": false}'
	var batt_calls: int = 0
	func get_ambient_lux_sample() -> String:
		return lux
	func get_battery_level_sample() -> String:
		batt_calls += 1
		return batt


func _initialize() -> void:
	MotionSeam.off_screen = false
	MotionSeam.replayed = null
	var none = Adapter.new(null, true)
	check(none.lux() == null and none.battery(0).is_empty(), "none: no node, no light, no battery")
	var s = SensesScript.new()
	s.ixmnn = none
	check(s.machine_reading(0) == {"lux": null, "battery_pct": null, "charging": null}, "none: the senses' reading all absent")
	var f := FakeMnn.new()
	var a = Adapter.new(f, true)
	check(a.lux() == null, "lux: before the first event (or no light sensor) absent")
	f.lux = '{"value": 320.5, "startup_default": false}'
	check(a.lux() == 320.5, "lux: the light door's value on screen")
	MotionSeam.off_screen = true
	MotionSeam.sample_source = func() -> Variant: return {"lux": {"value": 12.0, "age_ms": 90000}}
	check(a.lux() == 12.0, "lux: off screen the keep row's lux, however old (on change only)")
	# A keep row's sensors as HexyKeepService.sensorsJson() writes them (JSON
	# text: the four sensors' {x, y, z, age_ms} first, then lux {value, age_ms}).
	var row_text: String = JSON.stringify({"accelerometer": {"x": 0.1, "y": 0.2, "z": -9.8, "age_ms": 40},
		"gravity": {"x": 0.0, "y": 0.0, "z": -9.81, "age_ms": 40}, "lux": {"value": 41.5, "age_ms": 2500}})
	MotionSeam.sample_source = func() -> Variant: return row_text
	check(a.lux() == 41.5, "lux: a row laid out as sensorsJson() writes it, as JSON text, gives its lux")
	MotionSeam.sample_source = func() -> Variant: return {}
	check(a.lux() == null, "lux: off screen with no light in the row: absent")
	MotionSeam.replay_sample({"lux": {"value": 7.0, "age_ms": 0}})
	MotionSeam.off_screen = false
	check(a.lux() == 7.0, "lux: in the replay the row's own lux")
	MotionSeam.end_replay()
	MotionSeam.sample_source = Callable()
	check(a.battery(1000) == {"pct": 64.0, "charging": true}, "battery: pct and charging from the battery door")
	f.batt = '{"value": 63.0, "plugged": false, "startup_default": false}'
	check(a.battery(30_000) == {"pct": 64.0, "charging": true} and f.batt_calls == 1, "battery: polled once a minute")
	check(a.battery(61_000) == {"pct": 63.0, "charging": false} and f.batt_calls == 2, "battery: the next minute's read")
	f.batt = '{"value": -1.0, "plugged": false, "startup_default": true}'
	check(a.battery(130_000).is_empty(), "battery: no level: absent")
	f.batt = '{"value": 80.0, "plugged": false, "startup_default": false}'
	s.ixmnn = Adapter.new(f, true)
	check(s.machine_reading(0) == {"lux": 320.5, "battery_pct": 80.0, "charging": false}, "tick: the senses carry lux, battery_pct, charging")
	s.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
