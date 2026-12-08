extends RefCounted
## (b205 A3 + A4, mock v7) LIVE'S RING AND FIRST CONTACT, on the screen's side.
##   the ring   every command found by doing (commands.gd: hand, body, own, sense, stance) is a cell
##              of the shell's ring (ui/hex_ring.gd), gold while new, then lit. A tap on a cell
##              offers the ONE merged action list in the chat; a chip sets it.
##   the stance on Live a still stance held 1 s (static_pose.gd) is read as its hexagram
##              (havata_sign.gd) and set on the Sun; its first hold is the "pose" command found.
##              While a practice runs (Teach's step, Learn's board) the stance wins: arm shapes
##              that are also stances do not fire (stance_wins).
##   first contact  a fresh profile opens on Live: "I see you. Wave at me!"; the first wave asks
##              the birth in the chat (birth_ask.gd, the existing flow).
## Proof lines: ring_found id=<id> source=<s> n=<cells> / ring_set id=<id> action=<a> ok=<bool> /
## live_stance sign=<bits> / first_contact step=<wave|birth>.

const Commands = preload("res://scripts/logic/body/commands.gd")
const StaticPose = preload("res://scripts/logic/body/static_pose.gd")
const HavataSign = preload("res://scripts/logic/body/havata_sign.gd")
const GestureSkill = preload("res://scripts/integration/gesture_skill.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (b205a2) Live without the camera: the one line and its one chip.
const CAMERA_LINE: String = "I can't see you yet. Let me use the camera."

const LIVE: int = 2
const PICK_MS: int = 20000
const FRESH_MS: int = 500
const FIRST_LINE: String = "I see you. Wave at me!"
const WAVE: String = "wave"
## A stance needs this many of its six lines seen to be read.
const STANCE_SEEN: int = 4


static func _now(m: Object) -> int:
	return int(m.get("_now_ms")) if m.get("_now_ms") != null else 0


static func _state(m: Object) -> int:
	return int(m.get("state")) if m.get("state") != null else 0


## The ring's cells for the face in front: Live's commands ([] elsewhere, until their faces fill it).
static func cells(m: Object) -> Array:
	if _state(m) != LIVE:
		return []
	return Commands.cells(_now(m))


## Another face has something waiting (the menu cube's gold dot): a new command while away from Live.
static func waiting(m: Object) -> bool:
	if _state(m) == LIVE:
		return false
	for c: Dictionary in Commands.cells(_now(m)):
		if bool(c.gold):
			return true
	return false


## A shape held on Live (live_glass.gd): its first time lands it on the ring; a wave answers
## first contact.
static func found(m: Object, id: String, now_ms: int) -> bool:
	if id == WAVE and String(m.get_meta("first_contact", "")) == "wave":
		m.set_meta("first_contact", "birth")
		ProofScript.raw("first_contact step=birth")
		var ba: Object = m.get("birth_ask")
		var q: String = String(ba.call("start")) if ba != null and ba.has_method("start") else ""
		m.call("say", q if q != "" else "When and where were you born?", now_ms)
	if not Commands.discover(id, now_ms):
		return false
	m.set_meta("ring_found_ms", now_ms)
	ProofScript.raw("ring_found id=%s source=%s n=%d" % [id, Commands.source_of(id), Commands.found_ids().size()])
	if String(m.get_meta("first_contact", "")) != "birth" or id != WAVE:
		m.call("say", "New command: %s → %s!" % [Commands.word(id), Commands.action_word(Commands.action_of(id))], now_ms)
	return true


## A tap on a ring cell, or on one of its action chips.
static func tap(m: Object, a: Dictionary, now_ms: int) -> Dictionary:
	var id: String = String(a.get("id", ""))
	match String(a.get("do", "")):
		"ring_cell":
			if id == "":
				return {}
			Commands.seen(id)
			m.set_meta("ring_pick", {"id": id, "ms": now_ms})
			return {"picked": id}
		"live_settings":
			return m.call("act", "open_settings", {}) if m.has_method("act") else {}
		"ring_set":
			var act: String = String(a.get("a", ""))
			var ok: bool = Commands.set_action(id, act)
			ProofScript.raw("ring_set id=%s action=%s ok=%s" % [id, act, str(ok).to_lower()])
			m.set_meta("ring_pick", {})
			m.call("say", ("%s → %s" % [Commands.word(id), Commands.action_word(act)]) if ok else "%s keeps %s" % [Commands.word(id), Commands.action_word(Commands.action_of(id))], now_ms)
			return {"ok": ok}
	return {}


## Live's chat line: a picked cell's actions ({} none; first contact's line is the greeting).
static func guide(m: Object) -> Dictionary:
	if String(m.get_meta("first_contact", "")) == "wave":
		return {}  # the greeting says it (screen_model._wake); Allow all stays the newest line
	var cam: String = camera_state(m)
	if cam in ["unknown", "asked", "denied"]:
		var chip: Dictionary = {"label": "open settings", "taps": [{"do": "live_settings"}]} if cam == "denied" 			else {"label": "Allow all", "taps": [{"do": "allow"}]}
		return {"face": "live", "phase": "camera", "text": CAMERA_LINE, "chips": [chip]}
	var pick: Variant = m.get_meta("ring_pick", {})
	if not (pick is Dictionary) or (pick as Dictionary).is_empty() or _now(m) - int(pick.ms) > PICK_MS:
		return default_line(m, cam)
	var id: String = String(pick.id)
	var chips: Array = []
	for act: String in Commands.choices(id):
		chips.append({"label": Commands.action_word(act), "taps": [{"do": "ring_set", "id": id, "a": act}]})
	var text: String = "%s → %s" % [Commands.word(id), Commands.action_word(Commands.action_of(id))]
	if id == Commands.STANCE:
		text = "Hold a still pose: its hexagram goes to the Sun."
	return {"face": "live", "phase": "ring_pick", "text": text, "chips": chips}


## (mock v7) Live's own line with nothing picked: a body seen now (the pose reading, fresh)
## -> "I see you. Wave at me!"; the camera on and no body -> the invitation; else none.
const INVITE_LINE: String = "Step into the camera so I can see you."


static func body_seen(m: Object) -> bool:
	var gs: RefCounted = GestureSkill.of(m)
	return gs != null and _now(m) - int(gs.get("_pose_ms")) <= FRESH_MS and not (gs.get("_pose") as PackedFloat32Array).is_empty()


static func default_line(m: Object, cam: String) -> Dictionary:
	if body_seen(m):
		return {"face": "live", "phase": "seen", "text": FIRST_LINE, "chips": []}
	if cam == "granted":
		return {"face": "live", "phase": "invite", "text": INVITE_LINE, "chips": []}
	return {}


## A practice of stances runs (Teach's step or Learn's board): the stance wins over arm shapes.
static func stance_wins(m: Object) -> bool:
	if m.has_method("_dict") and not (m.call("_dict", "teach") as Dictionary).is_empty():
		return true
	return not (m.get_meta("learn_board_practice", {}) as Dictionary).is_empty()


## The stance held on Live, once per tick (screen_model.update).
static func step(m: Object, now_ms: int) -> void:
	if _state(m) != LIVE:
		return
	var gs: RefCounted = GestureSkill.of(m)
	if gs == null or now_ms - int(gs.get("_pose_ms")) > FRESH_MS:
		return
	feed(m, gs.get("_pose"), now_ms)


## One frame of the body (tests call it with their own frames): a caught hold sets the Sun.
static func feed(m: Object, n: PackedFloat32Array, now_ms: int) -> int:
	var h: RefCounted = m.get_meta("live_stance_holder") if m.has_meta("live_stance_holder") else null
	if h == null:
		h = StaticPose.new()
		m.set_meta("live_stance_holder", h)
	var r: Dictionary = h.feed(n, now_ms)
	if String(r.phase) != "caught":
		return -1
	var l: Dictionary = HavataSign.lines(r.pose)
	if int(l.seen) < STANCE_SEEN:
		return -1
	var bits: int = int(l.mask)
	m.set_meta("stance_sun", {"bits": bits, "ms": now_ms})
	ProofScript.raw("live_stance sign=%d" % bits)
	if not found(m, Commands.STANCE, now_ms):
		m.call("say", "Pose %d → the Sun" % KingWen.number(bits), now_ms)
	return bits


## The Sun's hexagram set by a stance (bits), or null.
static func sun_bits(m: Object) -> Variant:
	var s: Variant = m.get_meta("stance_sun", {})
	return int(s.bits) if s is Dictionary and (s as Dictionary).has("bits") else null


## The camera's permission on the tick: granted, unknown, asked, denied, no reader ("" unknown).
static func camera_state(m: Object) -> String:
	var p: Dictionary = m.call("_dict", "permissions") if m.has_method("_dict") else {}
	return String(p.get(Spine.SENSE_SIGHT, ""))
