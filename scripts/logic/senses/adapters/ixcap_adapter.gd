class_name IxCapAdapter
extends PluginAdapter

## N11 STEP 2 — THE CAMERA DOOR TO `IxCap`: the back camera's shutter, opened on
## the ROOM'S clock rather than this phone's.
##
## SIGNAL SINK. `ixcap/7` admits to a first frame with `cap_started(path,
## t_first_ns)` and to a finished take with `cap_done`; the only synchronous
## questions are about its own state. The shutter is a SCHEDULE: a room instant
## comes in ([shutter_at]), the shared `ChirpClock` turns it into a local one
## (`room_ms == local_ms + offset_ms()`), and [tick] opens the lens the moment
## the local clock reaches it. Two phones fed the same room instant name the
## same take and open within the clock's spread of each other.
##
## THE CAMERA SURFACE (`android_plugin/ixcap/.../IxCap.kt`, ixcap/7).
## SongStore owns pick_audio and its two signals.
##
##   methods  plugin_version, available, has_permission, prepare,
##            prepare_lens(lens), record(sid), stop_record, release, recording,
##            take_dir, cap_now_nanos, cap_intrinsics, cap_lock_state,
##            export_take(take_id, path), export_frame(take_id, at_ms, path)
##   signals  cap_ready(), cap_started(path, t_first_ns), cap_done(path, bytes, duration_ms,
##            t_first_ns), cap_exported(take, where),
##            cap_frame_exported(sid, path, presentation_ms, ok), cap_fault(why)
##
## WHERE IT GOES: `hexy_capture` has no sink of its own in this app yet — no
## `Senses.sample_*` takes a take. So this seam EMITS: [shutter_opened] with the
## first frame's instant on BOTH clocks (local ns and room ms), [take_done],
## [fault]. `hexy_together_sight` (N11 step 5.3) is the intended listener.
##
## GATES: plugin_unavailable -> consent_missing (`vision`) -> permission_denied
## -> plugin_busy (a take already rolling).

const SINGLETON := "IxCap"
const REQUIRES := "ixcap/7"
const TAG := "hexy_senses.cap"
const REAL := "camerax-video"
const MOCK := "none"

const CONSENT_VISION := "vision"
const PERMISSION := "CAMERA"
const LENS_MAIN := "main"

const REASON_OK := "ok"
const REASON_PLUGIN := "plugin_unavailable"
const REASON_CONSENT := "consent_missing"
const REASON_PERMISSION := "permission_denied"
const REASON_BUSY := "plugin_busy"
const REASON_PREPARING := "camera_preparing"
const REASON_NOT_ARMED := "camera_not_armed"
const REASON_TIMEOUT := "camera_prepare_timeout"
const REASON_BOOKED := "shutter_already_booked"
const REASON_LATE := "shutter_instant_passed_%d_ms_ago"
const PREPARE_TIMEOUT_MS := 5000

## A room instant further in the past than this is a shutter that was missed,
## not one to open late: two phones "together" a second apart are not together.
const LATE_MS := 1000

const LOG_KEY := "hexy.cap"

const METHODS := {
	"plugin_version": 0,
	"available": 0,
	"has_permission": 0,
	"prepare": 0,
	"prepare_lens": 1,
	"record": 1,
	"stop_record": 0,
	"release": 0,
	"recording": 0,
	"take_dir": 0,
	"cap_now_nanos": 0,
	"cap_intrinsics": 0,
	"cap_lock_state": 0,
	"export_take": 2,
	"export_frame": 3,
	"trim_take": 5,
}

const SIGNALS := ["cap_ready", "cap_started", "cap_done", "cap_exported", "cap_frame_exported", "cap_trimmed", "cap_fault"]

signal shutter_opened(sid: String, t_first_ns: int, room_ms: int)
signal take_done(path: String, bytes: int, duration_ms: int, t_first_ns: int)
signal frame_exported(sid: String, path: String, presentation_ms: int, ok: bool)
signal fault(why: String)
## (gd6) one gallery copy (IxCap.export_take): ok and "<relative path>/<name>", or not ok and why.
signal export_done(ok: bool, where: String)
## (gd6) one cut copy (IxCap.trim_take): the copy's path, its first and last kept sample
## (ms into the source; the first is a keyframe), ok.
signal trimmed(sid: String, path: String, cut_start_ms: int, cut_stop_ms: int, ok: bool)

## (pv3) Handshaken plugin pointer from the shell; construction opens nothing.
static var native: Object = null

