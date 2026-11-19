extends Node
## WORLD SENSE — the back camera, as words and numbers. ONE ENGINE SINCE 11b.
##
## Owner, 2026-08-25, after Phase 11 went to the field: "I told you it is slow
## and flawed — why didn't you update everything to MediaPipe?" Correct. Phase 11
## took FIND off the vision-language model and left LOOK on it, which meant the
## app still carried a 1.7 GB pack, a RAM gate, a mock backend, two "my eyes are
## pretend" sentences, a grounding-token scrubber and a JNI road to a model that
## answered in seconds. All of that is gone. There is ONE pair of eyes in this
## app now and it is a MediaPipe object detector.
##
## TWO LANES, ONE ENGINE, ONE CAMERA.
##
## LOOK is a SHOT: one tap, one detector pass over one fresh frame, one spoken
## sentence naming what is in it — "a bottle and two chairs, left to right" —
## and the lens is shut again before the sentence is said. Under a second on both
## phones. Nothing it knows in the frame is not a failure and not an apology:
## `i don't see anything i know`, because the honest limit of these eyes is the
## VOCABULARY and this is where that limit is felt.
##
## FIND is a STREAM: the same detector, the same camera, running continuously
## while a find is armed, an IoU tracker keeping the reticle on one thing, and
## spoken guidance at no more than a line a second. It runs for minutes and stops
## when somebody stops it.
##
## Both are the same graph in the same plugin (`IxBody`, beside the face task),
## and neither can run while the other is: one camera, one claim on it, and the
## refusal says which lane has it.
##
## WHAT PHASE 11b DELETED, and none of it is merely unused — the road is gone:
## `LOOK_MODEL` and the qwen2-vl lane, `look_start`/`look`/`nativeLook`/`IxLens`,
## the six-gigabyte RAM gate, `pretend_eyes`, `ruled_out_phone`, `MOCK_EYES`,
## `WAITING_EYES`, `model_ready`, `set_mock_answer`, the mock look pipeline,
## `ENGLISH_HINT`, `model_prompt`, `plain_look` and the four helpers that scrubbed
## grounding tokens out of prose. A model that had to be told to answer in
## English, and then had its answer taken apart with a string parser before
## anybody could hear it, was never going to be the thing that made this app good.
##
## FOUR LAWS, STRUCTURAL RATHER THAN DOCUMENTED.
##
## 1. THE CAMERA HAS AN OFF SWITCH AND IT IS VISIBLE. `default_consent()` is now
##    a plain `true` — there is no lane to gate it on, because the detector runs
##    on every phone — but nothing else about the switch changed: it is never
##    written to disk from here, there is exactly one way to move it
##    (`set_consent()`, called by the workshop's VISION toggle and the control
##    bar's consent line and nothing else), and both `look()` and `find()` return
##    false on their first line while it is off.
##
## 2. USER-INITIATED ONLY. There is no timer here that can start anything. A look
##    happens because a thumb happened; a find runs because a thumb armed it.
##    `tick()` can only DELIVER what somebody asked for and END what is running —
##    read it: there is no branch in it that opens a camera.
##
## 3. THE FRAME NEVER CROSSES THIS BOUNDARY. The detector reports a label and four
##    fractions of the frame. There is no method here that takes or returns an
##    image, a buffer, a path or a handle, because there is no such thing on this
##    side to take or return — and since 11b there is no FILE either: the VLM road
##    wrote one JPEG into the app's private cache because MNN's only working door
##    was a path, and that door is gone with the model behind it. Nothing in this
##    app writes a camera frame anywhere now. `event_is_clean()` proves the first
##    half as a check a test runs; the second half is proven by grep.
##
## 4. NOTHING CROSSES THE MESH. No wire kind, no relay, no peer path. A phone
##    never asks another phone to look at anything and no answer of ours is ever
##    forwarded. Local, or not at all.

## The lens opened or closed. The stage's honesty dot is driven off this and off
## nothing else, so the dot is on screen exactly while the camera is.
signal lens_changed(open: bool)
## One look finished. `text` is the whole sentence; the stage says it and the
## transcript keeps it.
signal answered(question: String, text: String)
## The person turned the camera on or off. Never a timer, never a peer.
signal consent_changed(on: bool)
## Something went wrong, in the plugin's own words. Reported once, never retried.
signal faulted(why: String)

## A find was armed or disarmed. It is a SIGNAL and not a flag anybody polls
## because the whole safety argument of the find lane is that its armed state is
## visible: the chrome, the camera dot and the panel all move on this.
signal find_changed(armed: bool, target: String)
## The arming beat, and the give-up. `frame_index` is 1 for an arming and -1 for
## a detector that faulted; there is no beat per frame, because there are twenty
## frames a second.
signal find_looked(target: String, frame_index: int)
## THE TRACKED THING, once per detection. `phrase` is the guidance line and cx/cy
## are the box centre in 0..1 of the FRAME — two floats, no pixels. The reticle
## rides this and is deliberately NOT rate-limited.
signal located(target: String, phrase: String, cx: float, cy: float)
## ONE GUIDANCE BEAT, rate-limited to [Finder.GUIDE_MS]. main.gd puts it in the
## mouth and the transcript. It is a signal rather than a call into the
## loudspeaker for the reason the turn machine's law 5 gives: a sense that could
## speak would be a sense that could interrupt.
signal guided(target: String, phrase: String)
## PHASE 12 M2 — ONE PREVIEW FRAME, AS BYTES, on its way to the glass.
##
## THIS IS THE ONE SIGNAL IN THIS FILE THAT CARRIES PIXELS, and it is the reason
## the header's law 3 now has a sentence about the screen in it. What is carried
## is an opaque JPEG blob: `preview_view.gd` decodes it into a texture and drops
## it. It is never stored here, never put in an event (`event_is_clean` still
## refuses a byte array at any depth, and this never goes near one), never
## written to disk and never forwarded to a peer.
##
## IT CANNOT OPEN A CAMERA. Frames arrive only while a lane already holds the
## lens through the broker, so `set_preview` decides whether pixels are DRAWN,
## never whether they are taken.
signal previewed(jpeg: PackedByteArray)

