extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
## (gd6, owner round 4 A) THE TOGETHER COIN. Two linked phones that each recognise the
## SAME skill within WINDOW_MS of each other both earn one coin, on the coin road a
## shared rhythm takes (actions.gd commit -> _apply -> _mint_feed: line 6, people).
##   send   each recognition on this phone (actions._recognised) goes to every Hexy
##          linked directly as one small signed message over the existing link
##          (mesh.send_wallet, the road body_read and the acts take):
##          {m: "together_seen", id, name, input, kind, wall_ms[, room_ms]}
##          room_ms is the room clock's instant (mesh.room_time: the radio/chirp
##          clock both phones share) when it is ready; wall_ms always
##   hear   a together_seen from a Hexy linked to this phone, checked (Clean, shape)
##   match  each new event (mine or theirs) against the other side's events of the last
##          KEEP_MS: the same skill (same name, or the same kind of change on the same
##          sense: both a gesture on motion, both a state on light) and |dt| <= WINDOW_MS,
##          dt on the room clock when both carry it, else on the wall clocks
##          A skill shared from the peer (skill_exchange, the existing share road)
##          keeps its name, so it matches by name; two skills learnt apart match by
##          sense + kind (the action is the phone's own and is not compared)
##   coin   one per pair per skill per COOLDOWN_MS; each phone credits itself once
##          (both phones see the match from their own two events)
## Proof: "hexy proof: together_seen <name> peer=<id8> dt_ms=<n>",
##        "hexy proof: together_coin <name> coin=<id> members=2",
##        "hexy proof: together_none <name> why=<why>" (matched, no coin: cooldown, the day's line-6 coin).
## The chat (both screens): "together: wave · +1 coin" (notes(), the tick's together_notes).

## (gd6, tg6: 1 of 8 joint waves paid) 3 s between the two ONSETS (each gesture's start,
## not its recognition: the cut closes a wave 0.5 to 1.5 s after it, differently per phone)
const WINDOW_MS: int = 3000
## (gd6, owner 2026-10-22) one shared gesture pays once: the same pair and skill within
## 10 s is the same moment (no other limit, no daily cap).
const COOLDOWN_MS: int = 10000
const KEEP_MS: int = 10000
const KEEP_N: int = 16
const NAME_MAX: int = 40
const M: String = Spine.RADIO.together_seen

var mesh: Object = null
## (name, peer, evidence) -> {minted, id, why, balance}: the coin road (actions.gd).
var credit: Callable = Callable()
## The wall clock in unix ms (Clock.the().wall_ms() by default; a test drives it).
var wall_ms: Callable = func() -> int: return Clock.the().wall_ms()
## The room clock's instant now, or null when it is not ready.
var room_ms: Callable = Callable()

var _mine: Array = []          # [{id, name, input, kind, wall_ms, room_ms}]
var _theirs: Dictionary = {}   # peer -> [events]
var _cool: Dictionary = {}     # "<peer>|<skill key>" -> wall ms of the coin
var _used: Dictionary = {}     # "<my id>|<peer>|<their id>" -> true
var _n: int = 0
var _notes: Array = []          # [{n, text}]
var _notes_n: int = 0


func _init(p_mesh: Object) -> void:
	mesh = p_mesh
	if mesh != null and mesh.has_signal("wallet_heard"):
		mesh.wallet_heard.connect(hear)
	else:
		mesh = null
	room_ms = _room_now


func close() -> void:
	if mesh != null and mesh.wallet_heard.is_connected(hear):
		mesh.wallet_heard.disconnect(hear)
	# the callables hold the owner (and room_ms this object): let them go, no cycle at exit
	credit = Callable()
	wall_ms = Callable()
	room_ms = Callable()
	mesh = null


func _room_now() -> Variant:
	if mesh == null or not mesh.has_method("room_time"):
		return null
	var st: Variant = mesh.room_time()
	if st is Dictionary and bool((st as Dictionary).get("ready", false)) and ((st as Dictionary).get("instant_ms") is float or (st as Dictionary).get("instant_ms") is int):
		return int(roundf(float((st as Dictionary).instant_ms)))
	return null


## The chat lines for the screen: [{n, text}], the newest last.
func notes() -> Array:
	return _notes.duplicate(true)


func _note(text: String) -> void:
	_notes_n += 1
	_notes.append({"n": _notes_n, "text": text})
	if _notes.size() > 8:
		_notes = _notes.slice(_notes.size() - 8)


## THIS PHONE RECOGNISED a skill: kept, sent to every Hexy linked directly, matched.
## `onset_age_ms`: how long before now the change began (the window's onset).
func seen(name: String, input: String, kind: String, onset_age_ms: int = 0) -> Dictionary:
	_n += 1
	if not wall_ms.is_valid():
		return {}
	var e: Dictionary = {"id": "%d-%d" % [int(wall_ms.call()) % 100000000, _n], "name": name.substr(0, NAME_MAX),
		"input": input, "kind": kind, "wall_ms": int(wall_ms.call()) - maxi(0, onset_age_ms)}
	var room: Variant = room_ms.call() if room_ms.is_valid() else null
	if room != null:
		e["room_ms"] = int(room) - maxi(0, onset_age_ms)
	_mine.append(e)
	_prune()
	_broadcast(e)
	for peer: String in _theirs:
		for t: Dictionary in (_theirs[peer] as Array):
			_try(e, peer, t)
	return e