var _override: Object = null
var _consent: Callable = Callable()
## The shared clock: anything with `offset_ms() -> int`. `ChirpClock` here.
var _clock: Object = null
## `func() -> int` local ms; defaults to the port clock. Injected so a test is exact.
var _now_ms: Callable = Callable()
var _armed := false
var _preparing := false
var _prepare_started_ms := 0
var _prepare_generation := 0
var _connected: Object = null

## The pending shutter, or empty: `{sid, room_ms, local_ms}`.
var pending: Dictionary = {}
var rolling_sid := ""
var last_fault := ""
var sig_prints: Dictionary = {}


func _init(override: Object = null) -> void:
	super._init(REQUIRES, TAG, REAL, MOCK)
	_override = override


func bind_deps(consent: Callable, clock: Object = null, now_ms: Callable = Callable()) -> void:
	_consent = consent
	_clock = clock
	_now_ms = now_ms


func singleton_name() -> String:
	return SINGLETON


func present() -> bool:
	if _override != null:
		return true
	return native != null


func fetch() -> Object:
	if _override != null:
		return _override
	return native


func plugin() -> Object:
	if node() != null:
		return node()
	return attach()


func _call(method: String, args: Array = [], fallback: Variant = null) -> Variant:
	if not METHODS.has(method):
		push_error("ixcap: refused an unknown method '%s' — ixcap/7 has no such door" % method)
		return fallback
	if args.size() != int(METHODS[method]):
		push_error("ixcap: '%s' takes %d argument(s), got %d"
			% [method, int(METHODS[method]), args.size()])
		return fallback
	var got: Object = plugin()
	if got == null:
		return fallback
	if _override != null and not got.has_method(method):
		return fallback
	var out: Variant = got.callv(method, args)
	return fallback if out == null else out


func _plugin_version() -> String:
	return String(_call("plugin_version", [], ""))


func _sig_once(kind: String, detail: String = "") -> void:
	if sig_prints.has(kind):
		return
	sig_prints[kind] = 1
	print(LOG_KEY, " sig ", kind, "" if detail == "" else " " + detail)


# ── gates ────────────────────────────────────────────────────────────────────

func vision_consent() -> bool:
	if _consent.is_valid():
		return bool(_consent.call(CONSENT_VISION))
	return true


func has_permission() -> bool:
	return bool(_call("has_permission", [], false))


func why_unavailable() -> String:
	if plugin() == null:
		return REASON_PLUGIN
	if not vision_consent():
		return REASON_CONSENT
	if not has_permission():
		return REASON_PERMISSION
	if rolling_sid != "" or bool(_call("recording", [], false)):
		return REASON_BUSY
	return ""


func availability() -> Dictionary:
	var why := why_unavailable()
	if why == "":
		return {"ok": true, "reason": REASON_OK}
	return {"ok": false, "reason": why}


# ── arming: explicitly prepare the camera ──────────────────────────────────────

func arm(lens: String = LENS_MAIN) -> bool:
	_check_prepare_timeout()
	if _armed:
		return true
	if _preparing:
		last_fault = REASON_PREPARING
		return false
	var why := why_unavailable()
	if why != "":
		last_fault = why
		print(LOG_KEY, " arm ok=false version=", _plugin_version(), " (", why, ")")
		return false
	_connect_signals()
	if _connected == null or not _connected.has_signal("cap_ready"):
		last_fault = "camera_ready_signal_missing"
		_disconnect_signals()
		return false
	_preparing = true
	_prepare_started_ms = local_now_ms()
	_prepare_generation += 1
	last_fault = REASON_PREPARING
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.create_timer(float(PREPARE_TIMEOUT_MS) / 1000.0).timeout.connect(
			_on_prepare_timer.bind(_prepare_generation), CONNECT_ONE_SHOT)
	_call("prepare_lens", [lens])
	print(LOG_KEY, " arm waiting version=", _plugin_version(), " calls=prepare_lens")
	return _armed


func _on_prepare_timer(generation: int) -> void:
	if generation == _prepare_generation and _preparing:
		_fail_preparation(REASON_TIMEOUT)


func _check_prepare_timeout() -> void:
	if _preparing and local_now_ms() - _prepare_started_ms >= PREPARE_TIMEOUT_MS:
		_fail_preparation(REASON_TIMEOUT)


func _fail_preparation(why: String) -> void:
	_preparing = false
	_armed = false
	_prepare_generation += 1
	pending = {}
	last_fault = why
	_call("release", [])
	fault.emit(why)


