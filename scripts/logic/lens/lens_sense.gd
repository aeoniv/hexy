extends Node
## LENS SENSE — where this phone is in the room, and where a thing is in it.
##
## Phase 19's first slice. The lens is NOT a seventh door: the bar has six and
## keeps six (`docs/SURFACE.md`). It is a SURFACE the doors borrow — a way of
## answering that puts a word at a place instead of at the bottom of the glass.
## FIND already knows a bearing and draws an arrow on flat chrome; VIDEO already
## knows where four phones should stand and can only say so in text. Neither
## wants a new button. Both want somewhere to point.
##
## THIS FILE MAKES NO MEANING, and that is inherited from `pose_sense.gd` on
## purpose. It owns a session, holds a pose, holds one floor and holds a small
## book of anchors somebody placed. It does not decide what an anchor is FOR, it
## renders nothing, and it knows the name of no door. What is built here is the
## WIRE; what is pinned to it is somebody else's sentence.
##
## SIX LAWS.
##
## 1. THE CAMERA IS CONTENDED, AND THE LENS LOSES. `android_plugin/ixbody` owns
##    CameraX for MediaPipe and the rig owns it for a take; ARCore takes the
##    camera for itself and fights both. So: this seam REFUSES to start while the
##    face camera's WINDOW IS OPEN (or held open by a screen), while the back
##    lens is open, or while the rig is
##    armed or recording — and if any of those becomes true under a running
##    session it STOPS ITSELF, out loud, in one line. TEARDOWN BEFORE ARM IS LAW.
##    The refusal is not a courtesy check somewhere else; it is here, on the only
##    door in, so there is one place it can be wrong.
##
## 2. OFF MEANS NOTHING HAPPENS, and off is the default. `_state` starts OFF, no
##    backend is bound until `attach_backend`, and every handler below returns on
##    its first line while the session is not running — so a frame already in
##    flight when somebody stopped the lens lands on the floor rather than on a
##    pose nothing is standing behind.
##
## 3. THE SHAPES ARE HONEST WHEN THERE IS NOTHING. `pose()` returns **null**, not
##    an identity transform — the origin of the room is a real and different
##    claim from "nobody measured". `floor_plane()` returns `{}` rather than a
##    plane at y=0, and `anchors()` returns an empty array rather than the ones
##    from the session before this one.
##
## 4. A POSE ROTS. Tracking runs at camera rate; a transform held across a pocket
##    is a claim about where a phone is that nothing has looked at. Past
##    `STALE_MS` the state falls to LOST on its own, and LOST answers null.
##
## 5. NOT EVERY PHONE HAS ONE. The Fold is ARCore-certified; the A22 is not, and
##    there will always be a phone in the room that is not. `supported()` is
##    asked before anything is offered, and `degrade_line()` is the sentence a
##    door says instead of drawing — words and the flat radar, which both already
##    work. A lens is a nicer answer, never the only one. AND THE ANSWER ARRIVES
##    LATE: ARCore's availability check is asynchronous and shrugs first, so
##    `supported()` starts as an opening guess and `lens_supported` corrects it.
##    Nothing here may cache the shrug — the Fold did, on 2026-09-03, and spent a
##    day looking uncertified.
##
## 6. CAMERA AND SCREEN TOGETHER, ALWAYS. The owner's ruling, 2026-09-03, and it
##    is a law rather than a feature: when the lens is on, the camera image IS on
##    the screen. There is no blind-tracking mode for a person — the readout-only
##    state this seam used to have was SCAFFOLDING. So THIS FILE IS THE ONE OWNER
##    of `scripts/ui/overlay_stack.gd`: it raises the stage the moment the room is
##    being tracked, it takes the view down with the session, and a view a person
##    closes STOPS THE SESSION. Two things deciding whether the camera is on the
##    glass is how a screen ends up disagreeing with the hardware, so exactly one
##    does, and it is the same file the contention law lives in.
##
## THE BACKEND IS PLUGGABLE, and the mock is not a stopgap. It drives the same
## handlers, the same staleness and the same signals a device session will, so
## every caller, every primitive and every test runs headless with no camera and
## no ARCore in the room. `backend_name()` is honest, exactly as PoseSense and
## MnnRuntime are: a mock pose is never presented as a measured one.

