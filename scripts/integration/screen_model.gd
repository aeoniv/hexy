extends RefCounted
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
## the faces live learn teach connect share reflect (interface.faces order);
## state 0n+2 = position n. 01 is the core mode over the cube (its current
## face drawn at 0.3, the tensegrity core shown); 08 is the config mode (the
## cube hidden, the settings panel up). Moves (engine.ts flip*):
##   swipe left / right  giving: Teach <-> Share; from another face the side
##                       face on the swiped side (ADJ[current][0 | 2])
##   swipe up / down     time: Live <-> Reflect; from a side face the top
##                       (swipe down) or bottom (swipe up) (ADJ[current][1 | 3])
##   double tap          reach: Learn <-> Connect
##   swipe along an active edge  that edge's axis (interface.edges[].flips)
##   gear                08 on / off; keys 1-8 jump
##   face centre tap     01 (interface.interactions "tap the centre"; the
##                       prototype has no gesture into 01 -- the record's)
## A move is a real rotation of the cube: rotateX / rotateY from the old
## orientation to the new face's ROT over 0.65 s, cubic-bezier(0.2, 0.75,
## 0.25, 1) (interface.css .cube transition); moves during the turn are
## ignored (interface.interactions: "input ignored during the turn").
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
## scripts/integration/model/ (hexy live learn teach connect share reflect out):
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

const LinesScript = preload("res://scripts/logic/brain/lines.gd")

## The face files, by state (index = state; 0 is unused).
const Hexy = preload("res://scripts/integration/model/hexy.gd")
const Live = preload("res://scripts/integration/model/live.gd")
const Learn = preload("res://scripts/integration/model/learn.gd")
const Teach = preload("res://scripts/integration/model/teach.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const Reflect = preload("res://scripts/integration/model/reflect.gd")
const Out = preload("res://scripts/integration/model/out.gd")
const MODELS: Array = [null, Hexy, Live, Learn, Teach, Connect, Share, Reflect, Out]
## The frame every face shares (not a face: no TAPS).
const Frame = preload("res://scripts/integration/model/frame.gd")

signal close_requested

const TURN_MS: int = 650
const LINE_MS: int = 4000
const SWIPE_PX: float = 40.0
## engine.ts HOLD_MS; extras.ts dial hold 600.
const HOLD_MS: int = 600
const NO_VOICE_TEXT: String = "no voice yet — download the pack"
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

# --- the cube (engine.ts) -----------------------------------------------------------

## engine.ts:9 POSITIONS, in the order of interface.faces.
const POSITIONS: PackedStringArray = ["top", "front", "left", "back", "right", "bottom"]
## interface.json faces[].key, same order.
const POS_KEY: PackedStringArray = ["live", "learn", "teach", "connect", "share", "reflect"]
## interface.json faces[].jump without its number (extras faceName).
const POS_NAME: PackedStringArray = ["Live", "Learn", "Teach", "Connect", "Share", "Reflect"]
## engine.ts:11-18 ROT: the cube's rotateX / rotateY (degrees) that brings a
## position to the front.
const ROT: Array[Vector2] = [Vector2(-90, 0), Vector2(0, 0), Vector2(0, 90), Vector2(0, 180), Vector2(0, -90), Vector2(90, 0)]
## engine.ts:19-26 NORMAL (y up).
const NORMAL: Array[Vector3] = [Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)]
## engine.ts:27-35 ADJ: [swipe right, swipe down, swipe left, swipe up].
const ADJ: Array = [[2, 3, 4, 1], [2, 0, 4, 5], [3, 0, 1, 5], [4, 0, 2, 5], [1, 0, 3, 5], [2, 1, 4, 3]]
## interface.json start: 1 -> front.
const START_POS: int = 1

