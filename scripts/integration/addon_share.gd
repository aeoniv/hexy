extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (ad2, step B19) AN ADD-ON FROM A HEXY NEAR. The phone's installed add-ons
## (addon_host.gd shareable(): the text of each attached add-on's addon.gd) are
## offered to every Hexy linked directly to it, by name, sha256 and source; an
## offer this phone lacks shows in its source's hexagon on 02 (addon_host.gd
## entries(), the row marked offer); a tap (act addon_request {hash}) asks for
## it; the pieces come back and the whole file, its sha256 matched to the
## offer's, goes through the same check and install as a file from the inbox
## (addon_host.gd stage): its manifest read from its text, nothing built, and
## then only staged: Hexy asks in the chat (one bubble, the chip "install",
## act addon_install_accept {id}) and only the tap attaches it
## (addon_host.gd attach_staged). The ask is the default while B19's open
## question (what the person is asked before an add-on attaches) stays open.
##
## THE PIECE ROAD, copied from the song's and the clips' (together.gd _send,
## _clip_send, ClipPool; TrackPool's offer / want / piece, its window, re-asks
## and sha256), never calling them: a third pool, AddonPool, whose messages are
## named addon_offer / addon_want / addon_chunk on the wire (so the song's and
## the clips' hearing never meet them), and its own send road: every row goes
## through Clean.split(.., Clean.allowance("addon", the linked Hexys)) before
## mesh.send_wallet, and every message heard through Clean.refusal(.., my id,
## Clean.allowance("addon", [my id])) before the pool hears it; nothing travels
## or is heard without the allowance.
##
## THE LINES. Each outcome is one said line ({n, text}, n rising), said once by
## model/connect.gd tick from the tick key `addon_share` (view()): installed, a
## refused manifest (with its reason), a corrupt transfer (the pool's reason), a
## retry exhaustion, an inbox with no new file.
##
## THE CLOCK. The mesh's pumped(now_ms) (the ring's clock) is the share's time:
## re-asks, re-offers once per AGAIN_MS and on a new link. No other time is read.

const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
const AddonAgreeScript = preload("res://scripts/logic/mesh/addon_agree.gd")

## (lg1) addon_agree: both halves of an add-on on (attached here, offered there)
## -> each side says it once and learns the pair from the other (addon_agree.gd).
## It travels the same road under the same "addon" allowance as the offer.
const KINDS: PackedStringArray = ["addon_offer", "addon_want", "addon_chunk", "addon_agree"]
const AGAIN_MS: int = 30000
const MAX_LINES: int = 8
const MAX_FILE_BYTES: int = 65536
const SOURCES: PackedStringArray = Spine.SENSE_KEYS
const ID_CHARS: String = "abcdefghijklmnopqrstuvwxyz0123456789_"


