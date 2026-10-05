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

const LinesScript = preload("res://scripts/logic/brain/lines.gd")
const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")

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

## interface.addons.items: the six tiles of 02, one per human line.
const TILES: Array[Dictionary] = [
	{"icon": "👁️", "title": "Sight", "angle": 210},
	{"icon": "🎙️", "title": "Sound", "angle": 150},
	{"icon": "🧍", "title": "Body", "angle": 90},
	{"icon": "📍", "title": "Place", "angle": 30},
	{"icon": "🌐", "title": "People nearby", "angle": 330},
	{"icon": "⌨", "title": "Prompt", "angle": 270, "fixed": true},
]

## interface.dials: who, name, the tap message.
const DIALS: Array[Dictionary] = [
	{"who": "user", "name": "human", "message": "Human: hexagram %s", "why": "no add-on granted"},
	{"who": "relation", "name": "world", "message": "World: %s lines apart", "why": "needs human and hexy"},
	{"who": "hexy", "name": "hexy", "message": "Hexy: hexagram %s", "why": "no brain pack"},
]

## interface.json states[connect].radar.
const RADAR_WEDGES: int = 8
const RADAR_RINGS: Array[Dictionary] = [{"k": "touch", "v": 0.3}, {"k": "room", "v": 0.56}, {"k": "far", "v": 0.82}]
const RADAR_FRAME: String = "heading-up"

## extras.ts SECTIONS (07).
const SECTIONS: PackedStringArray = ["pair", "becoming", "neighbours", "symmetries", "board", "time"]
## extras.ts TRI / TRI_NAME.
const TRI: Dictionary = {"111": "☰", "110": "☱", "101": "☲", "100": "☳", "011": "☴", "010": "☵", "001": "☶", "000": "☷"}
const TRI_NAME: Dictionary = {"111": "Qian", "110": "Dui", "101": "Li", "100": "Zhen", "011": "Xun", "010": "Kan", "001": "Gen", "000": "Kun"}

## 08 (extras.ts settingsHtml order): the folds, collapsed, one open at a time.
const OUT_GROUPS: PackedStringArray = ["Brain", "Add-ons", "Connect", "Language model", "Memory", "Screen", "Leave"]
## interface.config.groups[Senses].items: the add-ons' rows.
const SENSE_ITEMS: PackedStringArray = ["Sight · camera", "Sound · microphone", "Body · motion", "Place · location",
	"People nearby · radio", "Prompt · always on"]
## interface.config.items: the knobs of the Dials sub-fold.
const KNOBS: Array[Dictionary] = [
	{"label": "δ", "sub": "band around a threshold that counts as changing", "key": "delta", "min": 0.0, "max": 0.2, "step": 0.01},
	{"label": "habit days", "sub": "days a line stays open to count as a habit", "key": "k", "min": 1.0, "max": 8.0, "step": 1.0},
	{"label": "tick", "sub": "seconds between samples", "key": "tickS", "min": 0.5, "max": 5.0, "step": 0.5},
]

## The records' absent lines (extras.ts FACES, interface.honesty.absent).
const NO_BRAIN: String = "no brain yet — download the pack"
const NO_RECORDS: String = "nothing taught yet — show me something"
const NO_RECORD_SENSE: String = "nothing to record — no add-on granted"
const NO_SEND: String = "nothing to send — no link yet"
const NO_ADDON: String = "no add-on granted"
## (B3) The prototype's empty 02 when no sense was ever granted, and its jump
## to 01 where Allow all lives (interface.json core.jump).
const NO_SENSE_YET: String = "no sense granted yet: Allow all is on 01"
const NO_SENSE_READING: String = "no sense reading yet"
const TO_HEXY: String = "01 Hexy"
const DENIED: String = "denied: open Settings"
const ALLOW_FOLDED: String = "Allow all folded for this launch; it is back at the next launch"
## The words of each sense's tile tap (AC-S03: '{source}: {last reading} ·
## feeds {lines} · {always on | only during ...}'), by add-on key.
const TILE_FEEDS: Dictionary = {
	"sight": ["camera", "no line yet", "only during a shared shot"],
	"sound": ["microphone", "no line yet", "only during a sound skill or a shared act"],
	"body": ["motion and compass", "the brain", "always on"],
	"place": ["coarse place", "seeking", "only to tell a place never visited; no place leaves the phone"],
	"people": ["the mesh", "company", "always on, by itself"],
	"prompt": ["the typed chat", "no line", "while the person types"],
}
const NO_PEERS: String = "no Hexy near"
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
const TEACH_NEEDS_LABEL: String = "skill tag:"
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
	return maxi(maxi(turn_until_ms, mode_ms + 450), maxi(maxi(_line_until_ms, _line_full_until_ms), maxi(pop_until_ms, flash_until_ms)))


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
	if override.is_empty() and state == 1 and allow_due():
		var a: Dictionary = _dict("allow_all")
		return {"visible": true, "kind": "permission", "text": String(a.get("text", "")), "sub": String(a.get("line2", "")),
			"accept": String(a.get("accept", "Allow all")), "dismiss": "", "field": false, "swipe": true}
	if override.is_empty() and state == 6:
		for e in _list("events"):
			if e is Dictionary and String(e.get("dir", "")) == "in" and String(e.get("state", "")) == "offered":
				return {"visible": true, "kind": "keep", "text": "Keep %s from %s?" % [e.get("item", ""), e.get("peer_name", "")],
					"accept": "Keep", "dismiss": "Refuse", "field": false, "event": String(e.get("id", ""))}
	if override.is_empty() and state == 4 and _dict("teach").get("state") == "finished":
		# A refused Save keeps the backend's reason on the card, next to Save.
		return {"visible": true, "kind": "name", "text": "%d steps recorded · what is this called?" % int(_dict("teach").get("steps", 0)),
			"accept": "Save", "dismiss": "Discard", "field": true, "why": (SAVING % saving) if saving != "" else teach_why}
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
	if String(c["kind"]) == "keep":
		_do_reason("share_keep", {"event": String(c["event"])}, now_ms)
		return {}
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
		"step":
			ok = _do("learn_done", {}, "", now_ms)
		"name":
			if card_field.strip_edges() == "":
				return {"focus_field": true}
			ok = _do("teach_save", {"name": card_field.strip_edges()}, "saved " + card_field.strip_edges(), now_ms)
		"person":
			ok = _do("link_request", {"peer": peer}, "", now_ms)
		"offer":
			ok = _do("share_send", {"record": _record_name(picked), "peer": to_peer}, "", now_ms)
		"choice":
			say("kept", now_ms)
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
	if String(c["kind"]) == "keep":
		_do_reason("share_refuse", {"event": String(c["event"])}, now_ms)
		return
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
		"step":
			ok = _do("learn_skip", {}, "", now_ms)
		"name":
			ok = _do("teach_discard", {}, "discarded", now_ms)
		"offer":
			say("kept", now_ms)
		"choice":
			ok = _do("setting_set", {"key": "reset", "value": true}, "reset", now_ms)
	if ok:
		_fold()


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


