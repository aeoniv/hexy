extends Node
## (s7 actions) THE LIVE ADD-ONS: what this build can truly read on a phone
## with no native plugin, sampled on one clock, at RATE_HZ.
##
##   body   Input.get_accelerometer() + Input.get_gyroscope() (the engine's
##          own sensors; project.godot enables them). On a platform without
##          them (anything but Android/iOS) the reading is ABSENT -- a desktop
##          reads zero, and zero would be "lying perfectly still".
##   sound  the microphone through the engine's own audio input:
##          AudioStreamMicrophone on a muted bus carrying an AudioEffectCapture
##          (mute is applied after a bus's effects, so the capture hears the
##          room and the speaker hears nothing). Opened ONLY by open_mic(),
##          which the shell calls only while the microphone is granted AND a
##          sound skill or a shared act holds it (D34, build-order step B3:
##          the grant alone never opens it); needs audio/driver/enable_input
##          in project.godot and, on Android, RECORD_AUDIO. No frames from the
##          platform -> absent, with why.
##   compass the tilt-compensated bearing of Input.get_magnetometer() over
##          Input.get_gravity(), through the one heading formula
##          (SenseGeomagnetic.heading_of, Geo.heading_deg), on the same rows
##          (B3: the shell hands each row's motion and bearing to the brain).
##          No field -> null, never a made-up north.
##          The level is the RMS of the captured frames in dBFS, mapped
##          FLOOR_DB..0 dB -> 0..1 (theta 0.5 = -30 dBFS). NOT FROM THE
##          RECORDS: the mapping is this port's, owner to confirm.
## Nothing else is read here: sight (camera), place (location) and people
## (the mesh) are not this node's.
##
## BODY, the line-3 reading, from these rows (body_reading): movement over
## the last BODY_WINDOW_MS = mean | |a| - g | / 1.6 + mean |gyro| / 1.2,
## clamped 0..1 -- the scale Senses.stillness() reads its filter on (jerk/1.6
## + gyro/1.2), averaged over a second of 16 Hz rows instead of one instant
## every period_ms, so one quiet instant inside a walk does not read "still".
## Fewer than BODY_MIN_ROWS motion rows in the window: absent.
##
## THE ROWS. Each poll that is due appends one row {t_ms, motion: [ax, ay, az,
## gx, gy, gz] | null, sound: float | null, heading: degrees | null} to a ring
## of RING_S seconds and
## emits `sampled(row)`. Learn records from these rows; Teach scores the last
## window of them. A row never carries an invented channel: a channel with no
## reading is null in that row.
##
## THE CLOCK. poll(now_ms) is the only writer; the shell calls it on the
## ring's tick and, while this node is in the tree, _process calls it with
## Clock.now_ms() -- the one clock, the same the app hands the ring. A poll
## earlier than 1/RATE_HZ after the last row is a no-op.
##
## TEST SEAMS (the SensorSource provider pattern): motion_provider -> {accel:
## Vector3, gyro: Vector3, heading?: degrees, or magnet + gravity: Vector3} or
## {} for none; sound_provider -> float level 0..1 or null. With a provider
## set, the device is not read at all.

const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
signal sampled(row: Dictionary)

const RATE_HZ: float = 16.0
const RING_S: float = 30.0
const FLOOR_DB: float = -60.0
const MIC_BUS: String = "HexyMic"
## A mic that delivered no frame for this long after opening reads absent.
const MIC_SILENT_MS: int = 2000
## A level older than this is no reading: the frames stopped.
const MIC_STALE_MS: int = 1000
const GRAVITY: float = 9.80665
const BODY_WINDOW_MS: int = 1000
const BODY_MIN_ROWS: int = 8

var motion_provider: Callable = Callable()
var sound_provider: Callable = Callable()
## (gd4) The held senses' channels for each row (readers.gd row(now_ms) -> {light,
## near, tilt, baro, steps, loc, pose, peer}), merged into the row; none: no such keys.
var extra_provider: Callable = Callable()
## Whether this platform has motion sensors at all (the ring's own gate).
var has_motion_sensors: bool = OS.has_feature("android") or OS.has_feature("ios")

## The row ring: a fixed array written at _head, _count rows held (no
## pop_front on the hot path).
const RING_CAP: int = int(RING_S * RATE_HZ) + 16
var _rows: Array = []
var _head: int = 0
var _count: int = 0
## Whether the last captured frames were all exactly zero (a muted or
## zero-filling input: silence from the platform, not a measured 0).
var _mic_zero: bool = false
var _last_ms: int = -1
var _mic_player: AudioStreamPlayer = null
var _mic_capture: AudioEffectCapture = null
var _mic_bus: int = -1
var _mic_opened_ms: int = -1
var _mic_frame_ms: int = -1
var _mic_level: float = 0.0
var _mic_why: String = "the microphone is not open (Allow all)"