func disarm() -> void:
	if not _armed and not _preparing and rolling_sid == "":
		return
	_prepare_generation += 1
	_preparing = false
	if rolling_sid != "":
		_call("stop_record", [])
	_call("release", [])
	_disconnect_signals()
	pending = {}
	rolling_sid = ""
	_armed = false
	print(LOG_KEY, " disarm ok=true calls=stop_record, release")


## The finalized take is no longer rolling. Release only after its requested still is done.
func release_after_take() -> void:
	if rolling_sid != "":
		return
	_call("release", [])
	_disconnect_signals()
	pending = {}
	_armed = false


func is_armed() -> bool:
	_check_prepare_timeout()
	return _armed


# ?? the clock ????????????????????????????????????????????????????????????????

func local_now_ms() -> int:
	if _now_ms.is_valid():
		return int(_now_ms.call())
	return Clock.now_ms()


func clock_offset_ms() -> int:
	if _clock == null:
		return 0
	return int(_clock.offset_ms())


## room -> local, the one conversion: `room_ms == local_ms + offset_ms()`.
func local_of_room_ms(room_ms: int) -> int:
	return room_ms - clock_offset_ms()


func room_of_local_ms(local_ms: int) -> int:
	return local_ms + clock_offset_ms()


## (gd6, build 726: the peer-facing shot_take said err_ms=27796264) THE CAMERA'S
## STAMPS ARE ON System.nanoTime, NOT ON THIS CLOCK. The gap is measured once per
## bind (cap_now_nanos against local_now_ms, cam_deck.gd _measure_cap_base);
## a plugin that cannot say its clock (0) leaves the stamp as it is, and a stamp
## that still lands more than PLAUSIBLE_MS from now is taken at its arrival.
const PLAUSIBLE_MS := 60000
var _cap_gap_ms: Variant = null
var _first_ns: int = -1
var _first_local_ms: int = 0


func _measure_cap_gap() -> void:
	var theirs: int = int(_call("cap_now_nanos", [], 0))
	_cap_gap_ms = (theirs / 1_000_000 - local_now_ms()) if theirs > 0 else null


## A camera stamp (ns on the plugin's clock) as this phone's local ms.
func local_of_cap_ns(t_ns: int) -> int:
	if t_ns == _first_ns and _first_ns >= 0:
		return _first_local_ms
	var ms: int = t_ns / 1_000_000 - (int(_cap_gap_ms) if _cap_gap_ms != null else 0)
	if absi(ms - local_now_ms()) > PLAUSIBLE_MS:
		return local_now_ms()
	return ms


## A camera stamp as the room's ms.
func room_of_cap_ns(t_ns: int) -> int:
	return room_of_local_ms(local_of_cap_ns(t_ns))


## The take's name, from the room instant, so every phone calls it the same.
static func sid_for(room_ms: int) -> String:
	return "take_%d" % room_ms


# ── the shutter ──────────────────────────────────────────────────────────────

## BOOK A SHUTTER at a room instant. Refused behind a shut gate, when a shutter
## is already booked, or when the instant is already [LATE_MS] gone. Returns
## the sid it will open under, or "".
func shutter_at(room_ms: int) -> String:
	_check_prepare_timeout()
	if not _armed:
		if last_fault == "":
			last_fault = REASON_NOT_ARMED
		return ""
	# (gd6, build 720: "" with no fault said nothing) every refusal names itself
	if not pending.is_empty():
		last_fault = REASON_BOOKED
		return ""
	var why := why_unavailable()
	if why != "":
		last_fault = why
		return ""
	var local_ms := local_of_room_ms(room_ms)
	if local_now_ms() - local_ms > LATE_MS:
		last_fault = REASON_LATE % (local_now_ms() - local_ms)
		return ""
	pending = {"sid": sid_for(room_ms), "room_ms": room_ms, "local_ms": local_ms}
	return String(pending["sid"])


## (gd6) MOVE a booked, not yet open shutter to another room instant (the starter's
## shared rebook). "" when nothing is booked, it already rolls, or the new one is refused.
func rebook(room_ms: int) -> String:
	if pending.is_empty() or rolling_sid != "":
		return ""
	var was: Dictionary = pending
	pending = {}
	var sid := shutter_at(room_ms)
	if sid == "":
		pending = was
	return sid


## Open the shutter NOW on the room's clock: the same as booking the current
## room instant, for the phone that leads.
func shutter_now() -> String:
	return shutter_at(room_of_local_ms(local_now_ms()))


## Called every frame (or from a timer). Opens the pending shutter once the
## local clock reaches its instant; a booked shutter never fires early.
func tick() -> bool:
	_check_prepare_timeout()
	if not _armed or pending.is_empty():
		return false
	if local_now_ms() < int(pending["local_ms"]):
		return false
	var sid := String(pending["sid"])
	pending = {}
	if why_unavailable() != "":
		return false
	rolling_sid = sid
	_call("record", [sid])
	return true