# --- the faces (extras.ts FACES over the ring's real fields) ----------------------------

## The view of the face of state n (default: the current state).
func face_view(n: int = 0) -> Dictionary:
	match (state if n == 0 else n):
		1: return _core_view()
		2: return _hexagon_view()
		3: return _match_view()
		4: return _record_view()
		5: return _radar_view()
		6: return _exchange_view()
		7: return _iching_view()
	return _settings_view()


## The acts the body add-on is holding toward a receipt (actions.held,
## read through the ring: {rule: seconds}) with each rule's hold.
func acts_progress() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var acts: Object = ring.get("actions") if ring != null and is_instance_valid(ring) else null
	if acts == null:
		return out
	var held: Object = acts.get("held")
	if held == null or not held.has_method("holding"):
		return out
	var running: Dictionary = held.call("holding", _now_ms)
	var hold: Dictionary = held.get("hold_s") if held.get("hold_s") is Dictionary else {}
	for rule in running:
		var need: String = "body" if String(rule) == "walk" else "focus"
		out.append({"rule": String(rule), "need": need, "s": float(running[rule]), "of": float(hold.get(rule, 0))})
	return out


## 01 core: struts lit by the hexy lines, dashed without the brain pack (with
## its reason from packs); under it what is fed, the acts on their way to a
## receipt and the receipts so far.
func _core_view() -> Dictionary:
	var x: Variant = tick.get("X")
	var needs: Array = _list("needs")
	var fed: Array = _list("fed")
	var brain: bool = has_brain()
	var struts: Array[Dictionary] = []
	for i in range(6):
		var v: Variant = needs[i] if needs.size() == 6 else null
		struts.append({"need": STRUTS[i]["need"], "chemistry": STRUTS[i]["chemistry"], "value": v,
			"lit": x != null and ((int(x) >> i) & 1) == 1, "absent": not brain,
			"unfed": fed.size() == 6 and fed[i] != true})
	var notes: PackedStringArray = PackedStringArray()
	var fed_names: PackedStringArray = PackedStringArray()
	for i in range(mini(6, fed.size())):
		if fed[i] == true:
			fed_names.append(String(STRUTS[i]["need"]))
	if x != null:
		notes.append(UNFED if fed_names.is_empty() else "fed: " + ", ".join(fed_names))
	for a in acts_progress():
		notes.append("%s %ds of %ds → %s" % [a["rule"], int(a["s"]), int(a["of"]), a["need"]])
	var rc: Variant = tick.get("receipts_count")
	notes.append("receipts %s" % ("—" if rc == null else str(rc)))
	var pack: String = String(_dict("packs").get("brain", ""))
	return {"kind": "core", "struts": struts, "absent": not brain, "dashed": not brain,
		"line": "" if brain else NO_BRAIN, "button": "" if brain else "Download pack",
		"why": "" if brain else (pack if pack != "" else "brain tier: %s" % str(tick.get("tier"))),
		"unfed_note": unfed_note(), "notes": notes}


## The add-on keys of the six lines (Senses.ADDON_LINES; grants keys).
const SENSE_KEYS: PackedStringArray = ["sight", "sound", "body", "place", "people", "prompt"]


func _human_why(i: int) -> String:
	var why: Array = _list("human_why")
	if i < why.size() and why[i] != null:
		return String(why[i])
	return ""