## interface.json states (journey order), the state's line (frame text) and
## its how (else purpose), copied whole; engine.ts howLine takes the first
## sentence. card = states[].component kind / accept / dismiss.
const STATES: Array[Dictionary] = [
	{"n": 1, "key": "hexy", "name": "Hexy", "jump": "01 Hexy", "line": "one thing today",
		"how": "Loop step: tick → needs decay → moving line k → I Ching (X, k) → Qwen ask → act sensed by add-on → need_k restored → line flips → d recomputed → journal event.",
		"card": {"kind": "ask", "accept": "Do it", "dismiss": "Later"}},
	{"n": 2, "key": "live", "name": "Live · Add-ons", "jump": "02 Live", "line": "the six ways to move a line",
		"how": "Live = the six add-ons: each tick every granted add-on samples once (addons.gd → Senses.sample), the signal is compared with θ_i to give human line i (H); a tile shows the real reading and the need it serves; an ungranted add-on is dashed and its line reads absent, never yin by default; Allow all lives on 01; a denied tile reads 'denied: open Settings'; an empty line offers + install from a Hexy near (06).",
		"card": {"kind": "hold", "accept": "Keep going", "dismiss": "Stop"}},
	{"n": 3, "key": "learn", "name": "Learn", "jump": "03 Learn", "line": "a recorded way to restore a line (bring its need back above 0.5)",
		"how": "Learn = replay a skill that closes a line: FlySkillMemory holds the KC code per step; live window embedded the same way; s = PAM − PPL1; step passes at s ≥ 0.7 for 2 s. No skill for this line → 'nothing taught yet' with a jump to Teach. No pack → UNAVAILABLE.",
		"card": {"kind": "step", "accept": "Done", "dismiss": "Skip"}},
	{"n": 4, "key": "teach", "name": "Teach", "jump": "04 Teach", "line": "show me a way to restore a line",
		"how": "Teach = record a way to restore a line: pick the need, do it, pauses cut steps, Save projects each step into a KC code, names it, rewards it (PAM). The skill is tagged with the need it serves.",
		"card": {"kind": "name", "accept": "Save", "dismiss": "Discard"}},
	{"n": 5, "key": "connect", "name": "Connect", "jump": "05 Connect", "line": "Hexys near, on Q6",
		"how": "The calcium radar: the ring attractor of Hexy's brain model gives the heading (bump on 8 rim wedges + needle). Peers heard on the mesh are blips at their bearing and proximity ring (touch 0.30 / room 0.56 / far 0.82).",
		"card": {"kind": "person", "accept": "Ask for it", "dismiss": "×"}},
	{"n": 6, "key": "share", "name": "Share", "jump": "06 Share", "line": "give a way to restore a line",
		"how": "Share = one record or add-on over one link. Pick item + Hexy, Send signs an event (journal), mesh carries it, pending → delivered on receipt.",
		"card": {"kind": "offer", "accept": "Send", "dismiss": "Keep"}},
	{"n": 7, "key": "reflect", "name": "Reflect · I Ching", "jump": "07 Reflect", "line": "explore Q6",
		"how": " Learning: Hexy explains the hexagram and its changing lines (Ordeal). Teaching: the person tells Hexy what a moment meant; the reading is stored on the event and travels when shared (Reward).",
		"card": {"kind": "why", "accept": "Tell", "dismiss": "×"}},
	{"n": 8, "key": "out", "name": "Out · Config", "jump": "08 Out", "line": "alignment",
		"how": "Leave with something. Config: switches, export a record, close.",
		"card": {"kind": "choice", "accept": "Keep", "dismiss": "Reset"}},
]

## interface.nodes: the eight corners, keyed by their bits time.reach.giving;
## tap = the corner's tap line, hold = its three links.
const NODES: Dictionary = {
	"100": {"icon": "📡", "name": "Mesh", "faces": ["live", "connect", "share"],
		"tap": "Mesh: who is near, links, transport",
		"hold": "links: peer state · message · heading ↔ bearing"},
	"101": {"icon": "🧠", "name": "Brain", "faces": ["live", "connect", "teach"],
		"tap": "Brain: ring attractor gives the heading, six chemistries drive the struts",
		"hold": "links: tick · sense stream · heading ↔ bearing"},
	"110": {"icon": "💬", "name": "Language model", "faces": ["live", "learn", "share"],
		"tap": "Language model: Qwen through MNN, speaks in the chat band",
		"hold": "links: wording / log · message · description"},
	"111": {"icon": "👁", "name": "Senses", "faces": ["live", "learn", "teach"],
		"tap": "Senses: six add-ons, one line each on the human dial",
		"hold": "links: record / replay · sense stream · description"},
	"011": {"icon": "📚", "name": "Memory", "faces": ["reflect", "learn", "teach"],
		"tap": "Memory: named records and progress per skill",
		"hold": "links: record / replay · timestamp · record → event"},
	"010": {"icon": "📜", "name": "Journal", "faces": ["reflect", "learn", "share"],
		"tap": "Journal: signed events, sent and received",
		"hold": "links: wording / log · event → hexagram · record → event"},
	"001": {"icon": "⏱", "name": "Clock", "faces": ["reflect", "connect", "teach"],
		"tap": "Clock: the tick and the calendar order everything",
		"hold": "links: tick · timestamp · time → change"},
	"000": {"icon": "⬡", "name": "Q6", "faces": ["reflect", "connect", "share"],
		"tap": "Q6: before over now = hexagram; distance = relation",
		"hold": "links: peer state · event → hexagram · time → change"},
}

