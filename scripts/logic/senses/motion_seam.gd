extends RefCounted
## THE ONE SEAM FOR MOTION AND COMPASS (B13 slice 2). Every reading of the
## accelerometer, gyroscope, magnetometer and gravity under scripts/ goes
## through these four functions (tests/senses/test_motion_seam.gd pins that no
## other file calls Input for them).
##
## ON SCREEN: the engine's own value (Input), exactly as before -- a Vector3,
## the zero vector where the engine has no sensor (each caller already reads a
## zero vector as absent, never as a reading).
## OFF SCREEN: the engine stops being fed when the activity pauses, so the
## reading is the keep service's own sample (IxMnn.keep_sensors, already in the
## engine's units, axes and signs), handed in by the shell
## (scripts/integration/hand_ins.gd). A sensor the service does not read, no
## source, or a sample older than STALE_MS reads absent: null, never a stale
## vector passed as fresh and never a zero.
##
## Logic layer: this file loads nothing; the shell sets the two hand-ins.

## How old an off-screen sample may be and still count as now, ms.
const STALE_MS: int = 3000
const NAMES: Array[String] = ["accelerometer", "gyroscope", "magnetometer", "gravity"]

## The keep service's sample door: returns the JSON text of
## IxMnn.keep_sensors() (or, from a test's stand-in, the parsed Dictionary).
## Invalid: there is no native sample, so off screen every reading is absent.
static var sample_source: Callable = Callable()
## Whether the app is off screen now (the shell sets it at pause and resume).
static var off_screen: bool = false
## (cu1) THE REPLAYED SAMPLE: while the shell replays the beat rows the service
## kept off screen, each row's own sensors ({name: {x, y, z, age_ms}}, the age
## taken at that row's beat) stand in for the live door, so the STALE_MS rule
## is judged against the row's instant, not against now. {}: a slice stepped
## without senses (every reading absent). null: no replay, the live door.
static var replayed: Variant = null


## (cu1) The shell's replay: one row's sample (a Dictionary, {} for none).
static func replay_sample(sample: Variant) -> void:
	replayed = sample if sample is Dictionary else {}


## (cu1) The replay ended: the live door again.
static func end_replay() -> void:
	replayed = null


static func accelerometer() -> Variant:
	return _native("accelerometer") if off_screen else Input.get_accelerometer()


static func gyroscope() -> Variant:
	return _native("gyroscope") if off_screen else Input.get_gyroscope()


static func magnetometer() -> Variant:
	return _native("magnetometer") if off_screen else Input.get_magnetometer()


static func gravity() -> Variant:
	return _native("gravity") if off_screen else Input.get_gravity()


## The service's samples now: {name: {x, y, z, age_ms}}; {} with no source or
## an unreadable answer. The probe reads it whole (present, age).
static func native_samples() -> Dictionary:
	if replayed is Dictionary:
		return replayed
	if not sample_source.is_valid():
		return {}
	var raw: Variant = sample_source.call()
	var parsed: Variant = JSON.parse_string(raw) if raw is String else raw
	return parsed if parsed is Dictionary else {}


## How old the accelerometer sample is, ms: the service's own `age_ms` off
## screen; 0 on screen (the engine's value is read now).
static func accelerometer_age_ms() -> int:
	if not off_screen:
		return 0
	var s: Variant = native_samples().get("accelerometer")
	if s is Dictionary and s.get("age_ms") != null:
		return maxi(0, int(float(s["age_ms"])))
	return 0


## One sensor's native sample as a Vector3, or null: not read, malformed, or
## older than STALE_MS.
static func _native(name: String) -> Variant:
	var s: Variant = native_samples().get(name)
	if not (s is Dictionary):
		return null
	var d: Dictionary = s
	if d.get("age_ms") == null or float(d["age_ms"]) > float(STALE_MS):
		return null
	if d.get("x") == null or d.get("y") == null or d.get("z") == null:
		return null
	return Vector3(float(d["x"]), float(d["y"]), float(d["z"]))