## 02 hexagon (B3): the six tiles the prototype draws, each with its bar and
## its foot: a live reading (the bar and its value), "denied: open Settings"
## (asked, not granted: a tap opens Android's page), "no reader in this
## build", "unknown" (not granted, no Allow all tap on record: Allow all on
## 01; the OS's history is not known here), or the backend's few words
## ("closed": the microphone outside a sound skill or a shared act). No Allow
## all here: with no sense ever granted the centre says so and jumps to 01.
func _hexagon_view() -> Dictionary:
	var sig: Array = human_signals()
	var grants: Dictionary = _dict("grants")
	var perms: Dictionary = _dict("permissions")
	var tiles: Array[Dictionary] = []
	var not_granted: PackedStringArray = PackedStringArray()
	var denied: PackedStringArray = PackedStringArray()
	var any: bool = false
	for i in range(6):
		var t: Dictionary = TILES[i]
		var key: String = SENSE_KEYS[i]
		var fixed: bool = t.get("fixed", false)
		var v: Variant = _signal_value(sig[i])
		var g: Variant = grants.get(key)
		var perm: String = String(perms.get(key, ""))
		var why: String = _human_why(i)
		var status: String = "live"
		var foot: String = ""
		if v != null:
			foot = "%.1f" % float(v)
		elif perm == "denied":
			status = "denied"
			foot = DENIED
		elif perm == "asked":
			status = "asked"
			foot = "asked"
		elif perm == "no reader":
			status = "none"
			foot = "no reader in this build" if g == null and key == "sight" else "no reader on this device"
		elif perm == "unknown":
			status = "unknown"
			foot = "unknown"
		else:
			status = "why"
			foot = _short_why(why, g)
		if g == false:
			not_granted.append(key)
		if status == "denied":
			denied.append(key)
		if v != null and not fixed:
			any = true  # the prompt always reads (0 while nobody types): not a sense
		var level: float = clampf(float(v), 0.0, 1.0) if v != null else 0.0
		if fixed:
			level = maxf(typing, level)
		tiles.append({"icon": t["icon"], "title": t["title"], "angle": t["angle"], "line": i + 1, "need": STRUTS[i]["need"],
			"key": key, "fixed": fixed, "on": v != null or (fixed and g == true), "level": level, "value": v, "grant": g,
			"permission": perm, "status": status, "why": why, "hint": foot, "foot": foot})
	var line: String = ""
	var button: String = ""
	if not any:
		var never: bool = bool(_dict("allow_all").get("due", false))
		line = NO_SENSE_YET if never else NO_SENSE_READING
		button = TO_HEXY if never else ""
	return {"kind": "hexagon", "tiles": tiles, "absent": not any, "line": line, "button": button, "jump": 1,
		"not_granted": not_granted, "denied": denied, "why": "" if any else GAPS["addon_lines"]}


## A tile's tap line (AC-S03): '{source}: {last reading} · feeds {lines} ·
## {always on | only during ...}', or why it reads nothing.
func tile_line(i: int) -> String:
	var t: Dictionary = (_hexagon_view()["tiles"] as Array)[i]
	var key: String = String(t["key"])
	var f: Array = TILE_FEEDS.get(key, [key, "—", ""]).duplicate()
	var feeds: PackedStringArray = PackedStringArray()
	var rows: Array = _list("line_tiles")
	if rows.is_empty(): rows = STRUTS
	for row: Dictionary in rows:
		if key in row.get("sources", []): feeds.append(String(row.key))
	f[1] = ", ".join(feeds) if not feeds.is_empty() else "no line"
	var reading: String = ""
	match String(t["status"]):
		"live":
			reading = _reading_words(key, float(t["value"]))
		"denied":
			return "%s: %s" % [String(t["title"]).to_lower(), DENIED]
		"unknown":
			return "%s: unknown · Allow all is on 01" % String(t["title"]).to_lower()
		"asked":
			return "%s: %s" % [String(t["title"]).to_lower(), String(t["why"])]
		"none":
			reading = String(t["foot"])
		_:
			reading = String(t["why"]) if String(t["why"]) != "" else "no reading"
	return "%s: %s · feeds %s · %s" % [f[0], reading, f[1], f[2]]


## A live reading in the tile's own words.
func _reading_words(key: String, v: float) -> String:
	match key:
		"place":
			return "a place never visited" if v >= 0.5 else "a place visited before"
		"body":
			return "moving %.1f" % v if v >= 0.5 else "still %.1f" % v
	return "%.1f" % v


## The few words a tile shows for its reason.
static func _short_why(why: String, grant: Variant) -> String:
	if why == "":
		return "—"
	if grant == null:
		return "not in build"
	if why.begins_with("closed"):
		return "closed"
	if why.contains("no coarse fix"):
		return "no fix yet"
	if why.contains("Allow all") or why.contains("not allowed") or why.contains("denied"):
		return "allow"
	if why.contains("stale"):
		return "stale"
	return "no reading"


func _record_name(i: int) -> String:
	var recs: Array = _list("records")
	if recs.is_empty():
		return ""
	var r: Variant = recs[clampi(i, 0, recs.size() - 1)]
	return String((r as Dictionary).get("name", "")) if r is Dictionary else str(r)