## The session moved. Carries what it was and what it became, both from [STATES].
signal state_changed(from: String, to: String)
## A new phone pose, in room space: metres, +Y up, origin where the session
## started. Emitted only while TRACKING.
signal pose_changed(xform: Transform3D)
## The floor was found, or moved. Carries its height in metres above the origin.
signal floor_changed(y: float)
## Somebody pinned a point of the room. Carries the id it was given and where.
signal anchor_placed(id: String, at: Vector3)
signal anchor_dropped(id: String)
## THE LOUD ONE. A start was asked for and refused, or a running session was torn
## down under law 1. Verbatim, and a person is meant to read it — a lens that
## silently declines is a lens somebody will hunt a bug in.
signal refused(why: String)
## WHETHER THIS PHONE HAS A LENS AT ALL, once something definitive is known.
## ARCore answers that question ASYNCHRONOUSLY — its first reply is "still
## checking" — so a single early ask is a shrug, and a shrug cached at attach is
## how a certified phone spent a shoot with a disabled toggle. The panel listens
## to this and redraws when the real answer lands.
signal supported_changed(can: bool)
## A picture of the room arrived. RGBA8, tightly packed, top row first, already
## cropped and turned the right way up for the glass by the session itself. The
## view listens; nothing else may, and nothing keeps it.
signal framed(w: int, h: int)

## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
const SINGLETON := "IxLens"
## THE ONE DOOR TO IxLens. Refactor R5.
const LensAdapterScript = preload("res://scripts/logic/senses/adapters/lens_adapter.gd")
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixlens/2"

## ── the states ───────────────────────────────────────────────────────────────
## OFF is not "idle": nothing is bound, nothing is running and nothing is held.
const S_OFF := "off"
## Asked for, not yet answering. ARCore needs a handful of frames of parallax
## before it has any pose at all, and pretending otherwise would mean drawing an
## arrow off a transform nobody measured.
const S_STARTING := "starting"
const S_TRACKING := "tracking"
## Running, but blind — a covered lens, a white wall, a phone in a pocket.
## Distinct from OFF because the session is alive and will come back on its own,
## and distinct from TRACKING because nothing here may be drawn on.
const S_LOST := "lost"
const STATES := [S_OFF, S_STARTING, S_TRACKING, S_LOST]

## A pose older than this is not a pose. Tracking runs at camera rate (~30 Hz),
## so half a second is fifteen frames of silence — long enough to survive one
## dropped frame and one scheduler hiccup, short enough that nothing is drawn
## over a room that moved while nobody was looking.
const STALE_MS := 500

## How many anchors one session may hold. Not a memory bound — a legibility one.
## Every anchor is something drawn on the glass, and a room with forty labels in
## it is a room with none.
const MAX_ANCHORS := 32

## What an anchor's id is made of, so two placed in the same millisecond differ.
const ID_HEX := 8


# ── the pure half ────────────────────────────────────────────────────────────
# No node, no session, no camera. Everything here is arithmetic a test can run
# with nothing built, and everything here is what the primitives are handed.


## The seven floats a session reports, as one matrix: position, then quaternion,
## in ARCore's own `Pose` order. ARCore is right-handed, +Y up, metres — the same
## convention Godot uses — so this is a repack and not a basis change, and saying
## so here is what stops somebody "fixing" it with a sign flip later.
static func xform_of(px: float, py: float, pz: float,
		qx: float, qy: float, qz: float, qw: float) -> Transform3D:
	var q := Quaternion(qx, qy, qz, qw)
	# A zero quaternion is not a rotation. It is what an uninitialised struct
	# looks like, and normalising one is a division by nothing.
	if q.length_squared() < 0.0001:
		q = Quaternion.IDENTITY
	return Transform3D(Basis(q.normalized()), Vector3(px, py, pz))


## Where the phone is, out of the transform it reports. Named rather than
## `.origin` at every call site, because "the position of the camera" and "the
## translation of a matrix" read as the same thing right up until somebody
## passes the wrong matrix.
static func eye_of(xform: Transform3D) -> Vector3:
	return xform.origin


## Which way the phone is looking. Godot cameras look down LOCAL -Z, and every
## bearing in this feature is measured off this one line — so if the convention
## is ever wrong it is wrong in exactly one place.
static func forward_of(xform: Transform3D) -> Vector3:
	return -xform.basis.z.normalized()


## The same, flattened onto the floor. A person pointing a phone at their feet is
## still facing a direction, and an arrow that tips into the ground with the
## phone is an arrow that stops meaning "that way".
static func heading_of(xform: Transform3D) -> Vector3:
	var f := forward_of(xform)
	var flat := Vector3(f.x, 0.0, f.z)
	# Straight down (or straight up) has no heading at all. Fall back to the
	# phone's own up-vector flattened — which is where its top edge points — and
	# say so by returning that rather than a silent zero somebody divides by.
	if flat.length() < 0.001:
		var u := xform.basis.y
		flat = Vector3(u.x, 0.0, u.z)
	if flat.length() < 0.001:
		return Vector3.FORWARD
	return flat.normalized()