func _ready() -> void:
	set_process(true)


func _process(_delta: float) -> void:
	poll(Clock.now_ms())


func _exit_tree() -> void:
	close_mic()


# -- the microphone -------------------------------------------------------------

## Open the engine's audio input. Called by the shell only after the person
## allowed it. {ok, reason}; ok means the capture is running, not that a
## frame has arrived (sound_reading says that).
func open_mic() -> Dictionary:
	if _mic_player != null:
		return {"ok": true, "reason": "already open"}
	if sound_provider.is_valid():
		_mic_why = ""
		return {"ok": true, "reason": "provider"}
	if not bool(ProjectSettings.get_setting("audio/driver/enable_input", false)):
		_mic_why = "audio input is disabled in the project (audio/driver/enable_input)"
		return {"ok": false, "reason": _mic_why}
	if not is_inside_tree():
		_mic_why = "the live senses are not in the scene tree yet"
		return {"ok": false, "reason": _mic_why}
	_mic_bus = AudioServer.bus_count
	AudioServer.add_bus(_mic_bus)
	AudioServer.set_bus_name(_mic_bus, MIC_BUS)
	AudioServer.set_bus_mute(_mic_bus, true)
	_mic_capture = AudioEffectCapture.new()
	AudioServer.add_bus_effect(_mic_bus, _mic_capture)
	_mic_player = AudioStreamPlayer.new()
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = MIC_BUS
	add_child(_mic_player)
	_mic_player.play()
	_mic_opened_ms = Clock.now_ms()
	_mic_frame_ms = -1
	_mic_zero = false
	_mic_why = ""
	return {"ok": true, "reason": "opened"}


func close_mic() -> void:
	if _mic_player != null:
		_mic_player.stop()
		_mic_player.free()
		_mic_player = null
	if _mic_bus >= 0 and _mic_bus < AudioServer.bus_count and AudioServer.get_bus_name(_mic_bus) == MIC_BUS:
		AudioServer.remove_bus(_mic_bus)
	_mic_bus = -1
	_mic_capture = null
	_mic_opened_ms = -1
	_mic_frame_ms = -1
	_mic_zero = false
	_mic_why = "the microphone is closed"


func mic_open() -> bool:
	return _mic_player != null or (sound_provider.is_valid() and _mic_why == "")


## Drain the capture: RMS of every frame since the last read, in dBFS.
func _read_mic(now_ms: int) -> void:
	if _mic_capture == null:
		return
	var n: int = _mic_capture.get_frames_available()
	if n <= 0:
		return
	ingest_frames(_mic_capture.get_buffer(n), now_ms)


## One batch of captured frames (stereo), stamped `now_ms`: the level is
## their RMS in dBFS. A batch of exact zeros is remembered as zero frames,
## never turned into a measured silence.
func ingest_frames(buf: PackedVector2Array, now_ms: int) -> void:
	if buf.is_empty():
		return
	var acc: float = 0.0
	for f in buf:
		acc += (f.x * f.x + f.y * f.y) * 0.5
	var rms: float = sqrt(acc / float(buf.size()))
	_mic_zero = rms == 0.0
	if not _mic_zero:
		_mic_level = clampf((linear_to_db(rms) - FLOOR_DB) / -FLOOR_DB, 0.0, 1.0)
	_mic_frame_ms = now_ms


# -- readings -------------------------------------------------------------------

## {value, source} or {absent: reason}.
func sound_reading(now_ms: int) -> Dictionary:
	if sound_provider.is_valid():
		if _mic_why != "":
			return {"absent": _mic_why}
		var v: Variant = sound_provider.call()
		if v == null:
			return {"absent": "the microphone delivered no level"}
		return {"value": clampf(float(v), 0.0, 1.0), "source": "microphone"}
	if _mic_player == null:
		return {"absent": _mic_why}
	if _mic_frame_ms < 0:
		if _mic_opened_ms >= 0 and Clock.now_ms() - _mic_opened_ms > MIC_SILENT_MS:
			return {"absent": "the microphone is open but the platform delivered no audio frames"}
		return {"absent": "the microphone is opening"}
	if now_ms - _mic_frame_ms > MIC_STALE_MS:
		return {"absent": "no audio frames for %.1f s" % (float(now_ms - _mic_frame_ms) / 1000.0)}
	if _mic_zero:
		return {"absent": "the microphone delivers silence: zero frames"}
	return {"value": _mic_level, "source": "microphone"}


