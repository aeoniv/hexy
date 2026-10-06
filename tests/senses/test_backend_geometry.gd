extends SceneTree

## B1-B4 -- THE LIVING GRAPH, MADE TRUTHFUL (docs/plans/brief-2026-09-25/
## backend-geometry-fixes.md).
##   B1  the compass rides the halteres Sense and pulls the central complex.
##   B2  one heading formula: HexySenses, the telemetry dict and the
##       geomagnetic Sense agree with Geo.heading_deg, flat and tilted.
##   B4  the lamina's high-pass is dt-correct: a 3.5 s beat still sees motion.
##   B3  the circadian clock advances with the wall clock, shifted by the
##       phone's clock_offset_h handed in from the gauge.
##
## Every millisecond, field and frame here is one this file chose.
##
## PORT SPLIT (s3 senses): the checks that publish through HexySenses' organ
## doors onto a real HexyTopic or route a HexyMsg Sense into the brain
## (scripts/core/senses.gd door half, scripts/core/topic.gd, msg.gd; mesh,
## not ported) are the deferred part tests/test_backend_geometry_bus.gd:
## all of B1 (9 checks), B2's imu/telemetry/sense agreement loop (3) and B3's
## told-hour pair (2). B2's tilt and no-gravity checks, B3's wall clock and
## gauge offset, and B4 run here.

const GeoScript = preload("res://scripts/logic/senses/geo.gd")
const FlyBrainScript = preload("res://scripts/logic/brain/fly_brain.gd")
const FlyOpticLobeScript = preload("res://scripts/logic/brain/fly_optic_lobe.gd")
const GeomagneticScript = preload("res://scripts/logic/senses/machine/geomagnetic.gd")

const T0: int = 1_700_000_000_000_000_000
const BEAT_S: float = 3.5
const FLAT_GRAV := Vector3(0.0, 0.0, -9.8)
const CELLS: int = 16

var failures: int = 0
var _wall: float = 0.0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST BACKEND GEOMETRY (B1-B4) ---")
	Consents.use_path("user://test_backend_geometry_consents.json")
	Consents.clear()
	Consents.remember(Consents.BODY, true)
	_test_b2_one_heading_formula()
	_test_b4_flow_survives_the_beat()
	_test_b3_clock_follows_the_wall()
	Consents.clear()
	if failures == 0:
		print("--- ALL BACKEND GEOMETRY TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- BACKEND GEOMETRY TESTS FAILED: ", failures, " ---\n")
		quit(1)


## A horizontal field whose flat-pose heading is `deg` (clockwise from north).
## Flat, face up, the phone's top is north when the field comes out of +Y; a
## phone turned clockwise by `deg` sees that field rotated counter-clockwise.
static func _field_for(deg: float, dip_z: float = 0.0) -> Vector3:
	var r: float = deg_to_rad(deg)
	return Vector3(-30.0 * sin(r), 30.0 * cos(r), dip_z)


static func _ang_dist(a: float, b: float) -> float:
	return absf(fposmod(a - b + PI, TAU) - PI)


func _test_b2_one_heading_formula() -> void:
	print("\n[B2] one heading formula, flat and tilted")
	## The phone pitched 15 deg and rolled 10 deg: device vectors are the flat
	## ones seen through the inverse of that rotation.
	var tilt := (Basis(Vector3.RIGHT, deg_to_rad(15.0)) * Basis(Vector3.UP, deg_to_rad(10.0))).inverse()
	## Pitch and roll do not turn the phone: the tilted bearing is the flat one.
	var tilted_hd: float = GeomagneticScript.heading_of(tilt * _field_for(30.0, -45.0), tilt * FLAT_GRAV)
	check(absf(tilted_hd - 30.0) < 0.5, "tilt-compensated: tilted still reads 30 deg (%.2f)" % tilted_hd)
	## No gravity reading: taken as flat, which is the old path minus its mirror.
	var no_grav: float = GeomagneticScript.heading_of(_field_for(30.0), Vector3.ZERO)
	check(absf(no_grav - 30.0) < 0.01, "no gravity reading reads as flat (%.2f)" % no_grav)
	var mirrored: float = fposmod(rad_to_deg(atan2(-_field_for(30.0).x, -_field_for(30.0).y)), 360.0)
	check(absf(mirrored - 30.0) > 1.0, "and the dropped formula really was a mirror (%.2f)" % mirrored)


