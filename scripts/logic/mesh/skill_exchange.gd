extends RefCounted

const RecordGate := preload("res://scripts/logic/journal/skill_record.gd")
const StoreScript := preload("res://scripts/logic/journal/skill_store.gd")
const PIECE_BYTES := 8000
const MAX_RECORD_BYTES := 1000000
const MAX_OPEN := 16
const MAX_PEER_OPEN := 4
const MAX_PEER_BYTES := 1000000
const MAX_OPEN_BYTES := 2000000
const STALE_MS := 120000

signal ended(peer: String, name: String, outcome: String)

var mesh: Object
var web: Object
var store: Object
var restore: Callable
var forget: Callable
var relations: Object
var _asks: Dictionary = {}
var _serial: int = 0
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
	web.effect_changed.connect(func(_id: String, _moves: bool) -> void: refresh_names())
	refresh_names()

func refresh_names() -> void:
	var names: Array = []
	for value: Variant in store.records:
		var row: Dictionary = value
		row["available"] = _available(row)
		if bool(row.available):
			names.append(String(row.get("name", "")))
	mesh.set_skills(names)

func _available(row: Dictionary) -> bool:
	var payment: String = String(row.get("payment_id", ""))
	return payment == "" or bool(web.status(payment).get("moves", false))

func row_state(row: Dictionary) -> Dictionary:
	return {"available": _available(row), "payment_id": String(row.get("payment_id", ""))}

func request(peer: String, name: String) -> Dictionary:
	if not mesh.is_linked(peer):
		return {"ok": false, "reason": "not linked"}
	if web.balance(mesh.my_id()) < 1 and _payment_for(peer, "") == "":
		# A paid, interrupted request is retried after its metadata supplies the hash.
		var paid_before: bool = false
		for value: Variant in web.entries():
			var e: Dictionary = value
			if String(e.get("kind", "")) == "pay" and String(e.get("by", "")) == mesh.my_id() and String(e.get("to", "")) == peer and String(e.get("act", "")).length() == 64 and bool(web.status(String(e.id)).get("moves", false)):
				paid_before = true
		if not paid_before:
			return {"ok": false, "reason": "no coin"}
	var held: Dictionary = store.by_name(name)
	if name.strip_edges() == "" or (not held.is_empty() and (String(held.get("from_id", "")) != peer or not _available(held))):
		return {"ok": false, "reason": "no skill to learn"}
	_expire()
	if not _room(peer, 0):
		return {"ok": false, "reason": "too many transfers"}
	_serial += 1
	var tx: String = (mesh.my_id() + peer + name + str(_serial) + str(Clock.the().ticks_ms())).sha256_text()
	_asks[tx] = {"peer": peer, "name": name, "part": 0, "parts": [], "hash": "", "count": 0, "bytes": 0, "payment": "", "at": Clock.the().ticks_ms()}
	_send(peer, {"m": "skill_ask", "tx": tx, "name": name})
	return {"ok": true, "tx": tx}

func retry(tx: String) -> void:
	_expire()
	if not _asks.has(tx):
		return
	var a: Dictionary = _asks[tx]
	if int(a.count) == 0:
		_send(String(a.peer), {"m": "skill_ask", "tx": tx, "name": String(a.name)})
	else:
		_send_payment(String(a.peer), tx, a)
		_send(String(a.peer), {"m": "skill_piece_ask", "tx": tx, "part": int(a.part), "hash": String(a.hash), "payment": String(a.payment)})

func retry_peer(peer: String) -> void:
	refresh_names()
	for tx: String in _asks.keys():
		if String((_asks[tx] as Dictionary).peer) == peer:
			retry(tx)
	_send_recognitions(peer)

func _record(name: String) -> Dictionary:
	var row: Dictionary = store.by_name(name)
	if row.is_empty() or not _available(row):
		return {}
	var rec: Dictionary = StoreScript._without_tags(row)
	rec.erase("available")
	# Provenance is the teacher carrying this copy, including a paid learner who teaches onward.
	rec["from_peer"] = mesh.my_id()
	return rec

func _record_bytes(name: String) -> PackedByteArray:
	var rec: Dictionary = _record(name)
	return JSON.stringify(rec).to_utf8_buffer() if not rec.is_empty() else PackedByteArray()