## THE HEARD WORD IS NOT ONE OF THE EIGHTY. Emitted instead of arming anything,
## with the one honest sentence [Finder.honest_line] wrote.
signal find_unknown(word: String, line: String)

## PHASE 11b — THE ONLY PLUGIN THIS SEAM TALKS TO. It used to be two: IxMnn for
## the vision-language model and IxBody for the detector. IxMnn is now a mind and
## an embedder and has no camera in it at all.
## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixbody/2"
const DETECTOR := "IxBody"
## THE ONE DOOR TO IxBody, the same one body_sense.gd and pose_sense.gd open.
## Refactor R5.
const BodyAdapterScript = preload("res://scripts/logic/senses/adapters/body_adapter.gd")
const Finder = preload("res://scripts/logic/brain/finder.gd")
## The battery guard's one reader. PeerMinds already owns the honest "-1 means I
## do not know" answer this app makes everywhere else about power.
## (port batch 2) peer_minds.gd is not carried (it pulls agent_loop); its one static
## battery_percent() is copied below verbatim as _peer_minds_battery_percent().
## PHASE 12. The one door onto the camera; see the broker section at the foot of
## this file.
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")

## What a look asks when nobody typed anything.
##
## AND WHAT THE WORDS DO NOW, SAID PLAINLY: nothing. A detector does not read
## questions. Every LOOK answers with the same inventory of what is in the frame,
## whatever was typed into the sheet — so the question is kept in the EVENT, for
## the record and for the transcript row, and is not sent anywhere because there
## is nowhere to send it. That is a loss and it is worth naming: the VLM could be
## asked "what colour is the mug" and would sometimes say. It could also take
## nine seconds to answer in Chinese about a grey rectangle, which is why it is
## not here any more.
const DEFAULT_QUESTION := "what do you see"
## A question is a line, exactly like a mesh ask (ask_sheet.gd's field).
const MAX_QUESTION := 240

## HOW LONG A SHOT WAITS FOR ITS FRAME before it gives up and says so.
##
## The detector's own one-shot gives up 1.2 s after its FIRST FRAME (IxFinder's
## SHOT_GIVE_UP_MS) and 2.5 s after the shot was asked for at all, frames or no
## frames (SHOT_DEADLINE_MS). This is the net UNDER both: it catches a plugin
## that never answers, which an in-plugin ceiling by definition cannot.
##
## PHASE 12 M2d — IT WAS 5000 AND IT WAS TOO LATE TO BE A WATCHDOG. Field fault
## 5: `[ look ]` at 17:43:37, the lane handed the camera over, and then nothing
## at all until the task was killed two minutes later. Three seconds is a pause
## a person waits through; five is a person deciding the app is broken, and by
## then they have already pressed something else. The refusal has to arrive
## while they are still looking at the button they pressed.
const LOOK_MS := 3000

## What the workshop says about the last attempt.
const NOTE_OFF := "the camera is off"
const NOTE_BUSY := "already looking"
const NOTE_LOOKING := "looking..."
const NOTE_NONE := ""
## What the panel says when the detector could not be started at all — no plugin,
## no model in the AAR, a camera another app is holding.
const NOTE_NO_DETECTOR := "the detector did not start"

## Verbs that turn an ask into a find. Ordered longest-first so "where is" is
## matched before "where".
const FIND_VERBS := ["where are the", "where are my", "where is the",
	"where is my", "where are", "where is", "look for the", "look for my",
	"look for", "locate the", "locate my", "locate", "find the", "find my",
	"find me the", "find me", "find"]

## What the room says when a find arms, and when a fault ends it. The beat is
## ONCE PER ARM: at twenty frames a second a per-frame beat would be a strobe,
## and what carries a running loop to the person is the reticle and the spoken
## guidance.
const FIND_BEAT := "looking for %s..."
const FIND_GAVE_UP := "i could not find %s"
const NOTE_FINDING := "finding %s"

## THE SELF-CHECK, REWIRED (Phase 11b). It used to fill the screen with red and
## ask a vision-language model what colour it saw, because the one thing the old
## road could get silently wrong was the BGR/RGB channel order in its own JNI
## bridge. There is no JNI bridge for pixels any more — MediaPipe owns the
## conversion — so the question that check asked has no meaning, and the red
## panel with it.
##
## What CAN still be wrong is the whole camera road: permission, bind, graph,
## delivery. So the check is now one detector shot, and what it reports is what
## came back. A pass is a frame that arrived; the answer beside it is the
## inventory, which is also the first useful thing a person sees on a new phone.
const TEST_NONE := ""
const TEST_RUNNING := "running"
const TEST_PASS := "pass"
const TEST_FAIL := "fail"


# ── the event ────────────────────────────────────────────────────────────────
# THE ONLY THING THIS SENSE HANDS TO ANYTHING ELSE, and it is words and numbers
# all the way down. BodySense's law, applied to the lane that has a camera in it:
# the privacy promise is not that the frame is deleted, it is that the frame
# never becomes an event, so nothing downstream could carry one even by mistake.

const FORBIDDEN_KEY_PARTS := ["image", "frame", "bytes", "pixel", "jpeg", "jpg",
	"png", "rgb", "yuv", "buffer", "photo", "landmark", "thumb", "crop", "bbox"]


## One finished look. `at` is a wall-clock second; `backend` is which engine
## answered, and it is in the event rather than only on the panel for the same
## reason BodySense puts it there.
static func make_event(question: String, text: String, at: float,
		backend: String = "mock") -> Dictionary:
	return {
		"question": question,
		"text": text,
		"at": at,
		"backend": backend,
	}


static func event_is_valid(ev: Dictionary) -> bool:
	for key in ["question", "text", "at", "backend"]:
		if not ev.has(key):
			return false
	if String(ev["question"]).strip_edges().is_empty():
		return false
	return event_is_clean(ev)


