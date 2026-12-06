extends Node
## POSE SENSE — the body, the hands and a settled hand shape, as numbers.
##
## Phase 13, the second slice harvested out of ix64-avatar's `ixmirror`. On
## Android the same IxBody singleton `body_sense.gd` already talks to answers,
## because it is the same camera on the same duty cycle; everywhere else a
## deterministic mock does, so every caller and every test runs headless with no
## camera at all. `backend_name()` is honest, exactly as BodySense and MnnRuntime
## are: a mock reading is never presented as a real one.
##
## THIS FILE MAKES NO MEANING, AND THAT IS THE WHOLE DESIGN. It receives
## landmarks, remembers the most recent set, and answers questions about what it
## is holding. It does not decide what a raised hand is for, what a pose means,
## whether somebody is standing or sitting, or when a gesture is a command. Every
## one of those is a ruling the owner has not made yet, and a seam that guessed
## one would have to be unguessed later by whoever makes it. What is built here
## is the WIRE; what travels on it is somebody else's sentence.
##
## FOUR LAWS, and the first two are inherited rather than restated:
##
## 1. NOTHING HERE STARTS A CAMERA. Not a tick, not a signal, not a caller —
##    there is no code path in this file that binds a lens, because the lane it
##    reads rides on frames `body_sense.gd`'s consented duty cycle is already
##    producing. Switching this on between windows loads two graphs and sees
##    nothing; the next reading arrives when the FACE window next opens, under
##    the consent switch a person pressed. That is not a courtesy, it is the
##    arrangement: one camera owner, one consent switch, one place to be wrong.
##
## 2. OFF MEANS NOTHING HAPPENS, and off is the default. `_on` starts false, the
##    plugin's graphs are not built until `set_on(true)`, and every signal
##    handler below returns on its first line while it is false — so a stray
##    signal from a lane somebody just switched off cannot write state. The
##    smoke test asserts this against a full session of injected signals rather
##    than by reading the flag.
##
## 3. LANDMARKS DO NOT BECOME EVENTS. They are held here and read here, and
##    there is deliberately no `make_event()` in this file: `body_sense.gd`'s
##    `event_is_clean()` refuses a float array at any depth under any name, and
##    that law is right. A skeleton is a measurement of a person's body, and the
##    mesh, the ledger and the tangle have no business carrying one. What may
##    cross to another phone is a word about a body, and nothing in this build
##    mints one.
##
## 4. THE SHAPES ARE HONEST WHEN THERE IS NOTHING. `pose()` returns an empty
##    array rather than 33 zeroed landmarks, `hand()` returns empty rather than a
##    fist at the origin, and `gesture()` returns "none" rather than the last
##    thing seen an hour ago. A zero that means "not measured" and a zero that
##    means "measured as zero" must never share a value.

## A body arrived: WHEN THE FRAME WAS, then 33 landmarks flat as
## (x, y, z, visibility) twice over.
##
## `at_ns` is on `chirp_sense.now_nanos` — `System.nanoTime`, the one clock this
## app's chirps, takes and rave cues are all on — so a body and a chirp arrival
## may be subtracted from each other. It is the FRAME's instant, not this seam's:
## the graph hands a result back several frames after the shutter, and the two
## are as far apart as its queue is deep. 0 means the plugin never stamped that
## frame, which is not a time and must not be treated as one.
##
## `landmarks` is WORLD space — metres from the hip midpoint — so it is a shape
## and not a place on a screen. `norm` is the SAME body in NORMALIZED IMAGE
## space, [0, 1] fractions of the frame, which is what a COCO-shaped consumer
## reads; honest empty when the frame carried none, exactly
## as the recorded lane's is.
signal pose_changed(at_ns: int, landmarks: PackedFloat32Array,
	norm: PackedFloat32Array)
