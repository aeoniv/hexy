extends SceneTree
## OWN TEST (build-order step B3; D32, AC-P4j): MOTION AND COMPASS REACH THE
## BRAIN EVERY TICK, through the real senses path: the engine's own sensors
## (Input.set_accelerometer / gyroscope / magnetometer / gravity, the calls a
## phone's sensors answer through) -> the live senses' 16 Hz rows -> the
## ring's halteres frames -> Character.bus_tick, each frame lived over its own
## interval -> the fly brain.
##   - on the real FlyWire pack the app carries: a phone lying still gives no
##     startle; one jolt (one 62 ms frame of shock) gives exactly one;
##   - the brain's heading follows the compass with the original's 2 s time
##     constant (FlyBrain.feed, 1 - e^(-t/2)), on the brain tier that carries
##     that pull (the sketch circuits, which run when no pack is installed);
##   - with no compass the heading reads absent, never a made-up north; a
##     compass that goes quiet makes it absent again;
##   - on the real pack the bearing reaches the brain's ring every tick; how
##     far its bump follows is printed (INFO), measured, not asserted (see the
##     B3 report).
## Every file the rings write is in this test's own scratch folder.

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Scratch = preload("res://tests/support/scratch.gd")

const REAL_PACK: String = "res://packs/ffbrain-flywire-v2"
## The live senses read at most 16 rows a second (62.5 ms apart): 15 frames
## of 63 ms, then the tick.
const FRAME_MS: int = 63
const FRAMES: int = 15
const GRAVITY: Vector3 = Vector3(0.0, 0.0, -9.8)

var failed: bool = false
var _dir: String = ""
var _t: int = 0


func _initialize() -> void:
	_dir = Scratch.make("motion_brain")
	check(_dir != "", "the test's own scratch folder (%s)" % _dir)
	ActionsScript.skills_path = _dir.path_join("skills.json")
	ActionsScript.practice_path = _dir.path_join("practice.json")
	ActionsScript.leave_path = _dir.path_join("leave.json")
	ActionsScript.needs_path = _dir.path_join("needs.json")
	ActionsScript.places_path = _dir.path_join("places.json")
	ConfigScript.save_path = _dir.path_join("hexy.cfg")
	IdentityScript.config_path = _dir.path_join("identity.cfg")
	Consents.set_path(_dir.path_join("consents.json"))
	FlyConnectomeScript.bundled_install_root = _dir.path_join("models")
	_jolt_on_the_real_pack()
	_heading_pull_sketch()
	_heading_on_the_real_pack()
	Input.set_accelerometer(Vector3.ZERO)
	Input.set_gyroscope(Vector3.ZERO)
	Input.set_magnetometer(Vector3.ZERO)
	Input.set_gravity(Vector3.ZERO)
	FlyConnectomeScript.override_pack_dir = ""
	FlyConnectomeScript.bundled_install_root = "user://models"
	ActionsScript.skills_path = "user://skills.json"
	ActionsScript.practice_path = "user://practice_log.json"
	ActionsScript.leave_path = "user://leave.json"
	ActionsScript.needs_path = "user://needs.json"
	ActionsScript.places_path = "user://places.json"
	ConfigScript.save_path = ConfigScript.SAVE_PATH
	IdentityScript.config_path = IdentityScript.CONFIG_PATH
	Consents.set_path("")
	Clock.use(null)
	check(Scratch.remove(_dir), "the scratch folder is removed again")
	quit(1 if failed else 0)


func _ring(clock: Clock) -> Object:
	var ring = Ring.new(_dir.path_join("receipts.json"), clock)
	ring.has_motion_sensors = true
	ring.actions.live.has_motion_sensors = true
	return ring


## A field whose flat-pose bearing is `deg` (clockwise from north).
static func _field(deg: float) -> Vector3:
	var r: float = deg_to_rad(deg)
	return Vector3(-30.0 * sin(r), 30.0 * cos(r), -40.0)


## One second of the phone: FRAMES frames read by the live senses, then the tick.
## `accel_at` gives frame k's accelerometer; `bearing` the compass (< 0: none).
func _second(ring: Object, clock: Clock, accel_at: Callable, bearing: float) -> Dictionary:
	for k in range(FRAMES):
		Input.set_accelerometer(accel_at.call(k))
		Input.set_gyroscope(Vector3.ZERO)
		Input.set_gravity(GRAVITY)
		Input.set_magnetometer(_field(bearing) if bearing >= 0.0 else Vector3.ZERO)
		_t += FRAME_MS
		clock.advance_ms(FRAME_MS)
		ring.actions.live.poll(_t)
	_t += 1000 - FRAMES * FRAME_MS
	clock.advance_ms(1000 - FRAMES * FRAME_MS)
	return ring.tick(_t)


func _still(_k: int) -> Vector3:
	return GRAVITY