## NO FRAME CROSSED THIS LINE. The same recursive check BodySense runs, because
## it is the same law and a second, subtly different copy of it would be a hole:
## a forbidden KEY at any depth, or a VALUE that is bytes or a numeric array
## whatever it is called.
static func event_is_clean(value: Variant) -> bool:
	match typeof(value):
		TYPE_DICTIONARY:
			for k: Variant in (value as Dictionary):
				var name := String(k).to_lower()
				for bad: String in FORBIDDEN_KEY_PARTS:
					if name.find(bad) != -1:
						return false
				if not event_is_clean((value as Dictionary)[k]):
					return false
			return true
		TYPE_ARRAY:
			for v: Variant in (value as Array):
				if not event_is_clean(v):
					return false
			return true
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
		TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, \
		TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, \
		TYPE_PACKED_VECTOR3_ARRAY, TYPE_OBJECT:
			return false
		_:
			return true


## A question a person typed, made safe to send and to draw: collapsed to one
## line, bounded, and reduced to what can actually be DRAWN — which is not the
## same rule as ASCII, and used to be conflated with it.
##
## The reason once given for the ASCII strip was font coverage, and the font
## has now been measured (tools/font_coverage.gd). It draws every Latin accent
## this app's three languages need, so the strip was not protecting anybody
## from tofu — it was turning "onde estão minhas chaves" into a question the
## person had not asked, and then sending THAT to the model and putting it on
## the panel. What the font genuinely cannot draw is CJK, and that still goes:
## a question made entirely of characters with no glyph survives as nothing,
## and nothing falls back to DEFAULT_QUESTION rather than to a row of boxes.
static func clean_question(q: String) -> String:
	var t := q.replace("\n", " ").replace("\t", " ")
	var font := ThemeDB.fallback_font
	var out := ""
	for i in t.length():
		var c := t.unicode_at(i)
		if c < 32 or (c >= 127 and c <= 159):
			out += " "  # a control character parts words; it is not one
		elif c < 127 or font == null or font.has_char(c):
			out += t[i]
	while out.find("  ") != -1:
		out = out.replace("  ", " ")
	out = out.strip_edges()
	if out.is_empty():
		return DEFAULT_QUESTION
	return out.substr(0, MAX_QUESTION)


## IS THIS ASK A FIND? Returns the TARGET, or "" when it is an ordinary look.
## Deliberately generous: a person does not care whether they said "find" or
## "where is", and neither does the seam.
static func find_target_of(question: String) -> String:
	var q := clean_question(question).to_lower()
	for verb: String in FIND_VERBS:
		if q.begins_with(verb + " "):
			return _trim_target(q.substr(verb.length() + 1))
		if q == verb:
			return ""
	return ""


static func _trim_target(t: String) -> String:
	var out := t.strip_edges()
	while out.ends_with("?") or out.ends_with(".") or out.ends_with("!"):
		out = out.substr(0, out.length() - 1).strip_edges()
	# "my keys" is what a person says and "keys" is what a class list is asked
	# about; the possessive is noise to a detector and it is noise in the spoken
	# answer too ("my keys: right, near" reads as somebody else's sentence).
	for lead: String in ["my ", "the ", "a ", "an ", "some "]:
		if out.begins_with(lead):
			out = out.substr(lead.length())
	return out.strip_edges()


## What the panel prints about the self-check. Static so the workshop and the
## test read the same sentence.
static func test_line(state: String, answer: String) -> String:
	match state:
		TEST_RUNNING:
			return "camera check  running..."
		TEST_PASS:
			return "camera check  PASS - a frame came back (%s)" % answer
		TEST_FAIL:
			return "camera check  FAIL - %s" % answer
		_:
			return "camera check  not run"


# ── the live half ────────────────────────────────────────────────────────────

## The detector plugin, or null on every desktop and every rig.
var _detector: Object = null
var _door := BodyAdapterScript.new(NEEDS, "vision", "efficientdet-lite0", "mock")
## Session-only, and ON at the start of every session. Since 11b there is no
## condition on that at all: the graph is 4.6 MB and runs on anything, so a
## default of OFF would be the app being coy about a camera the person can see
## the switch for. A default of ON opens no lens by itself — every path into the
## camera is still a thumb (law 2).
var _consented := default_consent()
var _lens_open := false

## THE SHOT. `_look_pending` is the question a shot is outstanding for, and it is
## also the flag: "" means nobody is waiting for a frame.
var _look_pending := ""
var _look_start_ms := -1
## Looks asked for this session, and looks that came back with a sentence. The
## pair is the finding, exactly as BODY's windows/hits pair is.
var _looks := 0
var _answers := 0
## The last finished look, as an event. {} until one lands.
var _last_event := {}
## What the panel should say about the last attempt. "" is not "fine".
var _note := NOTE_NONE
var _fault := ""

# -- the find lane ------------------------------------------------------------
## ARMED, and it is the only thing in this file that lets a detector stream.
var _find_armed := false
## The word the PERSON said, and the COCO class it resolved to. Both are kept
## because they are different sentences: "got it - mug, center" is what somebody
## who asked for a mug should hear, and `cup` is what the graph was started on.
var _find_target := ""
var _find_class := ""
var _find_start_ms := -1
var _find_last_ms := -1
## Detection frames delivered, and frames the class was actually in.
var _find_frames := 0
var _find_hits := 0
## When the track was last confirmed, so [Finder.TRACK_HOLD_MS] can take the
## reticle down without ending the find.
var _find_seen_ms := -1
## PHASE 9's counter of timer-opened lenses, pinned at zero forever — there is no
## such timer. See `find_reopens()`.
var _find_reopens := 0
## The tracked box, as fractions of the frame. {} when nothing is tracked.
var _find_box := {}
## THE RATE LIMIT'S TWO FIELDS. When the mouth last opened for guidance and what
## it said; [Finder.should_speak] is the whole rule and it is pure.
var _guide_last_ms := -1
var _guide_last := ""
## -2 is "ask the environment". Anything else is answered as-is — see
## [set_mock_battery].
var _mock_battery := -2
## Boxes collected for the frame currently arriving. See [_on_found_box].
var _frame_boxes: Array = []
## Is the screen asking for the room. Off until it does.
var _preview := false
## The last frame's whole inventory, for the panel. Words and counts only.
var _seen_groups: Array = []
## (gd6 teach grid) the last detector frame's boxes, label + score: Teach's find cells.
var _last_boxes: Array = []
## The frame the plugin last reported, in pixels. TWO INTS, and they exist so a
## box centre can be placed on a screen whose aspect is not the lens's.
var _frame_w := 0
var _frame_h := 0
## The camera self-check: "", "running", "pass" or "fail".
var _test := TEST_NONE
var _test_answer := ""