func hear(peer: String, msg: Dictionary) -> void:
	_expire()
	var kind: String = String(msg.get("m", ""))
	if not kind.begins_with("skill_") or not mesh.is_linked(peer):
		return
	if kind == "skill_recognised" or kind == "skill_recognised_ack":
		_recognition(peer, msg)
		return
	var tx: String = String(msg.get("tx", ""))
	if tx.length() != 64:
		return
	match kind:
		"skill_ask":
			var name: String = String(msg.get("name", ""))
			var bytes: PackedByteArray = _record_bytes(name)
			if bytes.is_empty() or bytes.size() > MAX_RECORD_BYTES:
				_send(peer, {"m": "skill_refused", "tx": tx, "why": "record unavailable"})
				return
			_send(peer, {"m": "skill_meta", "tx": tx, "hash": _hash(bytes), "count": ceili(float(bytes.size()) / PIECE_BYTES), "bytes": bytes.size()})
		"skill_meta":
			if not _asks.has(tx):
				return
			var a: Dictionary = _asks[tx]
			var count: int = int(msg.get("count", 0))
			var size: int = int(msg.get("bytes", 0))
			var hash: String = String(msg.get("hash", ""))
			if peer != String(a.peer) or count < 1 or size < 1 or size > MAX_RECORD_BYTES or count != ceili(float(size) / PIECE_BYTES) or hash.length() != 64:
				return
			if int(a.count) != 0 and (String(a.hash) != hash or int(a.bytes) != size):
				return
			if int(a.count) == 0 and not _room(peer, size):
				_refuse(peer, tx, String(a.name))
				return
			a.hash = hash
			a.count = count
			a.bytes = size
			var payment: String = _payment_for(peer, hash)
			if payment == "":
				var paid: Dictionary = web.pay(peer, hash, [peer])
				if not bool(paid.get("ok", false)):
					_refuse(peer, tx, String(a.name))
					return
				payment = String(paid.id)
			a.payment = payment
			_send_payment(peer, tx, a)
			_send(peer, {"m": "skill_piece_ask", "tx": tx, "part": int(a.part), "hash": hash, "payment": payment})
		"skill_paid":
			var value: Variant = msg.get("entry", null)
			if not value is Dictionary:
				return
			var entry: Dictionary = value
			if String(entry.get("by", "")) != peer or String(entry.get("to", "")) != mesh.my_id() or String(entry.get("kind", "")) != "pay":
				return
			var result: Dictionary = web.append(entry)
			if not bool(result.get("ok", false)) and not (result.get("refused", []) as Array).is_empty():
				var parents: Array = entry.get("p", [])
				for p: Variant in parents:
					if String(p) != "" and not web.has(String(p)):
						_send(peer, {"m": "skill_parent_want", "tx": tx, "id": String(p)})
		"skill_parent_want":
			var id: String = String(msg.get("id", ""))
			var needed: Dictionary = {}
			var todo: Array[String] = [id]
			while not todo.is_empty():
				var next_id: String = todo.pop_back()
				if needed.has(next_id):
					continue
				var ancestor: Dictionary = web.get_entry(next_id)
				if ancestor.is_empty():
					continue
				needed[next_id] = true
				for parent_id: Variant in ancestor.get("p", []):
					if String(parent_id) != "":
						todo.append(String(parent_id))
			for ancestor: Variant in web.entries_for(needed.keys()):
				_send(peer, {"m": "skill_parent", "tx": tx, "entry": ancestor})
			if _asks.has(tx):
				_send_payment(peer, tx, _asks[tx])
		"skill_parent":
			var value: Variant = msg.get("entry", null)
			if not value is Dictionary:
				return
			var entry: Dictionary = value
			var result: Dictionary = web.append(entry)
			if not bool(result.get("ok", false)):
				for p: Variant in entry.get("p", []):
					if String(p) != "" and not web.has(String(p)):
						_send(peer, {"m": "skill_parent_want", "tx": tx, "id": String(p)})
		"skill_piece_ask":
			var name: String = ""
			var hash: String = String(msg.get("hash", ""))
			var payment: String = String(msg.get("payment", ""))
			var entry: Dictionary = web.get_entry(payment)
			if entry.is_empty() or String(entry.get("act", "")) != hash or String(entry.get("by", "")) != peer or String(entry.get("to", "")) != mesh.my_id() or not bool(web.status(payment).get("moves", false)):
				_send(peer, {"m": "skill_payment_want", "tx": tx, "payment": payment})
				return
			for value: Variant in store.records:
					var row: Dictionary = value
					var bytes: PackedByteArray = _record_bytes(String(row.get("name", "")))
					if not bytes.is_empty() and _hash(bytes) == hash:
						name = String(row.name)
						break
			if name == "":
				return
			var bytes: PackedByteArray = _record_bytes(name)
			var part: int = int(msg.get("part", -1))
			if part < 0 or part >= ceili(float(bytes.size()) / PIECE_BYTES):
				return
			_send(peer, {"m": "skill_piece", "tx": tx, "part": part, "hash": hash,
				"data": Marshalls.raw_to_base64(bytes.slice(part * PIECE_BYTES, (part + 1) * PIECE_BYTES))})
		"skill_payment_want":
			if _asks.has(tx):
				var a: Dictionary = _asks[tx]
				if String(a.peer) == peer:
					_send_payment(peer, tx, a)
		"skill_piece":
			if not _asks.has(tx):
				return
			var a: Dictionary = _asks[tx]
			if peer != String(a.peer) or int(msg.get("part", -1)) != int(a.part) or String(msg.get("hash", "")) != String(a.hash):
				return
			var chunk: PackedByteArray = Marshalls.base64_to_raw(String(msg.get("data", "")))
			if chunk.is_empty() or chunk.size() > PIECE_BYTES:
				return
			(a.parts as Array).append(chunk)
			a.part = int(a.part) + 1
			a.at = Clock.the().ticks_ms()
			if int(a.part) < int(a.count):
				_send(peer, {"m": "skill_piece_ask", "tx": tx, "part": int(a.part), "hash": String(a.hash), "payment": String(a.payment)})
			else:
				_finish(peer, tx, a)
		"skill_refused":
			if _asks.has(tx) and String((_asks[tx] as Dictionary).peer) == peer:
				var name: String = String((_asks[tx] as Dictionary).name)
				_asks.erase(tx)
				ended.emit(peer, name, "refused")
			_send(peer, {"m": "skill_refused_ack", "tx": tx})
		"skill_refused_ack":
			pass

