extends RefCounted
## THE SCREEN MODEL (s6 screen): where the person is on the cube and what each
## of the eight states shows, as plain data. No Node, no drawing: ui/ draws
## what this answers and hands every gesture back here. The UI talks to this
## and to nothing in scripts/logic/ (tests/test_layers.gd, layer "ui").
##
## SOURCE OF EVERY CONSTANT: sdlc/hexy/design/interface.json (states, faces,
## axes, nodes, edges, dials, core.struts, addons.items, chat, screen) and
## wireframes.json (the corner placement per face, cards 01..08). Text the
## records give is copied verbatim; nothing here is a reading.
##
## THE CUBE. Three bits time . reach . giving (interface.bits). The person's
## corner = `bits`; every face fixes one bit (live time=1, reflect time=0,
## learn reach=1, connect reach=0, teach giving=1, share giving=0). A move
## flips one bit and shows the face of that axis holding the new corner, so
## the blue ring is always on the active face:
##   swipe up/down = time, swipe left/right = giving, double tap = reach,
##   an edge swiped along on the active face = that edge's axis,
##   centre tap = 01 (in 01: raise today's ask), gear = 08, keys 1-8 = jump.
## A move starts a 0.65 s turn; moves during the turn are ignored.
##
## ABSENT IS DRAWN AS ABSENT. Every face view below reads only the ring's tick
## (scripts/integration/ring.gd) and the config drawer. Where the ring has no
## source the view carries `absent: true` and the line the records give for
## it plus the reason (`why`). The gaps that leave a face absent are listed in
## GAPS (and the ring.gd header); nothing here fills them.

const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")

signal close_requested

const TIME: int = 0
const REACH: int = 1
const GIVING: int = 2
const AXIS_NAMES: PackedStringArray = ["time", "reach", "giving"]

const TURN_MS: int = 650
const LINE_MS: int = 4000
const SWIPE_PX: float = 40.0
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

## interface.states: n, key, name, line, how (interactions[5]: the state's
## how; 02 and 08 have none, the wireframes use the purpose), component.
const STATES: Array[Dictionary] = [
	{"n": 1, "key": "hexy", "name": "Hexy", "line": "one thing today",
		"how": "Loop step: tick → needs decay → moving line k → I Ching (X, k) → Qwen ask → act sensed by add-on → need_k restored → line flips → d recomputed → journal event.",
		"card": {"kind": "ask", "accept": "Do it", "dismiss": "Later"}},
	{"n": 2, "key": "live", "name": "Live · Add-ons", "line": "the six ways to move a line",
		"how": "Add-ons: each one is the sense that can close one line.",
		"card": {"kind": "permission", "accept": "Allow all", "dismiss": "Not now"}},
	{"n": 3, "key": "learn", "name": "Learn", "line": "a recorded way to restore a line (bring its need back above 0.5)",
		"how": "Learn = replay a skill that closes a line: FlySkillMemory holds the KC code per step; live window embedded the same way; s = PAM − PPL1; step passes at s ≥ 0.7 for 2 s. No skill for this line → 'nothing taught yet' with a jump to Teach. No pack → UNAVAILABLE.",
		"card": {"kind": "step", "accept": "Done", "dismiss": "Skip"}},
	{"n": 4, "key": "teach", "name": "Teach", "line": "show me a way to restore a line",
		"how": "Teach = record a way to restore a line: pick the need, do it, pauses cut steps, Save projects each step into a KC code, names it, rewards it (PAM). The skill is tagged with the need it serves.",
		"card": {"kind": "name", "accept": "Save", "dismiss": "Discard"}},
	{"n": 5, "key": "connect", "name": "Connect", "line": "Hexys near, on Q6",
		"how": "The calcium radar: the ring attractor of Hexy's brain model gives the heading (bump on 8 rim wedges + needle). Peers heard on the mesh are blips at their bearing and proximity ring (touch 0.30 / room 0.56 / far 0.82). Tap a blip → person card; Link sends a link request; the link exists when both accept, and the blip gets a ring. Linking is automatic: two Hexys within the room ring for 10 s link by themselves; the person only sees who is around and who is linked.",
		"card": {"kind": "person", "accept": "Ask for it", "dismiss": "×"}},
	{"n": 6, "key": "share", "name": "Share", "line": "give a way to restore a line",
		"how": "Share = one record or add-on over one link. Pick item + Hexy, Send signs an event (journal), mesh carries it, pending → delivered on receipt. Receiving: keep card; a received add-on installs into its line's tile on 02.",
		"card": {"kind": "offer", "accept": "Send", "dismiss": "Keep"}},
	{"n": 7, "key": "reflect", "name": "Reflect · I Ching", "line": "explore Q6",
		"how": "Learning: Hexy explains the hexagram and its changing lines (Ordeal). Teaching: the person tells Hexy what a moment meant; the reading is stored on the event and travels when shared (Reward). Q6 figures use the 32-dim q6_embed; the oracle uses DTW (dtw_ruler) to compare sense tendencies.",
		"card": {"kind": "why", "accept": "Tell", "dismiss": "×"}},
	{"n": 8, "key": "out", "name": "Out · Config", "line": "alignment",
		"how": "Leave with something. Config: switches, export a record, close.",
		"card": {"kind": "choice", "accept": "Keep", "dismiss": "Reset"}},
]