## The song's pool taking add-on files (hexy_<id>.gd, at most MAX_FILE_BYTES):
## give() is TrackPool's offer with the source in the offer; an offer heard is
## kept, never asked for by itself; request() asks for one.
class AddonPool:
	extends "res://scripts/logic/mesh/track_pool.gd"

	## hash -> {src, name, size, chunks, source}
	var _offers: Dictionary = {}

	func give(name: String, bytes: PackedByteArray, joined: Array, now_ms: int, source: Variant) -> Dictionary:
		if bytes.is_empty() or bytes.size() > MAX_FILE_BYTES:
			return _result(false, "invalid add-on size")
		if not _file_name(name):
			return _result(false, "not an add-on file")
		var h := hash_bytes(bytes)
		var recipients: Array = []
		var out := _result(true)
		for peer: Variant in joined:
			if peer is String and peer != "" and not recipients.has(peer):
				recipients.append(peer)
				var msg: Dictionary = make_offer(h, name, bytes.size())
				msg[KIND_OFFER]["source"] = source if (source is String and SOURCES.has(source)) else null
				out.send.append({"to": peer, "msg": msg})
		_serving[h] = {"name": name, "bytes": bytes.duplicate(), "last_ms": now_ms, "offered": recipients}
		_held[h] = name
		out["hash"] = h
		return out

	func _on_offer(src: String, o: Dictionary, _now: int) -> Dictionary:
		if not o.get("name") is String or not _file_name(String(o.name)):
			return _result(false, "not an add-on file")
		if not _whole(o.get("size")) or o["size"] <= 0 or o["size"] > MAX_FILE_BYTES:
			return _result(false, "invalid add-on size")
		if not _whole(o.get("chunks")) or int(o.chunks) != chunk_count_for(int(o["size"])):
			return _result(false, "invalid chunk count")
		var source: Variant = o.get("source")
		if source != null and not (source is String and SOURCES.has(source)):
			return _result(false, "not one of the six sources")
		var h: String = o.hash
		if ready(h) or _getting.has(h):
			return _result(true, "already held or receiving")
		_offers[h] = {"src": src, "name": String(o.name), "size": int(o["size"]), "chunks": int(o.chunks), "source": source}
		return _result(true)

	## Ask the offering Hexy for the add-on of sha256 `h`.
	func request(h: String, joined: Array, now: int) -> Dictionary:
		if ready(h):
			return _result(false, "already here")
		if _getting.has(h):
			return _result(true, "already receiving")
		var o: Dictionary = _offers.get(h, {})
		if o.is_empty() or not joined.has(o.src):
			return _result(false, "no Hexy near offers it")
		var g := {"src": o.src, "name": o.name, "size": o["size"], "count": o.chunks,
			"chunks": {}, "asked": [], "due_ms": 0, "retries": 0}
		_getting[h] = g
		var out := _result(true)
		out.send.append(_next(h, g, now))
		return out

	## The offers held from Hexys still linked, not here: [{hash, name, id, peer, source}].
	func offers(joined: Array) -> Array:
		var out: Array = []
		for h: String in _offers:
			var o: Dictionary = _offers[h]
			if joined.has(o.src) and not ready(h):
				out.append({"hash": h, "name": o.name, "id": String(o.name).get_basename(), "peer": o.src, "source": o.source})
		out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) + String(a.hash) < String(b.id) + String(b.hash))
		return out

	func tick(now_ms: int, joined: Array) -> Dictionary:
		for h: String in _offers.keys():
			if not joined.has(_offers[h].src):
				_offers.erase(h)
		return super.tick(now_ms, joined)

	func name_of(h: String) -> String:
		if _offers.has(h):
			return String(_offers[h].name)
		var g: Dictionary = _getting.get(h, {})
		return String(g.get("name", ""))

	static func _file_name(name: String) -> bool:
		var id: String = name.get_basename()
		if name.get_extension() != "gd" or not id.begins_with("hexy_") or id.length() <= 5:
			return false
		for c: String in id:
			if not ID_CHARS.contains(c):
				return false
		return true


var _host: WeakRef = null
var mesh: Object = null
var pool: AddonPool = AddonPool.new()
var agree: RefCounted = AddonAgreeScript.new()
var _lines: Array = []
var _n: int = 0
var _now: int = 0
var _again_ms: int = -1
var _offered_sig: String = ""
## sha256 -> the add-on's id, for every transfer asked.
var _asked: Dictionary = {}


func _init(host: Object = null) -> void:
	_host = weakref(host) if host != null else null


func host() -> Object:
	return _host.get_ref() if _host != null else null


static func hash_of(bytes: PackedByteArray) -> String:
	return TrackPoolScript.hash_bytes(bytes)


## Hear and pump on this mesh (the facade's wallet_heard, linked, pumped,
## send_wallet, is_linked, peers, my_id). Again with the same mesh: nothing.
func bind(p_mesh: Object) -> void:
	if p_mesh == mesh or p_mesh == null:
		return
	close()
	mesh = p_mesh
	mesh.wallet_heard.connect(_heard)
	mesh.linked.connect(_linked)
	mesh.pumped.connect(pump)


func close() -> void:
	if mesh != null:
		for pair: Array in [[mesh.wallet_heard, _heard], [mesh.linked, _linked], [mesh.pumped, pump]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])
	mesh = null


## The Hexys linked directly to this phone, sorted ids.
func linked() -> Array:
	var out: Array = []
	if mesh == null:
		return out
	var peers: Variant = mesh.peers()
	if peers is Array:
		for p: Variant in peers:
			if p is Dictionary and bool((p as Dictionary).get("linked", false)) and bool((p as Dictionary).get("direct", false)):
				out.append(String((p as Dictionary).get("id", "")))
	out.sort()
	return out


func _me() -> String:
	return String(mesh.my_id()) if mesh != null else ""


## The tick key `addon_share`: {lines: [{n, text}], offers: [...], staged: [{id, ...}]}.
func view() -> Dictionary:
	var hst: Object = host()
	return {"lines": _lines.duplicate(true), "offers": offers(),
		"staged": hst.staged() if hst != null else [], "agreed": agree.pairs()}