## 03 match: nothing taught -> the empty ring + Teach; skills -> the list to
## start one; practising -> skill · step i/n, match, held, Done and Skip.
func _match_view() -> Dictionary:
	var skills: Array = _list("skills")
	var learn: Variant = tick.get("learn")
	if not (learn is Dictionary) and skills.is_empty():
		return {"kind": "match", "absent": true, "line": NO_RECORDS, "button": "Teach", "jump": 4, "why": GAPS["memory"]}
	if learn is Dictionary:
		var l: Dictionary = learn
		var steps: int = maxi(1, int(l.get("steps", 1)))
		var m: Variant = l.get("match")
		return {"kind": "match", "absent": false, "practising": true, "name": String(l.get("skill", "")), "steps": steps,
			"step": clampi(int(l.get("step", 1)), 1, steps), "done": clampi(int(l.get("step", 1)) - 1, 0, steps),
			"match": null if m == null else clampf(float(m), 0.0, 1.0), "held_s": float(l.get("held_s", 0.0)),
			"why": l.get("why"), "skills": skills}
	return {"kind": "match", "absent": false, "practising": false, "skills": skills}


## 04 record: pick the need, record, pause cuts a step, finish, name.
func _record_view() -> Dictionary:
	var teach: Variant = tick.get("teach")
	var t: Dictionary = teach if teach is Dictionary else {}
	var st: String = String(t.get("state", ""))
	if t.is_empty() and not human_here():
		return {"kind": "record", "absent": true, "line": NO_RECORD_SENSE, "button": "Allow all", "why": GAPS["recorder"]}
	var need: String = String(t.get("need", teach_need))
	var senses: Array = t.get("senses", []) if t.get("senses") is Array else []
	return {"kind": "record", "absent": false, "state": st, "recording": st == "recording", "need": need,
		"needs": STRUTS.map(func(s): return String(s["need"])), "elapsed": t.get("elapsed_s"),
		"steps": int(t.get("steps", 0)), "senses": senses, "off": rec_off.duplicate(),
		"needs_label": TEACH_NEEDS_LABEL, "hint": _record_hint(st, senses)}


## 04: what the recorder takes in, in plain words -- the draft's own senses,
## else the ones reading now (the backend records the live body / sound rows).
func _record_hint(st: String, senses: Array) -> String:
	var src: Array = senses
	if st == "":
		src = []
		if _signal_value(human_signals()[2]) != null:
			src.append("body")
		if _signal_value(human_signals()[1]) != null:
			src.append("sound")
	var words: PackedStringArray = PackedStringArray()
	for s in src:
		words.append({"body": "movement", "sound": "sound"}.get(String(s), String(s)))
	if words.is_empty():
		return "records movement or sound — none is reading now"
	return "%s %s · pause cuts a step" % ["recording" if st == "recording" else "records", " and ".join(words)]


## 05 radar: the rings and the peers heard (no bearing: listed, not placed),
## linked or near. (b6w) No tap opens the mesh: while it is not on, where the
## button was stands its state as a reading (waiting / absent) with why; when
## the reason is a permission not granted, the one handle there is Allow all
## (the same request as 01's card).
func _radar_view() -> Dictionary:
	var mesh: Dictionary = _dict("mesh")
	var st: String = String(mesh.get("state", "absent"))
	var on: bool = st == "on"
	var allow: bool = not on and mesh.get("allow") == true
	var peers: Array = _list("peers")
	return {"kind": "radar", "absent": peers.is_empty(), "wedges": RADAR_WEDGES, "rings": RADAR_RINGS,
		"heading": tick.get("heading"), "peers": peers, "mesh_on": on, "mesh_state": st, "allow": allow,
		"mesh_why": String(mesh.get("why", "")) if mesh.get("why") != null else "",
		"line": NO_PEERS if peers.is_empty() else "", "button": String(_dict("allow_all").get("accept", "Allow all")) if allow else "",
		"why": GAPS["heading"]}


## 06 exchange: a record to send, the peer to send it to, the exchanges and
## their states; offers that came in, to keep or refuse.
func _exchange_view() -> Dictionary:
	var recs: Array = _list("records")
	var peers: Array = _list("peers")
	var events: Array = _list("events")
	if recs.is_empty() and peers.is_empty() and events.is_empty():
		return {"kind": "exchange", "absent": true, "line": NO_SEND, "button": "Connect", "jump": 5,
			"why": GAPS["memory"] + "; " + GAPS["peers"]}
	var incoming: Array = events.filter(func(e): return e is Dictionary and String(e.get("dir", "")) == "in" and String(e.get("state", "")) == "offered")
	var mesh_on: bool = String(_dict("mesh").get("state", "off")) == "on"
	return {"kind": "exchange", "absent": false, "record": _record_name(picked), "records": recs.size(), "peers": peers,
		"to": to_peer, "events": events, "incoming": incoming, "mesh_on": mesh_on,
		"mesh_why": String(_dict("mesh").get("why", "")) if _dict("mesh").get("why") != null else ""}