## A hand arrived: the side, and 21 landmarks flat as (x, y, z) RELATIVE TO THE
## WRIST. Wrist-relative because a hand's shape is what a hand is; where the arm
## is, is the pose's business.
signal hand_changed(side: String, landmarks: PackedFloat32Array)
## A hand shape HELD STILL long enough to count as one. Fires on the transition
## into a shape, never per frame, so a listener may treat every emission as one
## occurrence — see IxPose.GestureDebounce, which is where the holding is judged.
signal gesture_changed(side: String, label: String)
## The lane was switched on or off. Carries what it became.
signal pose_on_changed(on: bool)

## A recorded take produced a pose: the frame's position in the file in
## milliseconds, the same 33x4 WORLD array the live lane sends, and a second
## 33x4 array of the SAME landmarks in NORMALIZED IMAGE space — [0, 1]
## fractions of the frame, for a consumer that wants COCO coords rather than
## metres from the hip. Honest empty
## (a zero-length array) when the take's own frame carried no image-space
## reading — never a world landmark relabelled as one.
signal video_pose(at_ms: float, landmarks: PackedFloat32Array,
	norm: PackedFloat32Array)
## The take was walked to its end. Carries how many frames had a body in them —
## which may be zero, and zero is a finding rather than a failure.
signal video_done(frames: int)
## The take could not be read, or the graph fell over on it. Verbatim.
signal video_failed(why: String)

## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
const SINGLETON := "IxBody"
## THE SAME ONE DOOR body_sense.gd opens. Refactor R5.
const BodyAdapterScript = preload("res://scripts/logic/senses/adapters/body_adapter.gd")
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixbody/9"

## How many numbers a body is: 33 landmarks of (x, y, z, visibility).
const POSE_POINTS := 33
const POSE_STRIDE := 4
const POSE_FLOATS := POSE_POINTS * POSE_STRIDE
## How many numbers a hand is: 21 landmarks of (x, y, z).
const HAND_POINTS := 21
const HAND_STRIDE := 3
const HAND_FLOATS := HAND_POINTS * HAND_STRIDE

const SIDE_LEFT := "left"
const SIDE_RIGHT := "right"
const SIDES := [SIDE_LEFT, SIDE_RIGHT]

## The word for no shape at all. Not the absence of a reading — the reading
## "this hand is not making a shape", which is what MediaPipe's floored
## classification comes to and what the debounce settles on when a hand leaves.
const GESTURE_NONE := "none"
## Every label the recogniser can settle on, renamed in IxPose.GESTURE_LABELS.
## Declared here so a caller can spell one without a magic string and so a test
## can assert the two sides agree — a label that exists on one side of the JNI
## boundary and not the other is the silent failure this list exists to prevent.
const GESTURES := [GESTURE_NONE, "open_palm", "fist", "point", "thumbs_up",
	"thumbs_down", "victory", "iloveyou"]

## A reading older than this is not a reading. The face window is 1.5 s long
## every 30 s (BodySense.WINDOW_MS / PERIOD_MS), so between windows there is
## genuinely nobody being looked at, and a skeleton held from twenty seconds ago
## would be a claim about a room nothing has seen. Sized to outlive a window and
## die well inside the gap.
const STALE_MS := 3000

## (b206, pose rate) THE RATE PROOF LINE, once a second while the lane is on:
##   hexy proof: pose_rate in=<frames/s> out=<bodies/s> ms_infer=<ms> delegate=<gpu|cpu> model=<full|lite>
##     res=<w>x<h> ms_hand=<ms> hands=<n/s> got=<bodies/s this seam received>
## (b208) delegate is the placement "<body>+<hands>" (gpu+cpu, cpu+gpu, cpu+cpu), "~" while timed.
## read from the plugin's `pose_rate()` (ixbody/9); with no plugin the mock says what it can
## (its own bodies a second, delegate=none model=mock).
## (b207) DRIVEN BY THE SIGNALS, NOT BY _process: body_live.gd holds this node OUT of the tree
## (a bare PoseSense.new()), so a _process-only line never printed on the A22. Every body or
## hand that arrives asks whether a second has passed; _process still asks when in a tree.
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const RATE_EVERY_MS := 1000
const CALL_POSE_RATE := "pose_rate"
const RATE_KEYS: PackedStringArray = ["in", "out", "ms_infer", "delegate", "model", "res",
	"ms_hand", "hands", "got"]


