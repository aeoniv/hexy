extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## THE SCREEN MODEL (s6 screen): where the person is on the cube and what each
## of the eight states shows, as plain data. No Node, no drawing: ui/ draws
## what this answers and hands every gesture back here. The UI talks to this
## and to nothing in scripts/logic/ (tests/test_layers.gd, layer "ui").
##
## SOURCE OF LOOK AND BEHAVIOUR: the owner's prototype, the "Interface" view of
## the web console (apps/hive/src/views/playground/design/ engine.ts,
## extras.ts, world.ts) over sdlc/hexy/design/interface.json. Navigation,
## gestures and every tap's chat line are engine.ts / extras.ts ported; the
## words are the document's, copied verbatim.
##
## THE CUBE (engine.ts). Six positions top front left back right bottom carry
## the faces live teach learn connect share reflect (interface.faces order);
## state 0n+2 = position n. 01 is the core mode over the cube (the creature
## in the face's disc); 08 is the config mode (the settings panel up). The
## cube itself is not drawn (interface.json screen.cube.visible false): its
## eight corners and twelve edges are the frame's ring of eight seats and
## twelve links (model/frame.gd), and it turns by quarter turns of a running
## orientation `orient` (frame.gd): the face it shows in front is `pos`.
## Moves (engine.ts turnTo, the running orientation, TS ring.ts):
##   swipe / push        a quarter turn the way the content is pushed: pushed
##                       left brings in the face on the right, pushed down the
##                       face above, from where the cube stands now; four the
##                       same way come back (no fixed flips)
##   wheel               down pushes up, up pushes down
##   pinch               out (fingers together) on 01 opens 08; in on 08
##                       returns to 01; once per gesture (ui/gestures.gd)
##   gear                the hexagon handle: 08 on / off; keys 1-8 jump (a jump
##                       to a face is the quarter turns that bring it in front)
##   tap outside the face  01 (interface.interactions "tap the centre" moved off
##                       the face, which keeps its own centre)
## No hold, no long press, no double tap: the drawings have none (D13).
## A move is a real turn of the cube: the quarter turns that bring the face
## to the front (frame.gd pushes_to: one, or two the same way), 380 ms for one,
## 300 ms each for two, cubic-bezier(0.25, 0.7, 0.3, 1) (engine.ts animate);
## turn_view says what is drawn on the way. Moves during the turn are ignored
## (interface.interactions: "input ignored during the turn").
##
## ABSENT IS DRAWN AS ABSENT. Every face view reads only the ring's tick
## (scripts/integration/ring.gd) and the config drawer. Where the ring has no
## source the view carries `absent: true` and the prototype's own absent
## drawing's words ('—', "no brain yet — download the pack", "nothing taught
## yet — show me something", "no Hexy near"); GAPS lists the missing sources.
##
## ALLOW ALL (build-order step B3; interface.json states[0].allowAll). The
## first and only card on 01 while a permission is not granted and no Allow
## all tap of this app is on record for it (tick.allow_all.due; its state is
## "unknown": GDScript cannot know what Android did before): the record's
## words for the senses this build ships, one button, Allow all, and no Not
## now. A swipe of SWIPE_PX or more folds it for this launch (this model is
## built once per launch); it is back on the next launch while that holds.
## 02 carries no Allow all: its empty drawing jumps to 01 (04's empty drawing
## is a later step's and keeps its own Allow all). A denial is a tile state on 02
## ("denied: open Settings", a tap opens Android's page for the app) and a
## row state in 08's Add-ons, never a card on 01.
##
## ACTIONS. Every button the prototype draws is live. Pure UI (navigation, the
## chat lines, 07's rail, 08's groups) is done here. Anything that needs a
## backend goes through act(id, args) -> {ok, reason}: it forwards to
## ring.act() when the ring has it, else answers {ok: false, reason: "not
## built: <id>"}; the reason is said in the chat line and nothing changes. No
## element fakes success; nothing starts a fetch, the mesh or a model load
## except through act() from a person's tap.
##
## THE SPLIT BY FACE (wire-s). This file keeps the frame and every variable:
## navigation, the cube and its parts, the tick helpers, the chat line, the
## card shell and the 04 Save worker, the dials, the act seam, the title. Each
## face's view, taps and card live in a static file under
## scripts/integration/model/ (hexy live teach learn connect share reflect out):
## `view(m)`, `tap(m, a, v, now_ms)`, `card(m)`, a TAPS list of the tap ids it
## answers and a CARDS list of the card kinds it answers (`accept`, `dismiss`).
## The model sends a tap by its id (face_of_tap) and a card answer by its kind
## (face_of_card); the files hold no state and never load this file.
##
## THE FRAME (face-f). scripts/integration/model/frame.gd builds what every face
## shares from the tick (frame_view: the rings of 6, 8 and 12, the eight seats,
## their twelve links, the two elections, which rings show on which state) and
## holds the cube's quarter-turn arithmetic; this file keeps its state (the
## pulses, the flashes) and answers a touch on a seat or a link.

const Stream = preload("res://scripts/integration/stream.gd")
const LinesScript = preload("res://scripts/logic/brain/lines.gd")
## (fx1) loaded where it is first used: off the first frame's path
const CardPromptScript_PATH: String = "res://scripts/logic/voice/card_prompt.gd"