func _payment_for(peer: String, hash: String) -> String:
	if hash == "":
		return ""
	for value: Variant in web.entries():
		var e: Dictionary = value
		if String(e.get("kind", "")) == "pay" and String(e.get("by", "")) == mesh.my_id() and String(e.get("to", "")) == peer and String(e.get("act", "")) == hash and bool(web.status(String(e.id)).get("moves", false)):
			return String(e.id)
	return ""

func _send_payment(peer: String, tx: String, a: Dictionary) -> void:
	var entry: Dictionary = web.get_entry(String(a.payment))
	if not entry.is_empty():
		_send(peer, {"m": "skill_paid", "tx": tx, "entry": entry})

func _finish(peer: String, tx: String, a: Dictionary) -> void:
	var bytes: PackedByteArray = PackedByteArray()
	for part: Variant in a.parts:
		bytes.append_array(part as PackedByteArray)
	if bytes.size() != int(a.bytes) or _hash(bytes) != String(a.hash):
		_defer(peer, tx, a)
		return
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not parsed is Dictionary:
		_defer(peer, tx, a)
		return
	var rec: Dictionary = StoreScript._without_tags(parsed as Dictionary)
	if String(rec.get("from_peer", "")) != peer or String(rec.get("name", "")) != String(a.name) or RecordGate.check(rec) != "":
		_defer(peer, tx, a)
		return
	var payment: String = String(a.get("payment", ""))
	var e: Dictionary = web.get_entry(payment)
	if e.is_empty() or String(e.get("act", "")) != String(a.hash) or not bool(web.status(payment).get("moves", false)):
		_defer(peer, tx, a)
		return
	var held: Dictionary = store.by_name(String(a.name))
	if not held.is_empty() and String(held.get("payment_id", "")) == payment:
		_asks.erase(tx)
		ended.emit(peer, String(a.name), "paid and received")
		return
	rec["id"] = "skill-in-" + payment
	rec["payment_id"] = payment
	rec["from_id"] = peer
	rec["origin_id"] = String((parsed as Dictionary).get("id", ""))
	rec["from"] = peer
	var columns: Array = rec.columns
	for i in columns.size():
		var column: Dictionary = (columns[i] as Dictionary).duplicate(true)
		column["skill_id"] = "%s#%d" % [String(rec.id), i]
		columns[i] = column
	if not forget.is_valid():
		_defer(peer, tx, a)
		return
	var restored: Dictionary = restore.call(rec)
	if not bool(restored.get("ok", false)):
		forget.call(rec)
		_defer(peer, tx, a)
		return
	var kept: Dictionary = store.add(rec)
	if not bool(kept.get("ok", false)):
		forget.call(rec)
		_defer(peer, tx, a)
		return
	_asks.erase(tx)
	refresh_names()
	ended.emit(peer, String(a.name), "paid and received")