## Line 3 from the last second of rows: {value, source} or {absent}.
func body_reading(now_ms: int) -> Dictionary:
	var lin: float = 0.0
	var rot: float = 0.0
	var n: int = 0
	for r in rows_between(now_ms - BODY_WINDOW_MS, now_ms):
		var m: Variant = (r as Dictionary).get("motion")
		if not (m is Array) or (m as Array).size() != 6:
			continue
		var a: Vector3 = Vector3(float(m[0]), float(m[1]), float(m[2]))
		var g: Vector3 = Vector3(float(m[3]), float(m[4]), float(m[5]))
		lin += absf(a.length() - GRAVITY)
		rot += g.length()
		n += 1
	if n < BODY_MIN_ROWS:
		return {"absent": "no motion rows in the last second"}
	var v: float = clampf((lin / float(n)) / 1.6 + (rot / float(n)) / 1.2, 0.0, 1.0)
	return {"value": v, "source": "accelerometer+gyroscope"}


## The compass bearing now, degrees clockwise from north, or null: from the
## provider's heading (or its magnet + gravity), else the engine's
## magnetometer and gravity through the one heading formula.
func _heading_now() -> Variant:
	var mag: Vector3 = Vector3.ZERO
	var grav: Vector3 = Vector3.ZERO
	if motion_provider.is_valid():
		var r: Variant = motion_provider.call()
		if not (r is Dictionary):
			return null
		var d: Dictionary = r
		if d.get("heading") != null:
			return fposmod(float(d["heading"]), 360.0)
		mag = d.get("magnet", Vector3.ZERO)
		grav = d.get("gravity", Vector3.ZERO)
	else:
		if not has_motion_sensors:
			return null
		# (B13 slice 2) the one seam; absent off screen reads no heading.
		var mag_v: Variant = MotionSeam.magnetometer()
		var grav_v: Variant = MotionSeam.gravity()
		if not (mag_v is Vector3):
			return null
		mag = mag_v
		grav = grav_v if grav_v is Vector3 else Vector3.ZERO
	if mag.length_squared() <= 0.01:
		return null  # no field: the engine's "no sensor" answer
	var hd: float = SenseGeomagnetic.heading_of(mag, grav)
	return hd if hd >= 0.0 else null


## The motion row [ax, ay, az, gx, gy, gz] or null when there is none.
func _motion_now() -> Variant:
	var accel: Vector3 = Vector3.ZERO
	var gyro: Vector3 = Vector3.ZERO
	if motion_provider.is_valid():
		var r: Variant = motion_provider.call()
		if not (r is Dictionary) or not (r as Dictionary).has("accel"):
			return null
		accel = (r as Dictionary)["accel"]
		gyro = (r as Dictionary).get("gyro", Vector3.ZERO)
	else:
		if not has_motion_sensors:
			return null
		# (B13 slice 2) the one seam; an absent accelerometer is no row.
		var accel_v: Variant = MotionSeam.accelerometer()
		var gyro_v: Variant = MotionSeam.gyroscope()
		if not (accel_v is Vector3):
			return null
		accel = accel_v
		gyro = gyro_v if gyro_v is Vector3 else Vector3.ZERO
		if accel.length_squared() <= 0.01:
			return null  # the engine's "no sensor" answer, not a reading
	return [accel.x, accel.y, accel.z, gyro.x, gyro.y, gyro.z]


## The trace starts afresh: no row, the next poll is due at once. The shell calls
## it at the first on-screen read after an off-screen run.
func reset_trace() -> void:
	_rows = []
	_head = 0
	_count = 0
	_last_ms = -1


## One row when one is due. Returns the row appended, or {} when none was.
func poll(now_ms: int) -> Dictionary:
	if _last_ms >= 0 and float(now_ms - _last_ms) < 1000.0 / RATE_HZ:
		return {}
	_last_ms = now_ms
	_read_mic(now_ms)
	var s: Dictionary = sound_reading(now_ms)
	var row: Dictionary = {
		"t_ms": now_ms,
		"motion": _motion_now(),
		"sound": float(s["value"]) if s.has("value") else null,
		"heading": _heading_now(),
	}
	if extra_provider.is_valid():
		var extra: Variant = extra_provider.call(now_ms)
		if extra is Dictionary:
			for k in (extra as Dictionary):
				if not row.has(k):
					row[k] = (extra as Dictionary)[k]
	if _rows.size() < RING_CAP:
		_rows.resize(RING_CAP)
	_rows[_head] = row
	_head = (_head + 1) % RING_CAP
	_count = mini(_count + 1, RING_CAP)
	sampled.emit(row)
	return row


## The rows with t_ms in [from_ms, to_ms], oldest first.
## Walks back from the newest row and stops at the first older than from_ms.
func rows_between(from_ms: int, to_ms: int) -> Array:
	var out: Array = []
	for k in range(_count):
		var r: Dictionary = _rows[(_head - 1 - k + RING_CAP) % RING_CAP]
		var t: int = int(r["t_ms"])
		if t < from_ms:
			break
		if t <= to_ms:
			out.append(r)
	out.reverse()
	return out


func row_count() -> int:
	return _count