## The face files, by state (index = state; 0 is unused).
const Hexy = preload("res://scripts/integration/model/hexy.gd")
const Live = preload("res://scripts/integration/model/live.gd")
const Teach = preload("res://scripts/integration/model/teach.gd")
const GestureLive = preload("res://scripts/integration/model/gesture_live.gd")
const Learn = preload("res://scripts/integration/model/learn.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const LearnBoard = preload("res://scripts/integration/model/learn_board.gd")
## (b205) loaded on first use, off the first frame's closure (test_boot_weight)
const LIVE_RING_PATH: String = "res://scripts/integration/model/live_ring.gd"
const FIRST_LINE: String = "I see you. Wave at me!"
const LIVE_STATE: int = 2
func _ring() -> GDScript:
	return load(LIVE_RING_PATH)
func _pr() -> GDScript:
	return load("res://scripts/integration/model/practice_ring.gd")
func _sr() -> GDScript:
	return load("res://scripts/integration/model/social_ring.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const Reflect = preload("res://scripts/integration/model/reflect.gd")
const Out = preload("res://scripts/integration/model/out.gd")
const BirthAsk = preload("res://scripts/integration/birth_ask.gd")
const MODELS: Array = [null, Hexy, Live, Teach, Learn, Connect, Share, Reflect, Out]
## The frame every face shares (not a face: no TAPS).
const Frame = preload("res://scripts/integration/model/frame.gd")
## (gd2) The sense card's readings, 03 and 04 (not a face: learn.gd answers its taps).
const Sense = preload("res://scripts/integration/model/sense.gd")
const LearnSlots = preload("res://scripts/integration/model/learn_slots.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")

signal close_requested
signal redraw_requested(now_ms: int)
## (f5) The chat store wakes its drawer even when no face or input changes.
signal chat_changed

## engine.ts turnTo: one quarter 380 ms, two 300 ms each, never under 90 ms.
const QUARTER_MS: int = 380
const QUARTER2_MS: int = 300
const QUARTER_MIN_MS: int = 90
const LINE_MS: int = 4000
const SWIPE_PX: float = 40.0
const NO_VOICE_TEXT: String = "no voice yet — download the pack"
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

# --- the cube (engine.ts) -----------------------------------------------------------

## engine.ts:9 POSITIONS, in the order of interface.faces.
const POSITIONS: PackedStringArray = ["top", "front", "left", "back", "right", "bottom"]
## interface.json faces[].key, same order.
const POS_KEY: PackedStringArray = Spine.STATE_FACE_KEYS
## interface.json faces[].jump without its number (extras faceName).
const POS_NAME: PackedStringArray = Spine.STATE_FACE_NAMES
## engine.ts:19-26 NORMAL (y up).
const NORMAL: Array[Vector3] = [Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)]
## interface.json start: 1 -> front.
const START_POS: int = 1

## interface.json states (journey order), the state's line (frame text) and
## its how (else purpose), copied whole; engine.ts howLine takes the first
## sentence. card = states[].component kind / accept / dismiss.
const STATES: Array[Dictionary] = Spine.STATES

## interface.nodes: the eight parts (the cube's corners, the frame's seats),
## keyed by their bits time.reach.giving (seat index = the bits read bottom
## line first, model/frame.gd bits_of); tap = the part's tap line. No icon: a
## seat carries no emoji.
const NODES: Dictionary = {
	"100": {"name": "Mesh", "faces": [Spine.FACE_LIVE, Spine.FACE_CONNECT, Spine.FACE_SHARE],
		"tap": "Mesh: who is near, links, transport"},
	"101": {"name": "Brain", "faces": [Spine.FACE_LIVE, Spine.FACE_CONNECT, Spine.FACE_LEARN],
		"tap": "Brain: ring attractor gives the heading, six chemistries drive the struts"},
	"110": {"name": "Language model", "faces": [Spine.FACE_LIVE, Spine.FACE_TEACH, Spine.FACE_SHARE],
		"tap": "Language model: Qwen through MNN, speaks in the chat band"},
	"111": {"name": "Senses", "faces": [Spine.FACE_LIVE, Spine.FACE_TEACH, Spine.FACE_LEARN],
		"tap": "Senses: six add-ons, one line each on the human dial"},
	"011": {"name": "Memory", "faces": [Spine.FACE_REFLECT, Spine.FACE_TEACH, Spine.FACE_LEARN],
		"tap": "Memory: named records and progress per skill"},
	"010": {"name": "Journal", "faces": [Spine.FACE_REFLECT, Spine.FACE_TEACH, Spine.FACE_SHARE],
		"tap": "Journal: signed events, sent and received"},
	"001": {"name": "Clock", "faces": [Spine.FACE_REFLECT, Spine.FACE_CONNECT, Spine.FACE_LEARN],
		"tap": "Clock: the tick and the calendar order everything"},
	"000": {"name": "Q6", "faces": [Spine.FACE_REFLECT, Spine.FACE_CONNECT, Spine.FACE_SHARE],
		"tap": "Q6: before over now = hexagram; distance = relation"},
}

## interface.edges: the two faces it joins, the axis it flips, its tap line.
const EDGES: Array[Dictionary] = [
	{"faces": ["teach", "learn"], "flips": "time", "tap": "Senses ⟷ Memory: record / replay — sense windows go into memory; memory replays them"},
	{"faces": ["teach", "share"], "flips": "time", "tap": "Language model ⟷ Journal: wording / log — the model words an event; the journal keeps what was said"},
	{"faces": ["connect", "learn"], "flips": "time", "tap": "Brain ⟷ Clock: tick — the clock ticks the brain; the brain marks the time of a heading"},
	{"faces": ["connect", "share"], "flips": "time", "tap": "Mesh ⟷ Q6: peer state — mesh peer signals feed Q6; Q6 gives the distance to a peer"},
	{"faces": ["live", "learn"], "flips": "reach", "tap": "Senses ⟷ Brain: sense stream — senses feed the brain each tick"},
	{"faces": ["live", "share"], "flips": "reach", "tap": "Language model ⟷ Mesh: message — the model words what goes over the mesh"},
	{"faces": ["reflect", "learn"], "flips": "reach", "tap": "Memory ⟷ Clock: timestamp — every record carries its clock time"},
	{"faces": ["reflect", "share"], "flips": "reach", "tap": "Journal ⟷ Q6: event → hexagram — journal events are placed on Q6"},
	{"faces": ["live", "teach"], "flips": "giving", "tap": "Senses ⟷ Language model: description — senses give the model something to name"},
	{"faces": ["live", "connect"], "flips": "giving", "tap": "Brain ⟷ Mesh: heading ↔ bearing — the brain heading places peers; peers pull the heading"},
	{"faces": ["reflect", "teach"], "flips": "giving", "tap": "Memory ⟷ Journal: record → event — a memory record becomes a signed event to send"},
	{"faces": ["reflect", "connect"], "flips": "giving", "tap": "Clock ⟷ Q6: time → change — the clock decides which lines are changing on Q6"},
]

## interface.core.struts: strut i = need i = hexy line i.
const STRUTS: Array[Dictionary] = LinesScript.TABLE

## interface.dials: who, name, the tap message.
const DIALS: Array[Dictionary] = [
	{"who": "user", "name": "human", "message": "Human: hexagram %s", "why": "no add-on granted"},
	{"who": "relation", "name": "world", "message": "World: %s lines apart", "why": "needs human and hexy"},
	{"who": "hexy", "name": "hexy", "message": "Hexy: hexagram %s", "why": "no brain pack"},
]

## The records' absent lines (extras.ts FACES, interface.honesty.absent). Each
## face file holds its own words; these are the names the tests read.
const NO_BRAIN: String = "no brain yet — download the pack"
const NO_RECORDS: String = Teach.NO_RECORDS
const NO_RECORD_SENSE: String = Learn.NO_RECORD_SENSE
const NO_SEND: String = Share.NO_SEND
const NO_ADDON: String = "no add-on granted"
## (B3) The prototype's empty 02 when no sense was ever granted, and its jump
## to 01 where Allow all lives (interface.json core.jump).
const NO_SENSE_YET: String = Live.NO_SENSE_YET
const NO_SENSE_READING: String = Live.NO_SENSE_READING
const TO_HEXY: String = Live.TO_HEXY
const DENIED: String = "denied: open Settings"
const ALLOW_FOLDED: String = "Allow all folded for this launch; it is back at the next launch"
const NO_PEERS: String = Connect.NO_PEERS
const UNFED: String = "unfed since launch"

## THE GAPS this step draws as absent, each with the missing source.
const GAPS: Dictionary = {
	"addon_lines": "no add-on feeds a human line: the add-on → line map is not built (nothing calls Senses.put_signal)",
	"memory": "skill records are not on the ring (FlySkillMemory is not built by the ring)",
	"recorder": "no recorder on the ring (skill recording is not built)",
	"peers": "no Hexy is linked over the mesh",
	"heading": "Brain.step has no heading",
	"hexy_corner": "Hexy's corner (reflex/memory, peer in bump, recording/sending) is not on Brain.step",
	"journal_path": "Journal.path is not built (a tick mints nothing)",
	"card": "Cards.word is not built: no card without a model",
}

# --- state ------------------------------------------------------------------------

var state: int = 1
var pos: int = START_POS
var core_mode: bool = true
## (cl1, gate 1 on the Fold) The state a card's drop borrowed (drop_pressed / drop_folded set
## `state` to the card's owner for the answer): -1 none. If the answer aborts on a script
## error the borrow is undone by heal(), so the screen never shows the owner's face.
var _borrowed: int = -1
var config_mode: bool = false
var came_from: int = 1

## The running orientation (frame.gd: exact quarter turns, row-major) and the
## turn on its way: its steps [{dir, out, inc}] (states; out 0 = none drawn,
## 1 = the creature), the fraction its first step starts from (a finger's).
var orient: Array[int] = [1, 0, 0, 0, 1, 0, 0, 0, 1]
var turn_steps: Array = []
var turn_from: float = 0.0
var turn_start_ms: int = -100000
var turn_until_ms: int = 0
## When core / config mode last changed (the UI's 0.4 s fades).
var mode_ms: int = -100000

## The last tick from the ring ({} until the first one), the config drawer
## and the ring itself (for act()), handed in by the shell.
var tick: Dictionary = {}
var config: Object = null
var ring: Object = null

## Until when a touched link shines (frame.gd links).
var flash_until_ms: int = 0

## 08: the fold open ("" = none), the dial whose thresholds are open, values
## the backend accepted through setting_set.
var out_open: String = ""
var dial_who: String = ""
var settings: Dictionary = {}
## The dial whose six values show (a tap, for LINE_MS) and until when.
var dial_shown: int = -1
var dial_shown_until_ms: int = 0
## 07: the section in view.
var section: int = 0
## 02: the prompt tile's level while the person types (extras.ts onType).
var typing: float = 0.0
## 04 / 06: the person's picks on the face (pure UI).
var rec_off: Array[String] = []
var picked: int = 0
var to_peer: String = ""
var peer: String = ""
## 04: the stored skill tag. Every sensed completion now feeds reward (B4).
var learn_need: String = "reward"
## The chat card: folded per state, an override card (ask / keep).
var folded: Dictionary = {}
var _card_ids: Dictionary = {}
var _card_folds: Dictionary = {}
var _face_overrides: Dictionary = {}
var _face_fields: Dictionary = {}
## (B3) 01's Allow all, folded by a swipe for this launch.
var allow_folded: bool = false
var allow_offered: bool = false # A source tap keeps its offer until answered or folded.
var override: Dictionary = {}
var card_field: String = ""
## 04: the backend's reason for the last refused Save, kept on the name card
## while the finished draft is open (cleared when it closes).
var learn_why: String = ""
## 04: the name a deferred Save is encoding now ("" when none).
var saving: String = ""
## The screen sets it: Save says "saving ..." and draws before the encode.
var defer_save: bool = false
const SAVING: String = "saving '%s' — the brain is encoding the recording…"
var _save_task: int = -1
var _save_result: Dictionary = {}

## The frame (model/frame.gd): when each line last flashed (a new feed) and each
## seat last pulsed (its part's own source changed), -1 never; the parts' last
## signatures; the feed rows seen (line -> newest time_ms); a touched link.
var _flash_at: Array[int] = [-1, -1, -1, -1, -1, -1]
var _pulse_at: Array[int] = [-1, -1, -1, -1, -1, -1, -1, -1]
var _sig: Array = []
var _feed_seen: Dictionary = {}
var _feeds_known: bool = false
var flash_link: int = -1

var _line: String = ""
var _line_until_ms: int = 0
var _line_sticky: bool = false
var _line_full_until_ms: int = 0
var _said: Array = []
var _drop_serial: int = 0
var _last_self_drop: Variant = null


var _last_said: String = ""
var _now_ms: int = 0
## (gd2) Each sense cell's live trace: input -> [level 0..1 | null], one per tick (sense.gd note_tick).
var sense_traces: Dictionary = {}


func _init() -> void:
	_sync()


# --- navigation (engine.ts) ---------------------------------------------------------

func state_key() -> String:
	return String(STATES[state - 1]["key"])


## The key of the face at the current position.
func face_key() -> String:
	return POS_KEY[pos]


## A face state (02..07): the cube with its active face.
func is_face() -> bool:
	return not core_mode and not config_mode


func turning(now_ms: int) -> bool:
	return now_ms < turn_until_ms


## CSS cubic-bezier(x1, y1, x2, y2) at progress t (x), solved for y.
static func cubic_bezier(t: float, x1: float, y1: float, x2: float, y2: float) -> float:
	if t <= 0.0:
		return 0.0
	if t >= 1.0:
		return 1.0
	var lo: float = 0.0
	var hi: float = 1.0
	var s: float = t
	for _i in range(32):
		s = (lo + hi) * 0.5
		var x: float = 3.0 * x1 * s * (1.0 - s) * (1.0 - s) + 3.0 * x2 * s * s * (1.0 - s) + s * s * s
		if x < t:
			lo = s
		else:
			hi = s
	return 3.0 * y1 * s * (1.0 - s) * (1.0 - s) + 3.0 * y2 * s * s * (1.0 - s) + s * s * s


## The orientation's arithmetic, for the ui (which may load only this file).
const I3: Array[int] = Frame.I3


static func turn_basis(dir: String, frac: float) -> PackedFloat32Array:
	return Frame.turn_of(dir, frac)


static func place_incoming(dir: String) -> Array[int]:
	return Frame.place_incoming(dir)


## How long step k of the turn on its way lasts (ms).
func _step_ms(k: int) -> int:
	var ms: int = QUARTER_MS if turn_steps.size() <= 1 else QUARTER2_MS
	if k == 0:
		return maxi(QUARTER_MIN_MS, int(round(float(ms) * (1.0 - turn_from))))
	return ms


## The turn drawn now: {dir, frac 0..1 of the quarter, out, inc, step}; {} at rest.
func turn_view(now_ms: int) -> Dictionary:
	if not turning(now_ms) or turn_steps.is_empty():
		return {}
	var t: int = now_ms - turn_start_ms
	for k in range(turn_steps.size()):
		var dur: int = _step_ms(k)
		if t < dur or k == turn_steps.size() - 1:
			var x: float = clampf(float(t) / float(dur), 0.0, 1.0)
			var f0: float = turn_from if k == 0 else 0.0
			var st: Dictionary = turn_steps[k]
			return {"dir": st["dir"], "frac": lerpf(f0, 1.0, cubic_bezier(x, 0.25, 0.7, 0.3, 1.0)),
				"out": st["out"], "inc": st["inc"], "step": k}
		t -= dur
	return {}


## The quarter turns `dirs` from the orientation now: the face in front
## changes at once (pos), the drawing follows over the turn.
func _turn(dirs: PackedStringArray, out_state: int, now_ms: int, from_frac: float = 0.0) -> void:
	turn_steps = []
	var o: int = out_state
	for d in dirs:
		var inc: int = Frame.face_at(orient, Frame.SIDE[d])
		orient = Frame.mul(Frame.quarter_of(d), orient)
		turn_steps.append({"dir": d, "out": o, "inc": inc + 2})
		o = inc + 2
	pos = Frame.face_at(orient, [0, 0, 1])
	turn_from = clampf(from_frac, 0.0, 1.0)
	turn_start_ms = now_ms
	var total: int = 0
	for k in range(turn_steps.size()):
		total += _step_ms(k)
	turn_until_ms = now_ms + total


## (cl1) A borrowed state left behind (an answer that aborted) goes back to the shown one.
func heal() -> void:
	if _borrowed >= 0:
		state = _borrowed
		_borrowed = -1


## (cl1, gate 1) THE WAKE: the app always opens on Connect (01, the radar), whatever face,
## turn, panel or borrowed state the model holds; nothing of a last face survives a launch.
func wake(now_ms: int) -> void:
	_borrowed = -1
	config_mode = false
	core_mode = true
	turn_steps = []
	turn_until_ms = 0
	orient = Frame.I3.duplicate()
	pos = START_POS
	_sync()
	mode_ms = now_ms


func _sync() -> void:
	if config_mode:
		state = 8
	elif core_mode:
		state = 1
	else:
		state = pos + 2


func _set_state_from(old: int, now_ms: int) -> void:
	_sync()
	if state != old:
		# (lb1 fix) leaving Live lets the front camera go (model/live.gd left).
		if old == 2:
			Live.left(self, now_ms)
		if state == 8:
			came_from = old
		_line = ""
		_line_sticky = false
		_face_overrides[old] = override.duplicate(true)
		_face_fields[old] = card_field
		override = _face_overrides.get(state, {}).duplicate(true)
		card_field = _face_fields.get(state, "")
		if state != 8:
			dial_who = ""
		mode_ms = now_ms
		ring_refresh()  # (b205c) the ring shows the new face's cells at once, not a tick later


## (cl2, owner 2026-10-08 "cube has 6 faces!!! up, down and sides!!!!") The 3D cube in the
## view (ui/cube3d.gd) turned to face `n` by the finger: the state follows it at once, with
## no turn of the model's own (the view drew the turn). Connect (05) is 01, the resting face.
func face_to(n: int, now_ms: int) -> bool:
	if n < 1 or n > 7:
		return false
	_tapped()
	close_chat(now_ms)
	var old: int = state
	turn_steps = []
	turn_until_ms = 0
	config_mode = false
	if n == 1 or n == 5:
		core_mode = true
	else:
		core_mode = false
		pos = n - 2
		orient = Frame.I3.duplicate()
		for d in Frame.pushes_to(orient, pos):
			orient = Frame.mul(Frame.quarter_of(d), orient)
	_set_state_from(old, now_ms)
	return true


## engine.ts goTo: leaves 08 and 01 and turns to position p by the quarter
## turns that bring it to the front (one, or two the same way).
func go_to(p: int, now_ms: int) -> bool:
	if p < 0 or p > 5 or turning(now_ms):
		return false
	var old: int = state
	var out_state: int = 0 if config_mode else (1 if core_mode else state)
	var dirs: PackedStringArray = Frame.pushes_to(orient, p)
	config_mode = false
	core_mode = false
	if not dirs.is_empty():
		_turn(dirs, out_state, now_ms)
	pos = p
	_set_state_from(old, now_ms)
	return true


## engine.ts toggleCore: 01 on / off over the current face.
func toggle_core(now_ms: int) -> void:
	var old: int = state
	config_mode = false
	core_mode = not core_mode
	_set_state_from(old, now_ms)


## engine.ts toggleConfig (the gear).
func toggle_config(now_ms: int) -> void:
	var old: int = state
	config_mode = not config_mode
	_set_state_from(old, now_ms)


## engine.ts exitConfig (✕, Close).
func exit_config(now_ms: int) -> void:
	if not config_mode:
		return
	var old: int = state
	config_mode = false
	_set_state_from(old, now_ms)


## engine.ts activate: jump to state n (keys 1-8, a face's jump, Back).
func go(n: int, now_ms: int) -> bool:
	if n < 1 or n > 8 or turning(now_ms):
		return false
	close_chat(now_ms)  # (ch2) a jump leaves the chat
	if n == 1:
		if config_mode:
			exit_config(now_ms)
		if not core_mode:
			toggle_core(now_ms)
	elif n == 8:
		if not config_mode:
			toggle_config(now_ms)
	else:
		return go_to(n - 2, now_ms)
	return true


func key(n: int, now_ms: int) -> bool:
	return go(n, now_ms)


func gear(now_ms: int) -> void:
	_tapped()
	close_chat(now_ms)
	toggle_config(now_ms)


## engine.ts turnTo of one push (a swipe, a wheel step): one quarter turn the
## way the content is pushed, from where the cube stands now; the face on that
## side comes to the front. `from_frac` is how far the finger already turned it.
## From 01 the creature fades as the face comes in; nothing in 08 or mid-turn.
func push(dir: String, now_ms: int, from_frac: float = 0.0, teaching: bool = true) -> bool:
	_tapped()
	if turning(now_ms) or not Frame.SIDE.has(dir):
		return false
	# (bg1) left / right walk the eight states in order, 01..08 and round: a push
	# left the next, a push right the one before. Up / down stay the cube's turn.
	if dir == "left" or dir == "right":
		if not step_face(1 if dir == "left" else -1, now_ms, from_frac, dir):
			return false
		if teaching:
			_learned("swipe", now_ms)
		return true
	if config_mode:
		return false
	var old: int = state
	_turn(PackedStringArray([dir]), 1 if core_mode else state, now_ms, from_frac)
	core_mode = false
	_set_state_from(old, now_ms)
	if teaching:
		_learned("swipe", now_ms)
	return true


## (bg1) One step along 01..08 (by = +1 the next, -1 the one before, round):
## 01 is the creature over the face in front, 08 the panel; 02..07 are reached by
## the quarter turns that bring that face to the front (go_to). No chat closed:
## a swipe is not a jump.
func step_face(by: int, now_ms: int, from_frac: float = 0.0, dir: String = "") -> bool:
	if turning(now_ms):
		return false
	return ring_to(next_state(state, by), dir, now_ms, from_frac)


## (cb1) Turn to state n (01..08) as one step: 02..07 by a quarter drawn the way
## `dir` went ("left" / "right"; else the quarter turns that bring it in), the
## cube then settled upright on it. The ui's six-face ring (cube_view.FACE_RING)
## calls this with its own next face; the swipe is taught once.
func ring_to(n: int, dir: String, now_ms: int, from_frac: float = 0.0) -> bool:
	_tapped()
	if turning(now_ms) or n < 1 or n > 8 or n == state:
		return false
	var old: int = state
	if n == 1:
		config_mode = false
		core_mode = true
		_set_state_from(old, now_ms)
		return true
	if n == 8:
		config_mode = true
		_set_state_from(old, now_ms)
		return true
	var out_state: int = 0 if config_mode else (1 if core_mode else state)
	config_mode = false
	core_mode = false
	if dir == "left" or dir == "right":
		# The quarter is drawn the way the finger went (the face it pushed in
		# is the next one); the cube's orientation then settles, unseen, to the
		# one with that face in front, so up / down still turn from it.
		_turn(PackedStringArray([dir]), out_state, now_ms, from_frac)
		turn_steps[0]["inc"] = n
		# The upright one: as the cube turns to it from the start, so 02 is
		# above and 07 below every side face again.
		orient = Frame.I3.duplicate()
		for d in Frame.pushes_to(orient, n - 2):
			orient = Frame.mul(Frame.quarter_of(d), orient)
	else:
		var dirs: PackedStringArray = Frame.pushes_to(orient, n - 2)
		if not dirs.is_empty():
			_turn(dirs, out_state, now_ms, from_frac if dirs.size() == 1 else 0.0)
	pos = n - 2
	_set_state_from(old, now_ms)
	return true


## The state `by` steps from `st` along 01..08, round.
static func next_state(st: int, by: int) -> int:
	return posmod(st - 1 + by, 8) + 1


## The state a push `dir` would bring in now (for a finger that is still turning it).
func face_at_push(dir: String) -> int:
	if dir == "left" or dir == "right":
		return next_state(state, 1 if dir == "left" else -1)
	return Frame.face_at(orient, Frame.SIDE.get(dir, [0, 0, 1])) + 2


## A drag of dx, dy px (`unit` = px per CSS px): under 40 px is not a swipe
## (screen.cube.turn movePx); else one push along the dominant axis.
func swipe(dx: float, dy: float, now_ms: int, unit: float = 1.0) -> bool:
	_tapped()
	if maxf(absf(dx), absf(dy)) < SWIPE_PX * unit or turning(now_ms):
		return false
	if absf(dx) > absf(dy):
		return push("left" if dx < 0.0 else "right", now_ms)
	if config_mode:
		return false
	return push("up" if dy < 0.0 else "down", now_ms)


## engine.ts wheel: down pushes up, up pushes down (a step at a time; the
## scene holds the next off 700 ms).
func wheel(dir: int, now_ms: int) -> bool:
	if config_mode or dir == 0:
		return false
	return push("up" if dir > 0 else "down", now_ms, 0.0, false)


## Live <-> Reflect, from a side face the top (dy > 0) or the bottom: kept for
## 07's sections (model/reflect.gd: a scroll past its first / last section
## leaves the face this way); by quarter turns like any move.
func flip_time(dy: float, now_ms: int) -> bool:
	var top: int = POS_KEY.find("live")
	var bottom: int = POS_KEY.find("reflect")
	if pos == top:
		return go_to(bottom, now_ms)
	if pos == bottom:
		return go_to(top, now_ms)
	return go_to(top if dy > 0.0 else bottom, now_ms)


## engine.ts pinch (gesture.ts pinchDirection): out on 01 opens 08, in on 08
## returns to 01. Anything else is no move.
func pinch(direction: String, now_ms: int) -> bool:
	_tapped()
	if chat_open:
		# (ch2) the chat's way back is the faces' own pinch in; nothing else moves.
		if direction == "in":
			close_chat(now_ms)
			return true
		return false
	if direction == "out" and state == 1:
		toggle_config(now_ms)
		_learned("pinch", now_ms)
		return true
	if direction == "in" and state == 8:
		if go(1, now_ms):
			_learned("pinch", now_ms)
			return true
	return false


func _learned(name: String, now_ms: int) -> bool:
	var line: String = Out.learned(self, name)
	if line != "":
		say(line, now_ms)
	return line != ""


## The face centre (interface.interactions): to 01; in 01, today's ask.
func centre_tap(now_ms: int) -> void:
	if state == 1:
		raise_card(now_ms)
	else:
		_tapped()
		go(1, now_ms)


# --- the parts ----------------------------------------------------------------------------

## The faces of a part / link by name (extras facesOf): "Live, Connect, Share".
static func faces_of(keys: Array) -> String:
	var names: PackedStringArray = PackedStringArray()
	for k in keys:
		var p: int = POS_KEY.find(String(k))
		names.append(POS_NAME[p] if p >= 0 else String(k))
	return ", ".join(names)


# --- the tick -----------------------------------------------------------------------

var _was_together: bool = false


func update(p_tick: Dictionary, now_ms: int) -> void:
	tick = p_tick
	_now_ms = now_ms
	_chat_drops(_dict("chat"), now_ms)  # (ch1) Hexy's answers and thoughts
	_together_drops(now_ms)  # (mc1) the meeting and the chat together
	# (b187, b186 Fold: after leaving a friend chat the raised chat kept covering Connect and ate every
	# swipe) the friend chat ending lowers the chat it raised
	var tog_now: bool = together_open()
	if _was_together and not tog_now and chat_open:
		close_chat(now_ms)
	_was_together = tog_now
	_chips_tick = null  # (ch2) the chips are read again from this tick
	_hand_acts()  # (cr2) the acts possible now, for the next typed line
	_wake(now_ms)  # (ch2) the first launch: Hexy greets in the chat
	_say_ask(now_ms)  # (ui1) the lowest line's ask: once, as Hexy's bubble
	if _dict("learn").get("state") != "finished":
		learn_why = ""
	Sense.note_tick(self)  # (gd2) the cells' live traces
	Sense.step(self, now_ms)  # (gd2) the sense card: closed off its face, catching on NEW SKILL
	LearnSlots.step(self, now_ms)  # (gd6) one Learn slot at a time; off Learn, none
	LearnBoard.step(self, now_ms)  # (b204) the sign pose held on the board
	if state == LIVE_STATE:
		_ring().step(self, now_ms)  # (b205) a stance held on Live sets the Sun
	elif state == 3 or state == 4:
		_pr().step(self, now_ms)  # (b205b) Teach's stance, Learn's capture
	elif _sr().holds(state):
		_sr().step(self, now_ms)  # (b205c) Connect's hot / cold and meetings, the faces' proof (01 is Connect)
	ring_refresh()  # (b205a2) the ring's cells and the gold dot, once per tick (never per frame)
	Trigger.step(self, now_ms)  # (gd3) a bound skill Hexy saw: ask, or fire its trigger
	# A sensed act committed on this tick: the chat line says so (its reason).
	for c in _list("sensed"):
		if c is Dictionary and bool((c as Dictionary).get("ok", false)):
			var cd: Dictionary = c
			# (bg2) a committed act is the journal's record, not a bubble: the log road.
			# (gd6, build 730: "act → : committed, nothing fed" read as a chat line) a proof
			# line, not the chat's log road
			print("hexy proof: sensed act=%s need=%s why=%s" % [String(cd.get("act", "-")), String(cd.get("need", "-")), String(cd.get("reason", ""))])
	Frame.note_tick(self, now_ms)
	# A face model with a static tick(m, now) goes on while another face is
	# shown (03's practice): each is called once per tick, in state order.
	var redraw: bool = false
	for k in range(1, 9):
		if _has_tick(k):
			var changed: Variant = MODELS[k].tick(self, now_ms)
			redraw = changed == true or redraw
	if redraw:
		redraw_requested.emit(now_ms)
	chat_changed.emit()  # typing, cards and chips can change without a new serial


## Whether face file k has a static tick(m, now) (read once per file).
static var _ticks: Dictionary = {}


static func _has_tick(k: int) -> bool:
	if not _ticks.has(k):
		var has: bool = false
		for md in (MODELS[k] as Script).get_script_method_list():
			if String(md["name"]) == "tick":
				has = true
		_ticks[k] = has
	return bool(_ticks[k])


# --- the frame (model/frame.gd) ---------------------------------------------------------------

## What the frame draws under the faces now (see frame.gd for the keys).
func frame_view(now_ms: int = -1) -> Dictionary:
	return Frame.view(self, _now_ms if now_ms < 0 else now_ms)


## A touch on a seat (index 0..7). On 01: both sides of the seat's two senses,
## "not sensed yet" for a side that is not fed (the console's seatLine). On
## 02..07: the part's line, and why when it is absent or dim.
func tap_seat(seat: int, now_ms: int) -> void:
	_tapped()
	if seat < 0 or seat > 7:
		return
	_pulse_at[seat] = -1
	_learned("seat", now_ms)
	if state == 1:
		# (bg2) the two senses' readings are a log line, not a bubble (D117).
		log_line("you · %s · Hexy · %s" % [_seat_side("human", seat), _seat_side("machine", seat)])
		return
	var st: Dictionary = Frame.part_states(self)[seat]
	var node: Dictionary = NODES.get(Frame.bits_of(seat), {})
	# (bg1) The part's name on the chat; the caption that explains it ("Brain:
	# ring attractor gives the heading, ...") goes to the log.
	if node.has("tap"):
		print("hexy seat %d: %s" % [seat, String(node["tap"])])
	var text: String = String(node.get("name", st["part"]))
	if String(st["state"]) != "present":
		text += " — " + String(st["reason"])
	say(text, now_ms)


## One side of a seat: the sense's own sentence when it is fed (present, score
## above zero), else "not sensed yet". Read through the ring's senses (the tick
## carries only the winners); no ring: not sensed yet.
func _seat_side(family: String, seat: int) -> String:
	var senses: Object = ring.get("senses") if ring != null and is_instance_valid(ring) else null
	var row: Variant = senses.get(family) if senses != null else null
	if row is Array and seat < (row as Array).size():
		var s: Object = (row as Array)[seat]
		if s != null and s.has_method("present") and bool(s.call("present")) and float(s.call("score")) > 0.0:
			return String(s.call("sentence"))
	return "not sensed yet"


## A touch on a link (index into frame_geometry.seat_links()): its between
## (interface.edges); it shines 1 s on its face, 0.25 s elsewhere. None on 01.
func tap_link(i: int, now_ms: int) -> void:
	_tapped()
	var links: Array = Frame.links_view(self, Frame.seats_view(self, now_ms), now_ms)
	if state == 1 or i < 0 or i >= links.size():
		return
	var l: Dictionary = links[i]
	var d: Dictionary = Frame.edge_doc(self, int(l["a"]), int(l["b"]))
	flash_link = i
	flash_until_ms = now_ms + (1000 if bool(l["on"]) else 250)
	var between: String = String(d.get("tap", ""))
	say(between if bool(l["on"]) else between + " — on " + faces_of(d.get("faces", [])), now_ms)


## The model pack is loaded (extras w.model): the voice is available.
func has_voice() -> bool:
	return tick.get("voice_available") == true


## The brain pack runs (extras w.brain): the ring's brain tier is the real
## connectome, or the pack's state says ready.
func has_brain() -> bool:
	var packs: Variant = tick.get("packs")
	if packs is Dictionary and String((packs as Dictionary).get("brain", "")) in ["ready", "loaded"]:
		return true
	return tick.get("tier") == "real"


## The six add-on signals (null = no source).
func human_signals() -> Array:
	var s: Variant = tick.get("human_signals")
	if s is Array and (s as Array).size() == 6:
		return s
	return [null, null, null, null, null, null]


func _signal_value(s: Variant) -> Variant:
	if s == null:
		return null
	if s is Dictionary:
		return (s as Dictionary).get("value")
	return float(s)


## extras humanHere: some add-on gives a signal.
func human_here() -> bool:
	if tick.get("H") != null:
		return true
	for s in human_signals():
		if _signal_value(s) != null:
			return true
	return false


## extras hexyHere: the hexy side has a hexagram.
func hexy_here() -> bool:
	return tick.get("X") != null


func _list(k: String) -> Array:
	var v: Variant = tick.get(k)
	return v if v is Array else []


func _dict(k: String) -> Dictionary:
	var v: Variant = tick.get(k)
	return v if v is Dictionary else {}


## The voice's own line. NO_VOICE only while the voice is not available.
func voice_line() -> String:
	var v: Variant = tick.get("line")
	if v != null:
		return String(v)
	return "" if has_voice() else NO_VOICE


# --- unfed since launch ---------------------------------------------------------------

## The needs no feed or act has touched since launch (Character.fed). A mask,
## bit i = need i + 1.
func unfed_mask() -> int:
	var fed: Array = _list("fed")
	if fed.size() != 6 or tick.get("X") == null:
		return 0
	var m: int = 0
	for i in range(6):
		if fed[i] != true:
			m |= 1 << i
	return m


func unfed_note() -> String:
	var m: int = unfed_mask()
	if m == 0:
		return ""
	if m == 63:
		return UNFED
	var names: PackedStringArray = PackedStringArray()
	for i in range(6):
		if (m >> i) & 1 == 1:
			names.append(String(STRUTS[i]["need"]))
	return "unfed: " + ", ".join(names)


# --- the chat line (extras.ts say / repeatLine / frameText) -----------------------------

## The state's own line: 01 without a model says the no-voice line, else
## 'Hexy · ' + states[].line (extras onState frameText).
func frame_text() -> String:
	if tick.get("ask") is Dictionary:
		# (gd6, build 742: "reward is lowest: practise a skill, or learn a new one" still the chat
		# line at start) the lowest line is drawn on its dial: no words for it in the chat
		return ""
	if state == 1 and not has_voice():
		return ""  # (cl2) silence over refusal: no voice is said by nothing
	return "Hexy · " + String(STATES[state - 1]["line"])


## (ui1) THE CHAT'S PLAIN WORDS: a line that reaches the chat is a reading or
## a handle in words a person reads. Each line the debug panel used to show is
## here: its plain bubble (Hexy says it, the chips of the moment beside it),
## or "" -- nobody can act on it or read it: it goes to the log, not the screen.
const PLAIN: Dictionary = {
	"no voice yet — download the pack": "I have no voice yet. Download the pack?",
	"no brain yet — download the pack": "I have no brain yet. Download the pack?",
	"an exchange is already running": "",
	"an exchange is running": "",
	"confirm one coin for this skill": "This skill costs one coin. Touch teach again to confirm.",
	"no birth figure of your own": "I need your birth day first.",
	"learn a skill on 04": "Teach me a skill first.",
}
## Endings and beginnings of lines that go to the log (the build's own state).
const LOG_SUFFIX: PackedStringArray = [": no reader for skills in this build"]
const LOG_PREFIX: PackedStringArray = ["not built: ", "no answer: ", "one download at a time"]
## A Hexy's raw mesh name ("hexy-" and its hash): never on the screen.
static var _raw_id: RegEx = RegEx.create_from_string("\\bhexy-[0-9a-f]{2,}\\b")
## The lines sent to the log instead of the screen (tests read it).
var logged: Array[String] = []


## (ui1) `text` as the chat shows it: its plain words, the raw mesh name of a
## Hexy said as "a Hexy near", or "" when the line belongs to the log.
func plain(text: String) -> String:
	var t: String = text.strip_edges()
	if PLAIN.has(t):
		return String(PLAIN[t])
	for e in LOG_SUFFIX:
		if t.ends_with(e):
			return ""
	for b in LOG_PREFIX:
		if t.begins_with(b):
			return ""
	if _raw_id.search(t) != null:
		if _raw_id.sub(t, "", true).strip_edges() == "":
			return ""  # the line was only the raw name
		t = _no_raw(t)
	return t


## (ui1) A card's words with a Hexy's raw mesh name said as "a Hexy near".
func _no_raw(text: String) -> String:
	return _raw_id.sub(text, "a Hexy near", true).replace("a Hexy near near", "a Hexy near")


## Say one line for 4 s ('Hexy · ' added); `sticky` stays until the next tap.
## (ui1) In plain words; a line for the log is printed there and not said.
## (cl2, owner via coordinator: silence over refusal) No chat line says a reading is absent
## or refused, and no machine text reaches the chat: a part with nothing real says nothing.
## What such a line would have said goes to the log.
## A handle (where to grant a permission, a pack to download on a tap) is not a refusal: it stays.
const SILENT: PackedStringArray = ["absent", "not now", "cannot be sensed", "no line cells are loaded", " is lowest: ",
	"no earlier figure", "history goes when a hexy links", "lines change", "lines differ"]
static var _machine: RegEx = RegEx.create_from_string(r"(?i)figure \d+ (becomes|to) (figure )?\d+")


static func silent(text: String) -> bool:
	var low: String = text.to_lower()
	# (cl2, gate h0: a bubble "None.") an empty value printed is no line.
	if low.strip_edges().trim_suffix(".") in ["none", "null", "<null>", ""]:
		return true
	for w in SILENT:
		if low.contains(w):
			return true
	return _machine.search(text) != null


## (cl2) What reached the log road as "hexy chat log:" (the tests read it).
var printed: Array[String] = []


static func _bare_code(s: String) -> bool:
	var rx := RegEx.create_from_string(r"^[A-Za-z]{1,3}\d+$")
	return rx.search(s.strip_edges().trim_suffix(".")) != null


## Reflect readings are requested results and remain visible in their own face.
func say_reflect(text: String, now_ms: int) -> void:
	say(text, now_ms, false, true)


func say(text: String, now_ms: int, sticky: bool = false, reflect: bool = false, names: bool = false) -> void:
	# (gd6, build 738) `names`: the line names a Hexy the person picked ("hexy-65d8 → song · L1"):
	# its minted name is the reading, kept
	var said: String = text.strip_edges().trim_prefix("Hexy · ") if names else plain(text.trim_prefix("Hexy · "))
	if said != "" and _bare_code(said):
		logged.append(text)  # (lv1, g553) a bare code ("Q6") is never chat text
		return
	if said != "" and not reflect and silent(said):
		# (cl2, build 533) a refusal is silent in the log too ("company is lowest: cannot be
		# sensed: ..." was still printed there): kept in `logged`, never printed, never said.
		logged.append(text)
		return
	if said == "":
		logged.append(text)
		printed.append(text)
		print("hexy chat log: ", text)
		return
	text = said
	if not _said.is_empty() and String((_said[-1] as Dictionary).get("kind", "")) == "line" and String((_said[-1] as Dictionary).get("text", "")) == Stream.clip(said):
		logged.append(text)  # (bg2) never the same bubble twice in a row
		return
	_last_said = text.trim_prefix("Hexy · ")
	_line = "Hexy · " + _last_said
	_append_drop({"kind": "line", "text": _last_said, "buttons": [], "reflect": reflect}, now_ms)
	_line_until_ms = now_ms + LINE_MS
	_line_sticky = sticky
	_line_full_until_ms = 0


## (bg2) A line for the journal/log road only: printed, kept in `logged`, never a bubble.
func log_line(text: String) -> void:
	logged.append(text)
	printed.append(text)
	print("hexy chat log: ", text)


## The chat line now and whether it is shown whole (a tap on it).
func chat_line(now_ms: int) -> Dictionary:
	var text: String = frame_text()
	if _line != "" and (_line_sticky or now_ms < _line_until_ms):
		text = _line
	if now_ms < _line_full_until_ms:
		text = ("Hexy · " + _last_said) if _last_said != "" else frame_text()
	var out: Dictionary = {"text": text, "full": now_ms < _line_full_until_ms}
	if answering():
		out["answering"] = true  # (ch1) the band dims the prompt's line
	return out


## extras repeatLine: the last line whole for 4 s.
func tap_chat_line(now_ms: int) -> void:
	open_chat(now_ms)  # (ch2) a tap on Hexy's line opens the chat
	_line_sticky = false
	_line = ""
	_line_full_until_ms = now_ms + LINE_MS


## extras onAnyDown: a held line stays until the next tap elsewhere.
func _tapped() -> void:
	if _line_sticky:
		_line_sticky = false
		_line = ""


## (gd6 connect) The proof lines of Connect for the face to print (the ui loads this file only).
static func connect_proof_lines(v: Dictionary) -> PackedStringArray:
	return Connect.proof_lines(v)


## Until when something moves (a turn, a timed line, a flash, a fade).
func busy_until() -> int:
	return maxi(maxi(maxi(turn_until_ms, mode_ms + 450), maxi(maxi(_line_until_ms, _line_full_until_ms), flash_until_ms)),
		Frame.busy_until(self))  # (ui1) an open dial is still: nothing moves


## The prompt: 'heard: {text}' (screen.chat.prompt); the text goes to the
## backend; when it has none the reason is added.
## (b194) The game command in a typed line: with a friend chat open only "hexy <cmd>" or "/<cmd>";
## otherwise the line itself (the prefix is still accepted). "" when no command is meant.
static func game_command(t: String, friend_open: bool) -> String:
	var low: String = t.strip_edges()
	if low.to_lower().begins_with("hexy "):
		return low.substr(5).strip_edges()
	if low.begins_with("/"):
		return low.substr(1).strip_edges()
	return "" if friend_open else low


func send(text: String, now_ms: int) -> bool:
	var t: String = text.strip_edges()
	# (b204) a form waiting for its name takes the next line
	if t != "" and LearnBoard.name_typed(self, t, now_ms):
		_tapped()
		_append_drop({"kind": "me", "text": t, "buttons": []}, now_ms)
		typing = 0.0
		return true
	# A pending birth question owns the next line, even if a peer chat
	# arrives again after the local ask left it.
	var together: bool = together_open() and t != ""
	# (gd6) an open sense card on 03 / 04 takes the line first: the birth, asked on opening
	# the app, must not swallow a THEN word or a WHEN name typed into the card.
	if t != "" and (state == 3 or state == 4) and Sense.is_open(self):
		_tapped()
		if Sense.typed(self, t, now_ms):
			# (gd5) the open sense card took the line: its THEN (an action word) or its WHEN name
			typing = 0.0
			return true
	# (b186) a game command by name reaches the game first: before the birth asked and the friend chat
	# (b194, owner: the friend's words were taken by the game) with a friend chat open only an
	# explicit prefix ("hexy quest", "/quest") reaches the game; plain words go to the friend
	var cmd_game: Object = get_meta("hexy_game") if has_meta("hexy_game") else null
	var cmd: String = game_command(t, together)
	if cmd != "" and cmd_game != null and is_instance_valid(cmd_game) and cmd_game.has_method("is_command") 			and bool(cmd_game.call("is_command", cmd)):
		_tapped()
		_append_drop({"kind": "me", "text": t, "buttons": []}, now_ms)
		cmd_game.call("typed", cmd)
		typing = 0.0
		return true
	if birth_ask.active() and t != "":
		birth_answer(t, now_ms)
		return true
	_tapped()
	if t == "":
		return false
	# (b184 d) a pasted Gemini key never enters the chat stream: no echo, no record
	if t.to_lower().begins_with("gemini key "):
		var gk: Object = get_meta("hexy_game") if has_meta("hexy_game") else null
		if gk != null and is_instance_valid(gk):
			gk.call("typed", t)
		typing = 0.0
		return true
	_append_drop({"kind": "me", "text": t, "buttons": []}, now_ms)
	# (bg2) a typed line keeps the sheet at rest: the disc never vanishes.
	# (game) a question typed to Hexy ("...?", "cast", "explore", "quest") is the game's
	var game: Object = get_meta("hexy_game") if has_meta("hexy_game") else null
	if not together and game != null and is_instance_valid(game) and bool(game.call("typed", t)):
		typing = 0.0
		return true
	# (b201, b200 A22: "hexy what should I eat tonight?" went to the friend) with a friend chat
	# open, a line addressed to Hexy ("hexy ...", "/...") is asked of Hexy, not sent to the friend
	if together and cmd != "":
		together = false
		t = cmd
		if game != null and is_instance_valid(game) and bool(game.call("typed", t)):
			typing = 0.0
			return true
	if together:
		# (mc1) The two people talk: the line goes to the other phone, Hexy
		# listens (its model is not asked). A refusal (too long, too soon) is said.
		var tr: Dictionary = act("together_chat", {"text": t})
		if not bool(tr["ok"]):
			say(String(tr["reason"]), now_ms)
		typing = 0.0
		return true
	# (ch1) Asked of Hexy: its answer (or, with no model, its hexagram
	# speech) comes back on the tick's chat.said; no echo. Still answering:
	# the person's drop stays and the chat line says so.
	var r: Dictionary = act("prompt", {"text": t})
	if not bool(r["ok"]):
		say(String(r["reason"]), now_ms)
	if r.get("said") is Dictionary:
		_chat_drops({"said": [r["said"]]}, now_ms)
	typing = 0.0
	if state == 1:
		raise_card(now_ms, "", false)
	return true


## 02: the prompt tile's bar rises while the person types (extras onType).
func set_typing(chars: int) -> void:
	typing = minf(1.0, float(chars) / 24.0)


## (ch1) Hexy's lines from the tick's chat.said, each n once: an answer to a
## typed line is a plain line by Hexy (not a card, never counted as one); a
## thought is Hexy's own reading and obeys the stream's hour gate.
var _chat_seen: int = 0


func _chat_drops(chat: Dictionary, now_ms: int) -> void:
	for s in (chat.get("said", []) as Array):
		if not (s is Dictionary) or int((s as Dictionary).get("n", 0)) <= _chat_seen:
			continue
		_chat_seen = int(s["n"])
		if String(s.get("kind", "")) == "thought" and Trigger.quiet_on(self):
			# (gd4) Hexy is quiet: its own thoughts go to the log, not the chat
			log_line("quiet · " + String(s["text"]))
			continue
		if String(s.get("kind", "")) == "thought":
			_append_drop({"kind": "reading", "text": String(s["text"]), "buttons": [], "self": true}, now_ms)
		else:
			var serial: int = _drop_serial
			say(String(s["text"]), now_ms)
			if _drop_serial != serial:
				_propose(String(s["text"]), "said:%d" % _drop_serial)


# --- (cr2, B12b) Hexy acts from the chat ---------------------------------------------

## The model held now (the tick's chat.model.state "loaded").
func _model_loaded() -> bool:
	var md: Variant = _dict("chat").get("model")
	return md is Dictionary and String((md as Dictionary).get("state", "")) == "loaded"


## The act Hexy's answer `text` proposes, a chip key of chips_now() or "":
## with the model, the one its reply named in the set it was asked with
## (Qwen.proposed_act); without, the lowest line's act (D30), when one of the
## possible acts serves that line (CardPrompt.line_act).
func proposed_act(text: String) -> String:
	var keys: Array = chips_now().map(func(c): return String(c.key))
	var act: String = ""
	if _model_loaded():
		var q: Variant = ring.get("qwen") if ring != null and is_instance_valid(ring) else null
		if q != null and q.has_method("proposed_act"):
			act = String(q.call("proposed_act", text))
	else:
		act = load(CardPromptScript_PATH).line_act((String(_dict("ask")["key"]) if _dict("ask").get("key") is String else ""), keys)
	return act if keys.has(act) else ""


## The proposed act drawn as a chip on the answer's own bubble (the same
## offers chat_view draws; an offer of that act still live moves here).
func _propose(text: String, drop_id: String) -> void:
	var key: String = proposed_act(text)
	if key == "":
		return
	for c: Dictionary in chips_now():
		if String(c.key) != key:
			continue
		for o: Dictionary in _offers:
			if String(o.key) == key and o.get("gone") != true:
				o["anchor"] = drop_id
				o["proposed"] = true
				return
		_offers.append({"key": key, "anchor": drop_id, "label": String(c.label), "proposed": true})
		return


## The acts possible now handed to the voice each tick: a typed line is asked
## with them, and a reply may name one.
func _hand_acts() -> void:
	var q: Variant = ring.get("qwen") if ring != null and is_instance_valid(ring) else null
	if q != null and q.has_method("set_acts"):
		q.call("set_acts", _chips_of_tick().map(func(c): return String(c.key)))


## (ch1) Hexy is answering a typed line (the tick's chat.answering).
func answering() -> bool:
	return _dict("chat").get("answering") == true


# --- (ch2) the chat as a chatbot: its own full state, bubbles and chips ---------------

## The chat fills the screen under the dials (the rings and the creature do not
## draw); the way back is the faces' own: a pinch in, a key, a jump, the gear.
var chat_open: bool = false
## (ch2) The first minute: on a launch with no journal yet Hexy greets once.
var _greeting: Dictionary = {}
var _first_minute: bool = false
## (ch2) The chips Hexy offered, in order: {key, anchor, act, args, label, gone}.
## An offer stays where it was made; it dims when its act is no longer possible.
var _offers: Array = []
const CHAT_GREETING: String = "Hello, I am Hexy."
const CHAT_ASK_NAME: String = "What should I call you?"
const OFFERS_MAX: int = 24


func open_chat(_now: int) -> void:
	chat_open = true


func close_chat(_now: int) -> void:
	chat_open = false
	if _first_minute:
		# The greeting was said and its one thing answered or dismissed: kept on
		# disk, so a relaunch (even with a cleared journal) does not greet again.
		var f: FileAccess = FileAccess.open(GREETED_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"greeted": true}))
			f.close()
	_first_minute = false