## Whether an array is the shape a body is. Static so the check is available to
## anything that receives one, and so a test can run it with no node at all.
static func pose_is_whole(lms: PackedFloat32Array) -> bool:
	return lms.size() == POSE_FLOATS


static func hand_is_whole(lms: PackedFloat32Array) -> bool:
	return lms.size() == HAND_FLOATS


## The (x, y, z, visibility) of one pose landmark, or an empty array if the
## index is not one this body has. Never a zeroed placeholder — see law 4.
static func pose_point(lms: PackedFloat32Array, i: int) -> PackedFloat32Array:
	if i < 0 or (i + 1) * POSE_STRIDE > lms.size():
		return PackedFloat32Array()
	return lms.slice(i * POSE_STRIDE, (i + 1) * POSE_STRIDE)


static func hand_point(lms: PackedFloat32Array, i: int) -> PackedFloat32Array:
	if i < 0 or (i + 1) * HAND_STRIDE > lms.size():
		return PackedFloat32Array()
	return lms.slice(i * HAND_STRIDE, (i + 1) * HAND_STRIDE)


# ── the live half ────────────────────────────────────────────────────────────

var _android: Object = null
var _door := BodyAdapterScript.new(NEEDS, "pose", "mediapipe", "mock")
## OFF, and it is the default rather than a state somebody left behind. Turning
## it on loads 22 MB of graph; a lane nobody asked for should not cost that.
var _on := false
var _pose := PackedFloat32Array()
var _pose_at := -1
## The same body in NORMALIZED IMAGE space, and the FRAME's own instant on the
## rig's clock. Both live beside `_pose` rather than inside it so a reader that
## wants one is not made to parse the other, and both are honest-empty — an
## empty array, a 0 — for a reading that carried neither. `_pose_at_ns` is the
## PLUGIN's stamp of the frame and is a different number from `_pose_at`, which
## is this seam's own arrival time in engine ticks and is the only one staleness
## is measured against — two clocks, and neither is asked the other's question.
var _pose_norm := PackedFloat32Array()
var _pose_at_ns := 0
var _hands := {SIDE_LEFT: PackedFloat32Array(), SIDE_RIGHT: PackedFloat32Array()}
var _hands_at := {SIDE_LEFT: -1, SIDE_RIGHT: -1}
var _gestures := {SIDE_LEFT: GESTURE_NONE, SIDE_RIGHT: GESTURE_NONE}
## Poses received and hands received this session. Workshop numbers: a lane that
## has been on for a minute with zero of both is a framing problem or a broken
## graph, and the one thing this repo has paid for twice is a pipeline that
## breaks in silence.
var _poses := 0
var _hand_readings := 0
var _settles := 0
## What the plugin last complained about, verbatim. "" is not "fine" — it is
## "nothing has gone wrong yet".
var _fault := ""
## (b206) when the last rate line was said (-1: the window has not started), and the bodies then.
var _rate_ms := -1
var _rate_poses := 0

## The recorded lane, which shares nothing with the live one but this file.
var _video_running := false
var _video_frames := 0
var _video_path := ""
## The last baked frame's WORLD body and its NORMALIZED image-space twin, held
## side by side so a caller reading one can ask for the other without keeping
## its own copy. Both start empty and the norm one STAYS empty for a frame that
## carried no image-space reading — law 4 applies to the recorded lane exactly
## as it applies to the live one.
var _video_pose := PackedFloat32Array()
var _video_norm := PackedFloat32Array()


func _ready() -> void:
	set_process(_on)
	attach()


func _process(_delta: float) -> void:
	rate_proof()