func _refuse(peer: String, tx: String, name: String) -> void:
	_asks.erase(tx)
	_send(peer, {"m": "skill_refused", "tx": tx, "why": "record refused"})
	ended.emit(peer, name, "refused")

func _defer(peer: String, tx: String, a: Dictionary) -> void:
	if _asks.has(tx):
		a.part = 0
		a.parts = []
	ended.emit(peer, String(a.name), "paid, awaiting record")

func recognised(skill_id: String) -> bool:
	if relations == null:
		return false
	var row: Dictionary = store.by_id(skill_id)
	var peer: String = String(row.get("from_id", ""))
	var original_id: String = String(row.get("origin_id", ""))
	if peer == "" or original_id == "" or not _available(row):
		return false
	var first: bool = bool(relations.recognised(peer, original_id, "learned"))
	_send_recognitions(peer)
	return first

func _send_recognitions(peer: String) -> void:
	if relations == null or not mesh.is_linked(peer):
		return
	for value: Variant in store.records:
		var row: Dictionary = value
		var original: String = String(row.get("origin_id", ""))
		if String(row.get("from_id", "")) == peer and original != "" and _available(row) and relations.has_recognition(peer, original, "learned") and not relations.acknowledged(peer, original):
			_send(peer, {"m": "skill_recognised", "tx": String(row.get("payment_id", "")), "skill_id": original, "payment": String(row.get("payment_id", ""))})

func _recognition(peer: String, msg: Dictionary) -> void:
	if relations == null:
		return
	var original: String = String(msg.get("skill_id", ""))
	var payment: String = String(msg.get("payment", ""))
	if String(msg.get("m", "")) == "skill_recognised_ack":
		var learned: Dictionary = store.by_id("skill-in-" + payment)
		if String(learned.get("from_id", "")) == peer and String(learned.get("origin_id", "")) == original:
			relations.acknowledge(peer, original)
		return
	var row: Dictionary = store.by_id(original)
	var e: Dictionary = web.get_entry(payment)
	if row.is_empty() or not String(row.get("from_id", "")) == "" or e.is_empty() or String(e.get("by", "")) != peer or String(e.get("to", "")) != mesh.my_id() or String(e.get("act", "")) != _hash(_record_bytes(String(row.name))) or not bool(web.status(payment).get("moves", false)):
		return
	relations.recognised(peer, original, "taught")
	_send(peer, {"m": "skill_recognised_ack", "tx": payment, "skill_id": original, "payment": payment})

func _room(peer: String, bytes: int) -> bool:
	var count: int = 0
	var peer_count: int = 0
	var peer_bytes: int = bytes
	var total: int = bytes
	for value: Variant in _asks.values():
		var a: Dictionary = value
		count += 1
		if String(a.peer) == peer:
			peer_count += 1
			peer_bytes += int(a.bytes)
		total += int(a.bytes)
	return count < MAX_OPEN and peer_count < MAX_PEER_OPEN and peer_bytes <= MAX_PEER_BYTES and total <= MAX_OPEN_BYTES

func _expire() -> void:
	var now: int = Clock.the().ticks_ms()
	for tx: String in _asks.keys():
		if now - int((_asks[tx] as Dictionary).at) > STALE_MS:
			_asks.erase(tx)

func _send(peer: String, msg: Dictionary) -> void:
	if bool(mesh.send_wallet(peer, msg)):
		sent += 1

static func _hash(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()