## Metres from the phone to a point. Full 3D — a label one floor up is not close.
static func range_to(xform: Transform3D, at: Vector3) -> float:
	return xform.origin.distance_to(at)


## Compass-style bearing to a point, in degrees, RELATIVE TO WHERE THE PHONE IS
## FACING: 0 is dead ahead, positive is to the right, +/-180 is behind. This is
## the number every one of the four primitives is ultimately drawn from.
static func bearing_deg(xform: Transform3D, at: Vector3) -> float:
	var fwd := heading_of(xform)
	var to := at - xform.origin
	var flat := Vector3(to.x, 0.0, to.z)
	if flat.length() < 0.0001:
		return 0.0
	flat = flat.normalized()
	# The right-hand vector: the heading turned a quarter turn clockwise about
	# the world's up axis. Facing -Z, right is +X — which is the convention the
	# whole feature reads bearings in, written once here.
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	return rad_to_deg(atan2(flat.dot(right), flat.dot(fwd)))


## Wrap any angle into (-180, 180]. Used everywhere a bearing is compared, and
## written once because two implementations of this disagree at exactly 180.
static func wrap_deg(deg: float) -> float:
	var d := fposmod(deg + 180.0, 360.0) - 180.0
	return 180.0 if is_equal_approx(d, -180.0) else d


# ── the live half ────────────────────────────────────────────────────────────

var _backend: Object = null
var _android: Object = null
var _door := LensAdapterScript.new(NEEDS, "lens", "arcore", "mock")
var _state := S_OFF
var _pose := Transform3D()
var _pose_at := -1
var _floor := {}
var _anchors: Array[Dictionary] = []
var _next_id := 1
## Poses received and losses survived this session. Workshop numbers: a lens that
## has been on for a minute with zero poses is a covered camera or a session that
## never really started, and the one thing this repo has paid for twice is a
## pipeline that breaks in silence.
var _poses := 0
var _losses := 0
var _starts := 0
## Why the last start was refused, or the last session torn down. "" is not
## "fine" — it is "nothing has been refused yet".
var _why := ""
## Whether this handset can run a session at all. Assumed yes with a mock (there
## is nothing to be uncertified about in arithmetic) and asked of a real backend.
var _supported := true
## Pictures of the room that have reached the glass, counted the way `_poses` is
## counted — across sessions, never reset. The workshop's
## honesty number for law 6: a lens TRACKING with zero frames is a background
## that failed in silence, which is the one shape of failure this repo has paid
## for twice.
var _frames := 0

## THE SURFACE THE RULING IS ABOUT, and this file is its only owner — see law 6.
## Null on a headless run and on any caller that has not handed one over, and
## every use of it below is null-guarded for exactly that reason: a lens with no
## screen to draw on is still a lens that must refuse an armed rig correctly.
var _view: Object = null

## The three things that can be holding the camera. Duck-typed rather than
## typed against their scripts, so a test can hand this seam a stand-in and so
## this file does not import three subsystems to ask them one question each.
## THE ONE ARBITER. Phase 19: this used to be three duck-typed references and
## three questions asked of three subsystems, and the FIRST of those questions
## was wrong from the day it was written (it asked whether the face camera was
## CONSENTED, which defaults to true, rather than whether it was OPEN). Three
## places to be wrong about one camera is three places; `scripts/broker.gd`
## holds the whole picture and answers in one sentence.
var broker: Object = null


func _ready() -> void:
	attach()


## Finds the device plugin, if there is one. Idempotent, and it does NOT start a
## session — attaching is learning where the door is. Deliberately the same shape
## as `PoseSense.attach`, including the has_signal-never-has_method note: a
## JNISingleton answers false to has_method for every method it owns, so a guard
## around a plugin call is a call that silently never happens.
func attach() -> void:
	if _android != null:
		return
	# has_singleton, get_singleton and THE VERSION HANDSHAKE all happen in the
	# adapter; null back is either no plugin or a stale one, and this seam runs
	# its mock for both.
	_android = _door.attach("lens: source=mock (no %s)" % SINGLETON)
	if _android == null:
		return
	attach_backend(_android)
	print("lens: source=ixlens")