## (b206) The plugin's `key=value ...` rate reading as a Dictionary; a key it did not say is "-".
static func parse_rate(text: String) -> Dictionary:
	var out: Dictionary = {}
	for k: String in RATE_KEYS:
		out[k] = "-"
	for part: String in text.strip_edges().split(" ", false):
		var eq: int = part.find("=")
		if eq > 0 and RATE_KEYS.has(part.left(eq)):
			out[part.left(eq)] = part.substr(eq + 1)
	return out


## (b206) The proof line's words (without the "hexy proof: " prefix), keys in RATE_KEYS order.
static func rate_line(r: Dictionary) -> String:
	var words: PackedStringArray = ["pose_rate"]
	for k: String in RATE_KEYS:
		words.append("%s=%s" % [k, str(r.get(k, "-"))])
	return " ".join(words)


## (b206) Says the rate line when a second has passed since the last one (the first call only
## starts the window). Returns the line said, "" when none was. `now_ms` lets a test drive it.
func rate_proof(now_ms: int = -1) -> String:
	if not _on:
		_rate_ms = -1
		return ""
	var now: int = now_ms if now_ms >= 0 else Clock.now_ms()
	if _rate_ms < 0:
		_rate_ms = now
		_rate_poses = _poses
		return ""
	var span: int = now - _rate_ms
	if span < RATE_EVERY_MS:
		return ""
	var got: int = int(round(float(_poses - _rate_poses) * 1000.0 / float(span)))
	var r: Dictionary
	# A JNISingleton answers false to has_method for its own @UsedByGodot methods (see attach), so
	# the real plugin is called by class; a stand-in only when it has the method.
	if _android != null and (_android.get_class() == "JNISingleton" or _android.has_method(CALL_POSE_RATE)):
		r = parse_rate(String(_android.call(CALL_POSE_RATE)))
	elif _android != null:
		r = parse_rate("out=- delegate=- model=-")
	else:
		r = parse_rate("in=- out=%d ms_infer=- delegate=none model=mock res=0x0" % got)
	r["got"] = str(got)
	_rate_ms = now
	_rate_poses = _poses
	return ProofScript.raw(rate_line(r))


## Finds the plugin, if there is one, and connects its signals. Idempotent, and
## it does NOT switch the lane on — attaching is learning where the door is.
func attach() -> void:
	if _android != null:
		return
	# has_singleton, get_singleton and THE VERSION HANDSHAKE, all three in the
	# adapter now; null back means no plugin or a stale one, and either way this
	# seam runs its mock.
	_android = _door.attach("pose: source=mock (no %s)" % SINGLETON)
	if _android == null:
		return
	# has_signal, never has_method: a JNISingleton answers false to has_method
	# for every @UsedByGodot method it owns, so a guard around a plugin call is a
	# call that silently never happens. geo.gd paid for that one and body_sense
	# records it in the same words.
	for sig: String in ["pose_seen", "hand_seen", "gesture_seen", "video_pose",
			"video_done", "video_error"]:
		if _android.has_signal(sig):
			_android.connect(sig, Callable(self, "_on_" + sig))
		else:
			print("pose: ixbody has no ", sig, " — reading stays partial")
	print("pose: source=ixbody")


func available() -> bool:
	return _android != null


## "mediapipe" when a real camera and a real graph answered, "mock" otherwise.
func backend_name() -> String:
	return "mediapipe" if available() else "mock"


# ── the switch ───────────────────────────────────────────────────────────────


func on() -> bool:
	return _on


## THE ONLY DOOR. Turning it on builds the graphs; turning it off closes them and
## FORGETS what they said, because a skeleton left lying about after its lane was
## switched off is a reading nothing is standing behind.
##
## Returns what the lane actually became, which is not always what was asked: a
## plugin that could not load its models answers false, and a seam that reported
## "on" over a graph that never built would leave a caller waiting for landmarks
## that are not coming.
func set_on(want: bool) -> bool:
	if _on == want:
		return _on
	var became := want
	if _android != null:
		became = bool(_android.call("pose_set", want))
	_on = became
	_rate_ms = -1
	if is_inside_tree():
		set_process(_on)
	if not _on:
		_forget()
	print("pose: lane=", "on" if _on else "off")
	pose_on_changed.emit(_on)
	return _on


