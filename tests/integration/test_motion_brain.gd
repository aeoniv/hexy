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
##   - on the real pack, every tick: the bearing and the motion of that
##     second are the brain's inputs -- its latched halteres (bearing, accel,
##     yaw rate) and the connectome's input vector (the compass cosine over the
##     eight EPG wedges at the fused bearing, the giant fibre's shock, the P-EN
##     yaw drive) -- and the compass drive turns when the compass turns, by the
##     2 s pull; with no compass, no turn and
##     no shock the same detectors read nothing.
## Every file the rings write is in this test's own scratch folder.

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const Msg = preload("res://scripts/logic/floor/msg.gd")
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
	_inputs_on_the_real_pack()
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
## `accel_at` gives frame k's accelerometer; `bearing` the compass (< 0: none);
## `gyro` the gyroscope over the whole second.
func _second(ring: Object, clock: Clock, accel_at: Callable, bearing: float, gyro: Vector3 = Vector3.ZERO) -> Dictionary:
	for k in range(FRAMES):
		Input.set_accelerometer(accel_at.call(k))
		Input.set_gyroscope(gyro)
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


## What this slice hands the real pack, read where the connectome reads it:
## the halteres the brain latched from the tick's frames, and the input
## vector of its last cell step (built from the last frame of the second).
## The settled heading on the real pack is tested by the brain slice.
func _inputs_on_the_real_pack() -> void:
	print("--- motion and compass into the real pack's inputs, every tick ---")
	if not FileAccess.file_exists(REAL_PACK.path_join("weights.csr")):
		check(false, "the real pack is in the app at %s" % REAL_PACK)
		return
	FlyConnectomeScript.override_pack_dir = REAL_PACK
	CharacterScript.msg_schema = Msg
	_t = 6_000_000
	var clock: Clock = Clock.fake(_t)
	var ring = _ring(clock)
	var fb: Object = ring.brain.character.fly_brain
	check(String(ring.brain.character.ffbrain_tier()) == "real", "the real FlyWire pack is the brain")
	check(fb._role("sensory_gf").size() > 0 and _wedges(fb) == 8, "the pack names the giant fibre's input and eight EPG compass wedges")
	# The controls: no compass, no turn, a still phone -- the detectors read
	# nothing, on a second the connectome really stepped (the first beat steps
	# nothing: no time has passed yet).
	var out: Dictionary = _second(ring, clock, _still, -1.0)
	var steps: int = int(fb._cell_steps)
	out = _second(ring, clock, _still, -1.0)
	check(int(fb._cell_steps) > steps, "a second with no compass: the connectome stepped (%d cell steps)" % (int(fb._cell_steps) - steps))
	var drive: Vector2 = _compass_drive(fb)
	check(out.compass == null and out.heading == null and is_nan(float(fb._sketch._heading_deg)) and drive.length() < 1e-5,
		"no compass: no bearing latched, no compass drive in the inputs (%.6f), the heading reads absent" % drive.length())
	var absent_body: Dictionary = ring.brain.character.body_msg(_t)
	check(Msg.validate(absent_body) and absent_body.get("heading_rad") is float and is_nan(float(absent_body.heading_rad)),
		"the real-pack body message carries an absent bearing without a compass")
	check(absf(_mean_input(fb, "sensory_gf")) < 0.01 and _pen_drive(fb) == 0.0,
		"a still phone with no turn: no shock (%.4f) and no yaw drive (%.4f) in the inputs" % [_mean_input(fb, "sensory_gf"), _pen_drive(fb)])
	# Each tick, the bearing of that second: latched, and the cosine over the
	# eight wedges points at the fused bearing (b4f decision A: the gyro turns
	# it at once, the compass pulls it with the original's 2 s); it turns with
	# the compass by that pull.
	var turned: Array = []
	for bearing in [0.0, 90.0, 225.0]:
		var before: float = float(fb.bearing_rad)
		for s in range(2):
			steps = int(fb._cell_steps)
			out = _second(ring, clock, _still, bearing)
			drive = _compass_drive(fb)
			var at: float = fposmod(rad_to_deg(drive.angle()), 360.0)
			var fused: float = fposmod(rad_to_deg(float(fb.bearing_rad)), 360.0)
			var body: Dictionary = ring.brain.character.body_msg(_t)
			check(body.get("heading_rad") is float and _err(rad_to_deg(float(body.heading_rad)), fused) < 0.001,
				"the real-pack body message sends the fused bearing")
			check(int(fb._cell_steps) > steps and absf(float(fb._sketch._heading_deg) - bearing) < 0.5
				and drive.length() > 0.01 and _err(at, fused) < 1.0,
				"tick at bearing %.0f: stepped, latched %.1f, the compass drive points at %.1f, the fused bearing %.1f (strength %.3f)" % [bearing, float(fb._sketch._heading_deg), at, fused, drive.length()])
			turned.append(at)
		if not is_nan(before):
			var e0: float = _err(fposmod(rad_to_deg(before), 360.0), bearing)
			var e2: float = _err(float(turned[turned.size() - 1]), bearing)
			check(e2 < e0 and e2 <= e0 * exp(-(2.0 - 0.063) / 2.0) + 3.0,
				"the inputs turn when the compass turns, by the 2 s pull: %.1f deg off at the switch, %.1f after 2 s" % [e0, e2])
	# Motion, each tick: a push held over the second is the giant fibre's
	# shock; a turn is the yaw rate and the P-EN drive.
	var push: Vector3 = Vector3(0.0, 0.0, -15.0)
	out = _second(ring, clock, func(_k: int) -> Vector3: return push, 225.0, Vector3(0.0, 0.5, 0.0))
	var want_gf: float = FlyConnectomeScript.INJECT_GAIN * clampf(absf(push.length() - 9.81) / 15.0, 0.0, 1.0)
	check(fb._sketch._accel.is_equal_approx(push) and absf(_mean_input(fb, "sensory_gf") - want_gf) < 0.01,
		"a push held for the tick: accel latched %s, the giant fibre's input %.3f (the shock says %.3f)" % [str(fb._sketch._accel), _mean_input(fb, "sensory_gf"), want_gf])
	check(is_equal_approx(float(fb._sketch._yaw_rate), 0.5) and _pen_drive(fb) > 0.0,
		"a turn of 0.5 rad/s: the yaw rate latched (%.2f) and the P-EN drive in the inputs (%.4f)" % [float(fb._sketch._yaw_rate), _pen_drive(fb)])
	out = _second(ring, clock, _still, 225.0)
	check(fb._sketch._accel.is_equal_approx(GRAVITY) and absf(_mean_input(fb, "sensory_gf")) < 0.01 and _pen_drive(fb) == 0.0,
		"the next still tick: the push and the turn are gone from the inputs")
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	CharacterScript.msg_schema = null