## (ch2) The greeting's mark on disk (a fresh install has none). Tests point it elsewhere.
static var GREETED_PATH: String = "user://chat_greeted.json"


## (ch2) Whether Hexy has greeted on this install.
static func greeted() -> bool:
	return FileAccess.file_exists(GREETED_PATH)


## (ch2) The first launch: no receipt, no feed, no skill on the tick (each one
## held: an absent field is not "none"). Hexy wakes in the chat: one greeting
## that asks one thing (the lowest line's ask, else the person's name).
func _wake(now_ms: int) -> void:
	if not _greeting.is_empty() or greeted():
		return
	var rc: Variant = tick.get("receipts_count")
	var feeds: Variant = tick.get("last_feeds")
	var skills: Variant = tick.get("skills")
	if not (rc is int and int(rc) == 0 and feeds is Array and (feeds as Array).is_empty() and skills is Array and (skills as Array).is_empty()):
		return
	var ask: String = String(_dict("ask").get("text", "")).strip_edges()
	if birth_absent():
		# (b205 A4, owner 2026-12-03) first contact is the mirror: Live opens, Hexy asks a wave;
		# the birth is asked after the first wave (live_ring.gd found)
		go(LIVE_STATE, now_ms)
		turn_until_ms = 0  # the app opens there: no turn to wait out
		set_meta("first_contact", "wave")
		print("hexy proof: first_contact step=wave")
		_greeting = {"id": "hello", "side": "hexy", "text": FIRST_LINE, "sub": [], "chips": []}
		_first_minute = true
		return
	# (gd6, build 740: "The six lines are absent: no line cells are loaded." in the greeting) the
	# lowest line's words are the log's (_say_ask): the greeting asks the birth or the name
	if not birth_absent():
		ask = ""
	_greeting = {"id": "hello", "side": "hexy", "text": CHAT_GREETING + " " + (ask if ask != "" else CHAT_ASK_NAME), "sub": [], "chips": []}
	_first_minute = true  # (ui1) the band stays collapsed: the creature shows