## interface.faces + interface.bits: face key -> [axis, bit value, state n].
const FACES: Dictionary = {
	"live": [TIME, 1, 2], "reflect": [TIME, 0, 7],
	"learn": [REACH, 1, 3], "connect": [REACH, 0, 5],
	"teach": [GIVING, 1, 4], "share": [GIVING, 0, 6],
}

## interface.nodes: the eight corners, keyed by their bits time.reach.giving.
const NODES: Dictionary = {
	"100": {"icon": "📡", "name": "Mesh", "faces": ["live", "connect", "share"],
		"situation": "Mesh: who is near, links, transport",
		"hold": "links: peer state · message · heading ↔ bearing"},
	"101": {"icon": "🧠", "name": "Brain", "faces": ["live", "connect", "teach"],
		"situation": "Brain: ring attractor gives the heading, six chemistries drive the struts",
		"hold": "links: tick · sense stream · heading ↔ bearing"},
	"110": {"icon": "💬", "name": "Language model", "faces": ["live", "learn", "share"],
		"situation": "Language model: Qwen through MNN, speaks in the chat band",
		"hold": "links: wording / log · message · description"},
	"111": {"icon": "👁", "name": "Senses", "faces": ["live", "learn", "teach"],
		"situation": "Senses: six add-ons, one line each on the human dial",
		"hold": "links: record / replay · sense stream · description"},
	"011": {"icon": "📚", "name": "Memory", "faces": ["reflect", "learn", "teach"],
		"situation": "Memory: named records and progress per skill",
		"hold": "links: record / replay · timestamp · record → event"},
	"010": {"icon": "📜", "name": "Journal", "faces": ["reflect", "learn", "share"],
		"situation": "Journal: signed events, sent and received",
		"hold": "links: wording / log · event → hexagram · record → event"},
	"001": {"icon": "⏱", "name": "Clock", "faces": ["reflect", "connect", "teach"],
		"situation": "Clock: the tick and the calendar order everything",
		"hold": "links: tick · timestamp · time → change"},
	"000": {"icon": "⬡", "name": "Q6", "faces": ["reflect", "connect", "share"],
		"situation": "Q6: before over now = hexagram; distance = relation",
		"hold": "links: peer state · event → hexagram · time → change"},
}

## interface.edges: n, the two corners, the axis it flips, the between text.
const EDGES: Array[Dictionary] = [
	{"n": 1, "a": "111", "b": "011", "flips": TIME, "faces": ["learn", "teach"],
		"between": "Senses ⟷ Memory: record / replay — sense windows go into memory; memory replays them"},
	{"n": 2, "a": "110", "b": "010", "flips": TIME, "faces": ["learn", "share"],
		"between": "Language model ⟷ Journal: wording / log — the model words an event; the journal keeps what was said"},
	{"n": 3, "a": "101", "b": "001", "flips": TIME, "faces": ["connect", "teach"],
		"between": "Brain ⟷ Clock: tick — the clock ticks the brain; the brain marks the time of a heading"},
	{"n": 4, "a": "100", "b": "000", "flips": TIME, "faces": ["connect", "share"],
		"between": "Mesh ⟷ Q6: peer state — mesh peer signals feed Q6; Q6 gives the distance to a peer"},
	{"n": 5, "a": "111", "b": "101", "flips": REACH, "faces": ["live", "teach"],
		"between": "Senses ⟷ Brain: sense stream — senses feed the brain each tick"},
	{"n": 6, "a": "110", "b": "100", "flips": REACH, "faces": ["live", "share"],
		"between": "Language model ⟷ Mesh: message — the model words what goes over the mesh"},
	{"n": 7, "a": "011", "b": "001", "flips": REACH, "faces": ["reflect", "teach"],
		"between": "Memory ⟷ Clock: timestamp — every record carries its clock time"},
	{"n": 8, "a": "010", "b": "000", "flips": REACH, "faces": ["reflect", "share"],
		"between": "Journal ⟷ Q6: event → hexagram — journal events are placed on Q6"},
	{"n": 9, "a": "111", "b": "110", "flips": GIVING, "faces": ["live", "learn"],
		"between": "Senses ⟷ Language model: description — senses give the model something to name"},
	{"n": 10, "a": "101", "b": "100", "flips": GIVING, "faces": ["live", "connect"],
		"between": "Brain ⟷ Mesh: heading ↔ bearing — the brain heading places peers; peers pull the heading"},
	{"n": 11, "a": "011", "b": "010", "flips": GIVING, "faces": ["reflect", "learn"],
		"between": "Memory ⟷ Journal: record → event — a memory record becomes a signed event to send"},
	{"n": 12, "a": "001", "b": "000", "flips": GIVING, "faces": ["reflect", "connect"],
		"between": "Clock ⟷ Q6: time → change — the clock decides which lines are changing on Q6"},
]