## 07 iching: the pair (human, hexy), the neighbours of hexy, and -- once the
## journal holds receipts -- the time section: the receipts, newest first.
func _iching_view() -> Dictionary:
	var x: Variant = tick.get("X")
	var h: Variant = tick.get("H")
	var moving: Variant = tick.get("moving")
	var neighbours: Array[Dictionary] = []
	for i in range(6):
		var nb: Dictionary = {"line": i + 1, "need": STRUTS[i]["need"]}
		if x != null:
			var b: int = int(x) ^ (1 << i)
			nb["bits"] = b
			nb["number"] = KingWenScript.number(b)
			nb["name"] = KingWenScript.name(b)
		neighbours.append(nb)
	var drawn: PackedStringArray = ["pair", "neighbours"]
	var history: Array = receipts_history()
	if not history.is_empty():
		drawn.append("time")
	return {"kind": "iching", "absent": x == null and h == null,
		"H": _figure(h, null), "X": _figure(x, moving), "neighbours": neighbours, "drawn": drawn,
		"section": clampi(section, 0, drawn.size() - 1), "unfed_note": unfed_note(), "history": history,
		"journal": "journal empty" if history.is_empty() else "%d receipts" % int(tick.get("receipts_count", history.size()))}


## The journal's receipts, newest first (read through the ring), at most 6.
func receipts_history() -> Array:
	var out: Array = []
	if ring == null or not is_instance_valid(ring):
		var rows: Variant = tick.get("receipts")
		return (rows as Array).slice(0, 6) if rows is Array else out
	var rc: Object = ring.get("receipts")
	if rc == null:
		return out
	var recs: Array = rc.get("records") if rc.get("records") is Array else []
	for i in range(recs.size() - 1, maxi(-1, recs.size() - 7), -1):
		var r: Dictionary = recs[i] if recs[i] is Dictionary else {}
		out.append({"act": String(r.get("act", "")), "need": String(r.get("need", "")), "applied": r.get("applied", false) == true,
			"day": String(r.get("day", ""))})
	return out


func _figure(b: Variant, moving: Variant) -> Variant:
	if b == null:
		return null
	var v: int = int(b)
	return {"bits": v, "number": KingWenScript.number(v), "name": KingWenScript.name(v),
		"lower": _tri3(v & 7), "upper": _tri3((v >> 3) & 7),
		"moving": 0 if moving == null else int(moving)}


## A trigram (3 bits, line 1 lowest) as extras.ts TRI keys ("111" bottom→top).
static func _tri3(t: int) -> String:
	return "%d%d%d" % [t & 1, (t >> 1) & 1, (t >> 2) & 1]


func _peer_id(name_or_id: String) -> String:
	for p in _list("peers"):
		if p is Dictionary and (String(p.get("id", "")) == name_or_id or String(p.get("name", "")) == name_or_id):
			return String(p.get("id", name_or_id))
	return name_or_id


# --- face taps (extras.ts onClick / faceTap) ------------------------------------------------