## (ui1) The lowest line's ask (tick.ask.text), said once each time it
## changes: what the old one-line header showed, now Hexy's own bubble, the
## chips of the moment beside it. The greeting already says the first one.
var _asked: String = ""


func _say_ask(now_ms: int) -> void:
	var ask: String = String(_dict("ask").get("text", "")).strip_edges()
	if ask == "" or ask == _asked or Trigger.quiet_on(self):
		return  # (gd4) quiet: the ask waits until Hexy is loud again
	_asked = ask
	# (gd6, build 738: "reward is lowest: practise a skill, or learn a new one" in the chat, no
	# handle) the lowest line is drawn on its dial; (build 744: its "hexy chat log:" line still
	# read as a chat line on the phones) its words are a proof line, never the chat's log road
	print("hexy proof: lowest_line %s" % ask)


## (ch2) Every act a person can call from the chat now, by the same condition
## the face that owns it reads; each {key, act, args, label}. The label is the
## act's own name. Allow all, join and the cards' answers are not here: they
## are the stream's own drops, whose buttons become their bubble's chips.
func chips_now() -> Array:
	var out: Array = []
	# (gd6 Reflect redesign, build 156) Reflect's chips are Reflect's: one line of the cast, and
	# back while one hexagram is open
	if state == 7 and not together_open():
		out.append({"key": "cast", "act": "rf_line", "args": {}, "label": "cast"})
		if has_meta("reflect_focus"):
			out.append({"key": "rf_back", "act": "rf_back", "args": {}, "label": "back"})
		return out
	# The acts together (08's and 05's cells): start, leave, stop.
	for c: Dictionary in Out.together_cells(self):
		match String(c.get("handle", "")):
			"start":
				# (connect refactor) rhythm, song and shot start on Share, never from Connect's chat
				if state != 5:
					var chip_args: Dictionary = {"kind": String(c.act)}
					# (b200, b199 A22: the song chip played solo with the Fold linked) with a Hexy
					# linked, the song chip sends this phone's song to it
					var chip_peer: String = Share.chosen_peer(self) if String(c.act) == Spine.DOOR_SONG else ""
					if chip_peer != "":
						chip_args["args"] = {"peer": chip_peer, "held": true}
					out.append({"key": "act_start:" + String(c.act), "act": "act_start", "args": chip_args, "label": String(c.act)})
			"leave":
				out.append({"key": "act_leave", "act": "act_leave", "args": {}, "label": "leave"})
			"stop":
				out.append({"key": "act_stop", "act": "act_stop", "args": {}, "label": "stop"})
	# A pack missing (08's Words, Finder and Brain cells): its download.
	for p: Array in [["voice", "words"], ["finder", "finder"], ["brain", "brain"]]:
		var c2: Dictionary = Out._pack_cell(self, String(p[0]), String(p[1]))
		if bool(c2.get("start", false)) and String(c2.get("status", "")) != "dashed":
			out.append({"key": "download:" + String(p[0]), "act": "download", "args": {"pack": String(p[0])}, "label": "download " + String(p[1])})
	var learn_st: Variant = tick.get("learn")
	var teach_st: Variant = tick.get("teach")
	var learn_now: String = String((learn_st as Dictionary).get("state", "")) if learn_st is Dictionary else ""
	# (gd1) On 03 and 04 the face's guide line holds these acts as its own chips.
	var guided: bool = state == 3 or state == 4
	if learn_now in ["recording", "paused"] and not guided:
		out.append({"key": "learn_record_finish", "act": "learn_record_finish", "args": {}, "label": "finish"})
	elif learn_st == null and teach_st == null and tick.has("learn") and tick.has("teach") and not guided:
		# A skill can be taught: a granted sense 04 records with (Learn.can_record).
		var senses: Array = []
		for key in ["sound", "body"]:
			if Learn.can_record(self, key):
				senses.append(key)
		if not senses.is_empty():
			out.append({"key": "learn_record_start", "act": "learn_record_start", "args": {"senses": senses}, "label": "learn"})
		# A skill to practise: the newest one the store says is available.
		var best: Dictionary = {}
		for row in _list("skills"):
			if row is Dictionary and (row as Dictionary).get("available") == true and String((row as Dictionary).get("name", "")) != "":
				if best.is_empty() or int((row as Dictionary).get("at_ms", 0)) > int(best.get("at_ms", 0)):
					best = row
		if not best.is_empty():
			out.append({"key": "teach_practice_start:" + String(best.name), "act": "teach_practice_start", "args": {"skill": String(best.name)}, "label": "teach " + String(best.name).to_lower()})
	# (cr2) 07's act: a cast needs a figure now and a live motion reading
	# (tick_time.cast_tapped: the noise is the motion rows of the last second).
	# (bg1) The ring says whether the cast's own rows are there (cast_noise); the
	# body line is stamped every tick from the engine's accelerometer even on a
	# still phone, so on the A22 it showed the chip while the act had no row.
	var noise: Variant = tick.get("cast_noise")
	if tick.get("X") is int and (bool(noise) if noise is bool else _body_live()):
		out.append({"key": "cast", "act": "cast", "args": {}, "label": "cast"})
	# (cr2) 08's close (actions._map_close: what leaving saves), with a tick held
	# and no act together running (whose own "leave" is act_leave).
	if tick.has("time_ms") and not out.any(func(c): return String(c.act) in ["act_leave", "act_stop"]):
		out.append({"key": "map_close", "act": "map_close", "args": {}, "label": "leave"})
	# (ad2) An add-on staged, waiting for the person's yes: its install.
	var share: Variant = tick.get("addon_share")
	if share is Dictionary and (share as Dictionary).get("staged") is Array:
		for w: Variant in (share as Dictionary)["staged"]:
			if w is Dictionary and String((w as Dictionary).get("id", "")) != "":
				var wid: String = String((w as Dictionary)["id"])
				out.append({"key": "addon_install_accept:" + wid, "act": "addon_install_accept", "args": {"id": wid}, "label": "install"})
	# (mc1) The meeting's one chip: a Hexy near asked about, no chat yet.
	var tc: Dictionary = _dict("together_chat")
	if tc.get("asking") == true and tc.get("peer") != null:
		out.append({"key": "together_chat", "act": "together_chat", "args": {}, "label": "together"})
	# A permission refused: only Android's page can give it back.
	for v in _dict("permissions").values():
		if v is String and String(v) == "denied":
			out.append({"key": "open_settings", "act": "open_settings", "args": {}, "label": "open settings"})
			break
	if together_open():
		# (mc1) While a chat together runs: leave, and what both can still do
		# (the acts together started from here).
		out = out.filter(func(c): return String(c.act) in [Spine.ACT_CHAT_LEAVE, Spine.ACT_ACT_START, Spine.ACT_ACT_JOIN])
		if not out.any(func(c): return String(c.act) == "chat_leave"):
			out.append({"key": "chat_leave", "act": "chat_leave", "args": {}, "label": "leave"})
	return out


# --- (mc1) the meeting and the chat together ------------------------------------------

## A chat together runs (tick.together_chat.since_ms held).
func together_open() -> bool:
	return _dict("together_chat").get("since_ms") != null


## The chat together's lines, each n once: the other person's on the left
## with the name the person gave or "a Hexy near" under it; Hexy's (the ask,
## open, leave, ended) as its own bubbles. The person's own lines are already
## on the right (send()).
var _tc_seen: int = 0