## wireframes.json cards 02..07: where each corner sits when that face is in
## front. Slots 0..3 = the front square TL, TR, BL, BR; 4..7 = the back
## corners outside it, TL, TR, BL, BR. 01 and 08 draw the outlined face's
## placement with no face active (wireframes 01/08 = the live placement).
const PLACEMENT: Dictionary = {
	"live": ["111", "110", "101", "100", "011", "010", "001", "000"],
	"learn": ["111", "110", "011", "010", "101", "100", "001", "000"],
	"teach": ["111", "101", "011", "001", "110", "100", "010", "000"],
	"connect": ["101", "100", "001", "000", "111", "110", "011", "010"],
	"share": ["110", "100", "010", "000", "111", "101", "011", "001"],
	"reflect": ["011", "010", "001", "000", "111", "110", "101", "100"],
}

## interface.core.struts: strut i = need i = hexy line i.
const STRUTS: Array[Dictionary] = [
	{"need": "body", "chemistry": "dopamine (DA)"},
	{"need": "food", "chemistry": "neuropeptide F (NPF)"},
	{"need": "breath", "chemistry": "octopamine (OA)"},
	{"need": "rest", "chemistry": "GABA / 5-HT"},
	{"need": "focus", "chemistry": "acetylcholine (ACh)"},
	{"need": "connection", "chemistry": "fruitless / pC1"},
]

## interface.addons.items: the six tiles of 02, one per human line.
const TILES: Array[Dictionary] = [
	{"icon": "👁️", "title": "Sight", "angle": 210},
	{"icon": "🎙️", "title": "Sound", "angle": 150},
	{"icon": "🧍", "title": "Body", "angle": 90},
	{"icon": "📍", "title": "Place", "angle": 30},
	{"icon": "🌐", "title": "People nearby", "angle": 330},
	{"icon": "⌨", "title": "Prompt", "angle": 270},
]

## interface.dials (names) and screen.dials (the tap lines).
const DIALS: Array[Dictionary] = [
	{"name": "human", "message": "Human: hexagram %s"},
	{"name": "world", "message": "World: %s lines apart"},
	{"name": "hexy", "message": "Hexy: hexagram %s"},
]

## 08 Out: interface.config.groups, in the wireframe 08 order.
const OUT_GROUPS: PackedStringArray = ["Dials", "Senses", "Connect", "Language model",
	"Memory", "Screen", "Leave", "Brain"]

## The records' absent lines (interface.honesty.absent, states[].face).
const NO_BRAIN: String = "no brain yet — download the pack"
const NO_RECORDS: String = "nothing taught yet — show me something"
const NO_PEERS: String = "no Hexy near"
const UNFED: String = "unfed since launch"

## THE GAPS this step draws as absent, each with the missing source. The same
## names appear in the views' `why` and in the s6 report.
const GAPS: Dictionary = {
	"addon_lines": "no add-on feeds a human line: the add-on → line map is not built (nothing calls Senses.put_signal)",
	"memory": "skill records are not on the ring (FlySkillMemory is not built by the ring)",
	"recorder": "no recorder on the ring (skill recording is not built)",
	"peers": "Mesh.peers is not built and the mesh is not started",
	"heading": "Brain.step has no heading",
	"hexy_corner": "Hexy's corner (reflex/memory, peer in bump, recording/sending) is not on Brain.step",
	"journal_path": "Journal.path is not built (a tick mints nothing)",
	"symmetries": "Q6.complement / inverse / nuclear are not on the Q6 facade",
	"line_text": "no I Ching line texts in q6 (king_wen.gd has names only)",
	"card": "Cards.word is not built: no card without a model",
	"thresholds": "θ, δ, habitDays are not in the config drawer",
	"pack_fetch": "no fetcher for this pack (ModelFetch knows only the finder models)",
	"before_store": "no store for the next before: Leave saves nothing",
	"addon_list": "the add-on scanner is not on the ring",
}

var state: int = 1
var bits: Array[int] = [1, 1, 1]
var came_from: int = 1
var last_face: String = "live"
var turn_until_ms: int = 0
var turn_axis: int = -1

## The last tick from the ring ({} until the first one) and the config drawer
## the ring built (null when none), handed in by the shell.
var tick: Dictionary = {}
var config: Object = null

## 08: the group opened in the settings list ("" = the group list).
var out_group: String = ""
## The corner held right now ("" = none), for its three bright edges.
var held_corner: String = ""

var _line: String = ""
var _line_until_ms: int = 0
var _line_sticky: bool = false
var _line_full_until_ms: int = 0
var _now_ms: int = 0


# --- navigation ---------------------------------------------------------------

func state_key() -> String:
	return String(STATES[state - 1]["key"])


func is_face(key: String = "") -> bool:
	return FACES.has(state_key() if key == "" else key)


func turning(now_ms: int) -> bool:
	return now_ms < turn_until_ms