func close_shutter() -> void:
	pending = {}
	if rolling_sid == "":
		return
	_call("stop_record", [])


func is_rolling() -> bool:
	return rolling_sid != ""


func take_dir() -> String:
	return String(_call("take_dir", [], ""))


func export_take(sid: String, path: String) -> void:
	if sid == "" or path == "":
		return
	_call("export_take", [sid, path])


## A small still from a real recorded frame, scaled on the phone before it can
## enter the mesh. The plugin returns no image buffer through JNI.
func export_frame(sid: String, at_ms: int, path: String) -> bool:
	if sid == "" or at_ms < 0 or path == "":
		return false
	return bool(_call("export_frame", [sid, at_ms, path], false))


## (gd6) Cut the take at `src` to [start_ms, stop_ms] (ms into it) into `out`, on the
## phone; the answer comes as `trimmed`. False when no plugin can cut.
func trim_take(sid: String, src: String, start_ms: int, stop_ms: int, out: String) -> bool:
	if sid == "" or src == "" or out == "" or stop_ms <= start_ms:
		return false
	return bool(_call("trim_take", [sid, src, start_ms, stop_ms, out], false))


# ── wiring ───────────────────────────────────────────────────────────────────

func _connect_signals() -> void:
	var got: Object = plugin()
	if got == null or got == _connected:
		return
	_disconnect_signals()
	for sig: String in SIGNALS:
		if not got.has_signal(sig):
			print("cap: ixcap has no ", sig, " — the reading stays partial")
			continue
		var to := Callable(self, "_on_" + sig)
		if not got.is_connected(sig, to):
			got.connect(sig, to)
	_connected = got


func _disconnect_signals() -> void:
	if _connected == null:
		return
	if is_instance_valid(_connected):
		for sig: String in SIGNALS:
			if not _connected.has_signal(sig):
				continue
			var to := Callable(self, "_on_" + sig)
			if _connected.is_connected(sig, to):
				_connected.disconnect(sig, to)
	_connected = null


# ── handlers ─────────────────────────────────────────────────────────────────

func _on_cap_ready() -> void:
	if not _preparing:
		return
	_check_prepare_timeout()
	if not _preparing:
		return
	_preparing = false
	_armed = true
	last_fault = ""
	_measure_cap_gap()
	_sig_once("cap_ready")


## The first frame's instant on this phone's nanoTime, stamped onto the room's
## millisecond clock too, so two sidecars can be laid side by side.
func _on_cap_started(path: String, t_first_ns: int) -> void:
	_sig_once("cap_started")
	_first_ns = -1
	var local_ms: int = local_of_cap_ns(t_first_ns)
	_first_ns = t_first_ns
	_first_local_ms = local_ms
	print(LOG_KEY, " cap_started local_ms=", local_ms, " room_ms=", room_of_local_ms(local_ms), " gap_ms=", _cap_gap_ms)
	shutter_opened.emit(path.get_file().get_basename(), t_first_ns, room_of_local_ms(local_ms))


func _on_cap_done(path: String, bytes: int, duration_ms: int, t_first_ns: int) -> void:
	_sig_once("cap_done")
	if path.get_file().get_basename() == rolling_sid:
		rolling_sid = ""
		# Native finalization releases its camera; a later take must prepare again.
		_armed = false
	take_done.emit(path, bytes, duration_ms, t_first_ns)


func _on_cap_exported(take: String, where: String) -> void:
	_sig_once("cap_exported", take + " -> " + where)
	export_done.emit(true, where)


## (gd6) A gallery copy that failed is not a camera fault: the take is whole either way.
static func is_export_fault(why: String) -> bool:
	return why.begins_with("could not save") or why.find("save into the gallery") >= 0


func _on_cap_frame_exported(sid: String, path: String, presentation_ms: int, ok: bool) -> void:
	frame_exported.emit(sid, path, presentation_ms, ok)


func _on_cap_trimmed(sid: String, path: String, cut_start_ms: int, cut_stop_ms: int, ok: bool) -> void:
	trimmed.emit(sid, path, cut_start_ms, cut_stop_ms, ok)


func _on_cap_fault(why: String) -> void:
	if is_export_fault(why):
		export_done.emit(false, why)
		return
	if _preparing:
		_fail_preparation(why)
		return
	last_fault = why
	rolling_sid = ""
	_sig_once("cap_fault", why)
	fault.emit(why)