func _together_drops(now_ms: int) -> void:
	var lines: Variant = _dict("together_chat").get("lines")
	if not lines is Array:
		return
	_take_together_lines(lines, now_ms)


## (f5) The heard-line signal and the tick share one store and one serial.
## The store invalidates the room for the next frame, even between ticks.
func receive_chat(lines: Array, now_ms: int) -> void:
	_take_together_lines(lines, now_ms)


func _take_together_lines(lines: Array, now_ms: int) -> void:
	for l: Variant in lines:
		if not l is Dictionary or int((l as Dictionary).get("n", 0)) <= _tc_seen:
			continue
		var ld: Dictionary = l
		_tc_seen = int(ld.n)
		match String(ld.get("side", "")):
			"them":
				_append_drop({"kind": "line", "text": String(ld.text), "buttons": [], "them": true,
					"sub": [String(ld.get("who", "a Hexy near"))]}, now_ms)
			"hexy":
				say(String(ld.text), now_ms)


## (cr2) The motion sense read within the last second: the tick's body signal
## (index 2) holds a value stamped (at_ms) no older than CAST_NOISE_MS before
## the tick's time_ms -- the same window cast_tapped reads its motion rows in
## (tick_time.gd NOISE_MS), so the chip shows only when the tap would cast.
const CAST_NOISE_MS: int = 1000


func _body_live() -> bool:
	var sig: Array = _list("human_signals")
	if not (sig.size() > 2 and sig[2] is Dictionary):
		return false
	var b: Dictionary = sig[2]
	var now: Variant = tick.get("time_ms")
	var at: Variant = b.get("at_ms")
	if b.get("value") == null or not (now is int or now is float) or not (at is int or at is float):
		return false
	return int(now) - int(at) <= CAST_NOISE_MS and int(now) >= int(at)


## (ch2) chips_now read once per tick (update() forgets it), not per refresh.
var _chips_tick: Variant = null


func _chips_of_tick() -> Array:
	if _chips_tick == null:
		_chips_tick = chips_now()
	return _chips_tick


## (ch2) The chat as bubbles: {open, typing, bubbles}. Each bubble {id, side
## ("hexy" | "me"), text, sub, chips}; each chip {id, label, live}. No key, no
## stamp, no id is drawn: the words are the said lines, the cards' and the
## acts' own. A new offer anchors on the newest line Hexy said.
func chat_view(now_ms: int = -1) -> Dictionary:
	var bubbles: Array = []
	if not _greeting.is_empty():
		bubbles.append(_greeting.duplicate(true))
	for d: Dictionary in stream_view(now_ms):
		var own: bool = String(d.get("kind", "")) == "me"
		if not own and not bool(d.get("them", false)) and not bool(d.get("reflect", false)) and silent(String(d.get("text", ""))):
			continue  # (cl2) silence over refusal
		var sub: Array = (d.get("sub", []) as Array).duplicate()
		if String(d.get("status", "")) != "":
			sub.append(String(d.status))
		var chips: Array = []
		if not own and not bool(d.get("done", false)):
			for label in d.get("buttons", []):
				chips.append({"id": "drop|%s|%s" % [String(d.id), String(label)], "label": String(label), "live": true})
		chips = chips.filter(func(c): return bool(c.get("live", false)))  # (cl2) a chip that cannot act is hidden, not dimmed
		var bubble: Dictionary = {"id": String(d.id), "side": "me" if own else "hexy", "text": String(d.get("text", "")), "sub": sub, "chips": chips}
		if bool(d.get("them", false)):
			bubble["them"] = true  # (hm1) the other person's line: its own colour, the sender under it
		if bool(d.get("fold", false)) and not bool(d.get("done", false)):
			bubble["fold"] = true  # (ui1) a sideways swipe on it folds the card (drop_folded)
		if d.has("field") and not bool(d.get("done", false)):
			# (ui1) A card that asks for a word: the chat's entry is its field.
			bubble["field"] = true
			bubble["value"] = String(d.get("value", ""))
		bubbles.append(bubble)
	var now: Array = _chips_of_tick()
	var live: Dictionary = {}
	for c: Dictionary in now:
		live[String(c.key)] = c
	var ids: Array = bubbles.map(func(b): return String(b.id))
	ids.append("offer")
	_offers = _offers.filter(func(o): return ids.has(String(o.anchor)))
	for o: Dictionary in _offers:
		# Once dim an offer stays dim; a new one is made when the act comes back.
		if not live.has(String(o.key)):
			o["gone"] = true
	# The newest thing Hexy said (a card's own bubble stands for its card only).
	var newest: String = ""
	for b in bubbles:
		if String(b.side) == "hexy" and not bool(b.get("them", false)) and String(b.text) != MATCH_BIRTH_OFFER and (String(b.id).begins_with("said:") or String(b.id) == "hello"):
			newest = String(b.id)
	for c: Dictionary in now:
		if not _offers.any(func(o): return String(o.key) == String(c.key) and o.get("gone") != true):
			_offers.append({"key": String(c.key), "anchor": newest if newest != "" else "offer", "label": String(c.label)})
	if _offers.size() > OFFERS_MAX:
		_offers = _offers.slice(_offers.size() - OFFERS_MAX)
	if _offers.any(func(o): return String(o.anchor) == "offer"):
		# No bubble by Hexy held the offer: it is Hexy's own bubble, chips only.
		bubbles.append({"id": "offer", "side": "hexy", "text": "", "sub": [], "chips": []})
	# (ui1) While Hexy's own question is open (the greeting, the birth), only
	# its own chips show: the offers of the moment wait.
	var asking: bool = _first_minute or birth_ask.active()
	for o: Dictionary in _offers:
		if asking:
			break
		# (gd5, owner on build 687: rhythm and shot are unrelated to Learn) on 04 the acts
		# together and the cast are not offered: a rule's ask brings its own chips
		if state == 4 and (String(o.key).begins_with(Spine.ACT_ACT_START + ":") or String(o.key) == Spine.ACT_CAST):
			continue
		# (connect refactor, build 114) the acts together are offered on Share, never on Connect
		if state == 5 and String(o.key).begins_with(Spine.ACT_ACT_START + ":"):
			continue
		# (gd6 connect, owner: "move the things that does not fit here") Connect is GRAPHS: only
		# the chips of a link with a Hexy near (the chat together, an act's leave / stop) are offered
		# there; learn, teach, cast, downloads, settings, installs and 08's close wait for their faces.
		# (b205a2, owner via the coordinator: "one guiding line, chips only when they answer it")
		# on every face only the chips that answer a line with a Hexy near are offered; the rest
		# (downloads, learn, teach, leave, settings) wait for their faces' own lines
		if not CONNECT_CHIPS.has(String(o.key)) and not bool(o.get("proposed", false)) and not String(o.key).begins_with("addon_install_accept:"):
			continue  # a chip Hexy's own line proposes answers that line: it stays
		for b: Dictionary in bubbles:
			if String(b.id) == String(o.anchor) and o.get("gone") != true:  # (cl2) a gone offer is hidden, not dimmed
				(b.chips as Array).append({"id": "act|" + String(o.key), "label": String(o.label), "live": true})
	_birth_chip(bubbles)
	_peer_chips(bubbles)
	_together_chips(bubbles)
	# (f5) A gone boot offer must not leave an empty row after new speech.
	# Its old fade stamp made the newest sent or heard line disappear at once.
	bubbles = bubbles.filter(func(b): return String(b.text) != "" or not b.sub.is_empty() or not b.chips.is_empty())
	# (gd6) the birth is asked on opening (01 / 05) and stays pending: it holds the guide back
	# there only; on 02, 03, 04 and 06 the face's guide line is still Hexy's last bubble.
	if not _first_minute and (not birth_ask.active() or not (state == 1 or state == 5)):
		_guide_bubble(bubbles)
	# (gd3) Hexy's open question "Wave? → start rhythm" is the newest line: the floating
	# room keeps it whole with its [yes] [no] (an older line or the guide gives way).
	if state != 6:
		# (connect refactor, build 114) "<hexy> is near, start our rhythm?": an act's ask waits for Share
		# (2026-12-07, owner: it popped up on Teach) on every face but Share; held, shown on arrival
		bubbles = bubbles.filter(func(b): return not Trigger.act_line(self, String(b.id)))
	var open_asks: Array = bubbles.filter(func(b): return Trigger.owns(self, String(b.id)) and not (b.chips as Array).is_empty())
	if not open_asks.is_empty():
		bubbles = bubbles.filter(func(b): return not open_asks.has(b)) + open_asks
	if (state == 3 or state == 4) and Sense.is_open(self):
		# (gd5, A22: the open card touched the chat's lines) while the sense card is open the
		# room keeps only what belongs to it: the guide line, the naming card, a rule's ask.
		# The other lines and their chips (permission, downloads) come back when it closes.
		var kept: Array = []
		for b: Dictionary in bubbles:
			var bid: String = String(b.id)
			if bid.begins_with("guide:") or bid.begins_with("card:4:name") or Trigger.owns(self, bid):
				kept.append(b)
		bubbles = kept
	var learn_card: Dictionary = card_view() if state == 4 else {}
	var learn_field_active: bool = state == 4 and bool(learn_card.get("visible", false)) \
		and String(learn_card.get("kind", "")) == "name" and bool(learn_card.get("field", false))
	return {"open": chat_open, "typing": answering(), "bubbles": bubbles,
		"asking_birth": birth_ask.active(), "learn_field_active": learn_field_active}


## (gd6 connect) The chips Connect offers (chat_view): the links with a Hexy near only.
const CONNECT_CHIPS: PackedStringArray = [Spine.ACT_TOGETHER_CHAT, Spine.ACT_ACT_LEAVE, Spine.ACT_ACT_STOP, Spine.ACT_CHAT_LEAVE]


## (gd2) The sense card open on the face shown ({} none): sense.gd view, drawn by ui/sense_card.gd.
func sense_card_view() -> Dictionary:
	if bool(Sense.card(self).get("hidden", false)):
		return {}  # (build 151) a slot's card stays folded under its focus until its card handle
	return Sense.view(self)


## (gd1) THE FACE'S GUIDE LINE on 03 Teach and 04 Learn (teach.gd / learn.gd
## guide): {face, phase, text, chips}, {} on the other faces. `n` the face (the
## state now by default).
const GUIDE_CHIP: String = "guide"


func guide_view(n: int = -1) -> Dictionary:
	var k: int = state if n < 0 else n
	var g: Dictionary = _face_guide(k)
	# (b205c) another phone asks: yes / no in the chat on every face; a flow running with its own
	# chips on Live, Teach or Learn (a recording, a practice) keeps its line (the gold dot still asks)
	var ask: Dictionary = _sr().ask(self) if n < 0 or n == state else {}
	if not ask.is_empty() and not (k >= 2 and k <= 4 and not (g.get("chips", []) as Array).is_empty()):
		return ask
	return g


func _face_guide(k: int) -> Dictionary:
	if k == 1 or k == 5 or k == 7:
		# (b205c; 01 is Connect's radar) the birth asked in the chat keeps the last line until it is answered or let go
		return _sr().guide(self) if k == state and not birth_ask.active() else {}
	if k == 2:
		var gl: Dictionary = GestureLive.guide(self)
		return gl if not gl.is_empty() else _ring().guide(self)
	if k == 3 or k == 4:
		var pg: Dictionary = _pr().guide(self)
		if not pg.is_empty():
			return pg
	if k == 3:
		return Teach.guide(self)
	if k == 4:
		return Learn.guide(self)
	if k == 6:
		return Share.guide(self)
	return {}


## The guide as Hexy's last bubble, under every other line, its chips live. While
## the face's own card (04 name, 03 step) is open the card's bubble is the guide
## (_card_drop) and no second line is added. The id follows the phase and the line
## before it: a new line gets its full fade time, the words of one phase (the
## seconds ticking) are one bubble.
func _guide_bubble(bubbles: Array) -> void:
	var g: Dictionary = guide_view()
	if g.is_empty() or String(g.get("text", "")) == "":
		return
	var c: Dictionary = card_view()
	if bool(c.get("visible", false)) and String(c.get("kind", "")) == ("name" if state == 4 else "step"):
		return
	var before: String = String((bubbles[-1] as Dictionary).get("id", "")) if not bubbles.is_empty() else ""
	var chips: Array = []
	for chip: Dictionary in g.get("chips", []):
		chips.append({"id": "%s|%s" % [GUIDE_CHIP, String(chip.label)], "label": String(chip.label), "live": true})
	bubbles.append({"id": "guide:%d:%s:%s" % [state, String(g.phase), before], "side": "hexy", "text": String(g.text),
		"sub": [], "chips": chips, "guide": "%s line %s" % [String(g.face), String(g.phase)]})


## A guide chip touched: the guide read NOW (never a stale copy) and the chip's
## taps run in order through face_tap, the roads the centre and the cells take.
func guide_pressed(label: String, now_ms: int) -> Dictionary:
	var g: Dictionary = guide_view()
	for chip: Dictionary in g.get("chips", []):
		if String(chip.label) != label:
			continue
		print("hexy proof: guide %s %s %s" % [String(g.face), String(g.phase), label])
		var r: Dictionary = {}
		for t: Dictionary in chip.taps:
			r = face_tap(t, now_ms)
		return r
	say("%s: not now" % label, now_ms)
	return {}


## (ch2) A chip touched: a card's answer goes the card's way (drop_pressed);
## an offer calls its act through act() (actions.gd), never a second road. A
## dim chip does nothing. In the first minute, Allow all answered lets the
## creature explore: the chat gives the screen back.
func chip_pressed(id: String, now_ms: int) -> Dictionary:
	print("hexy proof: chip_pressed id=%s" % id)
	var parts: PackedStringArray = id.split("|")
	if parts.size() == 2 and parts[0] == GUIDE_CHIP:
		return guide_pressed(parts[1], now_ms)
	if parts.size() == 3 and parts[0] == "drop":
		var permission: bool = parts[1].contains(":permission:")
		var r: Dictionary = drop_pressed(parts[1], parts[2], now_ms)
		if permission and _first_minute:
			close_chat(now_ms)
		return r
	if id == BIRTH_ASK_CHIP and _match_birth_offer:
		_match_birth_offer = false
		if birth_absent():
			act(Spine.ACT_CHAT_LEAVE, {})
			say(birth_ask.start(), now_ms)
			open_chat(now_ms)
		return {}
	if parts.size() == 2 and parts[0] == TOGETHER_CHIP:
		print("hexy proof: connect_together_chip kind=%s" % parts[1])
		Connect.start_together(self, parts[1], now_ms)
		return {}
	if parts.size() == 2 and parts[0] == PEER_CHIP:
		print("hexy proof: connect_peer_chip act=%s" % parts[1])
		Connect.tap(self, {"do": "peer_act", "act": parts[1]}, {}, now_ms)
		return {}
	if id == BIRTH_LATER_CHIP:
		if birth_ask.active():
			birth_answer(BirthAsk.LATER_LABEL, now_ms)
		return {}
	if id == BIRTH_YES_CHIP or id == BIRTH_NO_CHIP:
		if birth_ask.offered() != "":
			birth_answer(BirthAsk.YES_LABEL if id == BIRTH_YES_CHIP else BirthAsk.NO_LABEL, now_ms)
		return {}
	if parts.size() == 2 and parts[0] == "act":
		for o: Dictionary in _offers:
			if String(o.key) != parts[1]:
				continue
			# (b203, b203 A22: the rhythm chip under "song · 8 s" did nothing) the offer was marked
			# gone while its act is offered again now: the act offered now is what the chip does
			if true:
				for c: Dictionary in chips_now():
					if String(c.key) == parts[1]:
						if String(c.act).begins_with("rf_"):
							face_tap({"do": String(c.act)}, now_ms)
							return {}
						_do(String(c.act), c.args, "", now_ms)
						return {}
				o["gone"] = true
			# (bg1) A chip tapped after its act went away (a dim chip) answers in
			# one line, never nothing: the cast says why it cannot cast now.
			if parts[1] == "cast":
				_do("cast", {}, "", now_ms)
			else:
				say("%s: not now" % String(o.get("label", parts[1])), now_ms, false, true)
			return {}
		# (b203, b202 A22: the rhythm/song/shot chips under the song's result line did nothing)
		# a chip whose offer was dropped from the list still acts while its act is offered now;
		# otherwise it says so, never nothing
		for c: Dictionary in chips_now():
			if String(c.key) == parts[1]:
				_do(String(c.act), c.args, "", now_ms)
				return {}
		say("%s: not now" % parts[1].get_slice(":", parts[1].get_slice_count(":") - 1), now_ms, false, true)
		return {}
	return {}