## One entry for every face target: `a` = {do, ...} from the face's hit list.
## Returns {focus_prompt: true} when the prompt should take focus.
func face_tap(a: Dictionary, now_ms: int) -> Dictionary:
	_tapped()
	var v: Dictionary = face_view()
	match String(a.get("do", "")):
		"download":
			_do("download", {"pack": String(a.get("pack", "brain"))}, "downloading the %s pack" % String(a.get("pack", "brain")), now_ms)
		"allow":
			_do_reason("allow_all", {}, now_ms)
		"jump":
			go(int(a["n"]), now_ms)
		"raise":
			raise_card(now_ms, String(a.get("peer", "")), false)
		"strut":
			var s: Dictionary = (_core_view()["struts"] as Array)[int(a["i"])]
			if not has_brain() or s["value"] == null:
				say("%s: — (%s)" % [s["need"], "no brain pack" if not has_brain() else "no needs on the tick"], now_ms)
			else:
				say("%s: %.1f (%s)%s" % [s["need"], float(s["value"]), s["chemistry"], " — unfed since launch" if s["unfed"] else ""], now_ms)
		"anchor":
			toggle_core(now_ms)
		# 02
		"tile":
			var t: Dictionary = (v["tiles"] as Array)[int(a["i"])]
			if bool(t["fixed"]):
				return {"focus_prompt": true}
			if String(t["status"]) == "denied":
				# Android's page for the app (a native door); the line names the state.
				act("open_settings")
			say(tile_line(int(a["i"])), now_ms)
		"bar":
			var t2: Dictionary = (v["tiles"] as Array)[int(a["i"])]
			var th: Variant = tick.get("human_theta")
			say("%s: — (%s)" % [String(t2["title"]).to_lower(), String(t2["why"]) if String(t2["why"]) != "" else "no reading"] if t2["value"] == null
				else "%s = %.1f vs θ %s" % [t2["title"], float(t2["value"]), str(th) if th != null else "—"], now_ms)
		"install":
			go(6, now_ms)
			say("no Hexy near to give an add-on", now_ms)
		# 03
		"skill":
			var row: Dictionary = a.get("row", {})
			if row.get("available") == false:
				say("%s: — (%s)" % [row.get("name", ""), str(row.get("why", ""))], now_ms)
			else:
				_do_reason("learn_start", {"skill": String(row.get("name", ""))}, now_ms)
		"learn_done":
			_do_reason("learn_done", {}, now_ms)
		"learn_skip":
			_do_reason("learn_skip", {}, now_ms)
		"dot":
			var i: int = int(a["i"])
			var done: int = int(v.get("done", 0))
			say("step %d %s" % [i + 1, "done" if i < done else ("now" if i == done else "later")], now_ms)
		"match":
			var why: Variant = v.get("why")
			say("match = PAM − PPL1 on the KC code; pass ≥ 0.7 for 2 s" + (" — %s" % str(why) if why != null else ""), now_ms)
		"ring":
			if a.has("ring"):
				say("ring %s = %.2f" % [a["ring"], float(a["v"])], now_ms)
			else:
				say("%s: step %d of %d" % [v.get("name", ""), int(v.get("step", 0)), int(v.get("steps", 0))], now_ms)
		# 04
		"need":
			teach_need = String(a["need"])
			say("this skill will restore %s" % teach_need, now_ms)
		"rec":
			var st: String = String(v.get("state", ""))
			if st == "recording":
				_do_reason("teach_pause", {}, now_ms)
			elif st == "paused":
				_do_reason("teach_resume", {}, now_ms)
			elif st == "":
				_do_reason("teach_start", {"need": String(v.get("need", teach_need))}, now_ms)
			else:
				say("finished: name it in the card, or discard", now_ms)
		"teach_finish":
			_do_reason("teach_finish", {}, now_ms)
		"teach_discard":
			if bool(_do_reason("teach_discard", {}, now_ms)["ok"]):
				_draft_closed()
				card_field = ""
				teach_why = ""
		"mark":
			say("step %d" % int(a["k"]), now_ms)
		"chip":
			var sense: String = String(a["sense"])
			var at: int = rec_off.find(sense)
			if at >= 0:
				rec_off.remove_at(at)
			else:
				rec_off.append(sense)
			say("%s %s for this record" % [sense, "on" if at >= 0 else "off"], now_ms)
		"trace":
			say("recording: pause cuts a step", now_ms)
		# 05
		"heading":
			say("heading %s°" % str(tick.get("heading")), now_ms)
		"me":
			say("you; frame %s" % String(settings.get("radar frame", RADAR_FRAME)), now_ms)
		"peer":
			var pid: String = _peer_id(String(a.get("name", "")))
			_do_reason("link_request", {"peer": pid}, now_ms)
		# 06
		"pick":
			var n_rec: int = maxi(1, _list("records").size())
			picked = (picked + 1) % n_rec
			say(_record_name(picked), now_ms)
		"to":
			var nm: String = String(a.get("name", ""))
			if a.get("linked", false) != true:
				_do_reason("link_request", {"peer": _peer_id(nm)}, now_ms)
			else:
				to_peer = nm
				peer = nm
				say("to %s" % nm, now_ms)
		"arrow", "send":
			if _record_name(picked) == "":
				say("nothing to send: teach a skill first (04)", now_ms)
			elif to_peer == "":
				say("pick a linked Hexy to send to", now_ms)
			else:
				_do_reason("share_send", {"record": _record_name(picked), "peer": _peer_id(to_peer)}, now_ms)
		"state":
			var ev: Dictionary = a.get("event", {})
			say("%s %s %s: %s%s" % [ev.get("item", ""), "to" if String(ev.get("dir", "")) == "out" else "from", ev.get("peer_name", ""),
				ev.get("state", ""), (" — " + str(ev.get("why"))) if ev.get("why") != null else ""], now_ms)
		"incoming":
			var item: Dictionary = a.get("event", {})
			override = {"text": "Keep %s from %s?" % [item.get("item", ""), item.get("peer_name", "")], "accept": "Keep", "dismiss": "Refuse",
				"yes_act": "share_keep", "no_act": "share_refuse", "args": {"event": item.get("id", "")}}
		# 07
		"goto":
			var sec: String = String(a["sec"])
			var drawn: PackedStringArray = v.get("drawn", PackedStringArray())
			var at2: int = drawn.find(sec)
			if at2 < 0:
				say("%s: — (journal empty)" % sec, now_ms)
			else:
				section = at2
		"scroll":
			var dr: PackedStringArray = v.get("drawn", PackedStringArray())
			var by: int = int(a["by"])
			# At the first / last section a swipe leaves the face (the
			# prototype's [data-scroll] would trap the person in 07).
			if (by < 0 and section <= 0) or (by > 0 and section >= dr.size() - 1):
				section = 0
				flip_time(-1.0 if by > 0 else 1.0, now_ms)
			else:
				section = clampi(section + by, 0, dr.size() - 1)
		"hline":
			var f: Variant = v[String(a["who"])]
			var li: int = int(a["i"])
			var words: String = hline_words(f, li)
			if words == "":
				say("line %d: — (%s)" % [li + 1, _human_why(li) if String(a["who"]) == "H" and _human_why(li) != "" else "no hexagram yet"], now_ms)
			else:
				say("line %d: %s" % [li + 1, words], now_ms)
		"tri":
			say("%s = lines %s" % [a["name"], a["lines"]], now_ms)
		"kw":
			var f2: Variant = v[String(a["who"])]
			say("— (no hexagram yet)" if f2 == null else "#%d %s" % [int(f2["number"]), f2["name"]], now_ms)
		"nbr":
			if not hexy_here():
				say("%s: — (no brain pack)" % a["need"], now_ms)
			else:
				raise_card(now_ms, "", false)
		"receipt":
			var rr: Dictionary = a.get("row", {})
			say("%s → %s%s" % [rr.get("act", ""), rr.get("need", ""), " (applied)" if rr.get("applied", false) else ""], now_ms)
		"say":
			say(String(a["text"]), now_ms)
	return {}