## 0 at rest, 0..1 through the 0.65 s turn.
func turn_progress(now_ms: int) -> float:
	if not turning(now_ms):
		return 0.0
	return 1.0 - float(turn_until_ms - now_ms) / float(TURN_MS)


## Jump to state n (keys 1-8, a face's jump, a card's accept). A face state
## puts the person's corner on that face.
func go(n: int, now_ms: int) -> bool:
	if n < 1 or n > 8 or turning(now_ms):
		return false
	if n == 8 and state != 8:
		came_from = state
	var key: String = String(STATES[n - 1]["key"])
	if FACES.has(key):
		var f: Array = FACES[key]
		bits[int(f[0])] = int(f[1])
		last_face = key
		turn_axis = int(f[0])
	else:
		turn_axis = -1
	if n != 8:
		out_group = ""
	state = n
	turn_until_ms = now_ms + TURN_MS
	held_corner = ""
	return true


## Flip one bit and show that axis's face holding the new corner.
func move(axis: int, now_ms: int) -> bool:
	if turning(now_ms) or axis < 0 or axis > 2:
		return false
	bits[axis] = 1 - bits[axis]
	for key in FACES:
		var f: Array = FACES[key]
		if int(f[0]) == axis and int(f[1]) == bits[axis]:
			go(int(f[2]), now_ms)
			break
	return true


## A drag of dx, dy logical px scaled to the 400 px design (`unit`). Less than
## 40 px is not a swipe. Vertical = time, horizontal = giving.
func swipe(dx: float, dy: float, now_ms: int, unit: float = 1.0) -> bool:
	if maxf(absf(dx), absf(dy)) < SWIPE_PX * unit:
		return false
	return move(TIME if absf(dy) >= absf(dx) else GIVING, now_ms)


func double_tap(now_ms: int) -> bool:
	return move(REACH, now_ms)


## Centre tap: to 01 from anywhere; in 01 it raises today's ask.
func centre_tap(now_ms: int) -> void:
	if state == 1:
		raise_card(now_ms)
	else:
		go(1, now_ms)


func gear(now_ms: int) -> void:
	go(8, now_ms)


func key(n: int, now_ms: int) -> bool:
	return go(n, now_ms)


## 08 Back: to the state the person came from.
func back(now_ms: int) -> void:
	go(came_from if came_from != 8 else 1, now_ms)


# --- the tick -----------------------------------------------------------------

func update(p_tick: Dictionary, now_ms: int) -> void:
	tick = p_tick
	_now_ms = now_ms


## The voice's own line. NO_VOICE only while the voice is not available; a
## voice that is available and has said nothing draws no line ("").
func voice_line() -> String:
	var v: Variant = tick.get("line")
	if v != null:
		return String(v)
	return "" if tick.get("voice_available") == true else NO_VOICE


# --- unfed since launch -----------------------------------------------------------

## The needs no feed or act has touched since launch (Character.fed): their
## values are the seed fills, not measurements. A mask, bit i = need i + 1.
func unfed_mask() -> int:
	var fed: Array = tick.get("fed", [])
	if fed.size() != 6 or tick.get("X") == null:
		return 0
	var m: int = 0
	for i in range(6):
		if fed[i] != true:
			m |= 1 << i
	return m


## The mark a value read from unfed needs carries: "unfed since launch" when no
## need was touched (the old readout's wording), "unfed: body, food" when some
## were, "" when all were fed.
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


# --- the chat line ------------------------------------------------------------

## Say one line in the chat band for 4 s ('Hexy · ' added when missing).
func say(text: String, now_ms: int, sticky: bool = false) -> void:
	_line = text if text.begins_with("Hexy · ") else "Hexy · " + text
	_line_until_ms = now_ms + LINE_MS
	_line_sticky = sticky
	_line_full_until_ms = 0


## The chat line now: a tap's line for 4 s (a long press's until the next
## tap), else the voice line. `full` while a tap on the line asks for it whole.
func chat_line(now_ms: int) -> Dictionary:
	var text: String = voice_line()
	if _line != "" and (_line_sticky or now_ms < _line_until_ms):
		text = _line
	return {"text": text, "full": now_ms < _line_full_until_ms}


func tap_chat_line(now_ms: int) -> void:
	if _line != "" and (_line_sticky or now_ms < _line_until_ms):
		_line_until_ms = maxi(_line_until_ms, now_ms + LINE_MS)
	_line_full_until_ms = now_ms + LINE_MS


func _tapped() -> void:
	_line_sticky = false


## Until when the screen has something moving (a turn, a timed line); after
## it nothing animates while idle (interface.screen.cube discrete).
func busy_until() -> int:
	return maxi(turn_until_ms, maxi(_line_until_ms, _line_full_until_ms))


func long_press(now_ms: int) -> void:
	say(String(STATES[state - 1]["how"]), now_ms, true)


func send(text: String, now_ms: int) -> bool:
	_tapped()
	var t: String = text.strip_edges()
	if t == "":
		return false
	say("heard: " + t, now_ms)
	return true