func _jolt_on_the_real_pack() -> void:
	print("--- a jolt and a still phone, on the real pack ---")
	if not FileAccess.file_exists(REAL_PACK.path_join("weights.csr")):
		check(false, "the real pack is in the app at %s (nothing was stepped)" % REAL_PACK)
		return
	FlyConnectomeScript.override_pack_dir = REAL_PACK
	_t = 2_000_000
	var clock: Clock = Clock.fake(_t)
	var ring = _ring(clock)
	var ch: Object = ring.brain.character
	check(String(ch.ffbrain_tier()) == "real", "the real FlyWire pack is the brain (%s)" % ch.ffbrain_why())
	var startles: Array = [0]
	ch.fly_brain.startled.connect(func(_i: float, _r: String) -> void: startles[0] += 1)
	var frames: Array = [0]
	var out: Dictionary = {}
	for s in range(8):
		out = _second(ring, clock, _still, 30.0)
		frames[0] += int(ring.actions.live.rows_between(_t - 1000, _t).size())
	check(startles[0] == 0, "8 s of a phone lying still: no startle (%d)" % startles[0])
	check(int(ch.brain_steps()) > 8 * 10, "every motion frame was lived by the brain (%d brain beats for 8 ticks)" % int(ch.brain_steps()))
	var jolt: Callable = func(k: int) -> Vector3: return GRAVITY + Vector3(0.0, 0.0, -20.0) if k == 7 else GRAVITY
	out = _second(ring, clock, jolt, 30.0)
	for s in range(3):
		out = _second(ring, clock, _still, 30.0)
	check(startles[0] == 1, "one jolt (one 63 ms frame at 2.9 g): exactly one startle (%d)" % startles[0])
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""


## The sketch tier carries the original's pull: after t s of a held bearing
## 90 degrees off, the heading is 90 * e^(-t/2) from it.
func _heading_pull_sketch() -> void:
	print("--- the heading follows the compass, 2 s time constant ---")
	_t = 4_000_000
	var clock: Clock = Clock.fake(_t)
	var ring = _ring(clock)
	var ch: Object = ring.brain.character
	check(String(ch.ffbrain_tier()) == "sketch", "no pack installed here: the sketch circuits, which carry the 2 s pull")
	var out: Dictionary = _second(ring, clock, _still, -1.0)
	check(out.compass == null and out.heading == null and String(out.heading_why).contains("no compass"),
		"no compass: the heading reads absent, never a made-up north (%s)" % str(out.heading_why))
	for s in range(8):
		out = _second(ring, clock, _still, 0.0)
	check(out.compass != null and absf(float(out.compass)) < 0.5, "the compass needle reads the bearing (%s)" % str(out.compass))
	var h0: float = _err(float(out.heading), 0.0)
	check(h0 < 2.0, "held at north for 8 s: the heading sits on it (%.2f deg off)" % h0)
	var errs: Array = []
	for s in range(6):
		out = _second(ring, clock, _still, 90.0)
		errs.append(_err(float(out.heading), 90.0))
	check(absf(float(out.compass) - 90.0) < 0.5, "a quarter turn: the needle is there at once (%.1f)" % float(out.compass))
	# The first frame at 90 lands 63 ms into the first second.
	for i in [1, 3, 5]:
		var t_s: float = float(i + 1) - 0.063
		var want: float = 90.0 * exp(-t_s / 2.0)
		check(absf(float(errs[i]) - want) < 3.0,
			"after %.2f s the heading is %.1f deg off (the 2 s pull says %.1f)" % [t_s, float(errs[i]), want])
	for s in range(3):
		out = _second(ring, clock, _still, -1.0)
	check(out.heading == null and String(out.heading_why).contains("quiet"),
		"the compass goes quiet: the heading reads absent again (%s)" % str(out.heading_why))
	ring.close()


func _heading_on_the_real_pack() -> void:
	print("--- the compass into the real pack's ring ---")
	if not FileAccess.file_exists(REAL_PACK.path_join("weights.csr")):
		check(false, "the real pack is in the app at %s" % REAL_PACK)
		return
	FlyConnectomeScript.override_pack_dir = REAL_PACK
	_t = 6_000_000
	var clock: Clock = Clock.fake(_t)
	var ring = _ring(clock)
	var ch: Object = ring.brain.character
	var out: Dictionary = _second(ring, clock, _still, -1.0)
	check(out.heading == null and out.compass == null, "the real pack with no compass: the heading reads absent")
	var line: String = ""
	for bearing in [0.0, 90.0]:
		for s in range(4):
			out = _second(ring, clock, _still, bearing)
			line += " %.0f->%.0f" % [bearing, float(out.heading)]
	check(is_equal_approx(float(ch.fly_brain._sketch._heading_deg), 90.0) and out.heading != null,
		"the bearing reaches the real pack's ring every tick (latched %.1f)" % float(ch.fly_brain._sketch._heading_deg))
	print("INFO: real pack, bearing -> heading each second:%s" % line)
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""


static func _err(a: float, b: float) -> float:
	return absf(fposmod(a - b + 180.0, 360.0) - 180.0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
