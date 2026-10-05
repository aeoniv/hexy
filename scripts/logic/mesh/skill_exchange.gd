extends RefCounted

## One skill, one coin, over the linked one-hop wallet hook. The learner asks
## for each piece until it arrives. Only a complete SHA-256-checked record can
## reach the restore call. A paid entry is sent again until the teacher has it.
const RecordGate := preload("res://scripts/logic/journal/skill_record.gd")
const StoreScript := preload("res://scripts/logic/journal/skill_store.gd")
const PIECE_BYTES := 8000
const MAX_RECORD_BYTES := 1000000

signal ended(peer: String, name: String, outcome: String)

var mesh: Object
var web: Object
var store: Object
var restore: Callable
var forget: Callable
var relations: Object
var _asks: Dictionary = {}
var _offers: Dictionary = {}
var _complete: Dictionary = {}
var sent: int = 0


func _init(p_mesh: Object, p_web: Object, p_store: Object, p_restore: Callable,
		p_forget: Callable = Callable(), p_relations: Object = null) -> void:
	mesh = p_mesh
	web = p_web
	store = p_store
	restore = p_restore
	forget = p_forget
	relations = p_relations
	mesh.wallet_heard.connect(hear)
	mesh.linked.connect(retry_peer)


func refresh_names() -> void:
	var names: Array = []
	for row: Variant in store.records:
		if String((row as Dictionary).get("from_id", "")) == "":
			names.append(String((row as Dictionary).get("name", "")))
	mesh.set_skills(names)


## Called after the learner's confirmation tap. A zero balance sends nothing.
func request(peer: String, name: String) -> Dictionary:
	if not mesh.is_linked(peer):
		return {"ok": false, "reason": "not linked"}
	if web.balance(mesh.my_id()) < 1:
		return {"ok": false, "reason": "no coin"}
	if name.strip_edges() == "" or not store.by_name(name).is_empty():
		return {"ok": false, "reason": "no skill to learn"}
	var tx: String = (mesh.my_id() + ":" + peer + ":" + name).sha256_text()
	_asks[tx] = {"peer": peer, "name": name, "part": 0, "parts": [], "hash": "", "count": 0, "bytes": 0}
	_send(peer, {"m": "skill_ask", "tx": tx, "name": name})
	return {"ok": true, "tx": tx}


func retry(tx: String) -> void:
	if _asks.has(tx):
		var a: Dictionary = _asks[tx]
		if int(a.count) == 0:
			_send(String(a.peer), {"m": "skill_ask", "tx": tx, "name": String(a.name)})
		else:
			_send(String(a.peer), {"m": "skill_piece_ask", "tx": tx, "part": int(a.part)})
	elif _complete.has(tx):
		var done: Dictionary = _complete[tx]
		_send(String(done.peer), {"m": "skill_paid", "tx": tx, "entry": done.entry})


func retry_peer(peer: String) -> void:
	for tx: String in _asks:
		if String((_asks[tx] as Dictionary).peer) == peer:
			retry(tx)
	for tx: String in _complete:
		if String((_complete[tx] as Dictionary).peer) == peer:
			retry(tx)


func hear(peer: String, msg: Dictionary) -> void:
	var kind: String = String(msg.get("m", ""))
	if not kind.begins_with("skill_") or not mesh.is_linked(peer):
		return
	var tx: String = String(msg.get("tx", ""))
	if tx.length() != 64:
		return
	match kind:
		"skill_ask":
			var name: String = String(msg.get("name", ""))
			var row: Dictionary = store.by_name(name)
			if row.is_empty() or String(row.get("from_id", "")) != "":
				_send(peer, {"m": "skill_refused", "tx": tx, "why": "not taught here"})
				return
			var record: Dictionary = StoreScript._without_tags(row)
			record["from_peer"] = mesh.my_id()
			var bytes: PackedByteArray = JSON.stringify(record).to_utf8_buffer()
			if bytes.size() > MAX_RECORD_BYTES:
				_send(peer, {"m": "skill_refused", "tx": tx, "why": "record too large"})
				return
			_offers[tx] = {"peer": peer, "name": name, "bytes": bytes,
				"hash": _hash(bytes), "count": ceili(float(bytes.size()) / PIECE_BYTES)}
			_meta(tx)
		"skill_meta":
			if not _asks.has(tx):
				return
			var a: Dictionary = _asks[tx]
			var count: int = int(msg.get("count", 0))
			var size: int = int(msg.get("bytes", 0))
			if peer != String(a.peer) or count < 1 or size < 1 or size > MAX_RECORD_BYTES or count != ceili(float(size) / PIECE_BYTES):
				return
			a.hash = String(msg.get("hash", ""))
			a.count = count
			a.bytes = size
			_send(peer, {"m": "skill_piece_ask", "tx": tx, "part": int(a.part)})
		"skill_piece_ask":
			if not _offers.has(tx):
				return
			var o: Dictionary = _offers[tx]
			if String(o.peer) != peer:
				return
			var part: int = int(msg.get("part", -1))
			if part < 0 or part >= int(o.count):
				return
			var bytes: PackedByteArray = o.bytes
			_send(peer, {"m": "skill_piece", "tx": tx, "part": part,
				"data": Marshalls.raw_to_base64(bytes.slice(part * PIECE_BYTES, (part + 1) * PIECE_BYTES))})
		"skill_piece":
			if not _asks.has(tx):
				return
			var a: Dictionary = _asks[tx]
			if String(a.peer) != peer or int(msg.get("part", -1)) != int(a.part):
				return
			var chunk: PackedByteArray = Marshalls.base64_to_raw(String(msg.get("data", "")))
			if chunk.is_empty() or chunk.size() > PIECE_BYTES:
				return
			(a.parts as Array).append(chunk)
			a.part = int(a.part) + 1
			if int(a.part) < int(a.count):
				_send(peer, {"m": "skill_piece_ask", "tx": tx, "part": int(a.part)})
			else:
				_finish(peer, tx, a)
		"skill_paid":
			if not _offers.has(tx) or String((_offers[tx] as Dictionary).peer) != peer:
				return
			var entry: Variant = msg.get("entry", null)
			if not entry is Dictionary or String((entry as Dictionary).get("by", "")) != peer or String((entry as Dictionary).get("to", "")) != mesh.my_id() or String((entry as Dictionary).get("act", "")) != String((_offers[tx] as Dictionary).name):
				return
			var result: Dictionary = web.append(entry as Dictionary)
			if (result.get("refused", []) as Array).is_empty() and bool(web.status(String((entry as Dictionary).get("id", ""))).get("moves", false)):
				_send(peer, {"m": "skill_done", "tx": tx})
				if not bool((_offers[tx] as Dictionary).get("paid", false)):
					(_offers[tx] as Dictionary).paid = true
					ended.emit(peer, String((_offers[tx] as Dictionary).name), "paid")
		"skill_done":
			if _complete.has(tx) and String((_complete[tx] as Dictionary).peer) == peer:
				_complete.erase(tx)
		"skill_refused":
			if _asks.has(tx) and String((_asks[tx] as Dictionary).peer) == peer:
				var name: String = String((_asks[tx] as Dictionary).name)
				_asks.erase(tx)
				ended.emit(peer, name, "refused")
			elif _offers.has(tx) and String((_offers[tx] as Dictionary).peer) == peer:
				var name: String = String((_offers[tx] as Dictionary).name)
				_offers.erase(tx)
				ended.emit(peer, name, "refused")
		"skill_recognised":
			if relations == null:
				return
			var original_id: String = String(msg.get("skill_id", ""))
			var row: Dictionary = store.by_id(original_id)
			if row.is_empty() or String(row.get("from_id", "")) != "":
				return
			var paid: bool = false
			for entry: Variant in web.entries():
				var e: Dictionary = entry
				if String(e.get("kind", "")) == "pay" and String(e.get("by", "")) == peer and String(e.get("to", "")) == mesh.my_id() and String(e.get("act", "")) == String(row.name) and bool(web.status(String(e.id)).get("moves", false)):
					paid = true
					break
			if paid:
				relations.recognised(peer, original_id, "taught")