func toggle() -> void:
	set_on(not _on)


func _forget() -> void:
	_pose = PackedFloat32Array()
	_pose_norm = PackedFloat32Array()
	_pose_at_ns = 0
	_pose_at = -1
	for side: String in SIDES:
		_hands[side] = PackedFloat32Array()
		_hands_at[side] = -1
		_gestures[side] = GESTURE_NONE


## Camera frames per gesture inference. See IxPose.GESTURE_EVERY: the graph runs
## its own palm detector over the whole frame, so it is sampled rather than run
## on every one. A no-op with no plugin, like every other tuning knob here.
func set_gesture_every(n: int) -> void:
	if _android != null:
		_android.call("gesture_every", maxi(1, n))


# ── what is being held right now ─────────────────────────────────────────────


## The latest body, or an empty array. `now_ms` lets a caller — and a test — ask
## the question at a stated time; a reading older than STALE_MS is not returned,
## because the camera is shut 19 seconds in 20 and a held skeleton would be a
## claim about a room nothing is looking at.
func pose(now_ms: int = -1) -> PackedFloat32Array:
	if not _fresh(_pose_at, now_ms):
		return PackedFloat32Array()
	return _pose.duplicate()


func has_pose(now_ms: int = -1) -> bool:
	return _fresh(_pose_at, now_ms) and _pose.size() == POSE_FLOATS


## The same body in NORMALIZED IMAGE space — [0, 1] fractions of the frame, the
## COCO-shaped coords an image-space consumer reads. Ages with
## the world body, because it IS the world body: one reading said twice.
func pose_norm(now_ms: int = -1) -> PackedFloat32Array:
	if not _fresh(_pose_at, now_ms):
		return PackedFloat32Array()
	return _pose_norm.duplicate()


## WHEN THE FRAME THE HELD BODY CAME OUT OF WAS, on `chirp_sense.now_nanos` —
## so a body may be placed against a chirp arrival, a take's first frame, or a
## rave cue without a conversion. 0 is "nothing stamped, or nothing held", and
## it is not a moment near boot: a caller comparing against 0 is comparing
## against the absence of an answer, which is what law 4 asks of every other
## reading in this file.
func pose_at_nanos(now_ms: int = -1) -> int:
	if not _fresh(_pose_at, now_ms):
		return 0
	return _pose_at_ns


func hand(side: String, now_ms: int = -1) -> PackedFloat32Array:
	if not SIDES.has(side) or not _fresh(int(_hands_at[side]), now_ms):
		return PackedFloat32Array()
	return (_hands[side] as PackedFloat32Array).duplicate()


func has_hand(side: String, now_ms: int = -1) -> bool:
	return hand(side, now_ms).size() == HAND_FLOATS


## The settled shape one hand is making. NOT aged: a gesture is a transition that
## already happened, not a measurement that decays, and a settled label stands
## until the debounce settles on another one — including on "none" when the hand
## leaves the frame, which is why the lane feeds "none" for a hand it did not see
## rather than skipping it.
func gesture(side: String) -> String:
	if not SIDES.has(side):
		return GESTURE_NONE
	return String(_gestures[side])


func _fresh(at_ms: int, now_ms: int) -> bool:
	if not _on or at_ms < 0:
		return false
	var now := now_ms if now_ms >= 0 else Clock.now_ms()
	return now - at_ms < STALE_MS


func poses_seen() -> int:
	return _poses


func hands_seen() -> int:
	return _hand_readings


func gestures_settled() -> int:
	return _settles


func fault() -> String:
	return _fault


