extends RefCounted
## (gd6) THE BODY REMOTE ACROSS THE MESH: one gesture runs on the nearest linked phone.
##
## Wire (rides the direct-link chat channel, Mesh.send_remote, P2P only, never a router):
##   {"op": "remote", "action": <ALLOW>, "from": <sender's Hexy name>, "seq": <int, rising>}
## The receiver runs it only when: the shape is exact (shape_refusal), the action is on ALLOW,
## the sender is LINKED, its seq is newer than the last one heard from it, and RECV_GAP_MS has
## passed since its last one. The sender keeps SEND_GAP_MS between sends.
##
## ROVER (not built, no go): the command is generic {action, from, seq}; a rover subscribes
## later to Mesh.remote_heard like a phone does and maps the same verbs (plus its own) to motors.
## Keep this shape free of phone-only fields.
##
## Pure: no node, no clock of its own; a test feeds ids, links and times.

const OP: String = "remote"
## What a friend's gesture may do here. song/rest stay own-phone only. (2026-12-07, owner)
## "chat": Connect's ring "hi" cell -- the friend's Hexy says "hi from <name>" and opens the
## chat with that Hexy (live_glass.gd on_remote_heard), never a gesture's action.
const ALLOW: PackedStringArray = ["sound", "vibrate", "torch", "photo", "chat"]
const SEND_GAP_MS: int = 1000
const RECV_GAP_MS: int = 1000
const FROM_MAX: int = 40

var _seq: int = 0
var _sent_ms: int = -1000000
var _heard: Dictionary = {}  # peer id -> {seq, ms}


## "" when `d` is exactly one remote command; else why not.
static func shape_refusal(d: Dictionary) -> String:
	if d.size() != 4 or not (d.has("op") and d.has("action") and d.has("from") and d.has("seq")):
		return "a remote command is op, action, from, seq"
	if not d["op"] is String or String(d["op"]) != OP:
		return "not a remote command"
	if not d["action"] is String or not ALLOW.has(String(d["action"])):
		return "action not allowed"
	if not d["from"] is String or String(d["from"]).length() > FROM_MAX:
		return "from is a short name"
	# a JSON wire turns ints into floats: a whole float is a whole number
	var sq: Variant = d["seq"]
	if not (sq is int or (sq is float and is_equal_approx(float(sq), floorf(float(sq))))) or float(sq) < 0.0:
		return "seq is a whole number"
	return ""


## {msg} to send now, or {why}. Advances seq and the send clock only on success.
func make(action: String, from: String, now_ms: int) -> Dictionary:
	if not ALLOW.has(action):
		return {"why": "action not allowed"}
	if now_ms - _sent_ms < SEND_GAP_MS:
		return {"why": "too soon"}
	_seq += 1
	_sent_ms = now_ms
	return {"msg": {"op": OP, "action": action, "from": from.left(FROM_MAX), "seq": _seq}}


## "" when the command from `id` may run here now; else why not (recorded only when run).
func accept(id: String, msg: Dictionary, linked: bool, now_ms: int) -> String:
	var why: String = shape_refusal(msg)
	if why != "":
		return why
	if not linked:
		return "not a linked peer"
	var last: Dictionary = _heard.get(id, {})
	if not last.is_empty():
		if int(msg["seq"]) <= int(last["seq"]):
			return "old seq"
		if now_ms - int(last["ms"]) < RECV_GAP_MS:
			return "too soon"
	_heard[id] = {"seq": int(msg["seq"]), "ms": now_ms}
	return ""


## The nearest linked peer's id from Mesh.peers() rows, or "": direct first, then fewest hops,
## then most recently seen.
static func nearest_linked(peers: Variant) -> String:
	if not peers is Array:
		return ""
	var best: Dictionary = {}
	for p: Variant in peers:
		if not p is Dictionary or not bool((p as Dictionary).get("linked", false)):
			continue
		var d: Dictionary = p
		if best.is_empty() or _closer(d, best):
			best = d
	return String(best.get("id", ""))


static func _closer(a: Dictionary, b: Dictionary) -> bool:
	var ad: bool = bool(a.get("direct", false))
	var bd: bool = bool(b.get("direct", false))
	if ad != bd:
		return ad
	var ah: int = int(a.get("hops", 99))
	var bh: int = int(b.get("hops", 99))
	if ah != bh:
		return ah < bh
	var al: Variant = a.get("last_seen_ms")
	var bl: Variant = b.get("last_seen_ms")
	return int(al if al != null else -1) > int(bl if bl != null else -1)