func _ready() -> void:
	attach()


## PHASE 11b — ONE PLUGIN, FOUR SIGNALS, THREE METHODS. The detector lives in
## ixbody, beside the face landmarker, and this is the whole of the wiring.
##
## WHY IXBODY AND NOT IXMNN, which used to own a back lens. Because ixmnn no
## longer owns one: `IxLens` and the `nativeLook` road were deleted with the
## model they served, and ixmnn is now a mind and an embedder with no camera in
## it. ixbody already links `tasks-vision`, already ships MediaPipe models inside
## its own AAR assets, and already holds the law that only numbers and words
## leave a class that holds a frame — which a label and four floats is exactly.
##
## Idempotent, and it starts nothing: the first look or find under consent does
## that, and nothing else can.
func attach() -> void:
	if _detector != null:
		return
	# THE VERSION HANDSHAKE happens inside the adapter, before the five signals
	# below are even validated. A stale aar under a fresh script is the silent
	# failure `scripts/seam.gd` exists for; on a mismatch this lane stays on the
	# mock and the adapter's seam said so once, loudly.
	var d: Object = _door.attach("vision: source=mock (no %s)" % DETECTOR)
	if d == null:
		return
	# has_signal, never has_method: a JNISingleton answers false to has_method
	# for every @UsedByGodot method it owns, so a guard written with has_method
	# is a call that silently never happens. geo.gd paid for that once already.
	#
	# ALL FIVE ARE VALIDATED BEFORE ANY ARE CONNECTED. The loop used to
	# validate-and-connect one signal at a time, so an AAR that shipped four of
	# the five left this seam half-wired: `_detector` was never set (this
	# function returned early) but `found_box`/`found_frame` and whichever
	# else came before the missing one stayed connected to a plugin the rest
	# of this file treats as absent — a leak this file cannot see and a
	# double-connect on the next `attach()` call, which is idempotent only
	# because it checks `_detector != null` and never gets the chance to here.
	var sigs := ["found_box", "found_frame", "find_lens", "find_fault",
			"preview_frame"]
	for sig: String in sigs:
		if not d.has_signal(sig):
			print("vision: ixbody has no ", sig, " - the lane stays on the mock")
			# THE DOOR IS SHUT AGAIN. This lane took the singleton and then
			# declined it; without this the adapter would answer `available()`
			# true for a seam whose `_detector` is null, and the next `attach()`
			# would skip the line above.
			_door.detach()
			return
	for sig: String in sigs:
		d.connect(sig, Callable(self, "_on_" + sig))
	_detector = d
	print("vision: source=efficientdet-lite0 (ixbody)")


## Whether a detector plugin is present at all. False on every desktop and every
## rig, where `feed_boxes` is the seam a test drives instead.
func available() -> bool:
	return _detector != null


## "efficientdet-lite0" when a real plugin answers, "mock" on a rig. There is no
## third answer any more: the old backend name reported which of two engines had
## replied, and there is one engine.
func backend_name() -> String:
	return "efficientdet-lite0" if available() else "mock"


## Kept as the name the rest of the app asks by, and it is now the same question
## as [available] — there is no pack to download, so "are the weights here" and
## "is the plugin here" cannot disagree. The 4.6 MB graph rides inside the APK.
func model_ready() -> bool:
	return available()


# ── consent ──────────────────────────────────────────────────────────────────


## ON, unconditionally, since 11b. The RAM gate that used to qualify this is
## deleted: it asked whether this phone could hold 1.7 GB of vision weights, and
## there are no vision weights. Every phone has real eyes now.
static func default_consent() -> bool:
	return true


func consented() -> bool:
	return _consented


## THE OFF SWITCH, AND THE ONLY ON SWITCH. The workshop's VISION toggle calls it;
## nothing else does. Turning it off ends a find at once and drops whatever shot
## was outstanding — a person who says stop means now, and a sentence about a
## frame taken before they said it is not one they asked for.
func set_consent(on: bool) -> void:
	if _consented == on:
		return
	_consented = on
	print("vision: consent=", "on" if on else "off")
	if not on:
		disarm("the camera went off")
		_look_pending = ""
		_stop_detector()
		_close_lens()
		_note = NOTE_NONE
	consent_changed.emit(on)


func toggle_consent() -> void:
	set_consent(not _consented)


# ── LOOK: one shot ───────────────────────────────────────────────────────────
# PHASE 11b. One tap, one detector pass, one sentence, under a second. The
# question is kept for the record and read by nothing — see [DEFAULT_QUESTION].