## A figure's line i (0 = line 1) in words: "yang" or "yin", ", changing" when
## its moving mask says so. "" when the figure or its bits are absent: absent
## bits are no figure, never figure zero (every line yin).
static func hline_words(f: Variant, li: int) -> String:
	if not (f is Dictionary) or (f as Dictionary).get("bits") == null:
		return ""
	var fig: Dictionary = f
	var yang: bool = ((int(fig["bits"]) >> li) & 1) == 1
	var moving: Variant = fig.get("moving")
	var ch: bool = moving != null and ((int(moving) >> li) & 1) == 1
	return ("yang" if yang else "yin") + (", changing" if ch else "")


## Runs an action and says the backend's own reason, ok or not.
func _do_reason(id: String, args: Dictionary, now_ms: int, prefix: String = "") -> Dictionary:
	var r: Dictionary = act(id, args)
	say(prefix + (String(r["reason"]) if String(r["reason"]) != "" else ("done: " + id if bool(r["ok"]) else "not built: " + id)), now_ms)
	return r


# --- 08 settings (extras.ts settingsHtml) ---------------------------------------------------

## The settings: the alignment line, then the folds, one open at a time.
func _settings_view() -> Dictionary:
	var d: Variant = tick.get("d")
	var groups: Array[Dictionary] = []
	for g in OUT_GROUPS:
		groups.append({"title": g, "open": g == out_open, "items": _group_items(g) if g == out_open else []})
	return {"kind": "settings", "align": "d " + ("—" if d == null else str(d)), "groups": groups, "dial_who": dial_who}


## A shown value: the config drawer's when it has the key, else what the
## backend accepted, else unknown (null).
func setting(key: String) -> Variant:
	if config != null and is_instance_valid(config) and not (config.call("row", key) as Dictionary).is_empty():
		return config.call("get_value", key)
	return settings.get(key)


## A config drawer row as a control (slider / switch), or {} when absent.
func _cfg_item(key: String, label: String) -> Dictionary:
	if config == null or not is_instance_valid(config):
		return {}
	var row: Dictionary = config.call("row", key)
	if row.is_empty():
		return {}
	if String(row.get("type", "")) == "bool":
		return {"type": "switch", "label": label, "sub": key, "key": key, "on": config.call("get_value", key), "disabled": false}
	return {"type": "slider", "label": label, "sub": key, "key": key, "value": config.call("get_value", key),
		"min": float(row.get("min", 0.0)), "max": float(row.get("max", 1.0)), "step": maxf(0.0001, float(row.get("step", 1.0)))}


