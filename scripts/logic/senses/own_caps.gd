extends RefCounted

## B7 OWN CAPS -- what THIS phone can really do, stated for PairRelation.
##
## One key per need in PairRelation.LINE_ACTIVITIES (motion, camera, haptic,
## audio, mesh), each read off a real availability signal the app already
## has. Nothing is assumed: a door with no reader, no plugin, no consent or
## no permission is false. The dictionary rides to peers via Wmn.set_own_caps.
##
##   motion <- organs.consented("imu") (BODY consent, HexySenses) AND a real
##             accel/gyro reading in Senses.telemetry_from_input() (which
##             leaves a zero/absent sensor out).
##   camera <- IxBodyAdapter.why_unavailable(): plugin + VISION consent + CAMERA
##             permission.
##   audio  <- MicBandFeed.why_unavailable(): plugin + VOICE consent +
##             RECORD_AUDIO permission.
##   haptic <- IxVoice pulse_available() = Android Vibrator.hasVibrator().
##   mesh   <- Wmn started with at least one mesh transport.
##
## "plugin_busy" (another reader holds the lens/mic right now) still counts:
## the door is present and permitted, only contended this instant.

const NEEDS: Array[String] = ["motion", "camera", "haptic", "audio", "mesh"]
const REASON_BUSY := "plugin_busy"


## Pure: every argument may be null (-> that need is false).
static func from_senses(organs: Object, telemetry: Dictionary, camera: Object,
		mic: Object, voice: Object, wmn: Object) -> Dictionary:
	return {
		"motion": _motion(organs, telemetry),
		"camera": _door_ok(camera),
		"haptic": _vibrator(voice),
		"audio": _door_ok(mic),
		"mesh": _mesh(wmn),
	}


## Read the phone and tell wmn, only when the answer changed. Returns the caps.
static func state(wmn: Object, organs: Object, senses: Object, camera: Object,
		mic: Object, voice: Object) -> Dictionary:
	var telemetry: Dictionary = {}
	if senses != null and senses.has_method("telemetry_from_input"):
		telemetry = senses.telemetry_from_input()
	var caps := from_senses(organs, telemetry, camera, mic, voice, wmn)
	if wmn != null and wmn.has_method("set_own_caps") and wmn.own_caps() != caps:
		wmn.set_own_caps(caps)
	return caps


static func _motion(organs: Object, telemetry: Dictionary) -> bool:
	if organs == null or not organs.has_method("consented"):
		return false
	if not bool(organs.consented("imu")):
		return false
	return telemetry.has("accel") or telemetry.has("gyro")


static func _door_ok(door: Object) -> bool:
	if door == null or not door.has_method("why_unavailable"):
		return false
	var why := String(door.why_unavailable())
	return why == "" or why == REASON_BUSY


static func _vibrator(voice: Object) -> bool:
	if voice == null or not voice.has_method("_call"):
		return false
	return bool(voice._call("pulse_available", [], false))


static func _mesh(wmn: Object) -> bool:
	if wmn == null or not wmn.has_method("started") or not bool(wmn.started()):
		return false
	var fabric: Variant = wmn.get("fabric")
	return fabric is Object and fabric != null and int(fabric.transport_count()) > 0