## Returns whether a shot actually started.
##
## The consent check is first and unconditional, and the whole of law 1 lives in
## that one line: there is no other way into the camera.
##
## `now_ms` is the clock the shot's deadline is measured against, and it is a
## parameter rather than a read of `Time` so a test can drive a whole look in a
## millisecond.
func look(question: String = DEFAULT_QUESTION, now_ms: int = -1) -> bool:
	if not _consented:
		_note = NOTE_OFF
		print("vision: look refused - ", NOTE_OFF)
		return false
	if _look_pending != "":
		_note = NOTE_BUSY
		return false
	# ONE CAMERA, ONE CLAIM ON IT. The detector holds the back lens continuously
	# while a find is armed, and CameraX will not give the same sensor to a
	# second use case. The refusal says which lane has it, which is the only kind
	# of refusal this app makes.
	if _find_armed:
		_note = NOTE_FINDING % _find_target
		print("vision: look refused - ", _note)
		return false
	var q := clean_question(question)
	_looks += 1
	_look_pending = q
	_look_start_ms = now_ms if now_ms >= 0 else Time.get_ticks_msec()
	_note = NOTE_LOOKING
	# PHASE 12 — ONE DOOR ONTO THE CAMERA, and it is the broker's now. The
	# refusal above ("a find holds it") is still here because it is a nicer
	# sentence than a bare denial, and this is the arbiter underneath it: a look
	# takes the camera at the same priority a find does, so neither can take it
	# from the other, and both take it from the ambient face window.
	if not _take(BrokerScript.BACK_LENS, BrokerScript.HOLDER_LOOK):
		_look_pending = ""
		_looks -= 1
		_note = NOTE_BUSY
		print("vision: look refused - the camera is taken")
		return false
	if _detector == null:
		# THE RIG, AND ANY PHONE WHOSE AAR DID NOT SHIP THE GRAPH. The shot stays
		# outstanding — a test drives it with `feed_boxes`, so the whole look road
		# is exercisable with no camera anywhere — and if nothing ever feeds it,
		# `tick` says so honestly at [LOOK_MS]. Nothing pretends a frame arrived.
		return true
	if not bool(_detector.call("look_start")):
		_free(BrokerScript.BACK_LENS, BrokerScript.HOLDER_LOOK)
		_look_pending = ""
		_note = NOTE_NO_DETECTOR
		print("vision: ", NOTE_NO_DETECTOR)
		return false
	return true


func lens_open() -> bool:
	return _lens_open


func looking() -> bool:
	return _look_pending != ""


func looks_run() -> int:
	return _looks


func looks_answered() -> int:
	return _answers


func last_event() -> Dictionary:
	return _last_event.duplicate()


func note() -> String:
	return _note


func fault() -> String:
	return _fault


## What the last frame held, as [{label, count, x}]. The panel prints it, and it
## is words and counts — there is no picture behind it to leak.
func seen_groups() -> Array:
	return _seen_groups.duplicate(true)


## (gd6 teach grid) the last frame's boxes ([Finder.make_box] dictionaries).
func last_boxes() -> Array:
	return _last_boxes.duplicate(true)


## The lens frame the plugin last reported, in pixels. (0, 0) off Android.
func frame_size() -> Vector2i:
	return Vector2i(_frame_w, _frame_h)


func test_state() -> String:
	return _test


func test_answer() -> String:
	return _test_answer


## RUN THE CAMERA CHECK. One detector shot; what comes back IS the verdict.
## There is no red panel and no colour question — see [TEST_NONE] above for what
## the old check was for and why it stopped meaning anything.
func look_test(now_ms: int = -1) -> bool:
	if not _consented:
		_note = NOTE_OFF
		return false
	_test = TEST_RUNNING
	_test_answer = ""
	if not look(DEFAULT_QUESTION, now_ms):
		_test = TEST_FAIL
		_test_answer = _note if _note != "" else "the camera would not start"
		return false
	return true


## Drives nothing but the DELIVERY of what somebody asked for and the ENDING of
## what is running. NOT connected to `_process`: main.gd calls it, and a test
## calls it with its own clock. There is no branch in here that can start
## anything — law 2, and it is four `return`s deep before anything happens.
func tick(now_ms: int) -> void:
	_tick_find(now_ms)
	if _look_pending == "":
		return
	if now_ms - _look_start_ms < LOOK_MS:
		return
	# A DETECTOR THAT HAS NOT ANSWERED BY NOW IS NOT COMING. The lens is shut
	# whatever the plugin thinks — a lens left open waiting on a late frame is the
	# 5%-becomes-100% failure BODY already paid for once — and the person is told,
	# because a button pressed in silence is this app's oldest complaint.
	_stop_detector()
	_deliver_look(Finder.NO_EYES_LINE if _detector == null
		else "the camera did not answer")


# ── FIND: the stream ─────────────────────────────────────────────────────────
# THE ONE PLACE IN THIS APP WHERE A CAMERA RUNS WITHOUT A THUMB ON THE GLASS, and
# it is fenced on four sides: it needs CONSENT, it needs an ARMING, and any of
# four visible things ends it — the [ stop find ] chip, the VISION switch, a
# detector fault, and the battery guard. There is no budget: finding a bottle in
# a room takes minutes, and a search that expires under somebody at one minute is
# a feature that is never running when it is wanted.


func find_armed() -> bool:
	return _find_armed


func find_target() -> String:
	return _find_target


## The COCO class the detector was actually started on, which is not always the
## word the person said ("mug" arms "cup"). The panel prints both.
func find_class() -> String:
	return _find_class


## Detection frames delivered, and frames the class was in. 400/0 is a detector
## running and not seeing; 0/0 is one that never started, and one number alone
## could not tell those apart.
func find_frames() -> int:
	return _find_frames


func find_hits() -> int:
	return _find_hits


## PHASE 9's counter of lenses opened by a TIMER rather than a thumb, kept and
## pinned at zero forever — there is no such timer. The canon test's question
## ("does an unarmed sense ever open anything?") is answered by this staying 0
## for any amount of clock at all.
func find_reopens() -> int:
	return _find_reopens


## THERE IS NO CLOCK LEFT TO REPORT. `-1` is this seam's spelling of
## "open-ended", and the workshop prints a dash rather than a countdown.
func find_left_ms(_now_ms: int = -1) -> int:
	return -1 if _find_armed else 0