## Bind the thing that produces poses: the plugin singleton on a phone, the mock
## node everywhere else. Connects whichever of the four signals it has and says
## which it does not — a backend missing `lens_plane` is a lens with no floor,
## which is a degraded feature rather than a broken one, and the log should say
## so before somebody debugs a ZONE that was never going to be drawn.
func attach_backend(node: Object) -> void:
	if node == null:
		return
	_backend = node
	for sig: String in ["lens_pose", "lens_plane", "lens_tracking", "lens_error",
			"lens_supported", "lens_frame"]:
		if node.has_signal(sig):
			if not node.is_connected(sig, Callable(self, "_on_" + sig)):
				node.connect(sig, Callable(self, "_on_" + sig))
		else:
			print("lens: backend has no ", sig, " — the reading stays partial")
	# CALLED, NEVER GUARDED. `has_method` is the trap this file's docstring names
	# above and `pose_sense.gd:185` records in the same words: a JNISingleton
	# answers false to it for every @UsedByGodot method it owns, so
	# a has_method guard around the question below on a real IxLens is a phone
	# that stays
	# "supported" forever because nothing ever asked it. A lens backend answers
	# all six — the mock in `mock_lens.gd` and the plugin both — so the gate is
	# whether a backend is bound at all, and it is bound right here.
	#
	# BUT THE ANSWER IS NOT CACHED AS FINAL, and that is the other half of the
	# same bug. `ArCoreApk.checkAvailability` is ASYNCHRONOUS: its first reply on
	# any process is "still checking", which reads as false, and a false latched
	# here disabled the lens row on an ARCore-certified Fold for the whole
	# session. So this is an OPENING answer only — `lens_supported` carries the
	# definitive one whenever ARCore commits, and [_on_lens_supported] below is
	# allowed to change its mind. The signal is gated by has_signal, never
	# has_method, exactly as the four above are.
	_set_supported(bool(node.call("supported")))


## LAW 6, WIRED. Hand this the fullscreen view and it becomes the view's only
## owner: raised when the room is being tracked, taken down when the session
## ends, and — the second half of the ruling — a view the person closes takes the
## session down with it. Idempotent, and a null unbinds.
func attach_view(view: Object) -> void:
	if _view == view:
		return
	if _view != null and _view.has_signal("closed") \
			and _view.is_connected("closed", Callable(self, "stop")):
		_view.disconnect("closed", Callable(self, "stop"))
	_view = view
	if _view == null:
		return
	if _view.has_signal("closed"):
		_view.connect("closed", Callable(self, "stop"))
	else:
		print("lens: the view cannot be closed — the session has no way out")
	# A view bound while a session is already running catches up immediately,
	# rather than waiting for a state change that has already happened.
	if _state == S_TRACKING or _state == S_LOST:
		_raise_view()
	else:
		_view.call("dismiss")


func view() -> Object:
	return _view


## UP, AND POINTED THROUGH THE SAME FRUSTUM THE SESSION IS. The projection is
## asked for HERE and not in the view, because the backend is this file's and the
## view must not know a plugin exists.
func _raise_view() -> void:
	if _view == null or bool(_view.call("mounted")):
		return
	_view.call("mount")
	if _backend != null:
		var nf: Vector2 = _view.call("near_far")
		var m: Variant = _backend.call("lens_projection", nf.x, nf.y)
		if m is Array or m is PackedFloat64Array:
			_view.call("set_projection", Array(m))


func _drop_view() -> void:
	if _view == null:
		return
	_view.call("dismiss")


## The screen this seam's holds belong to, so leaving it releases them (broker
## law 3). Set by main.gd on every mode change, like every other seam's.
var broker_mode := ""


## THE ONE BACKGROUND, `scripts/ui/picture_surface.gd`. Wired by main.gd. Null
## on a desktop and in a test that only cares about poses, which is why every
## call through it is guarded — a lens with nowhere to draw is still a lens.
var picture: Object = null


## THE ARBITER THIS SEAM LOSES TO. Wired by main.gd, once. Null means nobody is
## arbitrating, which on a desktop and in a test rig means the camera is free —
## the same "a null broker allows" law every other seam lives by.
func watch(arbiter: Object = null) -> void:
	broker = arbiter


func available() -> bool:
	return _android != null


## "arcore" when a device session is answering, "mock" otherwise. Said to
## everybody, and never fudged: a mocked pose presented as a measured one is how
## a field test passes on a phone that never saw the room.
func backend_name() -> String:
	return "arcore" if available() else "mock"


## Whether this handset can run a session at all. False on the A22 and on every
## other phone Google never certified — see law 5 and [degrade_line].
func supported() -> bool:
	return _supported


func set_supported(can: bool) -> void:
	_set_supported(can)


