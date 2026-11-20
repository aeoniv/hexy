class_name CamDeck
extends Node
## THE CAMERA END OF HEXCAM — the seam, and deliberately the only impure file in
## the feature.
##
## `scripts/net/cam_session.gd` holds the whole protocol: the roster, the clock
## gate, the (gen, src) order, the arm instant and the shutter schedule. It
## holds no camera, no disk and no socket, because a file that reached for one
## would stop being provable headless — `tests/hexcam_smoke.gd` runs three of
## them against each other with a fake wire and a dictionary for a clock, and
## that is only possible because the camera leaves as a SIGNAL.
##
## THIS FILE IS THAT SIGNAL'S FAR END. Its whole job:
##
##   * hold the `IxCap` singleton, or a stub when there is no phone under it,
##   * `prepare()` at the arm so the two-second lead is spent binding the camera
##     and letting the ISP converge, and `record()` at the instant,
##   * take the first-frame timestamp CameraX gives — on `elapsedRealtimeNanos`,
##     the SAME base `chirp_sense.gd` stamps arrivals in — and hand it to the
##     FSM, which converts it to the shared clock where the offset lives,
##   * write the JSON sidecar beside the MP4,
##   * run `CamHaul`'s two roads: an HTTPRequest per file on the push road, and
##     a small TCP server on the pull road.
##
## OFF ANDROID THERE IS NO CAMERA, so this seam RECORDS INTENTS and refuses
## LOUDLY, exactly as `voice_sense.gd` and `pulse_sense.gd` do: every road that
## cannot record emits `faulted` and returns false. Nothing here is ever silent.
## The stub also writes a real sidecar for a zero-byte file, which is what makes
## the desktop LAN backend a genuine end-to-end rehearsal of the protocol rather
## than a mime of one.