# --- (bd1) the birth, asked once in the chat ------------------------------------------

## The ask's state machine (scripts/integration/birth_ask.gd).
var birth_ask = BirthAsk.new()
const BIRTH_ASK_CHIP: String = "birth|ask"
var _match_birth_offer: bool = false
var _match_birth_until_ms: int = 0
## A match tapped before birth resumes only after that birth is kept.
var _match_birth_peer: String = ""
const MATCH_BIRTH_OFFER: String = "Your birth is missing for this match. Shall I ask for it?"
const BIRTH_LATER_CHIP: String = "birth|later"
const BIRTH_KEPT: String = "Kept on this phone: %s, %s, UTC%s%s."
const BIRTH_KEPT_CITY: String = "Kept on this phone: %s, %s, %s, UTC%s."
const BIRTH_YES_CHIP: String = "birth|yes"
const BIRTH_NO_CHIP: String = "birth|no"


## Both phones say the two distances from the completed match once.
func match_result(result: Dictionary, now_ms: int) -> void:
	var who: String = Connect.said_name(Connect.peer_row(self, String(result.peer)), String(result.peer), self)
	say("Match with %s: Sun distance %d of 6, line distance %d of 5." % [who,
		int(result.sun_figure_distance), int(result.sun_line_distance)], now_ms)


## A match needs this phone's birth. Offer the existing chat ask with one chip.
func offer_match_birth(now_ms: int) -> void:
	if birth_ask.active():
		# (gd6) the ask is open: it keeps its step (the answers given stay); only the proof
		print("hexy proof: connect_birth_ask why=offer_while_open step=%s" % birth_ask.step)
		return
	_match_birth_offer = true
	_match_birth_until_ms = now_ms + Connect.MatchWish.LAPSE_MS
	say(MATCH_BIRTH_OFFER, now_ms)


## The tick says the birth is absent (its key held, its value null).
func birth_absent() -> bool:
	return tick.has("birth") and tick.get("birth") == null


## One answer typed while the birth is asked: the person's bubble, then the
## next question, the same one again with one line, or birth_set called once
## with the whole. "here" is the engine's zone through the one clock.
func birth_answer(text: String, now_ms: int) -> void:
	_tapped()
	_append_drop({"kind": "me", "text": text, "buttons": []}, now_ms)
	pass  # (ui1) the band stays as the person left it
	# (gd6, owner 2026-11-17) one line holds it all: "1985-03-14 07:30 Lisbon", "14/03/1985 7:30 Sao Paulo"
	var said: String = text
	var parts: PackedStringArray = text.strip_edges().split(" ", false)
	if birth_ask.step == "date" and parts.size() >= 3 and parts[1].contains(":"):
		var r0: Dictionary = birth_ask.take(parts[0], OS.get_locale(), Clock.the().zone_minutes(), Clock.the().local_date())
		if birth_ask.step == "hour" and (r0["args"] as Dictionary).is_empty():
			birth_ask.take(parts[1], OS.get_locale(), Clock.the().zone_minutes(), Clock.the().local_date())
			said = " ".join(parts.slice(2))
		else:
			print("hexy proof: connect_birth_reject why=date_unread text=%s" % parts[0])
	var r: Dictionary = birth_ask.take(said, OS.get_locale(), Clock.the().zone_minutes(), Clock.the().local_date())
	if (r["args"] as Dictionary).is_empty():
		print("hexy proof: connect_birth_reject why=step_%s" % birth_ask.step)
	if not birth_ask.active() and (r["args"] as Dictionary).is_empty():
		_match_birth_peer = ""
	var args: Dictionary = r["args"]
	if args.is_empty():
		if String(r["say"]) != "":
			say(String(r["say"]), now_ms)
		return
	args["by"] = "chat"  # (gd6 build 172) the person's own typed answer: the one road a birth is kept by
	var done: Dictionary = act("birth_set", args)
	print("hexy proof: %s" % ("connect_birth_saved date=%s" % String(args.get("date", "")) if bool(done["ok"]) else "connect_birth_reject why=%s" % String(done.get("reason", "")).replace(" ", "_")))
	if bool(done["ok"]):
		_match_birth_offer = false
		set_meta("birth_kept_ms", now_ms)  # (b205 A4) Hexy's six lines take the birth hexagram now
		if String(r["how"]) == "city":
			say(BIRTH_KEPT_CITY % [String(args.date), String(args.hour), String(args.city),
				BirthAsk.BirthPlace.offset_text(int(done["offset_s"]))], now_ms)
		else:
			say(BIRTH_KEPT % [String(args.date), String(args.hour), BirthAsk.Entry.offset_text(int(args.place)),
				" (this phone's zone now)" if String(r["how"]) == "here" else ""], now_ms)
		if _match_birth_peer != "":
			var peer_id: String = _match_birth_peer
			_match_birth_peer = ""
			_do(Spine.ACT_MATCH_TAP, {"peer": peer_id}, Connect.MATCH_ASKED, now_ms)
	else:
		say(birth_ask.refused(String(done["reason"])), now_ms)


## (gd6, owner 2026-11-17) A neighbour touched on the radar: Hexy's line about it carries one chip
## per act (chat, match, leave), one tap each; one the app cannot do now says why when tapped.
const PEER_CHIP: String = "peer"


const TOGETHER_CHIP: String = "together"


## The "Do what together?" line's chips: one per act together, the suggested one first.
func _together_chips(bubbles: Array) -> void:
	var said: String = String(get_meta("connect_together_line", ""))
	if said == "":
		return
	for k in range(bubbles.size() - 1, -1, -1):
		var b: Dictionary = bubbles[k]
		if String(b.side) == "hexy" and String(b.get("text", "")) == said:
			for row: Dictionary in Connect.together_choices(self):
				(b.chips as Array).append({"id": "%s|%s" % [TOGETHER_CHIP, String(row.id)], "label": String(row.label), "live": true})
			return


func _peer_chips(bubbles: Array) -> void:
	var sel: String = Connect.selected(self)
	var said: String = String(get_meta("connect_peer_line", ""))
	var why: String = "no_sel" if sel == "" else ("no_line" if said == "" else "")
	var p: Dictionary = Connect.peer_row(self, sel) if why == "" else {}
	if why == "" and p.is_empty():
		why = "peer_gone"
	if why != "":
		_peer_chips_proof("none why=" + why)
		return
	for k in range(bubbles.size() - 1, -1, -1):
		var b: Dictionary = bubbles[k]
		if String(b.side) != "hexy" or String(b.get("text", "")) != said:
			continue
		# (mock v7; Fold 63ce972: the chips on this line were never seen, the chat shows its last
		# line) the ring holds the remote acts and "hi"; match and together ride on Hexy's guide
		# line (social_ring.guide), the chat's last. Only while no guide line shows (the birth
		# asked holds it back) they stay on this line.
		if not (guide_view().get("chips", []) as Array).is_empty():
			_peer_chips_proof("guide peer=" + sel.left(8))
			return
		for c: Dictionary in Connect.acts_of(self, p):
			if String(c["act"]) in [Spine.DOOR_MATCH, "together"]:
				(b.chips as Array).append({"id": "%s|%s" % [PEER_CHIP, String(c["act"])], "label": String(c["act"]), "live": true})
		_peer_chips_proof("shown peer=" + sel.left(8))
		return
	_peer_chips_proof("none why=line_not_in_chat")


## One proof line each time the peer chips' outcome changes (where it stops, on the phone log).
func _peer_chips_proof(what: String) -> void:
	if String(get_meta("peer_chips_said", "")) != what:
		set_meta("peer_chips_said", what)
		print("hexy proof: connect_peer_chips_view " + what)


## The "later" chip on the newest line Hexy said (not a card) while the birth is asked;
## beside a city offered, the "yes" and "no" chips.
func _birth_chip(bubbles: Array) -> void:
	if _match_birth_offer and birth_absent():
		for k in range(bubbles.size() - 1, -1, -1):
			var b: Dictionary = bubbles[k]
			if String(b.side) == "hexy" and String(b.get("text", "")) == MATCH_BIRTH_OFFER:
				b["chips"] = [{"id": BIRTH_ASK_CHIP, "label": "ask birth", "live": true}]
				return
	if not birth_ask.active():
		return
	for k in range(bubbles.size() - 1, -1, -1):
		var b: Dictionary = bubbles[k]
		# (b186) the answer chips ride the question: Hexy's newest line that ASKS (a "?"), not any
		# later line (a refused Save's reason carried "later" and kept the name card out of the room)
		if String(b.side) == "hexy" and not bool(b.get("them", false)) and (String(b.id) == "hello" or String(b.id).begins_with("said:")) 				and String(b.get("text", "")).contains("?"):
			if birth_ask.offered() != "":
				(b.chips as Array).append({"id": BIRTH_YES_CHIP, "label": BirthAsk.YES_LABEL, "live": true})
				(b.chips as Array).append({"id": BIRTH_NO_CHIP, "label": BirthAsk.NO_LABEL, "live": true})
			(b.chips as Array).append({"id": BIRTH_LATER_CHIP, "label": BirthAsk.LATER_LABEL, "live": true})
			return


# --- actions: the seam to the backend ----------------------------------------------------

## Forwards to ring.act(id, args) when the ring has it; else not built. The
## reason is what the chat line says when ok is false.
func act(id: String, args: Dictionary = {}) -> Dictionary:
	# (b189, b188 A22: the chat stayed raised after leaving a friend chat) leaving lowers it at once
	if id == Spine.ACT_CHAT_LEAVE and chat_open:
		close_chat(_now_ms)
	if ring != null and is_instance_valid(ring) and ring.has_method("act"):
		var r: Variant = ring.call("act", id, args)
		if r is Dictionary:
			# ok / reason normalised; the backend's other fields (a saved
			# skill's row, ...) pass through.
			var d: Dictionary = (r as Dictionary).duplicate()
			d["ok"] = d.get("ok") == true
			d["reason"] = String(d.get("reason", "")) if d.get("reason") != null else ""
			return d
		return {"ok": false, "reason": "no answer: " + id}
	return {"ok": false, "reason": "not built: " + id}


## Runs an action from a tap: says `ok_line` (if any) on success, the reason
## otherwise. Returns ok.
func _do(id: String, args: Dictionary, ok_line: String, now_ms: int) -> bool:
	if id == "act_join":
		_fold_offer_on_join(String(args.get("by", "")))
	var r: Dictionary = act(id, args)
	if bool(r["ok"]):
		if ok_line != "":
			say(ok_line, now_ms)
		return true
	# (b203, b202 A22: the chips under the song's result did nothing) a together act's refusal
	# from a chip is said, not silenced: the person tapped and must hear why
	say(String(r["reason"]) if String(r["reason"]) != "" else "not built: " + id, now_ms, false, id == "act_start")
	return false


## Said lines retain their order; only the current face's card is actionable.
func _append_drop(candidate: Dictionary, now_ms: int) -> void:
	var live: Array = _said.filter(func(d): return d.has("key")).map(func(d): return d.key)
	var d: Dictionary = Stream.pick_drop([candidate], live, _last_self_drop, now_ms)
	if d.is_empty() or String(d.get("text", "")).strip_edges() == "":
		return
	_drop_serial += 1
	d["id"] = "said:%d" % _drop_serial
	d["face"] = state  # (cl2) the face it was said on: Connect leaves Reflect's readings out
	d["text"] = Stream.clip(String(d.text))
	_said.append(d)
	_said = Stream.keep_last(_said)
	# (lv1) every line printed in the chat reaches the log road too (the gate reads "hexy chat log:";
	# it counted 0 of 0 lines while Hexy's voice lines were on screen). The person's own lines stay out.
	if String(d.get("kind", "")) != "me":
		print("hexy chat log: ", d.text)
	if d.get("self", false) and Stream.SELF_DROP_KINDS.has(String(d.kind)):
		_last_self_drop = now_ms
	chat_changed.emit()


func _card_drop(c: Dictionary, owner: int) -> Dictionary:
	var buttons: Array = []
	for key in ["accept", "dismiss"]:
		if String(c.get(key, "")) != "":
			buttons.append(String(c[key]))
	var id: String = _card_identity(c, owner)
	var d: Dictionary = {"id": id, "key": id,
		"kind": c.kind, "text": Stream.clip(_no_raw(String(c.get("text", "")))), "sub": [],
		"buttons": buttons, "fold": true}
	if c.kind == "permission" and d.text == "":
		d.text = "Let Hexy sense"
	if String(c.get("sub", "")) != "":
		d.sub.append(String(c.sub))
	if bool(c.get("field", false)):
		d["field"] = card_field
		d["value"] = card_field
	if String(c.get("why", "")) != "" and String(c.kind) == "name":
		d["status"] = String(c.why)
	# (gd1) 04's name card and 03's step card are the face's guide line while open:
	# the line's words, the card's own Save / Discard or Done / Skip as its chips.
	if (owner == 4 and String(c.kind) == "name") or (owner == 3 and String(c.kind) == "step"):
		var g: Dictionary = guide_view(owner)
		if not g.is_empty():
			d.text = Stream.clip(String(g.text))
			d["guide"] = "%s line %s" % [String(g.face), String(g.phase)]
	return d


func stream_view(now_ms: int = -1) -> Array:
	var drops: Array = _said.duplicate(true)
	# (cl2, owner) words on Connect are only the chat's: no Reflect reading ("Figure 0 becomes
	# figure 8. 1 lines change.") said on 07 follows the person to Connect.
	if state == 1 or state == 5:
		drops = drops.filter(func(d): return int(d.get("face", 0)) != 7 or bool(d.get("them", false)) or String(d.get("kind", "")) == "me")
	var candidates: Array = []
	var c: Dictionary = card_view()
	if bool(c.get("visible", false)):
		candidates.append(_card_drop(c, state))
	var picked_drop: Dictionary = Stream.pick_drop(candidates, [], _last_self_drop, _now_ms if now_ms < 0 else now_ms)
	if not picked_drop.is_empty():
		drops.append(picked_drop)
	# (ws) An ally's act on offer: one drop, one accept (join), folded for this act.
	var offer: Dictionary = _together_offer()
	# (2026-12-07, owner) a shot is answered by its yes / no ask (the guide line), never a join drop
	if not offer.is_empty() and String(offer.get("kind", "")) != Spine.DOOR_SHOT:
		drops.append({"id": "together:" + String(offer.act), "key": "together:" + String(offer.act), "kind": "together",
			"text": Stream.clip(plain("%s · %s" % [String(offer.kind), Connect._name_of(self, String(offer.by))])), "sub": [],
			"buttons": [TOGETHER_JOIN], "fold": true})
	# Allow all belongs to the whole screen until it is answered or folded.
	if allow_due() and (state != 1 or String(c.get("kind", "")) != "permission"):
		drops.append(_card_drop(Hexy.card(self), 1))
	for drop: Dictionary in drops:
		if String(drop.get("id", "")).begins_with("card:"):
			if ring != null and ring.has_method("card_offered"):
				ring.call("card_offered", String(drop.id))
	return Stream.stream_order(Stream.keep_last(drops))


func _drop_owner(id: Variant) -> int:
	for d in stream_view():
		if d.id == id and String(id).begins_with("card:"):
			return int(String(id).split(":")[1])
	return 0


## (ws) The standing offer of an ally's act, {} when none or folded for this act.
const TOGETHER_JOIN: String = "join"
var _together_folded: Dictionary = {}


func _together_offer() -> Dictionary:
	var o: Variant = Connect.together(self).get("offer")
	if not (o is Dictionary) or _together_folded.has(String((o as Dictionary).get("act", ""))):
		return {}
	return o


## An act joined from 08's cell folds the chat's offer drop as a join from the chat does.
func _fold_offer_on_join(by: String) -> void:
	var o: Dictionary = _together_offer()
	if not o.is_empty() and String(o.get("by", "")) == by:
		_together_folded[String(o.get("act", ""))] = true