## THE ONE PLACE `_supported` MOVES, so a change is always announced. A phone
## whose lens became available while the panel was open is a row that has to
## redraw, and a seam that flipped the flag quietly would leave a live toggle
## looking dead until something else happened to repaint.
func _set_supported(can: bool) -> void:
	if can == _supported:
		return
	_supported = can
	supported_changed.emit(can)


## THE LATE, DEFINITIVE ANSWER. ARCore would not give it synchronously, so it
## arrives here — possibly a second after attach, possibly never on a phone that
## answers no immediately. Believed either way: this is the only source that has
## actually finished asking.
func _on_lens_supported(can: bool) -> void:
	print("lens: this phone ", "has a lens" if can else "has no lens")
	_set_supported(can)


## What a door says INSTEAD of drawing, on a phone with no lens. One sentence,
## and it names the alternative rather than apologising: the arrow on the flat
## glass and the radar dial are not a consolation prize, they are how this app
## pointed at things before there was a lens and how it still points on most
## phones in the room.
static func degrade_line() -> String:
	return "no lens on this phone — pointing stays on the flat glass"


# ── the switch ───────────────────────────────────────────────────────────────


func state() -> String:
	return _state


func running() -> bool:
	return _state == S_STARTING or _state == S_TRACKING or _state == S_LOST


func tracking(now_ms: int = -1) -> bool:
	return _state == S_TRACKING and _fresh(now_ms)


## LAW 1, AS ONE QUESTION TO ONE FILE. "" means the camera is free; anything
## else is the sentence a person reads about why the lens did not open.
##
## WHAT THIS REPLACES, and it is the whole of defect D2 plus three of the four
## contention systems. This function used to ask three subsystems three
## duck-typed questions of its own, and the first one asked
## `body.consented()` — consent DEFAULTS TO TRUE, it is the person's standing
## permission and not a running sensor, while the face lane actually has the
## camera for 1.5 seconds in every 30. So on an ordinary phone out of the box
## the lens was told "ixbody has the camera" for twenty-eight and a half seconds
## out of every thirty: refused at every start, and torn down by [guard] on the
## tick after any start that slipped through.
##
## The right question is occupancy, and the file that knows about occupancy is
## the broker — including the part this seam could never have known on its own,
## that ARCore fights CameraX on BOTH lenses and that a rig outranks everybody.
## `why_not` is one reader and one wording, so the sentence in a test is the
## sentence on the glass.
func contention() -> String:
	if broker == null:
		return ""
	return String(broker.call("why_not", BrokerScript.BACK_LENS,
		BrokerScript.HOLDER_LENS))


## THE ONLY DOOR IN. Returns what the session actually became, which is not
## always what was asked: a phone with no ARCore answers false, and so does one
## whose camera another lane is already holding. A seam that reported "starting"
## over a session that was refused would leave a door waiting for a pose that is
## never coming.
func start() -> bool:
	if running():
		return true
	if not _supported:
		return _refuse(degrade_line())
	var busy := contention()
	if busy != "":
		return _refuse(busy)
	# AND IT IS TAKEN, not merely found free. Before this the lens asked whether
	# anybody had the camera and then opened one without telling anybody — so
	# every other lane went on believing the camera was free, and the refusal
	# only ever worked in one direction. ARCore excludes both lenses, which the
	# broker's exclusion table already says, so this one take is the whole
	# statement.
	if broker != null and not bool(broker.call("take", BrokerScript.BACK_LENS,
			BrokerScript.HOLDER_LENS, broker_mode)):
		return _refuse(contention())
	_why = ""
	_starts += 1
	_go(S_STARTING)
	# No has_method guard: see [attach_backend]. A guarded start on a device is a
	# start that never happens and a seam that reports success over a session
	# nothing opened.
	if _backend != null:
		if not bool(_backend.call("lens_start")):
			_go(S_OFF)
			return _refuse("the session would not open")
	return true