# --- the card -----------------------------------------------------------------

## The state's component. No model -> no card (interface.honesty.absent.card):
## the row stays reserved, drawn dashed with "no card".
func card_view() -> Dictionary:
	var c: Dictionary = STATES[state - 1]["card"]
	var card: Variant = tick.get("card")
	return {"kind": String(c["kind"]), "accept": String(c["accept"]), "dismiss": String(c["dismiss"]),
		"available": card != null, "text": card if card != null else "no card", "why": GAPS["card"]}


## Tap on an empty face / the 01 centre: raise the component. With no card the
## line says the fixed no-voice line.
func raise_card(now_ms: int) -> void:
	_tapped()
	if tick.get("card") == null:
		say(voice_line() if tick.get("voice_available") != true else "no card — " + GAPS["card"], now_ms)


## Accept / dismiss: as states[].component says, on a card the ring raised.
## No card is ever raised today (GAPS.card), so both only say so.
func card_accept(now_ms: int) -> void:
	raise_card(now_ms)


func card_dismiss(now_ms: int) -> void:
	raise_card(now_ms)


# --- dials --------------------------------------------------------------------

## The three dials: lit segments, needle (0-6, null = hidden), label, marks.
func dials_view() -> Array[Dictionary]:
	var x: Variant = tick.get("X")
	var h: Variant = tick.get("H")
	var d: Variant = tick.get("d")
	var moving: Variant = tick.get("moving")
	var out: Array[Dictionary] = []
	out.append(_dial("human", h, null, null))
	if d != null and x != null and h != null:
		out.append(_dial("world", int(x) ^ int(h), int(d), null))
	else:
		out.append(_dial("world", null, null, null))
	var hexy: Dictionary = _dial("hexy", x, null, moving)
	hexy["note"] = unfed_note() if x != null else ""
	out.append(hexy)
	return out


func _dial(name: String, lit: Variant, needle: Variant, moving: Variant) -> Dictionary:
	if lit == null:
		return {"name": name, "absent": true, "segments": [], "needle": null, "label": "—", "marks": [], "note": ""}
	var segs: Array[bool] = []
	var marks: Array[String] = []
	var n: int = 0
	for i in range(6):
		var on: bool = ((int(lit) >> i) & 1) == 1
		segs.append(on)
		if on:
			n += 1
		var m: String = ""
		if moving != null and ((int(moving) >> i) & 1) == 1:
			m = "×" if on else "○"
		marks.append(m)
	var nd: int = n if needle == null else int(needle)
	return {"name": name, "absent": false, "segments": segs, "needle": nd, "label": str(nd), "marks": marks, "note": ""}


func tap_dial(i: int, now_ms: int) -> void:
	_tapped()
	if state == 8:
		out_group = "Dials"
		say("%s thresholds: %s" % [String(DIALS[i]["name"]), GAPS["thresholds"]], now_ms)
		return
	var v: Variant = [tick.get("number_H"), tick.get("d"), tick.get("number_X")][i]
	if v == null:
		say("%s: absent — %s" % [String(DIALS[i]["name"]).capitalize(), _dial_why(i)], now_ms)
	else:
		var note: String = unfed_note() if i == 2 else ""
		say(String(DIALS[i]["message"]) % str(v) + (" — " + note if note != "" else ""), now_ms)


func _dial_why(i: int) -> String:
	match i:
		0:
			return GAPS["addon_lines"]
		1:
			return "needs both hexagrams (human is absent)" if tick.get("X") != null else "no hexagram yet"
	return "no needs from the brain"


## Hold: the six signals as numbers vs θ, with their source.
func hold_dial(i: int, now_ms: int) -> void:
	_tapped()
	var parts: PackedStringArray = PackedStringArray()
	if i == 2:
		var needs: Array = tick.get("needs", [])
		var m: int = unfed_mask()
		for j in range(6):
			var v: Variant = needs[j] if needs.size() == 6 else null
			parts.append("%s %s/0.5%s" % [STRUTS[j]["need"], "—" if v == null else "%.2f" % float(v),
				" (unfed)" if v != null and m != 63 and (m >> j) & 1 == 1 else ""])
		say("Hexy: " + " · ".join(parts) + (" — " + UNFED if m == 63 else "") + " (needs, character.gd)", now_ms)
	elif i == 0:
		var sig: Array = tick.get("human_signals", [])
		var theta: Variant = tick.get("human_theta")
		for j in range(6):
			var s: Variant = sig[j] if sig.size() == 6 else null
			parts.append("%s %s/%s" % [TILES[j]["title"], "—" if s == null else "%.2f" % float((s as Dictionary).get("value", 0.0)),
				"—" if theta == null else str(theta)])
		say("Human: " + " · ".join(parts), now_ms)
	else:
		var x: Variant = tick.get("X")
		var h: Variant = tick.get("H")
		if x == null or h == null:
			say("World: absent — " + _dial_why(1), now_ms)
		else:
			for j in range(6):
				parts.append("%d %s" % [j + 1, "differs" if ((int(x) ^ int(h)) >> j) & 1 == 1 else "same"])
			say("World: " + " · ".join(parts), now_ms)