func drop_pressed(id: Variant, label: String, now_ms: int) -> Dictionary:
	var game: Object = get_meta("hexy_game") if has_meta("hexy_game") else null
	if game != null and is_instance_valid(game) and bool(game.call("owns", String(id))):
		return game.call("chip", String(id), label)
	if Trigger.owns(self, String(id)):
		return Trigger.answer(self, String(id), label, now_ms)  # (gd3) "Wave? → start rhythm" [yes] [no]
	if String(id).begins_with("together:"):
		var offer: Dictionary = _together_offer()
		if offer.is_empty() or "together:" + String(offer.act) != String(id) or label != TOGETHER_JOIN:
			return {}
		_do("act_join", {"by": String(offer.by)}, "", now_ms)
		return {}
	var owner: int = _drop_owner(id)
	if owner == 0:
		return {}
	var shown: int = state
	_borrowed = shown
	state = owner
	var c: Dictionary = card_view()
	var result: Dictionary = {}
	if label == String(c.get("accept", "")):
		if ring != null and ring.has_method("card_answered"):
			ring.call("card_answered", String(id))
		result = card_accept(now_ms)
	elif label == String(c.get("dismiss", "")) and label != "":
		card_dismiss(now_ms)
	state = shown
	_borrowed = -1
	return result


func drop_folded(id: Variant, now_ms: int) -> void:
	if String(id).begins_with("together:"):
		_together_folded[String(id).trim_prefix("together:")] = true
		return
	var owner: int = _drop_owner(id)
	if owner == 0:
		return
	var shown: int = state
	_borrowed = shown
	state = owner
	card_swipe(SWIPE_PX, now_ms)
	state = shown
	_borrowed = -1


func drop_field(id: Variant, text: String) -> void:
	if _drop_owner(id) == 4 and bool(Learn.card(self).get("field", false)):
		card_field = text


# --- the card (extras.ts drawComponent / raise / accept / dismiss) ----------------------

## The state's component. Shown only with a model and a card the ring raised
## (Cards.word is not built: no card today); folded per state. An override
## (keep / ask) takes its place until answered. Hidden = the row stays
## reserved (interface.css .chat-component[hidden] visibility hidden).
## Fold memory belongs to a particular kind and subject, not the whole face.
func _card_identity(c: Dictionary, owner: int) -> String:
	var kind: String = String(c.get("kind", ""))
	var subject: Variant = c.get("subject", tick.get("card"))
	match kind:
		"permission": subject = "allow_all"
		"step":
			if not _dict("teach").is_empty():
				subject = [_dict("teach").get("skill"), _dict("teach").get("step")]
		"name":
			if owner == 4 and not _dict("learn").is_empty(): subject = _dict("learn")
		"person":
			if peer != "": subject = peer
		"offer": subject = [_record_name(picked), _peer_id(to_peer)]
		"keep": subject = c.get("event", override.get("args", {}))
		"why":
			if not _dict("cast").is_empty(): subject = c.get("subject", _dict("cast"))
	if owner == state and not override.is_empty():
		subject = override
	return "card:%d:%s:%s" % [owner, kind, JSON.stringify(subject)]

func card_view() -> Dictionary:
	var had_fold: bool = folded.has(state)
	var was_folded: bool = bool(folded.get(state, false))
	var old_id: String = _card_ids.get(state, "")
	if old_id != "":
		_card_folds[old_id] = was_folded
	folded.erase(state)
	var c: Dictionary = _card_view()
	var id: String = _card_identity(c, state)
	var is_folded: bool = was_folded if old_id == "" or old_id == id else bool(_card_folds.get(id, false))
	if is_folded or (had_fold and (old_id == "" or old_id == id)):
		folded[state] = is_folded
	_card_ids[state] = id
	if is_folded and c.get("kind") != "permission":
		c["visible"] = false
	return c

func _card_view() -> Dictionary:
	var c: Dictionary = STATES[state - 1]["card"]
	if override.is_empty():
		# The face's own card (01's Allow all, 04's name, 06's keep): the three are
		# state-exclusive and all need an empty override.
		var own: Dictionary = MODELS[state].card(self)
		if not own.is_empty():
			return own
	if not override.is_empty():
		return {"visible": true, "kind": String(override.get("kind", "choice")), "text": String(override["text"]), "accept": String(override["accept"]),
			"dismiss": String(override["dismiss"]), "field": false}
	var card: Variant = tick.get("card")
	var visible: bool = has_voice() and card != null and not folded.get(state, false)
	var text: String = ""
	if card is Dictionary:
		text = String((card as Dictionary).get("text", ""))
	elif card != null:
		text = String(card)
	return {"visible": visible, "kind": String(c["kind"]), "text": text, "accept": String(c["accept"]),
		"dismiss": String(c["dismiss"]), "field": String(c["kind"]) == "name", "why": GAPS["card"]}


## (B3) 01's Allow all is due: a permission is not granted with no Allow all
## tap on record, and the card was not folded this launch.
func allow_due() -> bool:
	return (allow_offered or bool(_dict("allow_all").get("due", false))) and not allow_folded


## AC-I17: a swipe of SWIPE_PX or more folds the card. Allow all folds for this
## launch and says so; another card folds as its dismiss would.
func card_swipe(dx: float, now_ms: int) -> bool:
	_tapped()
	if absf(dx) < SWIPE_PX:
		return false
	var c: Dictionary = card_view()
	if not bool(c["visible"]):
		return false
	if String(c["kind"]) == "permission":
		allow_folded = true
		allow_offered = false
		say(ALLOW_FOLDED, now_ms)
		return true
	var field: String = card_field
	_fold()
	if bool(c.get("field", false)):
		card_field = field
	return true


## extras raise(): without a model the line says no voice; else the card
## unfolds.
func raise_card(now_ms: int, p_peer: String = "", tapped: bool = true) -> void:
	if tapped:
		_tapped()
	if not has_voice():
		say(NO_VOICE_TEXT, now_ms)
		return
	if p_peer != "":
		peer = p_peer
	folded.erase(state)
	if tick.get("card") == null:
		log_line("no card — " + GAPS["card"])  # (bg2) a gap of the build: the log road


func _fold() -> void:
	folded[state] = true
	card_field = ""


## extras accept(): the component's action through act().
func card_accept(now_ms: int) -> Dictionary:
	_tapped()
	if not override.is_empty():
		var o: Dictionary = override
		override = {}
		if o.has("yes_act"):
			_do_reason(String(o["yes_act"]), o.get("args", {}), now_ms)
		else:
			say(String(o.get("yes_line", "")), now_ms)
		return {}
	var c: Dictionary = card_view()
	if not bool(c["visible"]):
		return {}
	var ok: bool = true
	if String(c["kind"]) == "name" and state == 4:
		return learn_record_save(now_ms)
	match String(c["kind"]):
		"permission":
			var r: Dictionary = _do_reason("allow_all", {}, now_ms)
			if bool(r["ok"]):
				allow_offered = false
				# The tap asked: the card goes now, before the ring's next tick agrees.
				var t: Dictionary = tick.duplicate()
				var a: Dictionary = _dict("allow_all").duplicate()
				a["due"] = false
				t["allow_all"] = a
				tick = t
			return {}
		"hold":
			say("not built: the hold (step B4)", now_ms)
			return {}
		"name":
			if card_field.strip_edges() == "":
				return {"focus_field": true}
			ok = _do("learn_record_save", {"name": card_field.strip_edges()}, "saved " + card_field.strip_edges(), now_ms)
		"choice":
			say("kept", now_ms)
		_:
			var face: int = face_of_card(String(c["kind"]))
			if face > 0:
				ok = MODELS[face].accept(self, c, now_ms)
	if ok:
		_fold()
	return {}


## extras dismiss().
func card_dismiss(now_ms: int) -> void:
	_tapped()
	if not override.is_empty():
		var o: Dictionary = override
		override = {}
		if o.has("no_act"):
			_do_reason(String(o["no_act"]), o.get("args", {}), now_ms)
		else:
			say(String(o.get("no_line", "")), now_ms)
		return
	var c: Dictionary = card_view()
	if not bool(c["visible"]):
		return
	var ok: bool = true
	if String(c["kind"]) == "name" and state == 4:
		if Sense.naming(self):
			Sense.name_done(self, "")  # (gd5) Keep: the name stays as it was
			return
		if saving != "":
			return
		if bool(_do_reason("learn_record_discard", {}, now_ms)["ok"]):
			_draft_closed()
		card_field = ""
		learn_why = ""
		return
	match String(c["kind"]):
		"permission":
			return  # no Not now: a swipe folds it (card_swipe)
		"name":
			ok = _do("learn_record_discard", {}, "discarded", now_ms)
		"choice":
			ok = _do("setting_set", {"key": "reset", "value": true}, "reset", now_ms)
		_:
			var face: int = face_of_card(String(c["kind"]))
			if face > 0:
				ok = MODELS[face].dismiss(self, c, now_ms)
	if ok:
		_fold()


## The face file that answers a card kind's accept / dismiss (1..8; 0 = the
## shell's own kinds: permission, name, choice, hold ...).
static func face_of_card(kind: String) -> int:
	for k in range(1, 9):
		if (MODELS[k].CARDS as PackedStringArray).has(kind):
			return k
	return 0


## 04 Save (the name card's accept, or Enter in its field): the name goes to
## the backend as typed. Saved -> the draft closes here at once (the skill
## joins 03 / 06's lists without waiting for the next tick) and the line
## says the backend's "saved ..."; refused -> the backend's reason stays on
## the line until the next tap and on the card while the draft is open.
## Returns {focus_field} when the name is what is missing.
## The brain's encode behind learn_record_save takes long on a phone without the
## native brain (~28 s for a 13 s recording on the A22, GDScript fallback),
## so with defer_save (the screen sets it) a Save says "saving ..." at once
## (line + card) and runs the backend on a worker thread; poll_save() (each
## frame, from the screen) applies its answer. Meanwhile the ring does not
## tick (hexy_view.step asks saving_now()) and a second Save / Discard is
## ignored.
func learn_record_save(now_ms: int) -> Dictionary:
	_tapped()
	if Sense.naming(self):
		# (gd5) the rule card's WHEN name, typed in the chat's field: kept, nothing saved yet
		Sense.name_done(self, card_field)
		Sense.step(self, now_ms)
		return {}
	if saving != "":
		return {}
	var name: String = card_field.strip_edges()
	if defer_save and name != "":
		saving = name
		say(SAVING % name, now_ms, true)
		_save_result = {}
		_save_task = WorkerThreadPool.add_task(func(): _save_result = act("learn_record_save", {"name": name}), false, "hexy learn_record_save")
		return {"run_save": true}
	return _save_done(act("learn_record_save", {"name": name}), name, now_ms)


## A threaded Save still running.
func saving_now() -> bool:
	return saving != ""


## Leaving: a Save still on its worker is waited for (its answer dropped).
func finish_save() -> void:
	if _save_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1
		saving = ""


## Each frame while saving: when the worker is done, its answer lands (true).
func poll_save(now_ms: int) -> bool:
	if _save_task < 0 or not WorkerThreadPool.is_task_completed(_save_task):
		return false
	WorkerThreadPool.wait_for_task_completion(_save_task)
	_save_task = -1
	var name: String = saving
	saving = ""
	var r: Dictionary = _save_result if not _save_result.is_empty() else {"ok": false, "reason": "no answer: learn_record_save"}
	_save_result = {}
	_save_done(r, name, now_ms)
	return true


## The backend's answer to a Save, ok or refused (see learn_record_save). Either
## stays on the line until the next tap.
func _save_done(r: Dictionary, name: String, now_ms: int) -> Dictionary:
	var reason: String = String(r["reason"])
	if bool(r["ok"]):
		card_field = ""
		learn_why = ""
		_draft_closed(r.get("skill"))
		# (gd1) Hexy says what it learned, in one line; the backend's reason goes to the log road.
		var learned: String = name
		if r.get("skill") is Dictionary and String((r["skill"] as Dictionary).get("name", "")) != "":
			learned = String((r["skill"] as Dictionary)["name"])
		if reason != "":
			log_line(reason)
		set_meta("learn_learned", learned)
		print("hexy proof: learn_save name=%s" % learned)
		say("I learned %s." % learned, now_ms, true)
		Sense.step(self, now_ms)  # (gd5) a rule saved from the card: bound now
		return {"saved": true}
	learn_why = reason if reason != "" else "not built: learn_record_save"
	print("hexy proof: learn_fail why=%s name=%s" % [learn_why, name])
	say(learn_why, now_ms, true)
	return {"focus_field": name == ""}


## The draft closed by a Save or Discard the backend accepted: the tick this
## model holds says so until the ring's next tick (which agrees).
func _draft_closed(skill: Variant = null) -> void:
	var t: Dictionary = tick.duplicate()
	t["learn"] = null
	if skill is Dictionary:
		var sk: Dictionary = skill
		for k in ["skills", "records"]:
			var rows: Array = (t.get(k) as Array).duplicate() if t.get(k) is Array else []
			var have: bool = false
			for x in rows:
				if x is Dictionary and String((x as Dictionary).get("id", "")) == String(sk.get("id", "")):
					have = true
			if not have:
				rows.append(sk.duplicate())
			t[k] = rows
	tick = t


# --- dials (dl1: the three dials as readings) ----------------------------------------------

## The 18 readings of the tick (scripts/logic/dials/readings.gd).
const DialReadings = preload("res://scripts/logic/dials/readings.gd")
const KingWenQ6 = preload("res://scripts/logic/q6/king_wen.gd")
## Arc taps reach tap_dial as ARC_TAP + dial * 6 + arc (the band's one gesture).
const ARC_TAP: int = 100
## (ui1) An opened dial stays open until tapped again (bounded: ten minutes).
const DIAL_OPEN_MS: int = 600_000

## The last minute of flat readings (the live arc), one sample per instant.
var _dial_hist: Array = []


## The three dials (D95 frame, the owner's "Human · World · Hexy"): each arc
## one real reading of its subject, segments[s] its fraction 0..1 of the arc
## or null when the phone does not hold it (dashed); the dial is absent when
## all six are. The needle is the live arc (DialReadings.live_arc): the reading
## that changed most in the last minute, else the lowest one. 07 Reflect keeps
## its figure distances (reflect_dials).
func dials_view() -> Array[Dictionary]:
	if state == 7:
		return dial_lines(face_view(7)["reflect_dials"])
	var r: Array = DialReadings.of_tick(tick)
	var flat: Array = DialReadings.flat(r)
	if _dial_hist.is_empty() or int(_dial_hist[-1]["t"]) != _now_ms or _dial_hist[-1]["v"] != flat:
		_dial_hist = DialReadings.note(_dial_hist, flat, _now_ms)
	var out: Array[Dictionary] = []
	for i in range(3):
		var segs: Array = []
		var absent: bool = true
		for s in range(6):
			var v: Variant = r[i][s]["value"]
			segs.append(v)
			absent = absent and v == null
		var nd: Variant = null if absent else DialReadings.live_arc(_dial_hist, i)
		out.append({"who": DIALS[i]["who"], "name": String(DIALS[i]["name"]), "absent": absent, "segments": segs,
			"needle": nd, "label": "—" if absent else "", "note": ""})
	return dial_lines(out)


## (vs1) The line under each dial, as the retired page's caption (hud3.gd:615,
## _figure_word l.1875: "#n Name", the figure's King Wen number and name, no
## other word), and the road its scrub walks:
##   Human  the person's lines' figure (tick X); its road today's periods as
##          the journal's hourly history lived them (tick periods.lived),
##          back from the present one
##   World  the day's figure (07's H: tick hour.bits); its road the forecast's
##          twelve periods (07's road, tick forecast.periods), ahead
##   Hexy   the body's figure: the present period's lived figure (the
##          creature's own levels as the journal holds them); its road the
##          same periods, back from the present one (the shell poses the
##          creature on it)
## A figure the tick does not hold gives no line ("") and a hole in the road.
func dial_lines(dials: Array[Dictionary]) -> Array[Dictionary]:
	var lived: Array = []
	var per: Dictionary = _dict("periods")
	var present: Variant = per.get("present")
	var rows: Variant = per.get("lived")
	for k in range(12):
		var row: Variant = (rows as Array)[k] if rows is Array and k < (rows as Array).size() else null
		var f: Variant = (row as Dictionary).get("figure") if row is Dictionary and present != null and k <= int(present) else null
		lived.append(int(f) if (f is int or f is float) else null)
	var ahead: Array = []
	var fc: Variant = _dict("forecast").get("periods")
	for k in range(12):
		var row: Variant = (fc as Array)[k] if fc is Array and k < (fc as Array).size() else null
		var f: Variant = (row as Dictionary).get("figure") if row is Dictionary else null
		ahead.append(int(f) if (f is int or f is float) else null)
	var now: int = int(present) if (present is int or present is float) else -1
	var x: Variant = tick.get("X")
	var h: Variant = _dict("hour").get("bits")
	var body: Variant = lived[now] if now >= 0 else null
	var own: Array = [x, h, body]
	var roads: Array = [lived, ahead, lived]
	for i in range(mini(3, dials.size())):
		var d: Dictionary = dials[i]
		d["line"] = figure_line(own[i])
		d["bits"] = int(own[i]) if (own[i] is int or own[i] is float) else null
		d["moving_line"] = int(tick.get("k")) - 1 if i == 0 and (tick.get("k") is int or tick.get("k") is float) else -1
		d["road_bits"] = roads[i]
		d["road"] = roads[i].map(func(b: Variant) -> String: return figure_line(b))
		d["way"] = "ahead" if i == 1 else "back"
		d["now"] = -1 if i == 1 else now
	return dials