## The eight EPG compass wedges the pack names.
static func _wedges(fb: Object) -> int:
	var n: int = 0
	for w in range(8):
		if fb._role("sensory_epg_w%d" % w).size() > 0:
			n += 1
	return n


## The mean input of a role's cells in the last cell step.
static func _mean_input(fb: Object, role: String) -> float:
	var idx: PackedInt32Array = fb._role(role)
	var input: PackedFloat32Array = fb._input
	var sum: float = 0.0
	for i in idx:
		sum += input[i]
	return sum / float(idx.size()) if idx.size() > 0 else NAN


## The compass drive in the inputs: the eight wedges' means as a population
## vector (wedge w at w * 45 degrees clockwise from north, as the read-out
## puts it). A uniform tonic cancels; only a bearing gives it a direction.
static func _compass_drive(fb: Object) -> Vector2:
	var v: Vector2 = Vector2.ZERO
	for w in range(8):
		var m: float = _mean_input(fb, "sensory_epg_w%d" % w)
		v += m * Vector2(cos(float(w) * PI * 0.25), sin(float(w) * PI * 0.25))
	return v


## The P-EN yaw drive in the inputs: the sum of its cells' magnitudes.
static func _pen_drive(fb: Object) -> float:
	var sum: float = 0.0
	var input: PackedFloat32Array = fb._input
	for side in ["l", "r"]:
		for w in range(8):
			for i in fb._role("sensory_pen_%s_w%d" % [side, w]):
				sum += absf(input[i])
	return sum


static func _err(a: float, b: float) -> float:
	return absf(fposmod(a - b + 180.0, 360.0) - 180.0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