# --- the cube -----------------------------------------------------------------

func user_corner() -> String:
	return "%d%d%d" % [bits[TIME], bits[REACH], bits[GIVING]]


## What the cube draws: the placement, which corners/edges are on the active
## face, the user's ring (Hexy's ring is absent: GAPS.hexy_corner).
func cube_view() -> Dictionary:
	var face: String = state_key() if is_face() else ""
	var place_key: String = face if face != "" else last_face
	var slots: Array = PLACEMENT[place_key]
	var corners: Array[Dictionary] = []
	for slot in range(8):
		var b: String = String(slots[slot])
		var node: Dictionary = NODES[b]
		corners.append({"bits": b, "slot": slot, "icon": node["icon"], "name": node["name"],
			"active": face != "" and (node["faces"] as Array).has(face),
			"user": b == user_corner(), "held": b == held_corner})
	var edges: Array[Dictionary] = []
	for e in EDGES:
		edges.append({"n": e["n"], "a": e["a"], "b": e["b"],
			"slot_a": slots.find(e["a"]), "slot_b": slots.find(e["b"]),
			"active": face != "" and (e["faces"] as Array).has(face),
			"bright": held_corner != "" and (e["a"] == held_corner or e["b"] == held_corner)})
	return {"face": face, "placement": place_key, "corners": corners, "edges": edges,
		"hexy_corner": null, "hexy_corner_why": GAPS["hexy_corner"], "outlined": last_face}


func tap_corner(b: String, now_ms: int) -> void:
	_tapped()
	if not NODES.has(b):
		return
	var node: Dictionary = NODES[b]
	var text: String = String(node["situation"])
	var face: String = state_key()
	if not (is_face() and (node["faces"] as Array).has(face)):
		text += " — on " + " · ".join(PackedStringArray(node["faces"]))
	if b == user_corner():
		text += " — you are here"
	say(text, now_ms)


func hold_corner(b: String, now_ms: int) -> void:
	_tapped()
	if not NODES.has(b):
		return
	held_corner = b
	say("%s — %s" % [NODES[b]["name"], NODES[b]["hold"]], now_ms)


func release_corner() -> void:
	held_corner = ""


func tap_edge(n: int, now_ms: int) -> void:
	_tapped()
	if n < 1 or n > 12:
		return
	var e: Dictionary = EDGES[n - 1]
	var text: String = String(e["between"])
	if not (is_face() and (e["faces"] as Array).has(state_key())):
		text += " — on " + " · ".join(PackedStringArray(e["faces"]))
	say(text, now_ms)


## A swipe along edge n on the active face: that edge's axis.
func swipe_edge(n: int, now_ms: int) -> bool:
	if n < 1 or n > 12:
		return false
	var e: Dictionary = EDGES[n - 1]
	if not (is_face() and (e["faces"] as Array).has(state_key())):
		return false
	return move(int(e["flips"]), now_ms)


# --- the faces ----------------------------------------------------------------

## The view of the face of the current state (or of state n).
func face_view(n: int = 0) -> Dictionary:
	match (state if n == 0 else n):
		1: return _hexy_view()
		2: return _live_view()
		3: return _learn_view()
		4: return _teach_view()
		5: return _connect_view()
		6: return _share_view()
		7: return _reflect_view()
	return _out_view()


## 01: six struts from the real needs; dashed when the brain is the sketch.
func _hexy_view() -> Dictionary:
	var needs: Array = tick.get("needs", [])
	var fed: Array = tick.get("fed", [])
	var moving: Variant = tick.get("moving")
	var k: Variant = tick.get("k")
	var struts: Array[Dictionary] = []
	var have: bool = needs.size() == 6 and needs.all(func(v): return v != null)
	for i in range(6):
		var v: Variant = needs[i] if have else null
		struts.append({"need": STRUTS[i]["need"], "chemistry": STRUTS[i]["chemistry"],
			"value": v, "lit": v != null and float(v) >= 0.5,
			"moving": moving != null and ((int(moving) >> i) & 1) == 1,
			"unfed": fed.size() == 6 and fed[i] != true})
	var tier: Variant = tick.get("tier")
	var dashed: bool = not have or tier != "real"
	var receipts: Variant = tick.get("receipts_count")
	return {"kind": "core", "struts": struts, "dashed": dashed, "absent": not have, "unfed_note": unfed_note(),
		"line": NO_BRAIN if dashed else "",
		"why": "no needs on the tick" if not have else ("brain tier: %s" % str(tier) if dashed else ""),
		"k": k,
		"phase": null, "caption": "phase — · %s" % ("no receipt minted yet" if receipts == null or int(receipts) == 0
			else "%d receipts; %s" % [int(receipts), GAPS["journal_path"]]),
		"outlined": last_face}