func offers() -> Array:
	return pool.offers(linked())


# -- the one send road ------------------------------------------------------------

func _send(answer: Dictionary) -> void:
	for row: Variant in answer.get("send", []):
		if not (row is Dictionary) or mesh == null:
			continue
		var to: String = String((row as Dictionary).get("to", ""))
		var msg: Variant = wire((row as Dictionary).get("msg"))
		var bad: String = refusal_of(msg, to)
		if bad != "":
			say("add-on · not clean: " + bad)
			continue
		mesh.send_wallet(to, msg)


## The send check of one row: Clean.split with the add-on's allowance naming the
## linked Hexys; "" when it may go to `to`.
func refusal_of(msg: Variant, to: String) -> String:
	var sp: Dictionary = CleanScript.split(msg, [to], CleanScript.allowance("addon", linked()))
	return String((sp["refused"] as Dictionary).get(to, ""))


## The pool's track_* message named addon_* for the wire, and back.
static func wire(msg: Variant) -> Variant:
	return _rename(msg, "track_", "addon_")


static func unwire(msg: Variant) -> Variant:
	return _rename(msg, "addon_", "track_")


static func _rename(msg: Variant, from: String, to: String) -> Variant:
	if not (msg is Dictionary):
		return msg
	var m: String = String((msg as Dictionary).get("m", ""))
	if not m.begins_with(from):
		return msg
	var kind: String = to + m.trim_prefix(from)
	var out: Dictionary = (msg as Dictionary).duplicate(true)
	out["m"] = kind
	if out.has(m):
		out[kind] = out[m]
		out.erase(m)
	return out


# -- hearing, pumping -----------------------------------------------------------

func _heard(peer: String, msg: Dictionary) -> void:
	var m: String = String(msg.get("m", ""))
	if not KINDS.has(m) or mesh == null or not bool(mesh.is_linked(peer)):
		return
	var me: String = _me()
	if CleanScript.refusal(msg, me, CleanScript.allowance("addon", [me])) != "":
		return
	var body: Variant = msg.get(m)
	if m == "addon_agree":
		_agree_out(agree.heard(peer, msg))
		return
	if m == "addon_offer":
		_agree_out(agree.offer_heard(peer, body))
	if m == "addon_want" and body is Dictionary:
		_serve(String((body as Dictionary).get("hash", "")))
	var out: Dictionary = pool.on_event(peer, unwire(msg), linked(), _now)
	_send(out)
	var done: Variant = out.get("completed")
	if done is Dictionary:
		_install(done as Dictionary, peer)
	elif m == "addon_chunk" and not bool(out.get("ok", false)):
		var reason: String = String(out.get("reason", ""))
		if reason.begins_with("sha256") or reason.begins_with("wrong piece"):
			var h: String = String((body as Dictionary).get("hash", "")) if body is Dictionary else ""
			say("%s · %s" % [_id_of(h), reason])


## The serving copy of an add-on this phone gives, made again when a want for it
## comes after the pool let it go idle (the offer's rows are not sent again).
func _serve(h: String) -> void:
	if h == "" or bool(pool.status(h)["serving"]):
		return
	var hst: Object = host()
	if hst == null:
		return
	for s: Dictionary in hst.shareable():
		if hash_of(s["bytes"]) == h:
			pool.give(String(s["name"]), s["bytes"], linked(), _now, s["source"])
			return


func _install(done: Dictionary, peer: String) -> void:
	var h: String = String(done["hash"])
	_asked.erase(h)
	var hst: Object = host()
	if hst == null:
		return
	var r: Dictionary = hst.stage(String(done["name"]), done["bytes"], h, peer, _now)
	if bool(r["ok"]):
		_ask(String(r["id"]))
	else:
		say("%s · refused: %s" % [String(r["id"]), String(r["reason"])])


func _linked(_peer: String) -> void:
	_offered_sig = ""
	_offer(_now)


## Once per mesh pump: the pool's re-asks and failures, and the offers made
## again when the linked set or what this phone holds changed, or AGAIN_MS passed.
func pump(now_ms: int) -> void:
	_now = now_ms
	var hst: Object = host()
	if hst != null:
		for id: String in hst.expire_staged(now_ms):
			say("%s · not installed: a day passed without a yes" % id)
	agree.set_linked(linked())
	var moved: Dictionary = pool.tick(now_ms, linked())
	_send(moved)
	for fl: Variant in moved.get("failed", []):
		var h: String = String((fl as Dictionary)["hash"])
		say("%s · %s" % [_id_of(h), String((fl as Dictionary)["reason"])])
		_asked.erase(h)
	_offer(now_ms)