func _meta(tx: String) -> void:
	var o: Dictionary = _offers[tx]
	_send(String(o.peer), {"m": "skill_meta", "tx": tx, "hash": String(o.hash),
		"count": int(o.count), "bytes": (o.bytes as PackedByteArray).size()})


func _finish(peer: String, tx: String, a: Dictionary) -> void:
	var bytes: PackedByteArray = PackedByteArray()
	for part: Variant in a.parts:
		bytes.append_array(part as PackedByteArray)
	if bytes.size() != int(a.bytes) or _hash(bytes) != String(a.hash):
		_refuse(peer, tx, String(a.name))
		return
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not parsed is Dictionary:
		_refuse(peer, tx, String(a.name))
		return
	var rec: Dictionary = StoreScript._without_tags(parsed as Dictionary)
	if String(rec.get("from_peer", "")) != peer or String(rec.get("name", "")) != String(a.name) or RecordGate.check(rec) != "":
		_refuse(peer, tx, String(a.name))
		return
	rec["id"] = "skill-in-" + tx
	rec["from_id"] = peer
	rec["origin_id"] = String((parsed as Dictionary).get("id", ""))
	rec["from"] = peer
	var columns: Array = rec.columns
	for i in columns.size():
		var column: Dictionary = (columns[i] as Dictionary).duplicate(true)
		column["skill_id"] = "%s#%d" % [String(rec.id), i]
		columns[i] = column
	var restored: Dictionary = restore.call(rec)
	if not bool(restored.get("ok", false)):
		_refuse(peer, tx, String(a.name))
		return
	var kept: Dictionary = store.add(rec)
	if not bool(kept.get("ok", false)):
		_undo(rec)
		_refuse(peer, tx, String(a.name))
		return
	var paid: Dictionary = web.pay(peer, String(a.name), [peer])
	if not bool(paid.get("ok", false)):
		store.remove(String(rec.id))
		_undo(rec)
		_refuse(peer, tx, String(a.name))
		return
	var entry: Dictionary = paid.entry
	_complete[tx] = {"peer": peer, "entry": entry}
	_asks.erase(tx)
	_send(peer, {"m": "skill_paid", "tx": tx, "entry": entry})
	ended.emit(peer, String(a.name), "paid and received")


func _undo(rec: Dictionary) -> void:
	if forget.is_valid():
		forget.call(rec)


func _refuse(peer: String, tx: String, name: String) -> void:
	_asks.erase(tx)
	_send(peer, {"m": "skill_refused", "tx": tx, "why": "record refused"})
	ended.emit(peer, name, "refused")


## The one call from the practice wiring after this brain recognises skill_id.
func recognised(skill_id: String) -> bool:
	if relations == null:
		return false
	var row: Dictionary = store.by_id(skill_id)
	var peer: String = String(row.get("from_id", ""))
	var original_id: String = String(row.get("origin_id", ""))
	if peer == "" or original_id == "":
		return false
	var first: bool = bool(relations.recognised(peer, original_id, "learned"))
	_send(peer, {"m": "skill_recognised", "tx": (mesh.my_id() + ":" + peer + ":" + String(row.name)).sha256_text(),
		"skill_id": original_id})
	return first


func _send(peer: String, msg: Dictionary) -> void:
	if bool(mesh.send_wallet(peer, msg)):
		sent += 1


static func _hash(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()