## (lv1) The dials Live draws inside its disc: one row per dial the app really reads, in the
## model's order (human, world, hexy), {name, index, bits, moving_line, segments, source}. A
## dial with no figure and no reading is not in the list (never faked). `source` names the tick
## key it reads: human tick.X (the brain's figure, the judgement's k its moving line), world
## tick.hour.bits (the day's figure), hexy the present period of tick.periods.lived.
func live_dials() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: Array[Dictionary] = dials_view()
	for i in range(rows.size()):
		var d: Dictionary = rows[i]
		var held: bool = d.get("bits") != null
		for sv: Variant in d.get("segments", []):
			held = held or (sv is float or sv is int or sv is bool)
		if not held:
			continue
		out.append({"name": String(d["name"]), "index": i, "bits": d.get("bits"), "moving_line": int(d.get("moving_line", -1)),
			"segments": d.get("segments", []), "source": ["tick.X", "tick.hour.bits", "tick.periods.lived"][i]})
	return out


## A figure's caption: "#n Name" (King Wen, the name's underscores as spaces), "" when the figure is not held.
static func figure_line(b: Variant) -> String:
	if not (b is int or b is float) or int(b) < 0 or int(b) > 63:
		return ""
	return "#%d %s" % [KingWenQ6.number(int(b)), KingWenQ6.name(int(b)).replace("_", " ")]


## A touch on a dial: its six values show on its arcs for LINE_MS
## (dial_values) and the chat says its subject and its live reading in words;
## a touch on an arc while they show (ARC_TAP + dial * 6 + arc) names that
## reading. In 08 the human / hexy dial opens its thresholds (the Dials
## sub-fold of Screen). No hold (D13).
func tap_dial(i: int, now_ms: int) -> void:
	if i >= ARC_TAP and i < ARC_TAP + 18 and state != 7:
		var j: int = (i - ARC_TAP) / 6
		if dial_shown_now(now_ms) == j:
			say("%s · %s" % [DialReadings.SUBJECTS[j], DialReadings.words(DialReadings.of_tick(tick), j, (i - ARC_TAP) % 6)], now_ms)
			dial_shown_until_ms = now_ms + DIAL_OPEN_MS
		return
	if i < 0 or i > 2:
		return
	_learned("dial", now_ms)
	if state == 7:
		face_tap({"do": "rf_dial", "i": i}, now_ms)
		_birth_on_dial(i, now_ms)
		return
	_tapped()
	# (ui1) The first tap opens the dial (its six values stay on the arcs) and
	# says its reading once, as Hexy's bubble; the second tap closes it, silent.
	if state != 8 and dial_shown_now(now_ms) == i:
		dial_shown = -1
		dial_shown_until_ms = 0
		return
	var d: Dictionary = dials_view()[i]
	dial_shown = i
	dial_shown_until_ms = now_ms + DIAL_OPEN_MS
	say(dial_sentence(i, d), now_ms)
	if state == 8 and i != 1:
		var who: String = String(DIALS[i]["who"])
		dial_who = "" if dial_who == who else who
		out_open = "Screen"


## (hm1) The one sentence a tap on dial i says: its figure's name and its
## lowest reading (dl1's words of that reading); what the phone does not
## hold is said as not held, never made up.
func dial_sentence(i: int, d: Dictionary) -> String:
	var b: Variant = d.get("bits")
	var fig: String = KingWenQ6.name(int(b)).replace("_", " ") if (b is int or b is float) and int(b) >= 0 and int(b) <= 63 else "no figure yet"
	var segs: Array = d.get("segments", [])
	var low: int = -1
	for s in range(segs.size()):
		var v: Variant = segs[s]
		if (v is float or v is int) and (low < 0 or float(v) < float(segs[low])):
			low = s
	if low < 0:
		return "%s · %s · no reading on the phone" % [DialReadings.SUBJECTS[i], fig]
	return "%s · %s · lowest %s: %s" % [DialReadings.SUBJECTS[i], fig, String(DialReadings.NAMES[i][low]), DialReadings.words(DialReadings.of_tick(tick), i, low)]


## (bd1, ix2) A tap on 07's human or world dial, the only dials that hold the
## birth figure (the others read the live tick), while it is absent: after the dial's own line, Hexy asks for the birth in
## the chat. Called from 07's branch of tap_dial only.
func _birth_on_dial(i: int, now_ms: int) -> void:
	if i == 2 or state == 8 or not birth_absent():
		return
	pass  # (ui1) asked in the collapsed chat: the scene stays
	if not birth_ask.active():
		# The question as Hexy's bubble; the dial's line stays the chat line.
		_append_drop({"kind": "line", "text": birth_ask.start(), "buttons": []}, now_ms)


## The dial whose values show now, or -1.
func dial_shown_now(now_ms: int) -> int:
	return dial_shown if now_ms < dial_shown_until_ms else -1


## The six values a touched dial shows on its arcs: each reading's fraction
## (one decimal), "—" where the phone does not hold it.
func dial_values(i: int) -> Array:
	var out_v: Array = []
	if i < 0 or i > 2:
		return out_v
	for v in DialReadings.flat(DialReadings.of_tick(tick)).slice(i * 6, i * 6 + 6):
		out_v.append("—" if v == null else "%.1f" % float(v))
	return out_v


# --- the faces (scripts/integration/model/<key>.gd) ---------------------------------------

## The view of the face of state n (default: the current state): its file's.
## On 02 each line also carries its habit (D61, the tick's `habits` from
## Habits.measure): habits[i] for line i + 1 is the run of days as a fraction
## of the threshold (settings.k, the actions' habit_days), 1.0 when the habit
## is held; null when the tick holds no measure for that line, or holds a run
## but no threshold to read it against (absent, never 0).
## (cut1) One sweep of the empty radar, in ms.
const SWEEP_MS: int = 4000


func face_view(n: int = 0) -> Dictionary:
	var k: int = state if n == 0 else n
	var v: Dictionary = MODELS[k if k >= 1 and k <= 7 else 8].view(self)
	if k == 2:
		var lines: Variant = _dict("habits").get("lines")
		var days: Variant = settings.get("k")
		var habits: Array = []
		for i in range(1, 7):
			var row: Variant = lines.get(i, lines.get(str(i))) if lines is Dictionary else null
			var run: Variant = row.get("run") if row is Dictionary else null
			if not (row is Dictionary and row.get("habit") is bool and (run is int or run is float)):
				habits.append(null)
			elif bool(row.habit):
				habits.append(1.0)
			elif (days is int or days is float) and int(days) >= 1:
				# Not held: below the full state even if the threshold moved under the run.
				habits.append(clampf(float(run) / float(days), 0.0, 5.0 / 6.0))
			else:
				habits.append(null)
		v["habits"] = habits
		v["dials"] = live_dials()
	elif k == 1:
		v["glance"] = radar_glance()
	elif k == 5:
		# (cut1) the creature at the radar's centre: the brain's figure and moving line (02's own reading).
		var b: Variant = MODELS[2].view(self).get("brain")
		v["me"] = {"figure": (b as Dictionary).get("figure"), "moving": int((b as Dictionary).get("moving", -1))} if b is Dictionary else {}
		# (gd6 connect, owner 2026-11-17) no sweep: a hair turning on the model's clock read nothing
		# (every mark a reading); with no Hexy near the radar is still.
		v["sweep"] = null
	elif k == 3 or k == 4:
		v["v7"] = _pr().view(self)
	if k >= 5 and k <= 7:
		v["v7"] = _sr().view(self, k)  # (b205c) the disc's live thing
	return v


## 01's radar (D78, D82, ds1 D111, D112): one entry per Hexy near that 05 draws, read from the same
## tick keys (peers through Connect.marks), linked or not. {id, name (ix4's said name: never the mesh
## id), angle (degrees clockwise from the top, 05's own), hops, blur 0..1 (how unsure its place is: 1
## when it sent no bearing, .5 when heard through another, 0 direct), light (05's recency light: .22
## for the unreachable, drawn as alpha)}. [] with no peer on the tick, or with 08's radar.visible off
## (the blips hidden on this screen; the mesh has no flag to stop being heard). Nothing is made up.
func radar_glance() -> Array:
	var out: Array = []
	if not radar_visible():
		return out
	for mk: Dictionary in Connect.radar_marks(self):
		var blur: float = 1.0 if bool(mk["hollow"]) else (0.0 if bool(mk["direct"]) else 0.5)
		out.append({"id": String(mk["id"]), "name": Connect.said_name(mk, String(mk["id"]), self), "angle": float(mk["angle"]),
			"hops": int(mk["slot_hops"]), "blur": blur, "light": float(mk["light"])})
	return out


## (ds1) 08's radar.visible: false only when the setting holds false; on by default.
func radar_visible() -> bool:
	return Out.setting(self, "radar.visible") != false


## The acts the body add-on is holding toward a receipt (01).
func acts_progress() -> Array[Dictionary]:
	return Hexy.acts_progress(self)


## A tile's tap line (02).
func tile_line(i: int) -> String:
	return Live.tile_line(self, i)


## The journal's receipts, newest first (07).
func receipts_history() -> Array:
	return Reflect.receipts_history(self)


## A figure's line in words (07; the tests call it on the class).
static func hline_words(f: Variant, li: int) -> String:
	return Reflect.hline_words(f, li)


## 08: a shown setting, a fold, the Dials sub-fold, a changed control, a button, the close.
func setting(key: String) -> Variant:
	return Out.setting(self, key)


func tap_fold(g: String) -> void:
	Out.tap_fold(self, g)


func tap_subfold(now_ms: int) -> void:
	Out.tap_subfold(self, now_ms)


func set_setting(key: String, value: Variant, now_ms: int) -> bool:
	return Out.set_setting(self, key, value, now_ms)


func out_act(item: Dictionary, now_ms: int) -> void:
	Out.out_act(self, item, now_ms)


func close_config(now_ms: int) -> void:
	Out.close_config(self, now_ms)


## The add-on keys of the six lines (Senses.ADDON_LINES; grants keys).
const SENSE_KEYS: PackedStringArray = Spine.SENSE_KEYS


func _human_why(i: int) -> String:
	var why: Array = _list("human_why")
	if i < why.size() and why[i] != null:
		return String(why[i])
	return ""


func _record_name(i: int) -> String:
	var recs: Array = _list("records")
	if recs.is_empty():
		return ""
	var r: Variant = recs[clampi(i, 0, recs.size() - 1)]
	return String((r as Dictionary).get("name", "")) if r is Dictionary else str(r)


func _peer_id(name_or_id: String) -> String:
	for p in _list("peers"):
		if p is Dictionary and (String(p.get("id", "")) == name_or_id or String(p.get("name", "")) == name_or_id):
			return String(p.get("id", name_or_id))
	return name_or_id


# --- face taps (extras.ts onClick / faceTap) ------------------------------------------------

## The face file that answers a tap id (1..8; 0 = the model's own shared ids and
## any unknown id). "ring" goes by its key: with one it is 05's ring, without
## one it is 03's progress.
static func face_of_tap(id: String, a: Dictionary = {}) -> int:
	if id == "ring":
		return 5 if a.has("ring") else 3
	for k in range(1, 9):
		if (MODELS[k].TAPS as PackedStringArray).has(id):
			return k
	return 0


## One entry for every face target: `a` = {do, ...} from the face's hit list.
## The ids every face shares stay here; any other goes to its face's file.
## Returns {focus_prompt: true} when the prompt should take focus.
func face_tap(a: Dictionary, now_ms: int) -> Dictionary:
	_tapped()
	var v: Dictionary = face_view()
	var id: String = String(a.get("do", ""))
	match id:
		"download":
			_do("download", {"pack": String(a.get("pack", "brain"))}, "downloading the %s pack" % String(a.get("pack", "brain")), now_ms)
		"allow":
			_do_reason("allow_all", {}, now_ms)
		"jump":
			go(int(a["n"]), now_ms)
		"raise":
			raise_card(now_ms, String(a.get("peer", "")), false)
		"anchor":
			toggle_core(now_ms)
		"dial":
			tap_dial(int(a["i"]), now_ms)
		"say":
			say(String(a["text"]), now_ms)
		"gesture_answer":
			return GestureLive.answer(self, a.get("v") == true, now_ms)
		"ring_cell", "ring_set", "live_settings", "practice_ask", "share_ask", "rf7_phase", "rf7_layer", "rf7_why":
			var rr: Dictionary = _pr().tap(self, a, now_ms) if state == 3 or state == 4 else (_sr().tap(self, a, now_ms) if _sr().holds(state) or id == "share_ask" else _ring().tap(self, a, now_ms))
			ring_refresh()
			return rr
		_:
			var face: int = face_of_tap(id, a)
			if face > 0:
				return MODELS[face].tap(self, a, v, now_ms)
	return {}


## Runs an action and says the backend's own reason, ok or not.
func _do_reason(id: String, args: Dictionary, now_ms: int, prefix: String = "") -> Dictionary:
	var r: Dictionary = act(id, args)
	if String(r["reason"]) == "" and bool(r["ok"]):
		# A done act with nothing to tell is not a sentence for a person: its id goes to the log road only.
		log_line("done: " + id)
		return r
	say(prefix + (String(r["reason"]) if String(r["reason"]) != "" else "not built: " + id), now_ms)
	return r


## The state title over the scene (extras onState title); none in 08, where
## the panel says OUT (the prototype draws it over the world dial).
func title() -> String:
	return "" if state == 8 else String(STATES[state - 1]["jump"])


## (b186 layers) THE SKY'S READINGS for the UI (ui/cube_view.gd): the UI may load only this model,
## so the rave wheel, the dial readings, the Moon pair and the friend's bearing are read here,
## loaded on first use (off the first frame's closure, test_boot_weight).
func sky_wheel_at(unix_s: float) -> Dictionary:
	return (load("res://scripts/logic/q6/rave_wheel.gd") as GDScript).call("at_unix", unix_s)


func sky_readings(tk: Dictionary) -> Array:
	return (load("res://scripts/logic/dials/readings.gd") as GDScript).call("of_tick", tk)


func sky_live_arc(hist: Variant, i: int) -> Variant:
	return (load("res://scripts/logic/dials/readings.gd") as GDScript).call("live_arc", hist, i)


func sky_moon_pair() -> Dictionary:
	return (load("res://scripts/integration/model/connect.gd") as GDScript).call("moon_pair", self)


func sky_goal(tk: Dictionary) -> Dictionary:
	return (load("res://scripts/integration/goal_bearing.gd") as GDScript).call("goal", tk)


# --- (b205 A2 / A3) the shell's ring, read by ui/cube_view.gd ----------------------------------

## The ring's cells for the face in front: [{id, word, gold}].
## (b205a2, A22 fps) the cells and the gold dot are read once per tick (ring_refresh) and on a
## change; a frame only reads these copies.
var _ring_cells_now: Array = []
var _waiting_now: bool = false


func ring_refresh() -> void:
	_ring_cells_now = _ring().cells(self) if state == LIVE_STATE else (_pr().cells(self) if state == 3 or state == 4 else (_sr().cells(self) if _sr().holds(state) else []))
	if not has_meta("learned_count"):
		_pr().learn_count(self)
	_waiting_now = (has_meta("ring_found_ms") and state != LIVE_STATE and _ring().waiting(self)) or _sr().waiting(self)


func ring_cells() -> Array:
	return _ring_cells_now if state >= 1 and state <= 7 else []


## The menu cube's gold dot: another face has something waiting.
func waiting_elsewhere() -> bool:
	return _waiting_now


## A shape held on Live (live_glass.gd): found by doing.
func command_found(id: String) -> bool:
	var f: bool = _ring().found(self, id, _now_ms)
	if f:
		ring_refresh()
	return f


## A practice of stances runs: arm shapes give way.
func stance_wins() -> bool:
	return _ring().stance_wins(self)


## The Sun's hexagram a held stance set (bits), or null.
func stance_sun() -> Variant:
	return _ring().sun_bits(self) if has_meta("stance_sun") else null