const CamHaulScript = preload("res://scripts/logic/mesh/cam_haul.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
## THE RECORDING CONTRACT'S OWN WORDS, taken from where the contract lives
## rather than restated here. `DEF_LENS` is the only field of it this file has
## an opinion about, and an opinion spelled as a second literal would be a
## second place for it to drift.
const CamSessionScript = preload("res://scripts/logic/mesh/cam_session.gd")

## Working detail only. The spoken sentences belong to the protocol — see the
## law at `CamSession.said`: one per operation, and this file performs none.
signal noted(line: String)
## ...WITH EXACTLY ONE EXCEPTION, AND IT IS AN HONEST ONE. Saving the take where
## its owner can reach it is a user-visible operation that the PROTOCOL cannot
## perform and must not know about: `CamSession` has never heard of MediaStore,
## a gallery, or a phone. So this one sentence is the seam's, and it is the same
## law rather than a hole in it — one sentence, per operation, spoken by whoever
## actually performs it. "Your take is in Movies/Hexy" is the only thing a person
## who has just finished a shoot wants to be told.
signal said(line: String)
## Something refused. The plugin's own words, or this seam's for a desktop.
signal faulted(why: String)
## A file is on disk, with its sidecar written beside it.
signal wrote(path: String, sidecar_path: String)

## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
const SINGLETON := "IxCap"
## THE ONE DOOR TO IxCap. Refactor R5: has_singleton, get_singleton and the
## version handshake live in `scripts/adapters/cap_adapter.gd`.
const CapAdapterScript = preload("res://scripts/logic/senses/adapters/cap_adapter.gd")
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixcap/7"

## Where takes go when there is no plugin to ask. `user://` is the only writable
## root a desktop build is guaranteed.
const FALLBACK_DIR := "user://hexcam"

## The FSM this deck serves. Assigned by main.gd; every road below no-ops
## honestly without it.
var session: RefCounted = null
## The haul plan, a `CamHaul`. Built here rather than injected because it has no
## life outside a take.
var haul: RefCounted = null
## (port batch 2) THE PULL ROAD OVER THE PORT'S P2P MESH (scripts/integration/cam_road.gd).
## Set by the port shell; with it, the LAN server and the HTTP GET below are not used
## (phones link directly, never through a router). Null: the original's roads, as written.
var road: RefCounted = null
## MONOTONIC NANOSECONDS, the chirp's own base. Injected by main.gd as
## `chirp_sense.now_nanos` so this file and the FSM read one clock.
var now_ns: Callable = Callable()

var _android: Object = null
## THE STUB'S LOG, exactly like VoiceSense's: ["prepare", "record:sid", "stop"].
## A test asserts against it and a desktop run can see the whole lane.
var _intents: Array[String] = []
var _recording := false
var _sid := ""
var _t_first_ns := 0
## WHAT OUR OWN CLOCK SAID when the encoder admitted to a first frame. Not as
## good as the plugin's own stamp — it carries a signal hop and a status period —
## but it is unarguably on the clock the rest of this rig schedules on, which
## makes it the honest fallback when the plugin's number cannot be true.
var _t_started_at_ns := 0
## HOW FAR THE PLUGIN'S CLOCK RUNS FROM THE ENGINE'S, pinned once. Exactly
## `ChirpSense._measure_base` and for exactly the same reason — see [_cap_base].
var _cap_base_ns := 0
var _cap_based := false
## How many files this export is waiting on, how many have landed, and the
## distinct places they landed in — so one operation gets one sentence however
## many files it moved.
var _export_want := 0
var _exported := 0
var _export_where: Array[String] = []
## WHICH WAY WAS DOWN AT THE ARM, in the handset's own axes. Sampled at the
## instant the rig arms rather than at the encoder flush, because that is the
## instant the sidecar's whole geometry is expressed against — and because by the
## flush the phone has usually been picked up. Empty off a phone.
var _gravity: Dictionary = {}
## Is a take armed but not yet rolling — the window the accelerometer is sampled
## over. False at every other instant of the app's life, which is what keeps
## [_process] free.
var _arming := false
## The raw accelerometer, one sample a frame, newest last. See [_accel_mean].
var _accel_samples: Array = []
## HOW MANY SAMPLES THE MEAN IS OVER. At 60 fps this is the last second of the
## arm's two-second lead — long enough to average out a hand letting go, short
## enough that it is all from after the phone was placed.
const ACCEL_SAMPLES := 60
var _path := ""
var _http: HTTPRequest = null
var _server: TCPServer = null
var _conns: Array[StreamPeerTCP] = []
var _fault := ""
var _door := CapAdapterScript.new(NEEDS, "cam", "ixcap", "mock")
var _last_note := ""
var _last_said := ""


func _ready() -> void:
	_attach()


## Find the plugin, or do not. Idempotent, and honest about which happened.
func _attach() -> bool:
	if _android != null:
		return true
	# The adapter asks the engine and then runs THE VERSION HANDSHAKE before a
	# single signal is connected; null back means no plugin or a stale one, and
	# this deck runs its mock for both.
	_android = _door.attach()
	if _android == null:
		return false
	for sig in ["cap_started", "cap_done", "cap_exported", "cap_fault"]:
		if _android.has_signal(sig):
			_android.connect(sig, Callable(self, "_on_" + sig))
	return true


func available() -> bool:
	return _android != null


## WIRE THE FSM'S THREE CAMERA SIGNALS TO THIS DECK. One call, so main.gd stays
## a line.
func attach(s: RefCounted) -> void:
	session = s
	s.wants_record.connect(_on_wants_record)
	s.wants_stop_record.connect(_on_wants_stop)
	s.wants_upload.connect(_on_wants_upload)
	s.state_changed.connect(func(_from: String, to: String):
		# THE ARM IS WHERE THE CAMERA BINDS. Two seconds of lead exists so this
		# call has somewhere to happen; doing it at the instant would make the
		# instant late by however long the bind took.
		if to == "armed":
			# THE ARM STARTS THE SAMPLING; the SHUTTER takes the reading. The
			# sidecar's `at` field has always said `t_start`, and until chirp24
			# that was a claim about a number read two seconds earlier — which
			# is a phone still being let go of. See [_process].
			_arming = true
			_accel_samples.clear()
			# THE PUMP IS SHARED WITH THE PULL SERVER and either of them may want
			# it. `unserve` turns it off again only when the other does not.
			set_process(true)
			# WHICH CAMERA, ASKED OF THE TAKE rather than assumed. The lens is
			# already a field of the recording contract every phone in the rig
			# agreed on, and the sidecar already writes whatever it says — so
			# reading it here is what makes those two the same fact instead of
			# two that happen to match.
			prepare(String(s.params().get("lens", CamSessionScript.DEF_LENS))))


func _now() -> int:
	return Clock.ns(now_ns)


## ── THE PLUGIN'S CLOCK, PINNED RATHER THAN ASSUMED ───────────────────────────
##
## `IxCap` stamps the first frame; this file schedules on `ChirpSense.now_nanos`.
## A timestamp is only worth something if those two are one clock, and THE LAST
## TWO FIELD FAULTS IN THIS APP WERE BOTH THAT ASSUMPTION IN A COMMENT:
##
##   Phase 18f — the rave. `System.nanoTime` against `Time.get_ticks_usec`, two
##   bases one subtraction, and the cue landed a day and a half away.
##   Field round 5 — this lane. `SystemClock.elapsedRealtimeNanos` against
##   `System.nanoTime`: both "since boot", differing by the handset's total DEEP
##   SLEEP, and the two sidecars said 4.31 hours and 3.98 days.
##
## So this asks, once, and keeps the difference. It should be zero — both are
## `System.nanoTime` now. The value of asking is that it will not be zero if
## somebody changes one of them again, and a measured zero is a different thing
## from an assumed one.
func _cap_base() -> int:
	if not _cap_based:
		_cap_based = true
		_cap_base_ns = _measure_cap_base()
	return _cap_base_ns


## THE CONSTANT, MEASURED. Zero for a desktop, where the engine's clock is the
## only clock in the building and the lane is self-consistent on it.
##
## A JNISingleton answers `has_method` FALSE for every method it owns, so the
## road is not "ask whether it is there" but "ask, and refuse an answer that
## cannot be true" — an AAR too old to answer returns 0, and 0 nanoseconds since
## boot is not a clock. THAT REFUSAL IS THE POINT: the build that wrote the
## 3.98-day sidecar was exactly such an AAR, and it said nothing at all.
func _measure_cap_base() -> int:
	if _android == null:
		return 0
	var mine := _now()
	var theirs := int(_android.call("cap_now_nanos"))
	if theirs <= 0:
		_refuse("the camera plugin will not say what clock it stamps on"
			+ " - this take's first frame is a guess, not a measurement")
		return 0
	var gap := mine - theirs
	_note("the camera clock is %d ms from the engine's" % (gap / 1_000_000))
	return gap


## ONE OF THE PLUGIN'S INSTANTS, ON OUR CLOCK.
func _plugin_ns(t_ns: int) -> int:
	return t_ns + _cap_base() if t_ns > 0 else 0


# ── the camera ───────────────────────────────────────────────────────────────

## BIND, WITHOUT ROLLING. Called at the arm.
##
## `lens` is the take's own — `CamSession.DEF_LENS` unless something asked for
## the other camera, and the arm is where it has to be said because the bind is
## where a camera is chosen. The default reaches the plugin through the method
## it has always reached it through: `prepare_lens` is younger than this seam's
## oldest AAR, and a JNISingleton answers `has_method` false for everything it
## owns, so there is no way to ask an old plugin whether it knows the new name —
## only a way to not need it for the ordinary take. See `IxCap.prepare_lens`.
func prepare(lens: String = CamSessionScript.DEF_LENS) -> bool:
	_intents.append("prepare" if lens == CamSessionScript.DEF_LENS
		else "prepare:" + lens)
	if _android == null and not _attach():
		# REHEARSING, AND SAYING SO. The rig deliberately arms anyway — the whole
		# protocol is testable with no lens on it, and a desktop pair driving two
		# real FSMs over the LAN is the bench this feature was built on. But the
		# field build said only "there is no camera off a phone" and then rolled,
		# so a phone whose PLUGIN WAS MISSING looked exactly like a laptop doing
		# what it was told, and both wrote an empty take without complaint.
		return _refuse("no camera here - rehearsing the take without recording")
	if lens == CamSessionScript.DEF_LENS:
		_android.call("prepare")
	else:
		_android.call("prepare_lens", lens)
	_note("the camera is binding")
	return true


func _on_wants_record(sid: String, params: Dictionary) -> void:
	# WHICH WAY IS DOWN, AT t_start, which is the instant the field name has
	# always claimed and now really is. The sampling started at the arm.
	_read_gravity()
	_arming = false
	set_process(_server != null)
	_sid = sid
	_recording = true
	_t_first_ns = 0
	_t_started_at_ns = 0
	_intents.append("record:" + sid)
	if _android == null:
		# THE DESKTOP REHEARSAL. No camera, so the first frame is NOW — which is
		# a lie about photons and the exact truth about the protocol, and the
		# protocol is what a desktop pair is testing.
		_t_first_ns = _now()
		_t_started_at_ns = _t_first_ns
		_path = _stub_path(sid)
		_refuse("rehearsing without a camera - this take will have no video in it")
		return
	# ── ONE NAMING CONVENTION FOR EVERY CLIP IN THE TAKE (chirp24) ───────────
	# The plugin names the file after whatever it is handed. It used to be handed
	# the bare take id, so the COLLECTOR's own clip was `<take>.mp4` while every
	# clip pulled off a peer was `<take>_<device>.mp4` — and the one file that
	# never travelled was the one `hexcam_take` could not pair by convention. The
	# owner renamed it by hand after the field shoot. It is handed the stem now,
	# and the JNI is untouched: the choice belongs on this side of it.
	var stem: String = CamHaulScript.stem(sid, String(session.fabric_id)) if session != null else sid
	_android.call("record", stem)
	_note("rolling at %dx%d" % [int(params.get("w", 1920)), int(params.get("h", 1080))])


## GIVE THE LENS BACK. Called once the take's file is closed.
##
## THE CHIRP21 FAULT, from this side. CameraX binds ONE lifecycle per camera, so
## a `VideoCapture` this class never unbound meant ixbody's analyzer could not
## open the lens again for the rest of the process — both handsets logged
## `body: fault camera unavailable: IllegalArgumentException` every thirty
## seconds, forever, after a take that had otherwise worked perfectly.
##
## The plugin releases at its own `Finalize`, which is the callback that knows
## the encoder has stopped writing. This asks as well, and asking twice is
## deliberately safe: the release is idempotent on both sides of the JNI, and a
## camera given back twice is worth far more than one given back never. It also
## puts the intent in `_intents`, which is the only way a headless bench can see
## that a take ends with the lens released.
func release() -> bool:
	_intents.append("release")
	if _android == null:
		return false
	_android.call("release")
	return true


func _on_wants_stop(sid: String) -> void:
	_intents.append("stop")
	if _android == null:
		# Close the rehearsal by hand: an empty file and a real sidecar, so the
		# haul and the trim tool both have something true to chew on.
		_finish(_stub_path(sid), 0, maxi(0, (_now() - _t_first_ns) / 1_000_000),
			_t_first_ns)
		return
	_android.call("stop_record")


## THE REHEARSAL'S FILE, under the same convention the real one uses — a bench
## that produced a differently-named clip would be a bench that could not
## reproduce the naming defect it exists to guard.
func _stub_path(sid: String) -> String:
	DirAccess.make_dir_recursive_absolute(FALLBACK_DIR)
	var who: String = String(session.fabric_id) if session != null else ""
	if who == "":
		return "%s/%s.mp4" % [FALLBACK_DIR, sid]
	return "%s/%s.mp4" % [FALLBACK_DIR, CamHaulScript.stem(sid, who)]


func _on_cap_started(path: String, t_first_ns: int) -> void:
	_path = path
	_t_first_ns = _plugin_ns(t_first_ns)
	# OUR OWN CLOCK, AT THIS INSTANT. The fallback if the plugin's number turns
	# out not to be on a clock we share — see `_believable_first_ns`.
	_t_started_at_ns = _now()
	_note("the first frame landed")


func _on_cap_done(path: String, bytes: int, duration_ms: int, t_first_ns: int) -> void:
	var t: int = _plugin_ns(t_first_ns) if t_first_ns > 0 else _t_first_ns
	_finish(path, bytes, duration_ms, t)


## ONE FILE LANDED WHERE ITS OWNER CAN REACH IT. Counted rather than announced
## one at a time: a take is two files and a collected rig is six, and six
## sentences about one operation is the law broken in the other direction.
func _on_cap_exported(name: String, where: String) -> void:
	_exported += 1
	if not _export_where.has(where):
		_export_where.append(where)
	_note("%s is in %s" % [name, where])
	if _exported >= _export_want and _export_want > 0:
		_export_want = 0
		_exported = 0
		var places: Array = _export_where.duplicate()
		_export_where.clear()
		# THE SIDECAR'S HOME IS SAID TOO. MediaStore refuses a JSON under
		# `Movies/`, so the pair is split across two roots, and a person who was
		# told only about the video would move half a take.
		_say("the take is saved in %s" % " and ".join(PackedStringArray(places)))


func _on_cap_fault(why: String) -> void:
	_refuse(why)


## ── HAND THESE FILES BACK TO THE PERSON WHO SHOT THEM ────────────────────────
##
## Takes are written to app-private internal storage, which is right for the
## WORKING set — it needs no permission, the pull road reads those paths back,
## and no clip belongs in a gallery while it is still half-collected. It is
## wrong as the only copy: a person who cannot find their video without a laptop
## and `adb` does not have a video.
##
## `IxCap.export_take` copies each one out through MediaStore, which on API 29+
## needs NO storage permission for media an app created itself — so
## `addons/ixcap/export_plugin.gd` still declares none. OFF ANDROID THIS IS NOT
## A FAULT: a desktop's `user://hexcam` is already a folder a person can open,
## so it is noted and not refused. There is nothing to rescue them from.
func export_take(paths: Array) -> bool:
	var sid := String(session.take_id()) if session != null else _sid
	# ONLY WHAT IS ACTUALLY ON THIS PHONE, BY DESIGN.
	#
	# `collect()` hands this the WHOLE rig's file list, because that is the list
	# it planned the haul from. On the phone that COLLECTED, every one of those
	# paths is real by the time the haul finishes. On the phone that merely SENT
	# ITS FILES AWAY, most of them never existed here at all — it served its two
	# and fetched nothing — and in chirp21 that phone spent the end of every
	# take saying "there is nothing at <peer's file> to save" once per clip it
	# was never going to have.
	#
	# `_worth_sending` is the existence test and it is applied below, so the
	# absent ones are simply not offered. A file that is missing on this side is
	# not a fault: it is the normal shape of the phone that is not the collector.
	var want: Array = []
	for p: Variant in paths:
		if _worth_sending(String(p)):
			want.append(_real_path(String(p)))
	if want.is_empty():
		_note("there is nothing written to save anywhere")
		return false
	if _android == null:
		_note("no gallery off a phone - the take is in %s" % FALLBACK_DIR)
		return false
	_exported = 0
	_export_where.clear()
	_export_want = want.size()
	for p: String in want:
		_android.call("export_take", sid, p)
	return true


## A PATH THE OTHER SIDE OF THE JNI CAN OPEN.
##
## THE SECOND HALF OF THE SAME CHIRP21 DEFECT, and the reason it survived a test
## that checks the file exists. This phone's OWN take comes back from the plugin
## as a real absolute path under `filesDir`, so exporting it always worked. The
## COLLECTED clips are addressed `user://hexcam/...`, which is a Godot virtual
## path: `FileAccess.file_exists` resolves it happily, and `java.io.File` cannot
## resolve it at all. So `_worth_sending` said yes and Kotlin said "there is
## nothing at ...".
##
## Every path handed across the JNI goes through here. A path that is already
## absolute comes back unchanged, so this is safe on the plugin's own paths and
## on a desktop where there is no plugin to hand anything to.
func _real_path(path: String) -> String:
	return ProjectSettings.globalize_path(path) if path.begins_with("user://") \
		else path


## THE FILE EXISTS. Write the sidecar and tell the FSM, in that order — the FSM
## broadcasts a receipt and asks for an upload, and an upload that raced ahead of
## its own sidecar would send half a take.
func _finish(path: String, bytes: int, duration_ms: int, t_first_ns: int) -> void:
	_recording = false
	_path = path
	# THE LENS GOES BACK FIRST, before the sidecar, the export or the receipt.
	# None of those three touch the camera and all of them can take a while —
	# forty megabytes of MediaStore copy among them — and every millisecond the
	# binding is held past the end of the take is a millisecond the body
	# pipeline cannot have its lens back. See [release].
	release()
	if session == null:
		_refuse("there is no session to report to")
		return
	# THE BACKSTOP, BEFORE EITHER THE SIDECAR OR THE RECEIPT. Both are built from
	# this one number, so it is checked once, here, and not twice downstream.
	var t_first := _believable_first_ns(t_first_ns, duration_ms)
	var side := _write_sidecar(path, bytes, duration_ms, t_first)
	if side != "":
		wrote.emit(path, side)
	# ...AND OUT OF THE SANDBOX, ONCE IT IS WHOLE. After the sidecar and not
	# before: a video in somebody's gallery without the sidecar that says WHEN it
	# is would be the one thing this feature exists to prevent, published.
	export_take([path, side])
	# THE CONVERSION HAPPENS IN THE FSM, not here and not in Kotlin: the offset
	# lives where the chirp put it, and doing the arithmetic twice would be two
	# places for the sign to be wrong. The ADDRESS is the seam's to supply —
	# `IP` is an engine singleton and the protocol does not touch one.
	session.report_done(bytes, duration_ms, t_first, lan_host())


## A FIRST FRAME THIS RIG CAN BELIEVE, OR THE BEST ONE THIS PHONE CAN HONESTLY
## OFFER — and a sentence either way.
##
## The plugin's stamp is preferred: it is the only number that knows about the
## encoder. But a stamp on a clock we do not share is not a slightly worse
## measurement, it is a DIFFERENT KIND OF THING, and the field proved the failure
## is silent — 4.31 hours and 3.98 days, in valid JSON, with every other field
## correct and nothing said out loud on either handset.
##
## `CamSession.first_frame_agrees` is the pure predicate. When it refuses, this
## falls back to what OUR clock said when the encoder announced the frame: worse
## by a signal hop and a status period, right by a factor of about ten million.
## And it SPEAKS, because a person at a shoot can re-arm a rig and cannot re-shoot
## a week later.
func _believable_first_ns(t_first_ns: int, duration_ms: int) -> int:
	if session == null:
		return t_first_ns
	var start: int = int(session.start_ns())
	if start == 0:
		return t_first_ns
	if session.first_frame_agrees(t_first_ns, start, duration_ms):
		return t_first_ns
	var off_s := float(t_first_ns - start) / 1e9
	_refuse(("the camera stamped its first frame %.0f s from the shutter"
		+ " - that is not this rig's clock, so the take is timed from the"
		+ " engine's instead") % off_s)
	# THE FALLBACK, and it must itself be believable: a `cap_started` we never
	# saw leaves zero, and zero is further from the truth than the arm instant.
	if _t_started_at_ns > 0 and session.first_frame_agrees(
			_t_started_at_ns, start, duration_ms):
		return _t_started_at_ns
	return start


## ── WHICH WAY WAS DOWN, AT THE ARM ───────────────────────────────────────────
##
## The one piece of camera POSE a phone knows without being told anything by
## anybody, measured by a sensor that is already running and costs nothing to
## ask. It fixes two of the three rotational degrees of freedom for every clip in
## the rig at once — the horizon, which is the axis a reconstruction most often
## gets subtly and expensively wrong, and the one it cannot recover from features
## in a dark or a textureless room.
##
## NO PLUGIN AND NO PERMISSION. `Input.get_gravity` is the engine's own, fed by
## Android's `TYPE_GRAVITY` sensor, which is not a protected sensor on any API
## level — so this adds nothing to the manifest and nothing to the four consent
## switches. It is read HERE rather than in the FSM for the ordinary reason: it
## is a singleton, and `scripts/net` does not touch one.
##
## OFF A PHONE IT IS THE ZERO VECTOR, and `CamHaul.orientation_of` reads that as
## absence rather than as a camera in free fall.
## ── AND chirp24 SWITCHED THE SENSOR ON ──────────────────────────────────────
##
## The field build wrote `orientation: {}` on BOTH handsets, and the builder was
## not at fault: Godot registers no Android sensor listener unless the project
## asks, and `project.godot` had no `[input_devices]` section at all. This was
## reading a vector nothing had ever written.
##
## With the switch thrown it reads for real — and it now reads BOTH sensors and
## lets the pure builder choose, because a fused TYPE_GRAVITY that is missing or
## slow to start is still a phone that can tell you which way is down. See
## `CamHaul.pick_gravity`.
func _read_gravity() -> void:
	var g: Vector3 = _vec(MotionSeam.gravity())
	var a: Vector3 = _accel_mean()
	_gravity = CamHaulScript.pick_gravity([g.x, g.y, g.z], [a.x, a.y, a.z])


## THE LOW-PASS OVER THE ARM'S OWN LEAD. Two seconds exist between the arm and
## the shutter so the camera can bind; this is the one other thing in the app
## with a use for them. A hand setting a phone down is not gravity, and a mean
## over the samples collected since the arm is what tells the two apart.
##
## The samples are gathered in [_process] while and only while a take is armed —
## see `_arming`. Nothing runs when nothing is armed.
func _accel_mean() -> Vector3:
	var mean: Array = CamHaulScript.mean_vec(_accel_samples)
	if mean.size() != 3:
		var a: Vector3 = _vec(MotionSeam.accelerometer())
		return a
	return Vector3(float(mean[0]), float(mean[1]), float(mean[2]))


## ONE SAMPLE A FRAME WHILE THE RIG IS ARMED, AND NOT ONE OTHERWISE. The flag is
## set by the `armed` edge and cleared the moment the reading is taken, so this
## is dead code on every frame of every session in which nobody shoots anything.
func _sample_accel() -> void:
	if not _arming:
		return
	if _accel_samples.size() >= ACCEL_SAMPLES:
		_accel_samples.pop_front()
	var a: Vector3 = _vec(MotionSeam.accelerometer())
	_accel_samples.append([a.x, a.y, a.z])


## WHAT THE PLUGIN SAYS ABOUT THE LENS AND ABOUT THE LOCK, as dictionaries.
##
## Two JSON documents cross the JNI (see `IxCap.cap_intrinsics`), and everything
## that can go wrong with one — no plugin, an AAR too old to have the method, a
## device that publishes none of it, a string that will not parse — lands in the
## same place: an empty dictionary, which every reader downstream already treats
## as "this phone did not measure it". A camera characteristic is a NICETY and
## the take is the product, so nothing here can refuse, fault or stop a shoot.
func _plugin_json(method: String) -> Dictionary:
	if _android == null:
		return {}
	var text: String = String(_android.call(method))
	if text == "":
		return {}
	var parsed: Variant = JSON.parse_string(text)
	return (parsed as Dictionary) if parsed is Dictionary else {}


## THE SIDECAR, beside the MP4, same stem, `.json`. Built by the pure module so
## its shape is asserted headless; written here because writing is not pure.
func _write_sidecar(path: String, bytes: int, duration_ms: int,
		t_first_ns: int) -> String:
	if session == null:
		return ""
	var me := String(session.fabric_id)
	var p: Dictionary = session.params()
	# THE RECEIPT, ASKED FOR RATHER THAN LOOKED UP. The first version read these
	# three numbers out of `session.reports()[me]` — a dictionary `report_done`
	# fills in AFTER this function has already run, and that `_adopt` had emptied
	# at the arm. It missed every time, and every sidecar the field build wrote
	# fell through to the defaults beside it: the raw local boot-clock timestamp
	# under a name that says `shared`, and a pair of zeroes claiming this phone's
	# clock agreed with the rig exactly. Two clips five days apart, both
	# certifying they were aligned.
	var mine: Dictionary = session.receipt(bytes, duration_ms, t_first_ns)
	# WHICH CAMERA IN THE RIG THIS IS, asked of the rig rather than asserted.
	# It was a literal `0` until chirp24, so both handsets in a two-phone shoot
	# described themselves as camera zero and the tool remapped every take.
	var slot: int = int(session.take_cam_index())
	var d := CamHaulScript.sidecar(me, maxi(0, slot), int(p.get("fps", 30)),
		int(mine.get("t_first", t_first_ns)), float(mine.get("off", 0.0)),
		float(mine.get("ppm", 0.0)), int(p.get("w", 1920)), int(p.get("h", 1080)),
		String(p.get("lens", "main")), String(session.take_id()),
		duration_ms, bytes, int(session.start_shared_ns()),
		# THE THREE v3 FIELDS, AND NOT ONE OF THEM CAN COST A TAKE. Each arrives
		# empty off a phone, empty from an AAR that does not know the method, and
		# empty from a handset that publishes nothing — and the PURE builder is
		# what decides what an empty one means, so this seam never invents a
		# focal length, a lock state or a direction of gravity.
		_plugin_json("cap_intrinsics"), _plugin_json("cap_lock_state"), _gravity,
		# THE RING, FROM THE HOST'S SIDECAR ALONE. Every phone knows the plan —
		# it travelled the mesh — but a take with four copies of it is a take
		# with four chances to disagree, so slot 0 writes it and everybody else
		# writes the same `{}` a free-form shoot does.
		session.ring() if slot == 0 else {},
		String(session.role()),
		# WHOSE THUMB STARTED IT, asked of the FSM rather than guessed off the
		# take id. `_gen_src` is the phone whose arm this rig adopted — the same
		# id `receipt` converts every clock against — so "was that us" is one
		# comparison and never a string prefix. The consumer downstream used to
		# infer it from `take_id` beginning with a device id, which is a naming
		# coincidence and not a fact.
		String(session.generation_src()) == String(session.fabric_id),
		# ── THE CLOCK TABLE, FROM THE REFERENCE PHONE ALONE (P18e) ───────────
		# Every phone in the rig froze one at the arm, and every one of them is
		# measured against ITS OWN clock. Only the initiator's is measured
		# against the clock this take's timestamps already live on, so only the
		# initiator writes one — the same argument that makes slot 0 the only
		# phone to write the ring, one step further on. Everybody else writes
		# `{}`, which the pure builder reads as "this sidecar carries no table".
		session.sync_manifest() if session.is_clock_reference() else {})
	var side := path.get_basename() + ".json"
	var f := FileAccess.open(side, FileAccess.WRITE)
	if f == null:
		_refuse("could not write the sidecar beside %s" % path.get_file())
		return ""
	f.store_string(JSON.stringify(d, "\t"))
	f.close()
	return side


## ── A PRIOR SOLVE, READ OFF THE DISK (chirp24) ──────────────────────────────
##
## THE SAME ROAD IN REVERSE. A take leaves this phone as `take.json` beside its
## clips; a consumer solves it and hands back either that file with `poses`
## filled in or a `take.solved.json` beside it (some keep the input immutable and
## write the second). A person puts either one back on the phone — the take
## folder, or Download — and the ring's marks become the positions the cameras
## actually had last time.
##
## READ AT GUIDE START AND AT NO OTHER TIME. This opens a file when somebody
## presses `[ ring ]` and never again: no watcher, no poll, no directory scan on
## a timer. A phone with no such file gets an empty array, which lays out the
## ideal ring — which is every first take.
##
## HEXCAM COMPUTES NO POSE. Everything here does is read nine numbers somebody
## else solved; `RigPlan.ghosts_from` decides what is readable and refuses the
## rest per-pose.
func read_ghosts() -> Array:
	for dir_path: String in [_take_dir(), FALLBACK_DIR, "user://"]:
		if dir_path == "":
			continue
		for name: String in ["take.solved.json", "take.json"]:
			var poses: Variant = _poses_in(dir_path.path_join(name))
			if poses is Array and not (poses as Array).is_empty():
				var ghosts: Array = CamHaulScript.ghosts_of(poses)
				if not ghosts.is_empty():
					_note("read %d solved camera(s) from %s"
						% [ghosts.size(), name])
					return ghosts
	return []


func _take_dir() -> String:
	if _android == null:
		return ""
	return String(_android.call("take_dir"))


## THE FOLDER A TAKE'S FILES LAND IN — the plugin's on a phone, the rehearsal's
## off one. Public because the take is no longer only clips: `kp_live.gd`
## writes its `.kp` and its sidecar into this same directory, and a second
## opinion about where a take lives would be a take split across two folders.
func take_folder() -> String:
	var d := _take_dir()
	return d if d != "" else FALLBACK_DIR


## The `poses` out of one JSON file, or null. Everything that can go wrong —
## no file, unreadable, not JSON, not an object, no poses — lands in the same
## place, because all of them mean "there is no prior solve here" and a ring
## guide is not the place to complain about a file nobody promised.
func _poses_in(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text: String = FileAccess.get_file_as_string(path)
	if text == "":
		return null
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return null
	return (parsed as Dictionary).get("poses", null)


# ── the haul ─────────────────────────────────────────────────────────────────

## THIS PHONE'S ADDRESS ON THE WIFI, for a peer to knock on. The CHOOSING is
## pure and lives in `CamHaul.lan_host`; this only asks the engine what the
## interfaces are. "" on a phone with no LAN — which is honest, and which the
## receiving end reads as "collect this one by hand".
func lan_host() -> String:
	# (port batch 2) on the P2P road a phone is knocked on by its fabric id.
	if road != null:
		return String(road.my_id.call()) if road.my_id.is_valid() else ""
	return CamHaulScript.lan_host(IP.get_local_addresses())


## A FILE WORTH SENDING: one that exists and has something in it. A zero-byte
## MP4 is what a take recorded with no camera bound leaves behind, and it is the
## thing the field build spent three retries and a stack trace on.
func _worth_sending(path: String) -> bool:
	if path == "" or not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var n := f.get_length()
	f.close()
	return n > 0


## THE FILES ARE READY. Build the plan and start whichever road the arm chose.
func _on_wants_upload(sid: String, url: String) -> void:
	var me := String(session.fabric_id) if session != null else ""
	var side := _path.get_basename() + ".json" if _path != "" else ""
	var files: Array = []
	if _worth_sending(_path):
		files.append({"path": _path, "ext": "mp4", "device": me})
	if _worth_sending(side):
		files.append({"path": side, "ext": "json", "device": me})

	# NOTHING WAS RECORDED. ONE LINE, NO RETRIES, NO NETWORK.
	#
	# This is the field fault, and it was three separate mistakes agreeing: the
	# camera was missing so the MP4 was zero bytes, the haul queued it anyway,
	# and every attempt failed instantly and synchronously — so the retry budget
	# burned through in one stack frame apiece and printed a backtrace instead of
	# the one sentence that was true. A phone with nothing to send says so, once,
	# and stops.
	if files.is_empty():
		_note("nothing was recorded, so there is nothing to send")
		return

	if url == "":
		# THE PULL ROAD, AND THIS PHONE IS THE SOURCE ON IT — not the sink. It
		# makes its files fetchable and waits; the phone that armed comes and
		# gets them. The first version of this function queued THIS phone's own
		# files for FETCHING, with no host to fetch them from, which is how a
		# rig full of cameras spent its upload budget asking `http://:47631/`
		# for files it was already sitting on.
		_serve()
		return

	haul = CamHaulScript.new()
	haul.said.connect(func(l: String): _note(l))
	haul.noted.connect(func(l: String): _note(l))
	haul.wants_post.connect(_on_wants_post)
	haul.wants_fetch.connect(_on_wants_fetch)
	haul.begin(sid, url, files)


## A REQUEST OF ITS OWN PER FILE, freed when it answers.
##
## The first version kept ONE `HTTPRequest` and connected `request_completed`
## only if nothing was connected yet — so the second file's reply was reported
## under the FIRST file's path forever, and a second request while the first was
## still in flight came back `ERR_BUSY` and was read as "the upload failed".
## One node per file costs nothing and cannot confuse two answers.
func _new_request() -> HTTPRequest:
	var r := HTTPRequest.new()
	r.use_threads = true
	add_child(r)
	return r


func _done_request(r: HTTPRequest, path: String, ok: bool, fatal := false) -> void:
	if is_instance_valid(r):
		r.queue_free()
	if haul != null:
		haul.on_result(path, ok, fatal)


## PULL EVERY OTHER PHONE'S TAKE ONTO THIS ONE. The far half of the pull road,
## and only the phone that armed the rig ever walks it.
##
## Each peer's `cam_done` carried the private LAN address it can be knocked on
## (see `CamSession.make_done`), so this needs no discovery of its own: the mesh
## already said who wrote what and where they are. A peer that reported no
## address is SKIPPED and named — that clip is collected by hand, which is a
## worse afternoon than an automatic pull and a much better one than a silent
## gap in the rig.
func collect() -> bool:
	if session == null:
		return _refuse("there is no rig to collect from")
	var sid := String(session.take_id())
	if sid == "":
		return _refuse("there is no take to collect")
	var reps: Dictionary = session.reports()
	var me := String(session.fabric_id)
	var files: Array = []
	var handless := 0
	for who: String in reps.keys():
		if who == me:
			continue
		var r: Dictionary = reps[who]
		var host := String(r.get("host", ""))
		if host == "":
			handless += 1
			continue
		for ext: String in ["mp4", "json"]:
			files.append({
				"path": "%s/%s.%s" % [FALLBACK_DIR, CamHaulScript.stem(sid, who), ext],
				"ext": ext, "device": who, "host": host})
	if handless > 0:
		_note("%d phones did not say where to find their clips" % handless)
	if files.is_empty():
		_note("there is nothing to collect from anybody")
		return false
	DirAccess.make_dir_recursive_absolute(FALLBACK_DIR)
	haul = CamHaulScript.new()
	haul.said.connect(func(l: String): _note(l))
	haul.noted.connect(func(l: String): _note(l))
	haul.wants_post.connect(_on_wants_post)
	haul.wants_fetch.connect(_on_wants_fetch)
	# THE COLLECTED RIG GOES OUT TOO, and only when the haul says it is done.
	# This phone already exported its OWN two files at `_finish`; these are the
	# peers' clips, which did not exist here until the pull road finished
	# fetching them. Exporting one mid-haul would put a half-downloaded MP4 in a
	# gallery — the same reason `IS_PENDING` exists one layer down.
	var pulled: Array = []
	for f: Variant in files:
		pulled.append(String((f as Dictionary).get("path", "")))
	haul.haul_done.connect(func(_sent: int, _failed: int): export_take(pulled))
	# EMPTY URL IS THE PULL ROAD, the same switch the arm used.
	haul.begin(sid, "", files)
	return true


## ONE FILE, POSTED. The URL is opaque and is never parsed, never logged whole
## and never split — see `CamHaul.url_note` for the argument.
func _on_wants_post(path: String, url: String, headers: PackedStringArray) -> void:
	# FATAL, NOT FLAKY. A file that is not there will not be there in a moment
	# either, and `fatal` is how this seam says so rather than spending the
	# retry budget finding out three times.
	if not FileAccess.file_exists(path):
		_done_request(null, path, false, true)
		return
	var body := FileAccess.get_file_as_bytes(path)
	if body.is_empty():
		_done_request(null, path, false, true)
		return
	var r := _new_request()
	r.request_completed.connect(func(result: int, code: int, _h, _b):
		# A CODE IN THE 4xx IS FATAL AND A DROPPED CONNECTION IS NOT. A signed
		# URL that has expired, or a path the endpoint refuses, will refuse the
		# same way in one second; a broken socket genuinely might not.
		var okay := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
		var doomed := code >= 400 and code < 500
		_done_request(r, path, okay, doomed))
	var err := r.request_raw(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		# A URL the client will not even attempt is malformed, not unlucky.
		_done_request(r, path, false, true)


## ONE FILE, PULLED. Only the initiator ever walks this road.
func _on_wants_fetch(url: String, into_path: String) -> void:
	# NO HOST, NO REQUEST. `CamHaul.pull_url` builds `http://:47631/...` from an
	# empty host, and Godot's client will chew on that forever; this is the
	# guard that turns the field build's retry storm into one honest refusal.
	if url.begins_with("http://:") or url.find("//:") != -1:
		_done_request(null, into_path, false, true)
		return
	# (port batch 2) the same request over the P2P mesh: the url's host is the peer's
	# fabric id and its path is read by the original's own `serve_of`.
	if road != null:
		var rest := url.trim_prefix("http://")
		var host := rest.substr(0, rest.find(":"))
		var want: Dictionary = CamHaulScript.serve_of(rest.substr(rest.find("/")))
		if want.is_empty():
			_done_request(null, into_path, false, true)
			return
		road.fetch(host, String(want["sid"]), String(want.get("device", "")), String(want["ext"]), into_path,
			func(ok: bool, fatal: bool): _done_request(null, into_path, ok, fatal))
		return
	var r := _new_request()
	r.download_file = into_path
	r.request_completed.connect(func(result: int, code: int, _h, _b):
		var okay := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
		var doomed := code >= 400 and code < 500
		_done_request(r, into_path, okay, doomed))
	var err := r.request(url)
	if err != OK:
		_done_request(r, into_path, false, true)


## THE TINY SERVER. Opened only while a take's files are waiting to be pulled,
## bound to the LAN, serving exactly the two files this phone wrote and nothing
## else — `CamHaul.serve_of` refuses anything that is not
## `/take/<sid>/<device>.<ext>` in the tame alphabet, so no request can name a
## path this phone did not build itself.
func _serve() -> bool:
	# (port batch 2) the same two files, answered over the mesh instead of a LAN socket;
	# the path is built from what this phone wrote, exactly as `_answer` builds it.
	if road != null:
		road.serve_path = func(sid: String, _device: String, ext: String) -> String:
			if sid != _sid or not (ext in ["mp4", "json"]):
				return ""
			var p := _path.get_basename() + "." + ext
			return p if FileAccess.file_exists(p) else ""
		_note("the clips are ready to be pulled")
		return true
	if _server != null:
		return true
	_server = TCPServer.new()
	var err := _server.listen(CamHaulScript.PORT)
	if err != OK:
		_server = null
		return _refuse("could not open the clip server on port %d" % CamHaulScript.PORT)
	set_process(true)
	_note("the clips are ready to be pulled")
	return true


## THE SERVER'S PUMP — and, while a take is armed, one accelerometer sample. The
## early return below belongs to the server alone, so the sampling is taken
## before it: the pull server and the arm window have nothing to do with each
## other and neither may switch the other off.
func _process(_delta: float) -> void:
	_sample_accel()
	if _server == null:
		return
	while _server.is_connection_available():
		_conns.append(_server.take_connection())
	for i in range(_conns.size() - 1, -1, -1):
		var c := _conns[i]
		c.poll()
		if c.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_conns.remove_at(i)
			continue
		if c.get_available_bytes() <= 0:
			continue
		var req := c.get_utf8_string(c.get_available_bytes())
		_answer(c, req)
		c.disconnect_from_host()
		_conns.remove_at(i)


func _answer(c: StreamPeerTCP, req: String) -> void:
	var line := req.split("\r\n")[0]
	var parts := line.split(" ")
	if parts.size() < 2 or parts[0] != "GET":
		_send(c, 405, "text/plain", "no".to_utf8_buffer())
		return
	var want: Dictionary = CamHaulScript.serve_of(parts[1])
	if want.is_empty():
		_send(c, 404, "text/plain", "no".to_utf8_buffer())
		return
	# THE PATH IS BUILT FROM WHAT THIS PHONE WROTE, never from the request. The
	# request only chooses WHICH of the two files, and `serve_of` has already
	# refused anything outside the tame alphabet.
	var base := _path.get_basename()
	var path := base + ("." + String(want["ext"]))
	if String(want["sid"]) != _sid or not FileAccess.file_exists(path):
		_send(c, 404, "text/plain", "no".to_utf8_buffer())
		return
	var mime := "video/mp4" if String(want["ext"]) == "mp4" else "application/json"
	_send(c, 200, mime, FileAccess.get_file_as_bytes(path))


func _send(c: StreamPeerTCP, code: int, mime: String, body: PackedByteArray) -> void:
	var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" \
		% [code, "OK" if code == 200 else "NO", mime, body.size()]
	c.put_data(head.to_utf8_buffer())
	if not body.is_empty():
		c.put_data(body)


## CLOSE THE SERVER. Called when the take is collected, or when the panel says
## the shoot is over: a socket left open on a LAN after the reason for it has
## gone is a surface with no purpose.
func unserve() -> void:
	if road != null:
		road.stop_serving()
	for c in _conns:
		c.disconnect_from_host()
	_conns.clear()
	if _server != null:
		_server.stop()
		_server = null
	# NOT UNCONDITIONALLY: an armed take is sampling the accelerometer on this
	# same pump, and a rig whose pull server went down mid-arm would silently
	# stop measuring which way was down.
	set_process(_arming)


# ── what a panel and a test can ask ──────────────────────────────────────────

func recording() -> bool:
	return _recording


func take_path() -> String:
	return _path


func intents() -> Array[String]:
	return _intents.duplicate()


func serving() -> bool:
	return _server != null


func state() -> Dictionary:
	var h: Dictionary = haul.state() if haul != null else {}
	return {"available": _android != null, "recording": _recording,
		"path": _path.get_file(), "serving": _server != null,
		"haul": h, "fault": _fault, "note": _last_note, "said": _last_said}


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)


## THE SEAM'S ONE SENTENCE. See [said] — the only operation in HexCam that this
## file performs rather than merely serves, and therefore the only one it speaks.
func _say(line: String) -> void:
	_last_said = line
	said.emit(line)


func _refuse(why: String) -> bool:
	_fault = why
	return Refusal.refuse(faulted, why)


## A motion-seam reading as a vector: the zero vector when absent.
func _vec(v: Variant) -> Vector3:
	return v if v is Vector3 else Vector3.ZERO