# ── the recorded lane ────────────────────────────────────────────────────────
# NO CAMERA IS INVOLVED HERE AT ALL. It reads an mp4 that a shoot already put on
# this phone, on purpose, and walks it frame by frame through the heavy pose
# model. It is not gated on the live switch and not gated on the duty cycle,
# because there is no lens to gate: the frames exist whether or not anything
# looks at them, and the consent that matters was given when they were recorded.


## Bake pose out of a recorded take. Returns whether a bake was set in motion —
## false means one is already running or there is no plugin, and a caller that
## assumed otherwise would sit waiting for a `video_done` nobody will send.
func process_video(path: String) -> bool:
	if _video_running or path == "":
		return false
	if _android == null:
		return false
	_video_running = true
	_video_frames = 0
	_video_path = path
	_android.call("process_video", path)
	return true


func video_running() -> bool:
	return _video_running


## Frames the last completed bake found a body in. Zero is a finding.
func video_frames() -> int:
	return _video_frames


func video_path() -> String:
	return _video_path


## The last baked frame's body in WORLD space, or an empty array if no whole one
## has arrived. Not aged: a recorded take has no duty cycle to go stale against,
## and the file is as old as the file is.
func video_pose_last() -> PackedFloat32Array:
	return _video_pose.duplicate()


## The same landmarks in NORMALIZED IMAGE space — [0, 1] fractions of the frame,
## the COCO-shaped coords an image-space consumer reads. Empty
## when the last frame carried none, and empty is the whole answer: a world
## landmark handed back here would be metres wearing a fraction's name.
func video_norm() -> PackedFloat32Array:
	return _video_norm.duplicate()


# ── what the plugin says ─────────────────────────────────────────────────────
# EVERY HANDLER CHECKS THE SWITCH FIRST. Law 2 in its structural form: there is
# no path through any of these that writes state while the lane is off, so a
# signal already in the graph when somebody switched it off lands on the floor
# instead of on a reading nothing is standing behind.


func _on_pose_seen(at_ns: int, landmarks: PackedFloat32Array,
		norm: PackedFloat32Array = PackedFloat32Array()) -> void:
	if not _on:
		return
	# A malformed array is dropped rather than stored short. A caller that
	# indexed into a half-body would read a shin as a shoulder, and doing that
	# quietly is worse than having no body at all.
	if landmarks.size() != POSE_FLOATS:
		print("pose: dropped a body of ", landmarks.size(), " floats (want ",
			POSE_FLOATS, ")")
		return
	# The norm array is honest-empty or whole, never partial — the same shape
	# rule the recorded lane's already lives by.
	if norm.size() != 0 and norm.size() != POSE_FLOATS:
		return
	_pose = landmarks.duplicate()
	_pose_norm = norm.duplicate()
	# A NEGATIVE STAMP IS NOT A TIME, and neither is one dressed up as zero:
	# floored so the accessor's "0 means unstamped" holds for anything the
	# plugin could hand over, rather than for the values it happens to send.
	_pose_at_ns = maxi(0, at_ns)
	_pose_at = Clock.now_ms()
	_poses += 1
	pose_changed.emit(_pose_at_ns, _pose.duplicate(), _pose_norm.duplicate())
	rate_proof()


func _on_hand_seen(side: String, landmarks: PackedFloat32Array) -> void:
	if not _on:
		return
	if not SIDES.has(side) or landmarks.size() != HAND_FLOATS:
		return
	_hands[side] = landmarks.duplicate()
	_hands_at[side] = Clock.now_ms()
	_hand_readings += 1
	hand_changed.emit(side, landmarks.duplicate())
	rate_proof()


func _on_gesture_seen(side: String, label: String) -> void:
	if not _on:
		return
	if not SIDES.has(side):
		return
	# AN UNKNOWN LABEL IS SAID, NOT SWALLOWED. A recogniser that learned a new
	# category, or a rename on one side of the boundary and not the other, is
	# exactly the mismatch GESTURES exists to catch — and catching it silently
	# would be catching it never.
	if not GESTURES.has(label):
		print("pose: unknown gesture '", label, "' — ignored")
		return
	if String(_gestures[side]) == label:
		return
	_gestures[side] = label
	_settles += 1
	gesture_changed.emit(side, label)