func _broadcast(e: Dictionary) -> void:
	if mesh == null:
		return
	var peers: Variant = mesh.peers()
	if not (peers is Array):
		return
	var msg: Dictionary = e.duplicate()
	msg["m"] = M
	if CleanScript.refusal(msg) != "":
		return
	for p: Variant in peers:
		if p is Dictionary and bool((p as Dictionary).get("linked", false)) and (p as Dictionary).get("direct", true) != false:
			mesh.send_wallet(String((p as Dictionary).id), msg)


## A together_seen from a Hexy linked to this phone.
func hear(peer: String, msg: Dictionary) -> void:
	if String(msg.get("m", "")) != M or mesh == null or not bool(mesh.is_linked(peer)):
		return
	if CleanScript.refusal(msg) != "" or not shape_ok(msg):
		return
	var t: Dictionary = {"id": String(msg.id), "name": String(msg.name), "input": String(msg.input), "kind": String(msg.kind),
		"wall_ms": int(msg.wall_ms), "heard_ms": int(wall_ms.call())}
	if msg.get("room_ms") is int or msg.get("room_ms") is float:
		t["room_ms"] = int(msg.room_ms)
	var list: Array = _theirs.get(peer, [])
	list.append(t)
	_theirs[peer] = list
	_prune()
	for e: Dictionary in _mine:
		_try(e, peer, t)


static func shape_ok(msg: Dictionary) -> bool:
	return msg.get("id") is String and String(msg.id) != "" and msg.get("name") is String and String(msg.name) != "" \
		and String(msg.name).length() <= NAME_MAX and msg.get("input") is String and msg.get("kind") is String \
		and (msg.get("wall_ms") is int or msg.get("wall_ms") is float)


## The same skill on both phones: the same name, or the same kind of change on the same sense.
static func same_skill(a: Dictionary, b: Dictionary) -> bool:
	if String(a.name).strip_edges().to_lower() == String(b.name).strip_edges().to_lower():
		return true
	return String(a.input) != "" and String(a.input) == String(b.input) and String(a.kind) == String(b.kind)


## The pair's skill key (the same on both phones).
static func skill_key(a: Dictionary, b: Dictionary) -> String:
	if String(a.name).strip_edges().to_lower() == String(b.name).strip_edges().to_lower():
		return "n:" + String(a.name).strip_edges().to_lower()
	return "s:%s:%s" % [String(a.input), String(a.kind)]


## mine - theirs in ms: on the room clock when both carry it, else on the wall clocks.
static func dt_of(a: Dictionary, b: Dictionary) -> int:
	if a.has("room_ms") and b.has("room_ms"):
		return int(a.room_ms) - int(b.room_ms)
	return int(a.wall_ms) - int(b.wall_ms)


func _try(e: Dictionary, peer: String, t: Dictionary) -> void:
	var used: String = "%s|%s|%s" % [String(e.id), peer, String(t.id)]
	if _used.has(used) or not same_skill(e, t):
		return
	var dt: int = dt_of(e, t)
	if absi(dt) > WINDOW_MS:
		return
	_used[used] = true
	var name: String = String(e.name)
	ProofScript.raw("together_seen %s peer=%s dt_ms=%d" % [name, ProofScript.peer8(peer), dt])
	var key: String = peer + "|" + skill_key(e, t)
	var now: int = int(wall_ms.call())
	if _cool.has(key) and now - int(_cool[key]) < COOLDOWN_MS:
		ProofScript.raw("together_none %s why=cooldown %d s" % [name, (COOLDOWN_MS - (now - int(_cool[key]))) / 1000])
		return
	_cool[key] = now
	var got: Dictionary = credit.call(name, peer, {"name": name, "peer": peer, "mine": e.duplicate(), "theirs": t.duplicate(),
		"dt_ms": dt, "members": 2, "key": skill_key(e, t)}) if credit.is_valid() else {"minted": false, "why": "no coin road"}
	if bool(got.get("minted", false)):
		ProofScript.raw("together_coin %s coin=%s members=2" % [name, String(got.get("id", "")).substr(0, 16)])
		_note("together: %s · +1 coin" % name)
	else:
		var why: String = String(got.get("why", "no coin"))
		ProofScript.raw("together_none %s why=%s" % [name, why])
		_note("together: %s · no coin: %s" % [name, why])


func _prune() -> void:
	var now: int = int(wall_ms.call())
	_mine = _mine.filter(func(e): return now - int(e.wall_ms) <= KEEP_MS)
	if _mine.size() > KEEP_N:
		_mine = _mine.slice(_mine.size() - KEEP_N)
	for peer in _theirs.keys():
		var list: Array = (_theirs[peer] as Array).filter(func(e): return now - int(e.heard_ms) <= KEEP_MS)
		if list.size() > KEEP_N:
			list = list.slice(list.size() - KEEP_N)
		if list.is_empty():
			_theirs.erase(peer)
		else:
			_theirs[peer] = list
	for k in _cool.keys():
		if now - int(_cool[k]) >= COOLDOWN_MS:
			_cool.erase(k)
	if _used.size() > 256:
		_used.clear()