## Close it, and FORGET. A pose left lying about after the session that measured
## it was torn down is a claim about a room nothing is looking at, and anchors
## are placed against an origin that no longer exists — ARCore mints a new one
## every session, so keeping them would be keeping coordinates in a frame that
## is gone. Deliberately louder than a flag flip, because this is also what
## `guard()` calls a hundred milliseconds before an ARM.
func stop() -> void:
	if _state == S_OFF:
		return
	# THE ONE THAT COSTS A TAKE if it is guarded. A has_method check in front of
	# this is a session that is never torn down on a device, which is
	# TEARDOWN-BEFORE-ARM failing silently a hundred milliseconds before an ARM.
	if _backend != null:
		_backend.call("lens_stop")
	# EVERYTHING IT HAS, not just the one it asked for. ARCore excludes both
	# lenses, so a take of the back one brings the front one across as well (the
	# broker's pair rule) — and releasing only the back one would leave this
	# seam holding a front lens it never wanted and the face window shut forever
	# afterwards.
	if broker != null:
		broker.call("release_all", BrokerScript.HOLDER_LENS)
	# AND THE PICTURE GOES WITH IT. A frame left on the glass after the session
	# that took it closed is a photograph of a room, held — this file's promise
	# is that nothing is kept, and the surface's `release` is how it is honoured
	# from here without reaching past whoever draws next.
	if picture != null:
		picture.call("release", "lens")
	_forget()
	_go(S_OFF)


## LAW 1'S SECOND HALF, and the reason it is a law rather than a check. Called on
## every tick and before every ARM: if the camera was taken while the lens had
## it, the lens lets go — immediately, with one honest line. Returns true if it
## had to. TEARDOWN BEFORE ARM.
func guard() -> bool:
	if not running():
		return false
	var busy := contention()
	if busy == "":
		return false
	stop()
	_why = busy
	print("lens: stood down — ", busy)
	refused.emit(busy)
	return true


## Age the session. No `_process` of its own: `main.gd` drives this from the same
## place it drives every other clock, so a lens cannot keep a phone awake by
## existing. Idempotent and cheap while OFF.
func tick(now_ms: int = -1) -> void:
	if not running():
		return
	if guard():
		return
	if _state == S_TRACKING and not _fresh(now_ms):
		_losses += 1
		_go(S_LOST)


func _forget() -> void:
	_pose = Transform3D()
	_pose_at = -1
	_floor = {}
	_anchors.clear()


## THE ONE PLACE THE STATE MOVES, and therefore — law 6 — the one place the view
## goes up and comes down. Raised on TRACKING, because that is the first moment
## there is a room to draw; kept up through LOST, because a person who has lost
## tracking needs to SEE the room to point the phone somewhere better, and taking
## the picture away at that exact moment is the worst possible time; down on OFF,
## with the session.
func _go(to: String) -> void:
	if to == _state:
		return
	var from := _state
	_state = to
	if to == S_TRACKING:
		_raise_view()
	elif to == S_OFF:
		_drop_view()
	state_changed.emit(from, to)


func _refuse(why: String) -> bool:
	_why = why
	return Refusal.refuse_logged("lens: refused — ", refused, why)


func _fresh(now_ms: int = -1) -> bool:
	if _pose_at < 0:
		return false
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	return now - _pose_at < STALE_MS


# ── what is being held right now ─────────────────────────────────────────────


## Where the phone is and which way it faces, or **null**. Never an identity
## transform: the origin of the room, facing -Z, is a real and different claim
## from "nobody has measured". Law 3, and the reason every caller in this feature
## writes `if p == null` instead of trusting a matrix it was handed.
func pose(now_ms: int = -1) -> Variant:
	if _state != S_TRACKING or not _fresh(now_ms):
		return null
	return _pose


func has_pose(now_ms: int = -1) -> bool:
	return pose(now_ms) != null


## The floor, as `{"y": float, "centre": Vector3, "extent": Vector2}`, or `{}`.
## ONE plane, deliberately: hexy needs the ground to stand a GHOST on and to draw
## a ZONE across, and a phone that reports eleven planes has still only got one
## floor. Named `floor_plane` and not `floor` because GDScript already has a
## `floor()` and a shadowed builtin is a bug waiting for a tired evening.
func floor_plane() -> Dictionary:
	if not running() or _floor.is_empty():
		return {}
	return _floor.duplicate(true)


func has_floor() -> bool:
	return not floor_plane().is_empty()


## The floor's height in metres above the session origin, or **null** — which is
## not zero, because the session origin is wherever the phone was held when it
## started and the ground is very rarely exactly there.
func floor_y() -> Variant:
	var f := floor_plane()
	return null if f.is_empty() else float(f.get("y", 0.0))


func poses_seen() -> int:
	return _poses


func losses() -> int:
	return _losses


func sessions_started() -> int:
	return _starts


## The last refusal, verbatim. "" is "nothing has been refused yet".
func why() -> String:
	return _why


# ── the anchor book ──────────────────────────────────────────────────────────
# A place in the room, remembered by name. Not ARCore Anchors yet — those are
# device-side handles the plugin will hold and re-report as they drift; this is
# the book that says which of them hexy asked for and what each was called. The
# split is deliberate: the names are hexy's and survive a bring-up, the handles
# are the session's and do not.