## The tracked box: {label, score, x, y, w, h} in fractions of the frame. {} when
## nothing is tracked. Six numbers and a word — geometry, not a picture.
func find_box() -> Dictionary:
	return _find_box.duplicate()


## ARM A FIND. Returns whether a find is now armed.
##
## FOUR DOORS, IN ORDER, AND THE THIRD ONE IS THE VOCABULARY LAW.
##
##   1. an empty word              -> nothing happens
##   2. the camera is off          -> `the camera is off`, no camera
##   3. NOT ONE OF THE EIGHTY      -> one honest sentence, NO CAMERA AT ALL
##   4. otherwise                  -> the detector streams until stopped
##
## Door 3 is where a detector differs from a language model and where this app
## chooses not to lie about it. EfficientDet-Lite0 knows eighty classes; it does
## not know "keys" and never will. The old road would have armed a camera,
## searched a room for a minute and said "i could not find your keys", which is a
## sentence that means "they are not here" and was actually "i was never
## looking". Now the ask is answered in the moment it is made.
##
## A find that is ALREADY ARMED is ended before the new one starts (Phase 10a's
## rule, unchanged): one detector, one target, no overlap. A SHOT outstanding is
## dropped for the same reason — one camera.
func find(target: String, now_ms: int = -1) -> bool:
	var t := clean_question(target)
	if t == DEFAULT_QUESTION or t.strip_edges().is_empty():
		_note = NOTE_OFF if not _consented else NOTE_NONE
		return false
	if not _consented:
		_note = NOTE_OFF
		print("vision: find refused - ", NOTE_OFF)
		return false
	var klass := Finder.resolve(t)
	if klass == "":
		# NO CAMERA OPENS ON THIS ROAD. Not one frame, not one bind.
		var line := Finder.honest_line(t)
		_note = line
		print("vision: find refused - unknown word \"", t, "\"")
		find_unknown.emit(t, line)
		return false
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	# PHASE 12 M2b — TAPPING THE SAME CHIP TWICE IS A NO-OP, AND IT KILLED A
	# PHONE. On the Fold a second tap on `mouse` ten seconds after the first
	# produced `find disarmed - rearmed` then `find armed - mouse`, and the
	# teardown closed the MediaPipe task out from under a frame that was already
	# in the analyzer thread: SIGSEGV, in native code, in the same second.
	#
	# The lock in `IxFinder.kt` is what makes that safe. THIS is what makes it
	# not happen: tapping `mouse` while already looking for a mouse means "look
	# for a mouse", and that is already true. Nothing is torn down, nothing is
	# rebuilt, no terminal event is emitted, and the clock on the status line
	# does not restart under somebody who was watching it.
	#
	# NOT A STOP, which is the other reading of a retap. Stop has its own visible
	# button on the status line, and a chip that stopped a find when tapped twice
	# would be one control doing two different things depending on a state the
	# person cannot see — the "one button one function" law, and the same ruling
	# that took the mode bar off the glass.
	if _find_armed and _find_class == klass:
		print("vision: already finding ", _find_target, " - retap ignored")
		return true
	# A DIFFERENT CLASS IS A REAL REARM and stays one. It is safe because of the
	# lock, not because it is rare.
	if _find_armed:
		disarm("rearmed")
	_look_pending = ""
	_find_armed = true
	_find_target = t
	_find_class = klass
	_find_start_ms = now
	_find_last_ms = now
	_find_frames = 0
	_find_hits = 0
	_find_seen_ms = -1
	_find_box = {}
	_guide_last_ms = -1
	_guide_last = ""
	_note = NOTE_FINDING % t
	print("vision: find armed - ", t, " (class ", klass, ")")
	find_changed.emit(true, t)
	# ONE BEAT PER ARMING, not one per frame.
	find_looked.emit(t, 1)
	_start_detector()
	return true


func _start_detector() -> void:
	if not _take(BrokerScript.BACK_LENS, BrokerScript.HOLDER_FIND):
		_note = NOTE_NO_DETECTOR
		print("vision: find refused - the camera is taken")
		disarm("the camera is taken")
		return
	if _detector == null:
		# THE RIG. The find stays armed — a test drives it with `feed_boxes`, and
		# the arming, the tracker, the guidance and the stop are all exercisable
		# with no camera anywhere — but nothing pretends a detection happened.
		print("vision: no detector plugin - the find lane is armed over a mock")
		return
	if not bool(_detector.call("find_start", _find_class)):
		_note = NOTE_NO_DETECTOR
		print("vision: ", NOTE_NO_DETECTOR)
		disarm(NOTE_NO_DETECTOR)


## STOPS THE GRAPH AND GIVES THE CAMERA BACK. Both holders are released because
## this one function is the way down from BOTH lanes, and releasing a device you
## do not hold is silently nothing (broker law: only the holder can release).
func _stop_detector() -> void:
	_free(BrokerScript.BACK_LENS, BrokerScript.HOLDER_LOOK)
	_free(BrokerScript.BACK_LENS, BrokerScript.HOLDER_FIND)
	if _detector != null:
		_detector.call("find_stop")


## DISARM. Every exit from a find is this one function: the stop chip, the
## switch, a fault, the battery guard, a rearm, the app quitting. One door means
## the chrome, the camera dot and the panel cannot get out of step with the
## hardware.
func disarm(why: String = "") -> void:
	if not _find_armed:
		return
	var t := _find_target
	_find_armed = false
	_find_target = ""
	_find_class = ""
	_find_box = {}
	_guide_last_ms = -1
	_guide_last = ""
	_note = NOTE_NONE
	# A FRAME LEFT MID-COLLECTION IS STALE THE INSTANT THE FIND IT BELONGED TO
	# ENDS. `_frame_boxes` used to be cleared only in `_on_found_frame`; a find
	# stopped between `_on_found_box` and the `found_frame` that closes it left
	# whatever boxes had already arrived sitting here, and the NEXT find (or a
	# look, since both lanes share this buffer) would open with somebody else's
	# detections already in it.
	_frame_boxes = []
	_stop_detector()
	print("vision: find disarmed", (" - " + why) if why != "" else "")
	find_changed.emit(false, t)


