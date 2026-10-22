extends SceneTree
## OWN TEST (gd4): THE READERS (scripts/logic/senses/readers.gd) and the ixmnn doors
## they read (ixmnn_adapter.gd: proximity, pressure, the sensor inventory, ixmnn/11).
## Fakes in this test only.
##   convert   each reader's raw value -> its row channels (practice.gd WIDTH), its
##             card text in its unit, its cell level
##   rows      the fast readers on every row, the slow ones from a 1 s cache; a
##             reader with no value writes null (a gap, never an invented value)
##   view      ok = the phone has the source, live = a value now, why when not
##   proof     one "reader <sense> ok=<bool> unit=<u> why=<..>" per sense, ASCII unit
##   adapter   proximity near below the sensor's own range (or 3 cm without one),
##             nothing before the first event; pressure in hPa; the inventory's types
##   widths    practice.gd WIDTH == skill_record.gd WIDTH (the share gate's copy)

const Readers = preload("res://scripts/logic/senses/readers.gd")
const Adapter = preload("res://scripts/logic/senses/adapters/ixmnn_adapter.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const SkillRecord = preload("res://scripts/logic/journal/skill_record.gd")

var failed: bool = false


class FakeMnn:
	extends RefCounted
	var prox: String = '{"value": 5.0, "startup_default": true, "max_range": 5.0}'
	var baro: String = '{"value": -1.0, "startup_default": true, "present": false}'
	var inv: String = '[{"type": 1}, {"type": 5}, {"type": 8}, {"type": 8}]'
	var inv_calls: int = 0
	func get_proximity_sample() -> String:
		return prox
	func get_pressure_sample() -> String:
		return baro
	func get_sensor_inventory_json() -> String:
		inv_calls += 1
		return inv


func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failed = true


func _initialize() -> void:
	MotionSeam.off_screen = false
	MotionSeam.replayed = null
	_test_convert()
	_test_rows()
	_test_adapter()
	check(PracticeScript.WIDTH == SkillRecord.WIDTH, "the share gate's widths are practice.gd's (%s)" % str(SkillRecord.WIDTH))
	for n in Readers.FAST + Readers.SLOW:
		check(PracticeScript.WIDTH.has(n), "%s: a skill sense of practice.gd" % n)
	quit(1 if failed else 0)


func _test_convert() -> void:
	check(absf(float(Readers.channels_of("light", 300.0)) - (log(310.0) / log(10.0) / 4.0 - 0.25)) < 1e-5, "light: log10(10 + lux) / 4 - 0.25")
	check(float(Readers.channels_of("light", 8.0)) < 0.07, "light: the sensor's dark steps (0..8 lx) stay near 0")
	check(float(Readers.channels_of("light", 0.0)) == 0.0 and Readers.channels_of("light", null) == null, "light: dark 0, none null")
	check(Readers.channels_of("near", {"cm": 0.0, "near": true}) == 1.0 and Readers.channels_of("near", {"cm": 5.0, "near": false}) == 0.0, "near: 1 near, 0 far")
	var t: Variant = Readers.channels_of("tilt", Vector3(0.0, -9.8, 0.0))
	check(t is Array and (t as Array).size() == 3 and is_equal_approx(float(t[1]), -0.5), "tilt: the unit gravity x 0.5, three channels (%s)" % str(t))
	check(Readers.channels_of("tilt", Vector3.ZERO) == null, "tilt: no gravity, none")
	check(Readers.channels_of("baro", 1013.2) == 1013.2 and Readers.channels_of("baro", -1.0) == null, "baro: hPa; a negative is none")
	check(is_equal_approx(float(Readers.channels_of("steps", 96.0)), 0.8), "steps: cadence / 120")
	check(is_equal_approx(float(Readers.channels_of("loc", 250.0)), 0.25), "loc: metres / 1000")
	check(Readers.channels_of("pose", {"upright": 0.8, "face": true}) == [0.8, 1.0] and Readers.channels_of("pose", {}) == null, "pose: [upright, face]")
	check(Readers.channels_of("peer", 2) == 0.5, "peer: count / 4")
	check(Readers.text_of("light", 12.4) == "12 lx" and Readers.text_of("near", {"cm": 0.0, "near": true}) == "near · 0 cm", "card: lx, near / far with cm")
	check(Readers.text_of("tilt", Vector3(0.0, 9.8, 0.0)) == "180°" and Readers.text_of("baro", 1001.04) == "1001.0 hPa", "card: degrees, hPa")
	check(Readers.text_of("steps", 100.0) == "100 steps/min" and Readers.text_of("loc", 12.0) == "12 m" and Readers.text_of("peer", 1) == "1 near", "card: steps/min, m, near")
	check(Readers.text_of("clock", 7.5) == "07:30" and Readers.text_of("clock", 23.99) == "23:59", "card: the clock hh:mm")
	check(Readers.text_of("pose", {"upright": 0.9, "face": false, "posture": "upright"}) == "upright · no face", "card: the pose's posture and face")
	check(Readers.level_of("tilt", Vector3(0.0, -9.8, 0.0)) == 0.0 and Readers.level_of("near", {"near": true}) == 1.0, "level: tilt by its angle, near 1")


func _test_rows() -> void:
	var r = Readers.new()
	var lux: Array = [300.0]
	var steps_reads: Array = [0]
	var steps_src: Callable = func() -> Variant:
		steps_reads[0] += 1
		return 90.0
	r.sources = {"light": func() -> Variant: return lux[0], "near": func() -> Variant: return {}, "steps": steps_src}
	r.present = {"light": func() -> String: return "", "near": func() -> String: return "", "baro": func() -> String: return "no barometer on this phone"}
	var row: Dictionary = r.row(1000)
	check(row.has("light") and row.has("near") and row.has("tilt") and row.has("baro") and row.has("steps") and row.has("pose"), "a row carries every held sense's key (%s)" % str(row.keys()))
	check(absf(float(row.light) - 0.373) < 0.01 and row.near == null and row.baro == null, "light read; near with no event and no barometer: null, a gap")
	check(is_equal_approx(float(row.steps), 0.75), "steps: the slow cache (%s)" % str(row.steps))
	lux[0] = 3.0
	var row2: Dictionary = r.row(1063)
	check(float(row2.light) < 0.2 and steps_reads[0] == 1, "the fast reader on every row; the slow one not before 1 s (reads %d)" % steps_reads[0])
	r.row(2100)
	check(steps_reads[0] == 2, "the slow reader again after 1 s")
	var v: Dictionary = r.view()
	check(bool(v.light.ok) and bool(v.light.live) and String(v.light.text) == "3 lx" and String(v.light.unit) == "lx", "view: light ok, live, '3 lx' (%s)" % str(v.light))
	check(bool(v.near.ok) and not bool(v.near.live) and String(v.near.why) == "no reading yet", "view: near present, no reading yet")
	check(not bool(v.baro.ok) and String(v.baro.why) == "no barometer on this phone", "view: a phone with no barometer says so")
	check(not bool(v.loc.ok) and String(v.loc.why).begins_with("no reader"), "view: a reader with no source: not ok, why")
	var lines: Array = r.proof_lines()
	check(lines.size() == Readers.NAMES.size() and lines.size() == 11, "one proof line per sense (%d)" % lines.size())
	check(lines.has("reader light ok=true unit=lx why=reading") and lines.has("reader baro ok=false unit=hPa why=no barometer on this phone"), "the line: reader <sense> ok=<bool> unit=<u> why=<..> (%s)" % str(lines.slice(2, 6)))
	var rx: RegEx = RegEx.create_from_string("^reader [a-z]+ ok=(true|false) unit=[ -~]+ why=[ -~]+$")
	check(lines.all(func(l): return rx.search(String(l)) != null), "every line ASCII and in the format")


func _test_adapter() -> void:
	var none = Adapter.new(null, true)
	check(none.proximity().is_empty() and none.pressure() == null and none.sensor_types().is_empty(), "no plugin: no proximity, no pressure, no inventory")
	var f := FakeMnn.new()
	var a = Adapter.new(f, true)
	check(a.proximity().is_empty(), "proximity: nothing before the first event")
	f.prox = '{"value": 5.0, "startup_default": false, "max_range": 5.0}'
	check(a.proximity() == {"cm": 5.0, "max_cm": 5.0, "near": false}, "proximity: at its range, far")
	f.prox = '{"value": 0.0, "startup_default": false, "max_range": 5.0}'
	check(bool(a.proximity().near), "proximity: under its range, near")
	f.prox = '{"value": 3.0, "startup_default": false, "max_range": 5.0}'
	check(not bool(a.proximity().near), "(gd6) proximity: 3 of 5 cm, over half its range: far")
	f.prox = '{"value": 1.0, "startup_default": false}'
	check(bool(a.proximity().near), "proximity: an older answer without max_range, near under 3 cm")
	check(a.pressure() == null, "pressure: no barometer (startup default)")
	f.baro = '{"value": 1009.25, "startup_default": false, "present": true}'
	check(a.pressure() == 1009.25, "pressure: hPa")
	MotionSeam.off_screen = true
	check(a.pressure() == null and a.proximity().is_empty(), "off screen: neither (the listeners are let go)")
	MotionSeam.off_screen = false
	check(a.sensor_types() == [1, 5, 8] and a.sensor_types() == [1, 5, 8] and f.inv_calls == 1, "the inventory's types, read once")