func _offer(now_ms: int) -> void:
	var hst: Object = host()
	var peers: Array = linked()
	if hst == null or peers.is_empty():
		return
	var files: Array = hst.shareable()
	var sig: String = ",".join(PackedStringArray(peers)) + "|" + str(files.size()) + "|" + ",".join(PackedStringArray(files.map(func(s: Dictionary) -> String: return String(s["id"]))))
	if sig == _offered_sig and _again_ms >= 0 and now_ms - _again_ms < AGAIN_MS:
		return
	_offered_sig = sig
	_again_ms = now_ms
	_agree_out(agree.set_mine(files.map(func(f: Dictionary) -> Dictionary: return {"hash": hash_of(f["bytes"]), "id": String(f["id"])})))
	for s: Dictionary in files:
		_send(pool.give(String(s["name"]), s["bytes"], peers, now_ms, s["source"]))


## The agree's rows on the one send road; each pair learned is one said line.
func _agree_out(out: Dictionary) -> void:
	_send(out)
	for l: Variant in out.get("learned", []):
		say("%s · agreed with %s" % [String((l as Dictionary)["id"]), String((l as Dictionary)["peer"]).left(8)])


func _id_of(h: String) -> String:
	if _asked.has(h):
		return String(_asked[h])
	var n: String = pool.name_of(h)
	return n.get_basename() if n != "" else "add-on"


# -- the two acts -----------------------------------------------------------------

## act addon_request {hash}: ask the linked Hexy that offered it.
func request(h: String) -> Dictionary:
	var id: String = pool.name_of(h).get_basename()
	var r: Dictionary = pool.request(h, linked(), _now)
	if not bool(r.get("ok", false)):
		say("%s · %s" % [id if id != "" else "add-on", String(r.get("reason", ""))])
		return {"ok": false, "reason": String(r.get("reason", ""))}
	_asked[h] = id
	_send(r)
	return {"ok": true, "reason": ""}


## act addon_install_file: every new add-on file in the inbox, checked and
## installed; one line each.
func install_file() -> Dictionary:
	var hst: Object = host()
	if hst == null:
		return {"ok": false, "reason": "no add-ons on this ring"}
	var results: Array = hst.install_inbox(_now)
	if results.is_empty():
		say("add-on · no new add-on file on this phone")
		return {"ok": false, "reason": "no new add-on file on this phone"}
	var ok: bool = false
	for r: Dictionary in results:
		if bool(r["ok"]):
			ok = true
			_ask(String(r["id"]))
		else:
			say("%s · refused: %s" % [String(r["id"]), String(r["reason"])])
	return {"ok": ok, "reason": "" if ok else String((results[0] as Dictionary)["reason"])}


## The ask: one line naming what waits (its source, its size, who gave it);
## the chat hangs the chip "install" on it (screen_model.gd chips_now reads
## view().staged).
func _ask(id: String) -> void:
	var hst: Object = host()
	for w: Dictionary in (hst.staged() if hst != null else []):
		if String(w["id"]) == id:
			var from: String = String(w["from"])
			say("%s · install? %s · %d KB · %s" % [id, str(w["source"]) if w["source"] != null else "no source",
				ceili(float(w["size"]) / 1024.0), ("from " + from.left(8)) if from != "" else "from a file"])
			return


## act addon_install_accept {id}: the person's yes, the staged add-on attached.
func accept(id: String) -> Dictionary:
	var hst: Object = host()
	if hst == null:
		return {"ok": false, "reason": "no add-ons on this ring"}
	var r: Dictionary = hst.attach_staged(id, _now)
	if bool(r["ok"]):
		say("%s · installed" % id)
		_offered_sig = ""
		_offer(_now)
	else:
		say("%s · refused: %s" % [id, String(r["reason"])])
	return {"ok": bool(r["ok"]), "reason": String(r["reason"])}


## One said line; the newest MAX_LINES kept.
func say(text: String) -> void:
	_n += 1
	_lines.append({"n": _n, "text": text})
	while _lines.size() > MAX_LINES:
		_lines.pop_front()