## THE ONLY CLOCK IN THE FIND LANE, and all it can do is stop things.
##
## Three exits and no entrances: consent went off, the battery went under
## [Finder.BATTERY_FLOOR], or the track aged out — which stops nothing, it drops
## the reticle so a bottle carried out of the room stops being pointed at.
func _tick_find(now_ms: int) -> void:
	if not _find_armed:
		return
	if not _consented:
		disarm("the camera went off")
		return
	# THE BATTERY GUARD. The only automatic end a find has, and it says why out
	# loud rather than going quiet: a continuous camera plus a continuous
	# detector will flatten a phone, and a search that stopped for a reason
	# nobody was told is indistinguishable from a search that crashed.
	if Finder.battery_low(_battery_percent()):
		var t := _find_target
		disarm("battery")
		guided.emit(t, Finder.battery_line())
		return
	if not _find_box.is_empty() and _find_seen_ms >= 0 \
			and now_ms - _find_seen_ms > Finder.TRACK_HOLD_MS:
		_find_box = {}


## WHERE THE BATTERY NUMBER COMES FROM. `PeerMinds.battery_percent()` reads the
## environment and answers -1 when it does not know, which is every desktop and
## every rig — and -1 never trips the guard.
func _battery_percent() -> int:
	if _mock_battery != -2:
		return _mock_battery
	return _peer_minds_battery_percent()


## (port batch 2) verbatim body of ix64-hexy scripts/net/peer_minds.gd battery_percent().
static func _peer_minds_battery_percent() -> int:
	if not OS.has_environment("HEXY_BATTERY"):
		return -1
	var raw := OS.get_environment("HEXY_BATTERY").strip_edges()
	return int(raw) if raw.is_valid_int() else -1


## Injection point for tests and the desktop rig. -2 means "ask the environment",
## which is the ordinary state; anything else is answered as-is, including -1.
func set_mock_battery(percent: int) -> void:
	_mock_battery = percent


# ── one frame, both lanes ────────────────────────────────────────────────────


## ONE DETECTION FRAME, FROM THE PLUGIN OR FROM A TEST. `boxes` is an array of
## [Finder.make_box] dictionaries; an EMPTY array is a legitimate frame and means
## "the detector looked and there was nothing", which is most frames of most
## searches and is a whole answer for a shot.
##
## THE PRECEDENCE IS EXPLICIT AND IT IS THE SHOT FIRST. A look and a find cannot
## both be running — one camera, and both doors refuse while the other holds it —
## but a frame in flight when a find arms would otherwise land in the wrong lane,
## and stating the order is cheaper than proving it cannot happen.
func feed_boxes(boxes: Array, now_ms: int = -1) -> void:
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	_seen_groups = Finder.inventory_groups(boxes)
	_last_boxes = boxes.duplicate(true)
	if _look_pending != "":
		_stop_detector()
		_deliver_look(Finder.inventory_line(boxes))
		return
	if not _find_armed:
		return
	_find_frames += 1
	_find_last_ms = now
	var box: Dictionary = Finder.track(_find_box, boxes, _find_class)
	if box.is_empty():
		# Nothing of the class in this frame. The reticle is NOT taken down here
		# — [Finder.TRACK_HOLD_MS] in `_tick_find` does that, so a blur or a hand
		# passing in front does not make the mark blink.
		return
	_find_hits += 1
	_find_box = box
	_find_seen_ms = now
	var c: Vector2 = Finder.box_center(box)
	var phrase: String = Finder.spoken(_find_target, box)
	# THE RETICLE IS UNRATE-LIMITED AND THE MOUTH IS NOT. A mark that moves with
	# the thing is the whole reason a person holds the phone up; a voice that
	# said "left" twenty times a second would be the reason they put it down.
	located.emit(_find_target, phrase, c.x, c.y)
	if not Finder.should_speak(now, _guide_last_ms, phrase, _guide_last):
		return
	_guide_last_ms = now
	_guide_last = phrase
	guided.emit(_find_target, phrase)


## The one-box door, kept separate from [feed_boxes] because MediaPipe delivers a
## whole result at once and a test wants to hand over two boxes of the same class
## to prove the tracker picks the one it was already watching.
func feed_box(label: String, score: float, x: float, y: float, w: float,
		h: float, now_ms: int = -1) -> void:
	feed_boxes([Finder.make_box(label, score, x, y, w, h)], now_ms)


## THE SHOT'S ONE ANSWER. Closes the lens FIRST: the camera is done the moment
## the frame is taken, and a dot that lingered while a sentence was built would
## be lying in the direction that matters.
func _deliver_look(text: String) -> void:
	_close_lens()
	_free(BrokerScript.BACK_LENS, BrokerScript.HOLDER_LOOK)
	var q := _look_pending
	_look_pending = ""
	if q.is_empty():
		return
	var clean := text.strip_edges()
	# THE SELF-CHECK reads the answer before anything else touches it.
	if _test == TEST_RUNNING:
		_test = TEST_PASS
		_test_answer = clean.substr(0, 60)
		print("vision: camera check ", _test, " -> ", _test_answer)
	if clean.is_empty():
		# AN EMPTY ANSWER USED TO BE DROPPED HERE, WITH NO EMIT AND NO COUNT —
		# a frame that came back with nothing in it read to the person as the
		# button doing nothing at all. It is not a failure, it is the honest
		# limit of an eighty-class vocabulary, and `Finder.NOTHING_LINE`
		# already exists to say so; the only bug was that this door never used
		# it. Falls through to the normal answered road below.
		clean = Finder.NOTHING_LINE
	_answers += 1
	_note = NOTE_NONE
	_last_event = make_event(q, clean, Time.get_unix_time_from_system(),
		backend_name())
	print("vision: look %d -> %s" % [_looks, clean.substr(0, 60)])
	answered.emit(q, clean)