## Pin a point of the room. Returns the id it was given, or "" if it was refused
## — no session, or the book is full. Never a silent no-op: an anchor that was
## not placed and reported as placed is a label that will never appear and a
## person who will look for it.
func place(name_v: String, at: Vector3) -> String:
	if _state != S_TRACKING:
		_refuse("nothing is tracking — there is no room to pin to")
		return ""
	if _anchors.size() >= MAX_ANCHORS:
		_refuse("the room already holds %d marks" % MAX_ANCHORS)
		return ""
	var id := "a%0*x" % [ID_HEX, _next_id]
	_next_id += 1
	_anchors.append({
		"id": id,
		"name": name_v,
		"at": at,
		"placed_ms": Time.get_ticks_msec(),
	})
	if _backend != null:
		_backend.call("lens_anchor", id, at.x, at.y, at.z)
	anchor_placed.emit(id, at)
	return id


## WHERE A TAP LANDS IN THE ROOM, or **null**. Screen pixels in, a world point
## out — the one question a backend can answer and hexy cannot, because it needs
## the camera frame the ray was cast through.
##
## Null, not the origin, and not a guess: a ray that met no floor met nothing,
## and a mark placed at the origin because a tap missed is a mark in the middle
## of a room nobody pointed at. Doors ask this and then decide; they are not
## handed a point that pretends to be a hit.
func hit_test(sx: float, sy: float) -> Variant:
	if _state != S_TRACKING:
		return null
	if _backend == null:
		return null
	var got: Variant = _backend.call("lens_hit", sx, sy)
	# Three floats or nothing. A PackedFloat64Array from the plugin and a plain
	# Array from the mock both answer size(), which is the whole reason this
	# reads a length rather than a type.
	if got == null or not (got is Array or got is PackedFloat64Array):
		return null
	if got.size() < 3:
		return null
	return Vector3(float(got[0]), float(got[1]), float(got[2]))


## Tap, hit, pin — the whole gesture, in one call, so no door has to know that
## screen pixels and room metres are different things. Returns the id, or "".
func place_at_tap(name_v: String, sx: float, sy: float) -> String:
	var at: Variant = hit_test(sx, sy)
	if at == null:
		_refuse("that tap met nothing the lens trusts")
		return ""
	return place(name_v, at)


## One anchor, or `{}`. A copy: a caller that mutated what it was handed would be
## moving a mark in the room by reading it.
func anchor(id: String) -> Dictionary:
	for a in _anchors:
		if String(a.get("id", "")) == id:
			return a.duplicate(true)
	return {}


func anchors() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in _anchors:
		out.append(a.duplicate(true))
	return out