static func _stripe(centre: float, width: float) -> Array:
	var out: Array = []
	for x in range(CELLS):
		var d: float = (float(x) - centre) / maxf(width, 0.001)
		out.append(exp(-0.5 * d * d))
	return out


func _test_b4_flow_survives_the_beat() -> void:
	print("\n[B4] a 3.5 s beat still sees motion")
	check(BEAT_S > FlyOpticLobeScript.LAMINA_TAU_SEC, "the beat is longer than the lamina's tau")
	var left = FlyOpticLobeScript.new()
	var c: float = 11.0
	for i in range(5):
		left.step(BEAT_S, _stripe(c, 2.0))
		c -= 0.6
	check(left.vx < -0.01, "a stripe moving left reads leftward flow at D=3500 ms (vx=%.4f)" % left.vx)
	var right = FlyOpticLobeScript.new()
	c = 4.0
	for i in range(5):
		right.step(BEAT_S, _stripe(c, 2.0))
		c += 0.6
	check(right.vx > 0.01, "and moving right reads rightward (vx=%.4f)" % right.vx)
	var still = FlyOpticLobeScript.new()
	for i in range(5):
		still.step(BEAT_S, _stripe(8.0, 2.0))
	check(absf(still.vx) < 1e-4, "a still frame at the same beat still says nothing (vx=%.5f)" % still.vx)


func _test_b3_clock_follows_the_wall() -> void:
	print("\n[B3] the clock advances with the wall, shifted by the gauge")
	var brain = FlyBrainScript.new()
	_wall = 9.0
	brain.wall_hour_fn = func() -> float: return _wall
	brain.bus_tick(BEAT_S)
	check(absf(brain.circadian_clock.solar_hour - 9.0) < 1e-4,
		"the first beat reads the wall (%.3f)" % brain.circadian_clock.solar_hour)
	_wall = 10.5
	brain.bus_tick(BEAT_S)
	check(absf(brain.circadian_clock.solar_hour - 10.5) < 1e-4,
		"and solar_hour advances with it (%.3f)" % brain.circadian_clock.solar_hour)

	## THE OFFSET IS HANDED IN from the gauge, which the brain never imports.
	var gauge := HexyGauge.new()
	gauge.data["clock_offset_h"] = 2.0
	brain.clock_offset_h = float(gauge.get_field("clock_offset_h", 0.0))
	brain.bus_tick(BEAT_S)
	check(absf(brain.circadian_clock.solar_hour - 8.5) < 1e-4,
		"a +2 h offset shifts it back two hours (%.3f)" % brain.circadian_clock.solar_hour)
	check(absf(brain.circadian_clock.solar_hour - gauge.internal_hour(_wall)) < 1e-4,
		"the same hour HexyGauge.internal_hour names")
	_wall = 1.0
	brain.bus_tick(BEAT_S)
	check(absf(brain.circadian_clock.solar_hour - 23.0) < 1e-4,
		"and wraps the circle (%.3f)" % brain.circadian_clock.solar_hour)

	## Two phones, one wall: the day-phase delta is the offset delta.
	var other = FlyBrainScript.new()
	other.wall_hour_fn = func() -> float: return _wall
	other.clock_offset_h = -1.5
	other.bus_tick(BEAT_S)
	var delta: float = fposmod(other.circadian_clock.solar_hour - brain.circadian_clock.solar_hour, 24.0)
	check(absf(delta - 3.5) < 1e-4, "two phones differ by their offsets (%.3f h)" % delta)

	## The real clock, unseamed.
	var live = FlyBrainScript.new()
	live.bus_tick(BEAT_S)
	var t: Dictionary = Time.get_time_dict_from_system()
	var sys: float = float(t["hour"]) + float(t["minute"]) / 60.0 + float(t["second"]) / 3600.0
	check(_ang_dist(deg_to_rad(live.circadian_clock.solar_hour * 15.0), deg_to_rad(sys * 15.0)) < deg_to_rad(0.5),
		"unseamed, it reads the system wall clock (%.3f vs %.3f)" % [live.circadian_clock.solar_hour, sys])