func _on_video_pose(at_ms: float, landmarks: PackedFloat32Array,
		norm: PackedFloat32Array = PackedFloat32Array()) -> void:
	if landmarks.size() != POSE_FLOATS:
		return
	# The norm array is honest-empty or whole, same as every other shape here —
	# never a partial list a caller could misread as a partial body.
	if norm.size() != 0 and norm.size() != POSE_FLOATS:
		return
	_video_frames += 1
	_video_pose = landmarks.duplicate()
	_video_norm = norm.duplicate()
	video_pose.emit(at_ms, landmarks.duplicate(), norm.duplicate())


func _on_video_done(frames: int) -> void:
	_video_running = false
	_video_frames = frames
	print("pose: video ", _video_path, " -> ", frames, " frames with a body")
	video_done.emit(frames)


func _on_video_error(why: String) -> void:
	_video_running = false
	_fault = why
	print("pose: video fault ", why)
	video_failed.emit(why)


# ── the mock ─────────────────────────────────────────────────────────────────
# The desktop rig, forever, and not a stopgap. It runs the whole path a camera
# runs — the same handlers, the same staleness, the same signals — and it never
# claims to be one: `backend_name()` says "mock" and says it to everybody.


## A body the mock can offer. Deterministic in `seed` so two runs of a test see
## the same skeleton, and deliberately not a plausible human — it is a shape for
## exercising a wire, and dressing it up as anatomy would invite somebody to read
## meaning off it, which is the one thing this file is built not to do.
static func mock_pose(seed_v: float = 0.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(POSE_FLOATS)
	for i in POSE_POINTS:
		out[i * POSE_STRIDE] = sin(float(i) + seed_v) * 0.5
		out[i * POSE_STRIDE + 1] = cos(float(i) + seed_v) * 0.5
		out[i * POSE_STRIDE + 2] = float(i) * 0.01
		out[i * POSE_STRIDE + 3] = 1.0
	return out


static func mock_hand(seed_v: float = 0.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(HAND_FLOATS)
	for i in HAND_POINTS:
		out[i * HAND_STRIDE] = sin(float(i) + seed_v) * 0.05
		out[i * HAND_STRIDE + 1] = cos(float(i) + seed_v) * 0.05
		out[i * HAND_STRIDE + 2] = float(i) * 0.001
	return out


## Injection point for tests and the desktop rig: one frame's worth of readings,
## delivered through the same handlers a plugin's signals land on. It is not a
## shortcut past the switch — a mock frame offered to a lane that is off does
## exactly nothing, which is the property the smoke test leans on.
## `at_ns` and `norm` default to what an unstamped, image-spaceless frame looks
## like, so a caller that only wants a body still gets the honest-empty pair
## rather than a fabricated stamp — the mock never mints a time the plugin
## would not have sent.
func offer_mock(pose_lms: PackedFloat32Array = PackedFloat32Array(),
		left: PackedFloat32Array = PackedFloat32Array(),
		right: PackedFloat32Array = PackedFloat32Array(),
		at_ns: int = 0,
		norm: PackedFloat32Array = PackedFloat32Array()) -> void:
	if pose_lms.size() > 0:
		_on_pose_seen(at_ns, pose_lms, norm)
	if left.size() > 0:
		_on_hand_seen(SIDE_LEFT, left)
	if right.size() > 0:
		_on_hand_seen(SIDE_RIGHT, right)


func offer_mock_gesture(side: String, label: String) -> void:
	_on_gesture_seen(side, label)


func _exit_tree() -> void:
	# A scene teardown is not consent to keep inferring. The plugin closes its
	# graphs on the Activity's own destroy as well; this is the belt.
	if _on and _android != null:
		_android.call("pose_set", false)