## Every anchor carrying a given name, oldest first. Doors name their marks
## rather than keeping ids — FIND wants "the bottle", not "a00000003".
func named(name_v: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in _anchors:
		if String(a.get("name", "")) == name_v:
			out.append(a.duplicate(true))
	return out


func anchor_count() -> int:
	return _anchors.size()


func drop(id: String) -> bool:
	for i in _anchors.size():
		if String(_anchors[i].get("id", "")) == id:
			_anchors.remove_at(i)
			if _backend != null:
				_backend.call("lens_drop", id)
			anchor_dropped.emit(id)
			return true
	return false


func drop_all() -> void:
	for a in anchors():
		drop(String(a.get("id", "")))


# ── what the backend says ────────────────────────────────────────────────────
# EVERY HANDLER CHECKS THE SESSION FIRST. Law 2 in its structural form: there is
# no path through any of these that writes state while the lens is off, so a
# frame already in flight when somebody stood the session down lands on the floor
# instead of on a pose nothing is standing behind.


## SEVEN FLOATS, not a Transform3D, and that is the JNI boundary talking rather
## than a preference. Godot's Android SignalInfo carries boxed primitives and
## strings and nothing else — ixbody hands over four doubles for a face and
## ixloc three for a fix, for exactly this reason — so a pose crosses as
## position and quaternion, in ARCore's own `Pose` order, and becomes a matrix
## here. One conversion, one place to be wrong.
func _on_lens_pose(px: float, py: float, pz: float,
		qx: float, qy: float, qz: float, qw: float) -> void:
	if not running():
		return
	_pose = xform_of(px, py, pz, qx, qy, qz, qw)
	_pose_at = Time.get_ticks_msec()
	_poses += 1
	if _state != S_TRACKING:
		_go(S_TRACKING)
	# THE EYE FOLLOWS THE PHONE. Straight on, in the same breath as the pose
	# arriving, because a camera one frame behind the picture it is drawn over is
	# an arrow that swims.
	if _view != null:
		_view.call("set_pose", _pose)
	pose_changed.emit(_pose)


## The floor moved, or was found. ARCore grows a plane as it sees more of it, so
## this arrives repeatedly with the same plane getting bigger; the newest wins.
func _on_lens_plane(y: float, cx: float, cy: float, cz: float,
		ex: float, ez: float) -> void:
	if not running():
		return
	# A plane with no area is not a plane. It is what a session reports in the
	# first frames before it has resolved one, and standing a ghost on it would
	# put a phone-shaped hole at the origin of the room.
	if ex <= 0.0 or ez <= 0.0:
		return
	_floor = {"y": y, "centre": Vector3(cx, cy, cz), "extent": Vector2(ex, ez)}
	floor_changed.emit(y)


## The session says it lost the room, or found it again. Believed immediately —
## the backend knows before the staleness clock does, and half a second of
## drawing on a room that has moved is exactly what law 4 exists to prevent.
func _on_lens_tracking(ok: bool) -> void:
	if not running():
		return
	if ok:
		if _state != S_TRACKING and _fresh():
			_go(S_TRACKING)
	elif _state == S_TRACKING:
		_losses += 1
		_go(S_LOST)


## A PICTURE OF THE ROOM — law 6's traffic, and the only frame that crosses this
## boundary. Straight to the view and nowhere else: it is not stored, not named,
## not written, not sent and not counted as anything but a number. `framed`
## carries the SIZE and not the bytes, deliberately, so nothing downstream can
## subscribe itself to a video feed by accident.
func _on_lens_frame(bytes: PackedByteArray, w: int, h: int) -> void:
	if not running():
		return
	_frames += 1
	# TO THE ONE BACKGROUND. This used to go to a TextureRect inside the lens's
	# own view, which is how the app ended up with two surfaces drawing camera
	# pixels — this one and `preview_view.gd` — each with its own staleness
	# clock and neither aware of the other. `picture_surface.gd` ranks the
	# producers and this one outranks both the others, because an AR session
	# that is up owns the camera.
	if picture != null:
		picture.call("show_lens", bytes, w, h)
	framed.emit(w, h)


func frames_seen() -> int:
	return _frames


func _on_lens_error(why_v: String) -> void:
	_why = why_v
	print("lens: fault ", why_v)
	stop()
	refused.emit(why_v)


# ── the mock ─────────────────────────────────────────────────────────────────
# The desktop rig, forever, and not a stopgap. It runs the whole path a device
# runs — the same handlers, the same staleness, the same signals — and it never
# claims to be one: `backend_name()` says "mock" and says it to everybody.


## A phone pose the mock can offer: standing at `at`, facing `yaw_deg` clockwise
## from -Z, held at eye height. Deliberately not a plausible walk — it is a
## transform for exercising a wire, and dressing it up as a person's stroll would
## invite somebody to read meaning off it.
static func mock_pose(at: Vector3 = Vector3.ZERO, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), at)


## Injection point for tests and the desktop rig, delivered through the same
## handlers a plugin's signals land on. NOT a shortcut past the switch: a mock
## frame offered to a lens nobody started does exactly nothing, which is the
## property the smoke test leans on.
## Takes a whole matrix and takes it apart again, deliberately: a test that
## injected the seven floats directly would be a test that never proves the
## unpacking above agrees with anything.
func offer_mock_pose(xform: Transform3D) -> void:
	var q := xform.basis.get_rotation_quaternion()
	_on_lens_pose(xform.origin.x, xform.origin.y, xform.origin.z,
		q.x, q.y, q.z, q.w)


func offer_mock_floor(y: float, centre: Vector3 = Vector3.ZERO,
		extent: Vector2 = Vector2(4.0, 4.0)) -> void:
	_on_lens_plane(y, centre.x, centre.y, centre.z, extent.x, extent.y)


func offer_mock_tracking(ok: bool) -> void:
	_on_lens_tracking(ok)


## A picture, mocked. Flat grey by default, and obviously synthetic — the point
## of it is the LIFECYCLE, not the pixels: that a frame at an off lens does
## nothing, and that a frame at a running one reaches the view.
func offer_mock_frame(w: int = 8, h: int = 8) -> void:
	var b := PackedByteArray()
	b.resize(w * h * 4)
	b.fill(128)
	_on_lens_frame(b, w, h)


func _exit_tree() -> void:
	# A scene teardown is not consent to keep holding a camera.
	if running():
		stop()