func _group_items(g: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var packs: Dictionary = _dict("packs")
	match g:
		"Brain":
			out.append({"type": "row", "label": "tier", "sub": "ffbrain: connectome pack or sketch",
				"value": "—" if tick.get("tier") == null else str(tick.get("tier"))})
			out.append({"type": "row", "label": "pack", "sub": str(packs.get("brain", "ffbrain-flywire-v2 hash")),
				"value": "present" if String(packs.get("brain", "")) == "present" else "—"})
			out.append({"type": "row", "label": "needs", "sub": "six lines from their cells", "value": "DA · NPF · OA · 5-HT · ACh · Fru"})
			# The pack on the device: nothing to download.
			if String(packs.get("brain", "")) != "present":
				out.append({"type": "act", "label": "Download", "do": "download", "pack": "brain"})
		"Add-ons":
			# (B3) Each sense's permission state (granted · denied: open
			# Settings · unknown: Allow all on 01 · no reader), and a
			# denied one's own "open Settings". No Allow all here: it lives on 01.
			var grants: Dictionary = _dict("grants")
			var perms: Dictionary = _dict("permissions")
			for i in range(6):
				var gv: Variant = grants.get(SENSE_KEYS[i])
				var perm: String = String(perms.get(SENSE_KEYS[i], ""))
				var v: Variant = _signal_value(human_signals()[i])
				var st: String = {"denied": DENIED, "unknown": "unknown: Allow all on 01", "asked": "asked: Android's dialog is open",
					"no reader": "no reader in this build" if i == 0 else "no reader on this device"}.get(perm, perm)
				var sub: String = (st + " · " if st != "" else "") + (("reading %.1f" % float(v)) if v != null else (_human_why(i) if _human_why(i) != "" and perm in ["granted", "built in"] else "—"))
				out.append({"type": "switch", "label": SENSE_ITEMS[i], "key": "sense-%d" % i, "on": gv,
					"disabled": true, "sub": sub, "denied": perm == "denied"})
				if perm == "denied":
					out.append({"type": "act", "label": "open Settings", "do": "open_settings", "sense": SENSE_KEYS[i]})
		"Connect":
			var mesh: Dictionary = _dict("mesh")
			out.append({"type": "row", "label": "mesh", "sub": str(mesh.get("why", "")) if mesh.get("why") != null else "Nearby",
				"value": str(mesh.get("state", "—"))})
			for k in [["mesh.link_after_s", "link after (s)"], ["mesh.link_receipts_per_day", "link receipts a day"], ["mesh.q6_on_wire", "Q6 on the wire"]]:
				var it: Dictionary = _cfg_item(String(k[0]), String(k[1]))
				if not it.is_empty():
					out.append(it)
			out.append({"type": "select", "label": "radar frame", "key": "radar frame", "choices": ["heading-up", "north-up"],
				"value": setting("radar frame")})
		"Language model":
			out.append({"type": "row", "label": "voice pack", "sub": str(packs.get("voice", "")),
				"value": "present" if String(packs.get("voice", "")) == "present" else "—"})
			out.append({"type": "row", "label": "Qwen", "sub": str(tick.get("voice_why", "")) if tick.get("voice_why") != null else "",
				"value": "loaded" if has_voice() else "unavailable"})
			if String(packs.get("voice", "")) != "present":
				out.append({"type": "act", "label": "Download", "do": "download", "pack": "voice"})
		"Memory":
			var recs: Array = _list("records")
			out.append({"type": "row", "label": "records", "sub": "skills taught or kept", "value": str(recs.size()) if not recs.is_empty() else "—"})
			out.append({"type": "row", "label": "receipts", "sub": "sensed acts committed", "value": str(tick.get("receipts_count", "—"))})
			out.append({"type": "act", "label": "export all records", "do": "export"})
			out.append({"type": "act", "label": "clear records", "do": "clear", "danger": true})
		"Screen":
			out.append({"type": "fold", "label": "Dials", "open": dial_who != ""})
			if dial_who != "":
				out.append({"type": "row", "label": ("human" if dial_who == "user" else "hexy") + " θ", "sub": "", "value": ""})
				for i in range(6):
					out.append({"type": "slider", "label": str(i + 1), "key": "%s θ%d" % [dial_who, i + 1],
						"value": setting("%s θ%d" % [dial_who, i + 1]), "min": 0.0, "max": 1.0, "step": 0.05})
			else:
				out.append({"type": "note", "label": "human thresholds θ1–θ6 (tap the human dial)"})
				out.append({"type": "note", "label": "hexy thresholds θ1–θ6 (tap the hexy dial)"})
			for k3 in [["acts.body_hold_s", "walk hold (s)"]]:
				var it3: Dictionary = _cfg_item(String(k3[0]), String(k3[1]))
				if not it3.is_empty():
					out.append(it3)
			out.append({"type": "switch", "label": "motion: core breathes, cube turns smoothly",
				"key": "motion: core breathes, cube turns smoothly", "on": setting("motion: core breathes, cube turns smoothly"), "disabled": false})
			out.append({"type": "switch", "label": "reduce motion", "key": "reduce motion", "on": setting("reduce motion"), "disabled": false})
		"Leave":
			out.append({"type": "act", "label": "Back", "do": "back"})
			out.append({"type": "act", "label": "Close", "do": "close"})
	return out


## A fold tapped: open it (others close) or close it.
func tap_fold(g: String) -> void:
	_tapped()
	out_open = "" if out_open == g else g


## The Dials sub-fold inside Screen.
func tap_subfold(now_ms: int) -> void:
	_tapped()
	if dial_who == "":
		say("tap the human or hexy dial for its thresholds", now_ms)
	else:
		dial_who = ""


## A settings control changed: through setting_set; shown only if accepted.
func set_setting(key: String, value: Variant, now_ms: int) -> bool:
	_tapped()
	var r: Dictionary = _do_reason("setting_set", {"key": key, "value": value}, now_ms)
	if bool(r["ok"]):
		settings[key] = value
	return bool(r["ok"])


## 08 buttons (extras .config-act / data-do).
func out_act(item: Dictionary, now_ms: int) -> void:
	_tapped()
	match String(item.get("do", "")):
		"download":
			_do("download", {"pack": String(item.get("pack", ""))}, "downloading the %s pack" % String(item.get("pack", "")), now_ms)
		"allow":
			_do_reason("allow_all", {}, now_ms)
		"open_settings":
			act("open_settings")
			say("%s: %s" % [String(item.get("sense", "")), DENIED] if String(item.get("sense", "")) != "" else DENIED, now_ms)
		"export", "clear":
			var what: String = String(item["do"])
			if _list("records").is_empty():
				say("nothing to %s — no records" % what, now_ms)
			else:
				override = {"text": "%s all records?" % what.capitalize(), "accept": "Yes", "dismiss": "No",
					"yes_act": what, "no_line": "%s cancelled" % what}
		"back":
			var r: Dictionary = act("leave")
			var prev: int = came_from
			exit_config(now_ms)
			if prev >= 1 and prev != 8:
				go(prev, now_ms)
			say(String(r["reason"]), now_ms)
		"close":
			var r2: Dictionary = act("leave")
			exit_config(now_ms)
			say(String(r2["reason"]), now_ms)


## The ✕ of the settings panel.
func close_config(now_ms: int) -> void:
	_tapped()
	exit_config(now_ms)


## The state title over the scene (extras onState title); none in 08, where
## the panel says OUT (the prototype draws it over the world dial).
func title() -> String:
	return "" if state == 8 else String(STATES[state - 1]["jump"])