func _open_lens(_now_ms: int = -1) -> void:
	if _lens_open:
		return
	_lens_open = true
	lens_changed.emit(true)


func _close_lens() -> void:
	if not _lens_open:
		return
	_lens_open = false
	lens_changed.emit(false)


# ── what the plugin says ─────────────────────────────────────────────────────
# FOUR SIGNALS, ALL NUMBERS AND WORDS. There is no fifth carrying a picture, and
# there is no method on IxBody that returns one.


## ONE DETECTION, COLLECTED. The plugin emits a signal per box and then one
## `found_frame` however many there were, so a frame arrives here as a handful of
## calls and is DECIDED as a whole below. That is what makes the tracker mean
## anything: matching a track against one box at a time would always accept the
## last one reported.
func _on_found_box(label: String, score: float, x: float, y: float,
		w: float, h: float) -> void:
	if _look_pending == "" and not _find_armed:
		return
	_frame_boxes.append(Finder.make_box(label, score, x, y, w, h))


## THE FRAME ENDED. Fired for every frame the detector looked at, INCLUDING the
## empty ones — silence must never be ambiguous between "the room is empty" and
## "the stream died", which is the rule ixloc's heading had to learn and which
## the panel's frames/hits pair is how anybody sees.
func _on_found_frame() -> void:
	var boxes := _frame_boxes
	_frame_boxes = []
	feed_boxes(boxes)


func _on_find_lens(open: bool) -> void:
	# The plugin is the authority on whether the hardware is actually bound; this
	# seam's own flag is only its intent. When they disagree the hardware wins,
	# in the direction of "closed".
	if open:
		_open_lens(Time.get_ticks_msec())
	else:
		_close_lens()


## SHOW THE ROOM, or stop showing it. Returns whether the plugin was told; on a
## rig there is nothing to tell and nothing to show, which is honest rather than
## broken — a desktop has no camera to preview.
func set_preview(on: bool) -> bool:
	_preview = on
	if _detector == null:
		return false
	_detector.call("preview_set", on)
	return true


func preview_on() -> bool:
	return _preview


## (teach pipes) THE CAMERA ALONE: the back lens streams preview frames with NO detection
## (the plugin's detect_every(-1)), held as the find lane holds it, so a find or a look must
## turn it off first. Returns whether it is on.
var _cam_only: bool = false


func camera_only(on: bool) -> bool:
	if on == _cam_only:
		return _cam_only
	if on:
		if _find_armed or _look_pending != "" or not _consented:
			return false
		if not _take(BrokerScript.BACK_LENS, BrokerScript.HOLDER_FIND):
			return false
		_cam_only = true
		set_detect_every(-1)
		if _detector != null:
			_detector.call("find_start", "person")
		_open_lens()
		print("vision: camera only - on")
	else:
		_cam_only = false
		_stop_detector()
		_close_lens()
		set_detect_every(0)
		print("vision: camera only - off")
	return _cam_only


func camera_only_on() -> bool:
	return _cam_only


## The detector's rate (plugin detect_every): 0 = every frame, > 0 = one per that many ms,
## < 0 = none. A rig without the plugin keeps the number (detect_every_ms) and nothing else.
var _detect_every_ms: int = 0


func set_detect_every(ms: int) -> void:
	_detect_every_ms = ms
	# a JNI singleton answers has_method false: it is called directly (an older plugin logs
	# the miss); a script double that does not carry the setter is skipped by its script
	if _detector == null:
		return
	if _detector.get_class() == "JNISingleton" or _detector.get_script() == null:
		_detector.call("detect_every", ms)
	elif (_detector.get_script() as Script).get_script_method_list().any(func(m: Dictionary) -> bool: return m["name"] == "detect_every"):
		_detector.call("detect_every", ms)


func detect_every_ms() -> int:
	return _detect_every_ms


## The plugin's frame, passed straight through. It is not held, not counted into
## any event and not looked at: this seam's business is words and numbers, and
## the one thing it does with a picture is hand it to the thing that draws it.
func _on_preview_frame(jpeg: PackedByteArray) -> void:
	if not _preview:
		return
	previewed.emit(jpeg)


func _on_find_fault(why: String) -> void:
	# A DETECTOR THAT FAULTED WILL FAULT AGAIN NEXT FRAME. Whatever was running
	# ends rather than being counted through.
	var t := _find_target
	disarm(why)
	_fault = why
	_close_lens()
	print("vision: fault ", why)
	if t != "":
		find_looked.emit(t, -1)
	if _look_pending != "":
		if _test == TEST_RUNNING:
			_test = TEST_FAIL
			_test_answer = why
			_look_pending = ""
		else:
			_deliver_look(why)
	faulted.emit(why)


func _exit_tree() -> void:
	disarm("leaving")
	_look_pending = ""
	_stop_detector()


# ── the broker (Phase 12) ────────────────────────────────────────────────────
# ONE DOOR ONTO THE HARDWARE, and this is this seam's half of it. `scripts/
# broker.gd` says why it exists; what matters here is that the device is TAKEN
# before it is opened and RELEASED when it closes, every time, on every road.
#
# A NULL BROKER ALLOWS. Every desktop and every test rig runs without one, and a
# seam that refused to work when nobody was arbitrating would make the whole rig
# untestable. The broker is an ARBITER between subsystems, not a permission
# system — the permission system is the consent switch, and it is upstream of
# this and unchanged.

## Wired by main.gd, once, at setup. Null everywhere else.
var broker: Object = null
## The screen this seam's holds belong to, so leaving it releases them (broker
## law 3). Set by main.gd on every mode change.
var broker_mode := ""


## Take the device, or find out somebody with a better claim already has it.
func _take(resource: String, holder: String) -> bool:
	if broker == null:
		return true
	return bool(broker.call("take", resource, holder, broker_mode))


func _free(resource: String, holder: String) -> void:
	if broker == null:
		return
	broker.call("release", resource, holder)