func tap_strut(i: int, now_ms: int) -> void:
	_tapped()
	var s: Dictionary = (_hexy_view()["struts"] as Array)[i]
	if s["moving"]:
		raise_card(now_ms)
		return
	var v: String = "—" if s["value"] == null else "%.2f" % float(s["value"])
	say("%s: %s (%s)%s" % [s["need"], v, s["chemistry"], " — unfed since launch" if s["unfed"] and s["value"] != null else ""], now_ms)


## 02: one tile per human line; a reading only where the ring has a signal.
func _live_view() -> Dictionary:
	var sig: Array = tick.get("human_signals", [])
	var tiles: Array[Dictionary] = []
	var any: bool = false
	for i in range(6):
		var s: Variant = sig[i] if sig.size() == 6 else null
		if s != null:
			any = true
		tiles.append({"icon": TILES[i]["icon"], "title": TILES[i]["title"], "angle": TILES[i]["angle"],
			"line": i + 1, "need": STRUTS[i]["need"],
			"reading": null if s == null else float((s as Dictionary).get("value", 0.0)),
			"source": null if s == null else String((s as Dictionary).get("source", "")),
			"prompt": i == 5})
	return {"kind": "hexagon", "tiles": tiles, "absent": not any,
		"line": "" if any else "no reading on any line", "why": "" if any else GAPS["addon_lines"]}


func tap_tile(i: int, now_ms: int) -> Dictionary:
	_tapped()
	var t: Dictionary = (_live_view()["tiles"] as Array)[i]
	if t["prompt"] and t["reading"] == null:
		say("Prompt: on while the person types or speaks", now_ms)
		return {"focus_prompt": true}
	if t["reading"] == null:
		go(6, now_ms)
		say("%s: no reading — receive an add-on from a Hexy near" % t["title"], now_ms)
		return {"jumped": 6}
	say("%s: %.2f → %s" % [t["title"], float(t["reading"]), t["need"]], now_ms)
	return {}


func _learn_view() -> Dictionary:
	return {"kind": "match", "absent": true, "records": null, "line": NO_RECORDS, "why": GAPS["memory"], "jump": 4}


func _teach_view() -> Dictionary:
	return {"kind": "record", "absent": true, "recording": false, "line": "nothing to record yet",
		"why": GAPS["recorder"], "chips": TILES.map(func(t): return t["title"])}


func _connect_view() -> Dictionary:
	return {"kind": "radar", "absent": true, "peers": null, "heading": null,
		"line": NO_PEERS, "why": GAPS["peers"] + "; " + GAPS["heading"]}


func _share_view() -> Dictionary:
	return {"kind": "exchange", "absent": true, "records": null, "peers": null,
		"line": NO_RECORDS, "peers_line": NO_PEERS, "why": GAPS["memory"] + "; " + GAPS["peers"], "jump": 4}


## 07: the pair (X real, H when it exists) and X's six neighbours by King Wen
## (king_wen.gd). Empty journal: pair and neighbours only (states[6].face).
func _reflect_view() -> Dictionary:
	var x: Variant = tick.get("X")
	var h: Variant = tick.get("H")
	var moving: Variant = tick.get("moving")
	var neighbours: Array[Dictionary] = []
	if x != null:
		for i in range(6):
			var nb: int = int(x) ^ (1 << i)
			neighbours.append({"line": i + 1, "bits": nb, "number": KingWenScript.number(nb),
				"name": KingWenScript.name(nb), "need": STRUTS[i]["need"]})
	return {"kind": "iching", "absent": x == null,
		"X": _figure(x, moving), "H": _figure(h, null), "unfed_note": unfed_note(),
		"neighbours": neighbours,
		"sections": [
			{"name": "pair", "absent": x == null},
			{"name": "becoming", "absent": true, "why": "empty journal: pair and neighbours only"},
			{"name": "neighbours", "absent": x == null},
			{"name": "symmetries", "absent": true, "why": GAPS["symmetries"]},
			{"name": "board", "absent": true, "why": GAPS["journal_path"]},
			{"name": "time", "absent": true, "why": GAPS["journal_path"]},
		],
		"line": "" if x != null else "no hexagram yet", "why": "" if x != null else "no needs on the tick",
		"journal": "journal empty"}


func _figure(b: Variant, moving: Variant) -> Variant:
	if b == null:
		return null
	var v: int = int(b)
	return {"bits": v, "number": KingWenScript.number(v), "name": KingWenScript.name(v),
		"lower": KingWenScript.trigram_name(KingWenScript.lower(v)),
		"upper": KingWenScript.trigram_name(KingWenScript.upper(v)),
		"moving": 0 if moving == null else int(moving)}


func tap_line(who: String, i: int, now_ms: int) -> void:
	_tapped()
	var f: Variant = _reflect_view()[who]
	if f == null:
		say("line %d: absent — %s" % [i + 1, GAPS["addon_lines"] if who == "H" else "no hexagram yet"], now_ms)
		return
	var on: bool = ((int(f["bits"]) >> i) & 1) == 1
	var mv: bool = ((int(f["moving"]) >> i) & 1) == 1
	var note: String = unfed_note() if who == "X" else ""
	say("line %d: %s%s%s — %s" % [i + 1, "yang" if on else "yin", ", moving" if mv else "",
		(" (" + note + ")") if note != "" else "", GAPS["line_text"]], now_ms)