## interface.edges: the two faces it joins, the axis it flips, its tap line.
const EDGES: Array[Dictionary] = [
	{"faces": ["learn", "teach"], "flips": "time", "tap": "Senses ⟷ Memory: record / replay — sense windows go into memory; memory replays them"},
	{"faces": ["learn", "share"], "flips": "time", "tap": "Language model ⟷ Journal: wording / log — the model words an event; the journal keeps what was said"},
	{"faces": ["connect", "teach"], "flips": "time", "tap": "Brain ⟷ Clock: tick — the clock ticks the brain; the brain marks the time of a heading"},
	{"faces": ["connect", "share"], "flips": "time", "tap": "Mesh ⟷ Q6: peer state — mesh peer signals feed Q6; Q6 gives the distance to a peer"},
	{"faces": ["live", "teach"], "flips": "reach", "tap": "Senses ⟷ Brain: sense stream — senses feed the brain each tick"},
	{"faces": ["live", "share"], "flips": "reach", "tap": "Language model ⟷ Mesh: message — the model words what goes over the mesh"},
	{"faces": ["reflect", "teach"], "flips": "reach", "tap": "Memory ⟷ Clock: timestamp — every record carries its clock time"},
	{"faces": ["reflect", "share"], "flips": "reach", "tap": "Journal ⟷ Q6: event → hexagram — journal events are placed on Q6"},
	{"faces": ["live", "learn"], "flips": "giving", "tap": "Senses ⟷ Language model: description — senses give the model something to name"},
	{"faces": ["live", "connect"], "flips": "giving", "tap": "Brain ⟷ Mesh: heading ↔ bearing — the brain heading places peers; peers pull the heading"},
	{"faces": ["reflect", "learn"], "flips": "giving", "tap": "Memory ⟷ Journal: record → event — a memory record becomes a signed event to send"},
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
const NO_RECORDS: String = Learn.NO_RECORDS
const NO_RECORD_SENSE: String = Teach.NO_RECORD_SENSE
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
var config_mode: bool = false
var came_from: int = 1

## The turn: orientation (rotateX, rotateY degrees) from -> to.
var rot_from: Vector2 = ROT[START_POS]
var rot_to: Vector2 = ROT[START_POS]
var turn_start_ms: int = -100000
var turn_until_ms: int = 0
## When core / config mode last changed (the UI's 0.4 s fades).
var mode_ms: int = -100000

## The last tick from the ring ({} until the first one), the config drawer
## and the ring itself (for act()), handed in by the shell.
var tick: Dictionary = {}
var config: Object = null
var ring: Object = null

## The corner held now ("" = none) and the flashes (engine.ts flash()).
var held_corner: String = ""
var pop_corner: String = ""
var pop_until_ms: int = 0
var flash_edge: int = -1
var flash_until_ms: int = 0

## 08: the fold open ("" = none), the dial whose thresholds are open, values
## the backend accepted through setting_set.
var out_open: String = ""
var dial_who: String = ""
var settings: Dictionary = {}
var dial_hold: int = -1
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
var teach_need: String = "reward"
## The chat card: folded per state, an override card (ask / keep).
var folded: Dictionary = {}
## (B3) 01's Allow all, folded by a swipe for this launch.
var allow_folded: bool = false
var override: Dictionary = {}
var card_field: String = ""
## 04: the backend's reason for the last refused Save, kept on the name card
## while the finished draft is open (cleared when it closes).
var teach_why: String = ""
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
var _last_said: String = ""
var _now_ms: int = 0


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


## 0 at rest, 0..1 through the 0.65 s turn.
func turn_progress(now_ms: int) -> float:
	if not turning(now_ms):
		return 0.0
	return clampf(float(now_ms - turn_start_ms) / float(TURN_MS), 0.0, 1.0)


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


## The cube's rotateX / rotateY now: interface.css .cube transition 0.65 s
## cubic-bezier(0.2, 0.75, 0.25, 1), each angle interpolated on its own as a
## CSS transform list does.
func orientation(now_ms: int) -> Vector2:
	if not turning(now_ms):
		return rot_to
	return rot_from.lerp(rot_to, cubic_bezier(turn_progress(now_ms), 0.2, 0.75, 0.25, 1.0))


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
		if state == 8:
			came_from = old
		_line = ""
		_line_sticky = false
		override = {}
		card_field = ""
		if state != 8:
			dial_who = ""
		mode_ms = now_ms


## engine.ts goTo: leaves 08 and 01 and turns to position p.
func go_to(p: int, now_ms: int) -> bool:
	if p < 0 or p > 5 or turning(now_ms):
		return false
	var old: int = state
	config_mode = false
	core_mode = false
	if p != pos:
		rot_from = orientation(now_ms)
		rot_to = ROT[p]
		turn_start_ms = now_ms
		turn_until_ms = now_ms + TURN_MS
		pos = p
	held_corner = ""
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
	toggle_config(now_ms)


func _pos_of(k: String) -> int:
	return POS_KEY.find(k)


## engine.ts flipReach: Learn <-> Connect.
func flip_reach(now_ms: int) -> bool:
	return go_to(_pos_of("connect" if face_key() == "learn" else "learn"), now_ms)


## engine.ts flipTime: Live <-> Reflect; from a side face to the top (swipe
## down) or bottom (swipe up).
func flip_time(dy: float, now_ms: int) -> bool:
	var up: int = _pos_of("live")
	var down: int = _pos_of("reflect")
	if pos == up:
		return go_to(down, now_ms)
	if pos == down:
		return go_to(up, now_ms)
	return go_to(int(ADJ[pos][1 if dy > 0.0 else 3]), now_ms)


## engine.ts flipGiving: Teach <-> Share; from another face to the side on
## the swiped side.
func flip_giving(dx: float, now_ms: int) -> bool:
	var a: int = _pos_of("teach")
	var b: int = _pos_of("share")
	if pos == a:
		return go_to(b, now_ms)
	if pos == b:
		return go_to(a, now_ms)
	return go_to(int(ADJ[pos][0 if dx > 0.0 else 2]), now_ms)


## A drag of dx, dy px (`unit` = px per CSS px). Under 40 px is not a swipe
## (screen.cube.hit). In 08 the panel covers the scene: no move.
func swipe(dx: float, dy: float, now_ms: int, unit: float = 1.0) -> bool:
	_tapped()
	if config_mode or maxf(absf(dx), absf(dy)) < SWIPE_PX * unit or turning(now_ms):
		return false
	if absf(dx) > absf(dy):
		return flip_giving(dx, now_ms)
	return flip_time(dy, now_ms)


## engine.ts edgeFlip: a swipe that starts on an active edge, by its axis.
func swipe_edge(i: int, dx: float, dy: float, now_ms: int) -> bool:
	_tapped()
	var e: Dictionary = edge_pairs()[i]
	if not is_face() or not (int(e["a"]) == pos or int(e["b"]) == pos) or turning(now_ms):
		return false
	match String(_edge_doc(int(e["a"]), int(e["b"]))["flips"]):
		"reach":
			return flip_reach(now_ms)
		"giving":
			return flip_giving(dx, now_ms)
	return flip_time(dy, now_ms)


## engine.ts wheel: down -> ADJ[current][1], up -> ADJ[current][3].
func wheel(dir: int, now_ms: int) -> bool:
	if config_mode or dir == 0:
		return false
	return go_to(int(ADJ[pos][1 if dir > 0 else 3]), now_ms)


## A double tap on the face content: reach (not in 01 or 08).
func double_tap(now_ms: int) -> bool:
	_tapped()
	if core_mode or config_mode:
		return false
	return flip_reach(now_ms)


## The face centre (interface.interactions): to 01; in 01, today's ask.
func centre_tap(now_ms: int) -> void:
	if state == 1:
		raise_card(now_ms)
	else:
		_tapped()
		go(1, now_ms)


# --- the cube's geometry ------------------------------------------------------------

## engine.ts:248-251: the 12 edges as position pairs, in the prototype's order.
static func edge_pairs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in range(6):
		for b in ADJ[a]:
			var dup: bool = false
			for e in out:
				if (int(e["a"]) == a and int(e["b"]) == int(b)) or (int(e["a"]) == int(b) and int(e["b"]) == a):
					dup = true
			if not dup:
				out.append({"a": a, "b": int(b)})
	return out


## The edge's two ends in cube coordinates (CSS: x right, y DOWN, z to the
## viewer; units of half the edge). engine.ts:253 puts the edge at
## NORMAL[a] + NORMAL[b] without flipping y, which draws the top / bottom
## faces' edges on the opposite face; here y is flipped like cornerXyz
## (engine.ts:80), so the 4 bright edges are the active face's
## (interface.screen.cube.edges).
static func edge_ends(a: int, b: int) -> Array[Vector3]:
	var m: Vector3 = NORMAL[a] + NORMAL[b]
	m.y = -m.y
	var axis: Vector3 = Vector3(1, 0, 0)
	if m.y == 0.0:
		axis = Vector3(0, 1, 0)
	elif m.z == 0.0:
		axis = Vector3(0, 0, 1)
	return [m - axis, m + axis]


## engine.ts cornerXyz: the corner where the node's three faces meet.
static func corner_xyz(faces: Array) -> Vector3:
	var s: Vector3 = Vector3.ZERO
	for k in faces:
		s += NORMAL[POS_KEY.find(String(k))]
	return Vector3(s.x, -s.y, s.z)


## engine.ts:273-290: corners n = 1..8, z in [1, -1], x in [-1, 1], y in [-1, 1].
static func corner_order() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for z in [1, -1]:
		for x in [-1, 1]:
			for y in [-1, 1]:
				out.append(Vector3(x, y, z))
	return out


static func node_at(xyz: Vector3) -> String:
	for b in NODES:
		if corner_xyz(NODES[b]["faces"]) == xyz:
			return String(b)
	return ""


## engine.ts sync: a corner is on the active face when NORMAL . (x, -y, z) > 0.
static func on_face(p: int, xyz: Vector3) -> bool:
	var nrm: Vector3 = NORMAL[p]
	return nrm.x * xyz.x - nrm.y * xyz.y + nrm.z * xyz.z > 0.0


func _edge_doc(a: int, b: int) -> Dictionary:
	for e in EDGES:
		var f: Array = e["faces"]
		if f.has(POS_KEY[a]) and f.has(POS_KEY[b]):
			return e
	return {"faces": [POS_KEY[a], POS_KEY[b]], "flips": "time", "tap": ""}


## What the cube draws now.
func cube_view(now_ms: int = -1) -> Dictionary:
	var now: int = _now_ms if now_ms < 0 else now_ms
	var corners: Array[Dictionary] = []
	var n: int = 1
	for xyz in corner_order():
		var b: String = node_at(xyz)
		var node: Dictionary = NODES.get(b, {})
		corners.append({"n": n, "bits": b, "xyz": xyz, "icon": String(node.get("icon", "•")), "name": String(node.get("name", "")),
			"on_face": on_face(pos, xyz), "held": b != "" and b == held_corner,
			"pop": b != "" and b == pop_corner and now < pop_until_ms})
		n += 1
	var edges: Array[Dictionary] = []
	var held_faces: Array = (NODES[held_corner]["faces"] as Array) if NODES.has(held_corner) else []
	var i: int = 0
	for e in edge_pairs():
		var a: int = int(e["a"])
		var b2: int = int(e["b"])
		var ends: Array[Vector3] = edge_ends(a, b2)
		edges.append({"i": i, "a": a, "b": b2, "ends": ends, "on": a == pos or b2 == pos,
			"held": held_faces.has(POS_KEY[a]) and held_faces.has(POS_KEY[b2]),
			"flash": i == flash_edge and now < flash_until_ms})
		i += 1
	return {"pos": pos, "core": core_mode, "config": config_mode, "corners": corners, "edges": edges,
		"user_ring": null, "hexy_ring": null, "rings_why": GAPS["hexy_corner"]}


## The faces of a node / edge by name (extras facesOf): "Live, Connect, Share".
static func faces_of(keys: Array) -> String:
	var names: PackedStringArray = PackedStringArray()
	for k in keys:
		var p: int = POS_KEY.find(String(k))
		names.append(POS_NAME[p] if p >= 0 else String(k))
	return ", ".join(names)


## engine.ts tapNode.
func tap_corner(b: String, now_ms: int) -> void:
	_tapped()
	if not NODES.has(b):
		return
	pop_corner = b
	pop_until_ms = now_ms + 150
	var node: Dictionary = NODES[b]
	var text: String = String(node["tap"])
	if not (is_face() and on_face(pos, corner_xyz(node["faces"]))):
		text += " — on " + faces_of(node["faces"])
	say(text, now_ms)


## engine.ts holdNode: its 3 edges bright; the line lists its links.
func hold_corner(b: String, now_ms: int) -> void:
	_tapped()
	if not NODES.has(b):
		return
	held_corner = b
	say(String(NODES[b]["hold"]), now_ms)


func release_corner() -> void:
	held_corner = ""


## engine.ts tapEdge: its between; a faint edge adds its faces.
func tap_edge(i: int, now_ms: int) -> void:
	_tapped()
	var pairs: Array[Dictionary] = edge_pairs()
	if i < 0 or i >= pairs.size():
		return
	var a: int = int(pairs[i]["a"])
	var b: int = int(pairs[i]["b"])
	var d: Dictionary = _edge_doc(a, b)
	var on: bool = (a == pos or b == pos)
	flash_edge = i
	flash_until_ms = now_ms + (1000 if on else 250)
	var between: String = String(d["tap"])
	say(between if on else between + " — on " + faces_of(d["faces"]), now_ms)


# --- the tick -----------------------------------------------------------------------

func update(p_tick: Dictionary, now_ms: int) -> void:
	tick = p_tick
	_now_ms = now_ms
	if _dict("teach").get("state") != "finished":
		teach_why = ""
	# A sensed act committed on this tick: the chat line says so (its reason).
	for c in _list("sensed"):
		if c is Dictionary and bool((c as Dictionary).get("ok", false)):
			var cd: Dictionary = c
			say("%s → %s: %s" % [String(cd.get("act", "act")), String(cd.get("need", "")), String(cd.get("reason", ""))], now_ms)
	Frame.note_tick(self, now_ms)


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
	if state == 1:
		say("you · %s · Hexy · %s" % [_seat_side("human", seat), _seat_side("machine", seat)], now_ms)
		return
	var st: Dictionary = Frame.part_states(self)[seat]
	var node: Dictionary = NODES.get(Frame.bits_of(seat), {})
	var text: String = String(node.get("tap", st["part"]))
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
		return "Hexy · " + String(tick.ask.get("text", "The six lines are absent."))
	if state == 1 and not has_voice():
		return NO_VOICE
	return "Hexy · " + String(STATES[state - 1]["line"])


## Say one line for 4 s ('Hexy · ' added); `sticky` stays until the next tap.
func say(text: String, now_ms: int, sticky: bool = false) -> void:
	_last_said = text.trim_prefix("Hexy · ")
	_line = "Hexy · " + _last_said
	_line_until_ms = now_ms + LINE_MS
	_line_sticky = sticky
	_line_full_until_ms = 0


## The chat line now and whether it is shown whole (a tap on it).
func chat_line(now_ms: int) -> Dictionary:
	var text: String = frame_text()
	if _line != "" and (_line_sticky or now_ms < _line_until_ms):
		text = _line
	if now_ms < _line_full_until_ms:
		text = ("Hexy · " + _last_said) if _last_said != "" else frame_text()
	return {"text": text, "full": now_ms < _line_full_until_ms}


## extras repeatLine: the last line whole for 4 s.
func tap_chat_line(now_ms: int) -> void:
	_line_sticky = false
	_line = ""
	_line_full_until_ms = now_ms + LINE_MS


## extras onAnyDown: a held line stays until the next tap elsewhere.
func _tapped() -> void:
	if _line_sticky:
		_line_sticky = false
		_line = ""


## Until when something moves (a turn, a timed line, a flash, a fade).
func busy_until() -> int:
	return maxi(maxi(maxi(turn_until_ms, mode_ms + 450), maxi(maxi(_line_until_ms, _line_full_until_ms), maxi(pop_until_ms, flash_until_ms))),
		Frame.busy_until(self))


## engine.ts howLine: the first sentence of the state's how.
func how_line() -> String:
	var text: String = String(STATES[state - 1]["how"]).strip_edges()
	var re: RegEx = RegEx.new()
	re.compile("^.*?[.!?](?=\\s|$)")
	var m: RegExMatch = re.search(text)
	return m.get_string() if m != null else text


## A long press on the scene: the how, held until the next tap.
func long_press(now_ms: int) -> void:
	_tapped()
	say(how_line(), now_ms, true)


## The prompt: 'heard: {text}' (screen.chat.prompt); the text goes to the
## backend; when it has none the reason is added.
func send(text: String, now_ms: int) -> bool:
	_tapped()
	var t: String = text.strip_edges()
	if t == "":
		return false
	var r: Dictionary = act("prompt", {"text": t})
	say("heard: " + t + ("" if bool(r["ok"]) else " — " + String(r["reason"])), now_ms)
	typing = 0.0
	if state == 1:
		raise_card(now_ms, "", false)
	return true


## 02: the prompt tile's bar rises while the person types (extras onType).
func set_typing(chars: int) -> void:
	typing = minf(1.0, float(chars) / 24.0)


# --- actions: the seam to the backend ----------------------------------------------------

## Forwards to ring.act(id, args) when the ring has it; else not built. The
## reason is what the chat line says when ok is false.
func act(id: String, args: Dictionary = {}) -> Dictionary:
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
	var r: Dictionary = act(id, args)
	if bool(r["ok"]):
		if ok_line != "":
			say(ok_line, now_ms)
		return true
	say(String(r["reason"]) if String(r["reason"]) != "" else "not built: " + id, now_ms)
	return false


# --- the card (extras.ts drawComponent / raise / accept / dismiss) ----------------------

## The state's component. Shown only with a model and a card the ring raised
## (Cards.word is not built: no card today); folded per state. An override
## (keep / ask) takes its place until answered. Hidden = the row stays
## reserved (interface.css .chat-component[hidden] visibility hidden).
func card_view() -> Dictionary:
	var c: Dictionary = STATES[state - 1]["card"]
	if override.is_empty():
		# The face's own card (01's Allow all, 04's name, 06's keep): the three are
		# state-exclusive and all need an empty override.
		var own: Dictionary = MODELS[state].card(self)
		if not own.is_empty():
			return own
	if not override.is_empty():
		return {"visible": true, "kind": "choice", "text": String(override["text"]), "accept": String(override["accept"]),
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
	return bool(_dict("allow_all").get("due", false)) and not allow_folded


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
		say(ALLOW_FOLDED, now_ms)
		return true
	if not override.is_empty():
		override = {}
		return true
	_fold()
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
		say("no card — " + GAPS["card"], now_ms)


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
		return teach_save(now_ms)
	match String(c["kind"]):
		"permission":
			var r: Dictionary = _do_reason("allow_all", {}, now_ms)
			if bool(r["ok"]):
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
			ok = _do("teach_save", {"name": card_field.strip_edges()}, "saved " + card_field.strip_edges(), now_ms)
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
		if saving != "":
			return
		if bool(_do_reason("teach_discard", {}, now_ms)["ok"]):
			_draft_closed()
		card_field = ""
		teach_why = ""
		return
	match String(c["kind"]):
		"permission":
			return  # no Not now: a swipe folds it (card_swipe)
		"name":
			ok = _do("teach_discard", {}, "discarded", now_ms)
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
## The brain's encode behind teach_save takes long on a phone without the
## native brain (~28 s for a 13 s recording on the A22, GDScript fallback),
## so with defer_save (the screen sets it) a Save says "saving ..." at once
## (line + card) and runs the backend on a worker thread; poll_save() (each
## frame, from the screen) applies its answer. Meanwhile the ring does not
## tick (hexy_view.step asks saving_now()) and a second Save / Discard is
## ignored.
func teach_save(now_ms: int) -> Dictionary:
	_tapped()
	if saving != "":
		return {}
	var name: String = card_field.strip_edges()
	if defer_save and name != "":
		saving = name
		say(SAVING % name, now_ms, true)
		_save_result = {}
		_save_task = WorkerThreadPool.add_task(func(): _save_result = act("teach_save", {"name": name}), false, "hexy teach_save")
		return {"run_save": true}
	return _save_done(act("teach_save", {"name": name}), name, now_ms)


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
	var r: Dictionary = _save_result if not _save_result.is_empty() else {"ok": false, "reason": "no answer: teach_save"}
	_save_result = {}
	_save_done(r, name, now_ms)
	return true


## The backend's answer to a Save, ok or refused (see teach_save). Either
## stays on the line until the next tap.
func _save_done(r: Dictionary, name: String, now_ms: int) -> Dictionary:
	var reason: String = String(r["reason"])
	if bool(r["ok"]):
		card_field = ""
		teach_why = ""
		_draft_closed(r.get("skill"))
		say(reason if reason != "" else "saved " + name, now_ms, true)
		return {"saved": true}
	teach_why = reason if reason != "" else "not built: teach_save"
	say(teach_why, now_ms, true)
	return {"focus_field": name == ""}


## The draft closed by a Save or Discard the backend accepted: the tick this
## model holds says so until the ring's next tick (which agrees).
func _draft_closed(skill: Variant = null) -> void:
	var t: Dictionary = tick.duplicate()
	t["teach"] = null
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


# --- dials (extras.ts readDial)------------------------------------------------------------

## The three dials: absent (dashed ring, no needle, '—') or lit segments,
## needle = count of lit (world: the distance), marks on changing lines.
func dials_view() -> Array[Dictionary]:
	var x: Variant = tick.get("X")
	var h: Variant = tick.get("H")
	var d: Variant = tick.get("d")
	var moving: Variant = tick.get("moving")
	var out: Array[Dictionary] = []
	var human: Dictionary = _dial(0, h, null, null)
	if h == null:
		var n: int = 0
		for sg in human_signals():
			if _signal_value(sg) != null:
				n += 1
		human["note"] = "%d/6 lines sensed" % n
	out.append(human)
	if d != null and x != null and h != null:
		out.append(_dial(1, int(x) ^ int(h), int(d), null))
	else:
		out.append(_dial(1, null, null, null))
	var hexy: Dictionary = _dial(2, x, null, moving)
	hexy["note"] = unfed_note() if x != null else ""
	out.append(hexy)
	return out


func _dial(i: int, lit: Variant, needle: Variant, moving: Variant) -> Dictionary:
	var name: String = String(DIALS[i]["name"])
	if lit == null:
		return {"who": DIALS[i]["who"], "name": name, "absent": true, "segments": [false, false, false, false, false, false],
			"needle": null, "label": "—", "marks": ["", "", "", "", "", ""], "note": ""}
	var segs: Array[bool] = []
	var marks: Array[String] = []
	var n: int = 0
	for k in range(6):
		var on: bool = ((int(lit) >> k) & 1) == 1
		segs.append(on)
		if on:
			n += 1
		var m: String = ""
		if moving != null and ((int(moving) >> k) & 1) == 1:
			m = "×" if on else "○"
		marks.append(m)
	var nd: int = n if needle == null else int(needle)
	return {"who": DIALS[i]["who"], "name": name, "absent": false, "segments": segs, "needle": nd, "label": str(nd),
		"marks": marks, "note": ""}


## extras dial tap: the dial's value; in 08 the human / hexy dial opens its
## thresholds (the Dials sub-fold of Screen).
func tap_dial(i: int, now_ms: int) -> void:
	_tapped()
	var d: Dictionary = dials_view()[i]
	var name: String = String(DIALS[i]["name"]).capitalize()
	if bool(d["absent"]) and i == 0:
		var whys: PackedStringArray = PackedStringArray()
		for j in range(6):
			if _human_why(j) != "":
				whys.append("%s: %s" % [SENSE_KEYS[j], _human_why(j)])
		say("Human: — (%s%s)" % [d.get("note", ""), ("; " + "; ".join(whys)) if not whys.is_empty() else ""], now_ms)
	elif bool(d["absent"]):
		say("%s: — (%s)" % [name, DIALS[i]["why"]], now_ms)
	else:
		var v: Variant = [tick.get("number_H"), tick.get("d"), tick.get("number_X")][i]
		var note: String = unfed_note() if i == 2 else ""
		say(String(DIALS[i]["message"]) % str(v if v != null else d["needle"]) + (" — " + note if note != "" else ""), now_ms)
	if state == 8 and i != 1:
		var who: String = String(DIALS[i]["who"])
		dial_who = "" if dial_who == who else who
		out_open = "Screen"


## extras dialText (hold 600 ms): the six signals vs θ.
func hold_dial(i: int, now_ms: int) -> void:
	_tapped()
	dial_hold = i
	var d: Dictionary = dials_view()[i]
	if bool(d["absent"]):
		say("%s: — (%s)" % [String(DIALS[i]["name"]).capitalize(), DIALS[i]["why"]], now_ms)
		return
	var parts: PackedStringArray = PackedStringArray()
	if i == 1:
		for k in range(6):
			if bool((d["segments"] as Array)[k]):
				parts.append(str(k + 1))
		say("World: lines that differ: " + (",".join(parts) if parts.size() > 0 else "none"), now_ms)
		return
	if i == 2:
		var needs: Array = _list("needs")
		var m: int = unfed_mask()
		for j in range(6):
			var v: Variant = needs[j] if needs.size() == 6 else null
			parts.append("%s vs θ 0.5%s" % ["—" if v == null else "%.1f" % float(v),
				" (unfed)" if v != null and m != 63 and (m >> j) & 1 == 1 else ""])
		say("hexy: " + " · ".join(parts) + (" — " + UNFED if m == 63 else ""), now_ms)
		return
	var theta: Variant = tick.get("human_theta")
	var sig: Array = human_signals()
	for j in range(6):
		var sv: Variant = _signal_value(sig[j])
		parts.append("%s vs θ %s" % ["—" if sv == null else "%.1f" % float(sv), "—" if theta == null else str(theta)])
	say("human: " + " · ".join(parts), now_ms)


func release_dial() -> void:
	dial_hold = -1


# --- the faces (scripts/integration/model/<key>.gd) ---------------------------------------

## The view of the face of state n (default: the current state): its file's.
func face_view(n: int = 0) -> Dictionary:
	var k: int = state if n == 0 else n
	return MODELS[k if k >= 1 and k <= 7 else 8].view(self)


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
const SENSE_KEYS: PackedStringArray = ["sight", "sound", "body", "place", "people", "prompt"]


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
		"say":
			say(String(a["text"]), now_ms)
		_:
			var face: int = face_of_tap(id, a)
			if face > 0:
				return MODELS[face].tap(self, a, v, now_ms)
	return {}


## Runs an action and says the backend's own reason, ok or not.
func _do_reason(id: String, args: Dictionary, now_ms: int, prefix: String = "") -> Dictionary:
	var r: Dictionary = act(id, args)
	say(prefix + (String(r["reason"]) if String(r["reason"]) != "" else ("done: " + id if bool(r["ok"]) else "not built: " + id)), now_ms)
	return r


## The state title over the scene (extras onState title); none in 08, where
## the panel says OUT (the prototype draws it over the world dial).
func title() -> String:
	return "" if state == 8 else String(STATES[state - 1]["jump"])