func tap_neighbour(i: int, now_ms: int) -> void:
	_tapped()
	var nbs: Array = _reflect_view()["neighbours"]
	if i < 0 or i >= nbs.size():
		return
	var nb: Dictionary = nbs[i]
	raise_card(now_ms)
	if tick.get("card") == null:
		var note: String = unfed_note()
		var why: String = NO_VOICE.trim_prefix("Hexy · ") if tick.get("voice_available") != true else "no card — " + GAPS["card"]
		say("#%d %s (line %d, %s)%s: %s" % [nb["number"], nb["name"], nb["line"], nb["need"],
			(" — one line from an X " + note) if note != "" else "", why], now_ms)


## 08: the settings groups; only what the ring and the drawer really hold.
func _out_view() -> Dictionary:
	var rows: Array[Dictionary] = []
	match out_group:
		"Dials":
			rows = [{"label": "θ human / hexy", "value": "—", "why": GAPS["thresholds"]},
				{"label": "δ", "value": "—", "why": GAPS["thresholds"]},
				{"label": "habitDays", "value": "—", "why": GAPS["thresholds"]},
				{"label": "tick", "value": "1 s", "why": "the screen's tick (hexy_view.gd)"}]
		"Senses":
			rows = [{"label": "add-ons", "value": "—", "why": GAPS["addon_list"]}]
			rows.append_array(_config_rows("senses"))
		"Connect":
			var mesh_value: String = "unavailable"
			if tick.get("mesh_started") == true:
				mesh_value = "on"
			elif tick.get("mesh_available") == true:
				mesh_value = "available, not started"
			rows = [{"label": "mesh", "value": mesh_value, "why": GAPS["peers"]}]
			rows.append_array(_config_rows("mesh"))
		"Language model":
			var avail: bool = tick.get("voice_available") == true
			rows = [{"label": "Qwen", "value": "loaded" if avail else "unavailable",
				"why": "" if avail else "why: %s" % str(tick.get("voice_why"))},
				{"label": "tier", "value": str(tick.get("voice_tier")) if tick.get("voice_tier") not in [null, ""] else "—", "why": ""},
				{"label": "Download", "value": "—", "why": GAPS["pack_fetch"], "disabled": true}]
			rows.append_array(_config_rows("qwen"))
		"Memory":
			rows = [{"label": "records", "value": "—", "why": GAPS["memory"]},
				{"label": "receipts", "value": "—" if tick.get("receipts_count") == null else str(tick.get("receipts_count")), "why": "journal receipts"}]
		"Screen":
			rows = _config_rows("hud")
		"Leave":
			rows = [{"label": "Back", "value": "", "why": "", "action": "back"},
				{"label": "Close", "value": "", "why": GAPS["before_store"], "action": "close"}]
		"Brain":
			rows = [{"label": "tier", "value": "—" if tick.get("tier") == null else str(tick.get("tier")), "why": "ffbrain: connectome pack or sketch"},
				{"label": "pack", "value": "—", "why": "pack hash is not on the ring"},
				{"label": "Download", "value": "—", "why": GAPS["pack_fetch"], "disabled": true}]
	return {"kind": "settings", "group": out_group, "groups": OUT_GROUPS, "rows": rows, "absent": false}


func _config_rows(group: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if config == null or not is_instance_valid(config):
		out.append({"label": group, "value": "—", "why": "no config drawer"})
		return out
	for row in config.call("schema"):
		if String(row["group"]) == group:
			out.append({"label": String(row["key"]).trim_prefix(group + "."),
				"value": str(config.call("get_value", String(row["key"]))), "why": String(row["doc"])})
	return out


func tap_out_row(i: int, now_ms: int) -> void:
	_tapped()
	if out_group == "":
		if i >= 0 and i < OUT_GROUPS.size():
			out_group = OUT_GROUPS[i]
		return
	var rows: Array = _out_view()["rows"]
	if i < 0:
		out_group = ""
		return
	if i >= rows.size():
		return
	var r: Dictionary = rows[i]
	match String(r.get("action", "")):
		"back":
			back(now_ms)
			return
		"close":
			close_requested.emit()
			return
	say("%s: %s%s" % [r["label"], r["value"] if String(r["value"]) != "" else "—",
		(" — " + String(r["why"])) if String(r["why"]) != "" else ""], now_ms)


## The face's absent line, tapped: say why, and take its one action (a jump).
func tap_absent(now_ms: int) -> void:
	_tapped()
	var v: Dictionary = face_view()
	if v.has("jump"):
		go(int(v["jump"]), now_ms)
		say(String(v["line"]) + " — " + String(v["why"]), now_ms)
		return
	if state == 1 and bool(v.get("dashed", false)):
		go(8, now_ms)
		out_group = "Brain"
	say("%s — %s" % [v.get("line", ""), v.get("why", "")], now_ms)
