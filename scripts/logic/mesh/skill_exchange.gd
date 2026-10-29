extends RefCounted
const SkillRelations = preload("res://scripts/logic/journal/skill_relations.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

const RecordGate := preload("res://scripts/logic/journal/skill_record.gd")
const StoreScript := preload("res://scripts/logic/journal/skill_store.gd")
const SafeWrite := preload("res://scripts/logic/journal/safe_write.gd")
const PIECE_BYTES := 8000
const MAX_RECORD_BYTES := 1000000
const MAX_OPEN := 16
const MAX_PEER_OPEN := 4
const MAX_PEER_BYTES := 1000000
const MAX_OPEN_BYTES := 2000000
const STALE_MS := 120000
## Why an exchange ended, in words a person reads (Share says them as they are).
const WHY_BRAIN := "That skill does not fit your brain."
const WHY_NOT_READY := "That skill is not ready to be taught."
const WHY_BAD := "The skill record did not check out."
const WHY_HELD := "You already hold this skill."
const WHY_UNPAID := "The coin could not be paid."
const WHY_SAVE := "This phone could not save the skill."

signal ended(peer: String, name: String, outcome: String)
## (gd6, build 728) the seller's side: a coin for `name` arrived from `peer`.
signal sold(peer: String, name: String, payment: String)

var mesh: Object
var web: Object
var store: Object
var restore: Callable
var forget: Callable
var relations: Object
var compatible: Callable
var _asks: Dictionary = {}
var _staged: Dictionary = {}
var _stage_fault: bool = false
var _offered: Dictionary = {}
var _offer_fault: bool = false
var sent: int = 0
var _heard_names: Dictionary = {}
var _paid_proved: Dictionary = {}
## (t9) recognised acks already logged: "sent:<peer>:<skill id>" / "heard:..." once each.
var _recognised_logged: Dictionary = {}

func _init(p_mesh: Object, p_web: Object, p_store: Object, p_restore: Callable,
		p_forget: Callable = Callable(), p_relations: Object = null,
		p_compatible: Callable = Callable()) -> void:
	mesh = p_mesh
	web = p_web
	store = p_store
	restore = p_restore
	forget = p_forget
	relations = p_relations
	compatible = p_compatible
	var loaded: Dictionary = SafeWrite.read_json(_stage_path())
	if bool(loaded.get("ok", false)) and loaded.get("value") is Dictionary:
		_staged = (loaded.value as Dictionary).duplicate(true)
		for tx: String in _staged:
			var a: Dictionary = _staged[tx]
			if a.has("staged") and a.has("peer") and a.has("hash"):
				_asks[tx] = a
	elif String(loaded.get("error", "")) != "not_found" or FileAccess.file_exists(_stage_path() + ".bak"):
		_stage_fault = true
	var offers: Dictionary = SafeWrite.read_json(_offer_path())
	if bool(offers.get("ok", false)) and offers.get("value") is Dictionary:
		_offered = (offers.value as Dictionary).duplicate(true)
	elif String(offers.get("error", "")) != "not_found" or FileAccess.file_exists(_offer_path() + ".bak"):
		_offer_fault = true
	mesh.wallet_heard.connect(hear)
	mesh.linked.connect(retry_peer)
	web.effect_changed.connect(func(_id: String, _moves: bool) -> void: refresh_names())
	if web.has_method("entries"):
		for value: Variant in web.entries():
			var entry: Dictionary = value
			var id: String = String(entry.get("id", ""))
			if String(entry.get("kind", "")) == "pay" and id != "" and bool(web.status(id).get("moves", false)):
				_paid_proved[id] = true
	refresh_names()
	for tx: String in _asks.keys():
		var a: Dictionary = _asks[tx]
		if a.has("staged"):
			_commit(String(a.peer), tx, a)

func refresh_names() -> void:
	var names: Array = []
	for value: Variant in store.records:
		var row: Dictionary = value
		row["available"] = _available(row)
		if bool(row.available) and _fits(row):
			names.append(String(row.get("name", "")))
	mesh.set_skills(names)


## Learn owns the saved record; Share owns the one signed skill-name advert.
func advert_saved(name: String) -> void:
	refresh_names()
	var peers: Array = []
	for peer: Dictionary in mesh.peers():
		if bool(peer.get("linked", false)) and bool(peer.get("direct", false)):
			peers.append(peer)
	if peers.is_empty():
		return
	# Skills ride the signed figure payload. Send one now so Save does not wait
	# for the next two-second presence heartbeat.
	if not mesh.publish_skills():
		return
	for peer: Dictionary in peers:
		print("hexy proof: skill_advert %s %s sent" % [String(peer.get("id", "")).left(8), name])


## Called by Connect's live peer reading when a new advertised skill name arrives.
func observe_peer(peer: String, names: Array) -> void:
	var seen: Array = _heard_names.get(peer, [])
	for name in names:
		if String(name) != "" and not seen.has(name):
			print("hexy proof: skill_advert %s %s heard" % [peer.left(8), String(name)])
			seen.append(name)
	_heard_names[peer] = seen

func _available(row: Dictionary) -> bool:
	var payment: String = String(row.get("payment_id", ""))
	return payment == "" or bool(web.status(payment).get("moves", false))

## A skill this phone's own brain cannot hold (taught on another pack) is not for sale: the buyer's gate would refuse it.
func _fits(row: Dictionary) -> bool:
	return not compatible.is_valid() or bool(compatible.call(row))

func row_state(row: Dictionary) -> Dictionary:
	return {"available": _available(row), "payment_id": String(row.get("payment_id", ""))}

func request(peer: String, name: String) -> Dictionary:
	if not mesh.is_linked(peer):
		return {"ok": false, "reason": "not linked"}
	# (gd6, build 728: "skill name already used" failed a paid transfer) a name this
	# phone already holds never refuses a skill: it is kept under a free name
	if name.strip_edges() == "":
		return {"ok": false, "reason": "no skill to learn"}
	if web.balance(mesh.my_id()) < 1:
		return {"ok": false, "reason": "no coin"}
	_expire()
	if not _room(peer, 0):
		return {"ok": false, "reason": "too many transfers"}
	var tx: String = Crypto.new().generate_random_bytes(32).hex_encode()
	_asks[tx] = {"peer": peer, "name": name, "part": 0, "parts": [], "hash": "", "count": 0, "bytes": 0, "payment": "", "at": Clock.the().ticks_ms()}
	if not _send(peer, {"m": Spine.RADIO.skill_ask, "tx": tx, "name": name}):
		_asks.erase(tx)
		return {"ok": false, "reason": "not linked"}
	print("hexy proof: pay_offer %s %s sent" % [peer.left(8), name])
	return {"ok": true, "tx": tx}

func retry(tx: String) -> void:
	_expire()
	if not _asks.has(tx):
		return
	_resend(tx, _asks[tx])


func _resend(tx: String, a: Dictionary) -> void:
	if a.has("staged"):
		_commit(String(a.peer), tx, a)
	elif int(a.count) == 0:
		_send(String(a.peer), {"m": Spine.RADIO.skill_ask, "tx": tx, "name": String(a.name)})
	else:
		_send(String(a.peer), {"m": Spine.RADIO.skill_piece_ask, "tx": tx, "part": int(a.part), "hash": String(a.hash)})

func retry_peer(peer: String) -> void:
	refresh_names()
	for tx: String in _asks.keys():
		if String((_asks[tx] as Dictionary).peer) == peer:
			retry(tx)
	_send_recognitions(peer)

func _record(name: String) -> Dictionary:
	var row: Dictionary = store.by_name(name)
	if row.is_empty() or not _available(row) or not _fits(row):
		return {}
	var rec: Dictionary = StoreScript._without_tags(row)
	rec.erase("available")
	rec.erase("trigger")  # (gd3) what it triggers is this phone's own, never shared
	rec.erase("coach")  # (gd6) and its daily streak
	# Provenance is the teacher carrying this copy, including a paid learner who teaches onward.
	rec["from_peer"] = mesh.my_id()
	return rec

func _record_bytes(name: String) -> PackedByteArray:
	var rec: Dictionary = _record(name)
	if rec.is_empty() or _offer_fault:
		return PackedByteArray()
	var bytes: PackedByteArray = JSON.stringify(rec).to_utf8_buffer()
	var hash: String = _hash(bytes)
	if String(_offered.get(hash, "")) != String(rec.get("id", "")):
		_offered[hash] = String(rec.get("id", ""))
		if not SafeWrite.write_json(_offer_path(), _offered):
			_offered.erase(hash)
			return PackedByteArray()
	return bytes

func hear(peer: String, msg: Dictionary) -> void:
	_expire()
	var kind: String = String(msg.get("m", ""))
	if not kind.begins_with("skill_") or not mesh.is_linked(peer):
		return
	if kind == Spine.RADIO.skill_recognised or kind == Spine.RADIO.skill_recognised_ack:
		_recognition(peer, msg)
		return
	var tx: String = String(msg.get("tx", ""))
	if tx.length() != 64:
		return
	match kind:
		Spine.RADIO.skill_ask:
			var name: String = String(msg.get("name", ""))
			var bytes: PackedByteArray = _record_bytes(name)
			if bytes.is_empty() or bytes.size() > MAX_RECORD_BYTES:
				print("hexy proof: pay_offer %s %s unavailable" % [peer.left(8), name])
				print("hexy proof: pay_fail why=record unavailable")
				_send(peer, {"m": Spine.RADIO.skill_refused, "tx": tx, "why": "record unavailable"})
				return
			print("hexy proof: pay_offer %s %s heard" % [peer.left(8), name])
			print("hexy proof: pay_send %s %s bytes=%d" % [peer.left(8), name, bytes.size()])
			_send(peer, {"m": Spine.RADIO.skill_meta, "tx": tx, "hash": _hash(bytes), "count": ceili(float(bytes.size()) / PIECE_BYTES), "bytes": bytes.size()})
		Spine.RADIO.skill_meta:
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
				_refuse(peer, tx, String(a.name), "too many transfers")
				return
			a.hash = hash
			a.count = count
			a.bytes = size
			a.at = Clock.the().ticks_ms()
			_send(peer, {"m": Spine.RADIO.skill_piece_ask, "tx": tx, "part": int(a.part), "hash": hash})
		Spine.RADIO.skill_piece_ask:
			var name: String = ""
			var hash: String = String(msg.get("hash", ""))
			for value: Variant in store.records:
					var row: Dictionary = value
					var bytes: PackedByteArray = _record_bytes(String(row.get("name", "")))
					if not bytes.is_empty() and _hash(bytes) == hash:
						name = String(row.name)
						break
			if name == "":
				_send(peer, {"m": Spine.RADIO.skill_refused, "tx": tx, "why": "record changed or unavailable"})
				return
			var bytes: PackedByteArray = _record_bytes(name)
			var part: int = int(msg.get("part", -1))
			if part < 0 or part >= ceili(float(bytes.size()) / PIECE_BYTES):
				return
			var sent_ok: bool = _send(peer, {"m": Spine.RADIO.skill_piece, "tx": tx, "part": part, "hash": hash,
				"data": Marshalls.raw_to_base64(bytes.slice(part * PIECE_BYTES, (part + 1) * PIECE_BYTES))})
			if part == ceili(float(bytes.size()) / PIECE_BYTES) - 1:
				print("hexy proof: pay_sent %s %s parts=%d ok=%s" % [peer.left(8), name, part + 1, str(sent_ok).to_lower()])
		Spine.RADIO.skill_piece:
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
				_send(peer, {"m": Spine.RADIO.skill_piece_ask, "tx": tx, "part": int(a.part), "hash": String(a.hash)})
			else:
				_finish(peer, tx, a)
		Spine.RADIO.skill_refused:
			if _asks.has(tx) and String((_asks[tx] as Dictionary).peer) == peer:
				if (_asks[tx] as Dictionary).has("staged"):
					return
				var name: String = String((_asks[tx] as Dictionary).name)
				_asks.erase(tx)
				var why: String = WHY_NOT_READY if String(msg.get("why", "")) in ["record unavailable", "record changed or unavailable"] else "refused"
				print("hexy proof: pay_refused %s %s why=%s" % [peer.left(8), name, String(msg.get("why", "")).left(60)])
				print("hexy proof: pay_fail why=%s" % String(msg.get("why", "")).left(60))
				ended.emit(peer, name, why)
			elif not _asks.has(tx):
				# the seller's side: the buyer refused the record (no coin moved)
				print("hexy proof: pay_fail why=the buyer refused (%s)" % String(msg.get("why", "")).left(60))
			_send(peer, {"m": Spine.RADIO.skill_refused_ack, "tx": tx})
		Spine.RADIO.skill_refused_ack:
			pass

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
		_refuse(peer, tx, String(a.name), WHY_BAD)
		return
	if _holds_origin(rec) and _payment_for(peer, String(a.hash)) == "":
		# the very skill already held (bought before): refused before any coin moves
		_refuse(peer, tx, String(a.name), WHY_HELD)
		return
	if compatible.is_valid() and not bool(compatible.call(rec)):
		_refuse(peer, tx, String(a.name), WHY_BRAIN)
		return
	if not compatible.is_valid():
		for value: Variant in rec.columns:
			var column: Dictionary = value
			if column.has("pack_hash") or column.has("engine"):
				_refuse(peer, tx, String(a.name), WHY_BRAIN)
				return
	a.peer = peer
	a.staged = true
	a.raw = Marshalls.raw_to_base64(bytes)
	a.parts = []
	_staged[tx] = a.duplicate(true)
	if not _save_staged():
		_staged.erase(tx)
		_refuse(peer, tx, String(a.name), WHY_SAVE)
		return
	_commit(peer, tx, a)

func _commit(peer: String, tx: String, a: Dictionary) -> void:
	if not a.has("staged"):
		return
	var raw: PackedByteArray = Marshalls.base64_to_raw(String(a.get("raw", "")))
	if raw.size() != int(a.get("bytes", -1)) or _hash(raw) != String(a.get("hash", "")):
		_refuse(peer, tx, String(a.name), WHY_BAD)
		return
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not parsed is Dictionary:
		_refuse(peer, tx, String(a.name), WHY_BAD)
		return
	var rec: Dictionary = StoreScript._without_tags(parsed as Dictionary)
	rec.erase("trigger")  # (gd3) a sender's own trigger is not taken in
	rec.erase("coach")  # (gd6) nor its streak
	if RecordGate.check(rec) != "" or String(rec.get("from_peer", "")) != peer or String(rec.get("name", "")) != String(a.name):
		_refuse(peer, tx, String(a.name), WHY_BAD)
		return
	var original_id: String = String(rec.get("id", ""))
	var payment: String = String(a.get("payment", ""))
	if payment == "":
		payment = _payment_for(peer, String(a.hash))
	if compatible.is_valid() and not bool(compatible.call(rec)):
		if payment == "":
			_refuse(peer, tx, String(a.name), WHY_BRAIN)
		else:
			_defer(peer, tx, a)
		return
	# the same payment already kept (a retry after the record was saved): done
	if payment != "" and _held_payment(payment):
		_asks.erase(tx)
		_staged.erase(tx)
		_save_staged()
		print("hexy proof: pay_done %s %s already held" % [peer.left(8), String(a.name)])
		ended.emit(peer, String(a.name), "paid and received")
		return
	if payment == "":
		var paid: Dictionary = web.pay(peer, String(a.hash), [peer])
		if not bool(paid.get("ok", false)):
			_refuse(peer, tx, String(a.name), WHY_UNPAID)
			return
		payment = String(paid.id)
		a.payment = payment
	if not bool(web.status(payment).get("moves", false)):
		_defer(peer, tx, a)
		return
	rec["id"] = "skill-in-" + payment
	rec["payment_id"] = payment
	var local_name: String = free_name(String(a.name))
	if local_name != String(a.name):
		print("hexy proof: pay_rename %s as=%s" % [String(a.name), local_name])
	rec["name"] = local_name
	rec["from_id"] = peer
	rec["origin_id"] = original_id
	rec["from"] = peer
	# (gd6, build 732) the seller's own name for it: the picker knows what is already held from it
	rec["from_name"] = String(a.name)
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
	_staged.erase(tx)
	_save_staged()
	refresh_names()
	print("hexy proof: skill_held %s from=%s" % [local_name, peer.left(8)])
	ended.emit(peer, String(a.name), "paid and received")


## A name no skill on this phone holds: `name`, else "<name> 2", "<name> 3", ...
func free_name(name: String) -> String:
	if store.by_name(name).is_empty():
		return name
	var n: int = 2
	while not store.by_name("%s %d" % [name, n]).is_empty():
		n += 1
	return "%s %d" % [name, n]


## This phone already holds the skill `rec` is a copy of (its origin, not its name).
func _holds_origin(rec: Dictionary) -> bool:
	var origin: String = String(rec.get("origin_id", "")) if String(rec.get("origin_id", "")) != "" else String(rec.get("id", ""))
	if origin == "":
		return false
	for value: Variant in store.records:
		var row: Dictionary = value
		if String(row.get("id", "")) == origin or String(row.get("origin_id", "")) == origin:
			return true
	return false


func _held_payment(payment: String) -> bool:
	for value: Variant in store.records:
		if String((value as Dictionary).get("payment_id", "")) == payment:
			return true
	return false


## Called when a wallet run settles. A signed incoming payment is the seller's proof of completion.
func wallet_settled(peer: String) -> void:
	for value: Variant in web.entries():
		var entry: Dictionary = value
		var payment: String = String(entry.get("id", ""))
		var hash: String = String(entry.get("act", ""))
		if String(entry.get("kind", "")) != "pay" or String(entry.get("by", "")) != peer or String(entry.get("to", "")) != mesh.my_id():
			continue
		if bool(_paid_proved.get(payment, false)) or not bool(web.status(payment).get("moves", false)):
			continue
		var record_id: String = String(_offered.get(hash, ""))
		var record: Dictionary = store.by_id(record_id)
		if record.is_empty():
			continue
		_paid_proved[payment] = true
		print("hexy proof: pay_done %s %s balance=%d" % [peer.left(8), String(record.get("name", "")), web.balance(mesh.my_id())])
		sold.emit(peer, String(record.get("name", "")), payment)

func _refuse(peer: String, tx: String, name: String, why: String = "") -> void:
	_asks.erase(tx)
	if _staged.erase(tx):
		_save_staged()
	_send(peer, {"m": Spine.RADIO.skill_refused, "tx": tx, "why": "record refused"})
	print("hexy proof: pay_refused %s %s why=%s" % [peer.left(8), name, why if why != "" else "refused"])
	print("hexy proof: pay_fail why=%s" % (why if why != "" else "refused"))
	ended.emit(peer, name, why if why != "" else "refused")

func _defer(peer: String, tx: String, a: Dictionary) -> void:
	if _asks.has(tx):
		if not a.has("staged"):
			a.part = 0
			a.parts = []
	ended.emit(peer, String(a.name), "staged, awaiting save")

func recognised(skill_id: String) -> bool:
	if relations == null:
		return false
	var row: Dictionary = store.by_id(skill_id)
	var peer: String = String(row.get("from_id", ""))
	var original_id: String = String(row.get("origin_id", ""))
	if peer == "" or original_id == "" or not _available(row):
		return false
	var first: bool = bool(relations.recognised(peer, original_id, SkillRelations.TEACH_PRACTISED))
	_send_recognitions(peer)
	return first

func _send_recognitions(peer: String) -> void:
	if relations == null or not mesh.is_linked(peer):
		return
	for value: Variant in store.records:
		var row: Dictionary = value
		var original: String = String(row.get("origin_id", ""))
		if String(row.get("from_id", "")) == peer and original != "" and _available(row) and relations.has_recognition(peer, original, SkillRelations.TEACH_PRACTISED) and not relations.acknowledged(peer, original):
			if _send(peer, {"m": Spine.RADIO.skill_recognised, "tx": String(row.get("payment_id", "")), "skill_id": original, "payment": String(row.get("payment_id", ""))}):
				_log_recognised("sent", peer, original, String(row.get("name", "")))

func _recognition(peer: String, msg: Dictionary) -> void:
	if relations == null:
		return
	var original: String = String(msg.get("skill_id", ""))
	var payment: String = String(msg.get("payment", ""))
	if String(msg.get("m", "")) == Spine.RADIO.skill_recognised_ack:
		var learned: Dictionary = store.by_id("skill-in-" + payment)
		if String(learned.get("from_id", "")) == peer and String(learned.get("origin_id", "")) == original:
			relations.acknowledge(peer, original)
		return
	var e: Dictionary = web.get_entry(payment)
	if e.is_empty() or String(e.get("by", "")) != peer or String(e.get("to", "")) != mesh.my_id() or String(_offered.get(String(e.get("act", "")), "")) != original or not bool(web.status(payment).get("moves", false)):
		return
	if not relations.has_recognition(peer, original, SkillRelations.LEARN_RECORDED) and not relations.recognised(peer, original, SkillRelations.LEARN_RECORDED):
		return
	_log_recognised("heard", peer, original, String(store.by_id(original).get("name", "")))
	_send(peer, {"m": Spine.RADIO.skill_recognised_ack, "tx": payment, "skill_id": original, "payment": payment})


## (t9) The proof line of a recognised ack, once per direction, peer and skill:
## "hexy proof: teach_recognised <skill> to=<peer8> sent|heard" (peer8 is the other phone).
func _log_recognised(way: String, peer: String, original: String, name: String) -> void:
	var key: String = "%s:%s:%s" % [way, peer, original]
	if name == "" or _recognised_logged.has(key):
		return
	_recognised_logged[key] = true
	ProofScript.raw("teach_recognised %s to=%s %s" % [name, ProofScript.peer8(peer), way])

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

## (gd6, build 730: the buyer gave up ~3 s in, the seller said nothing) a transfer that
## hears nothing asks again every RESEND_MS and fails, said on the log and to the
## person, after ANSWER_MS with nothing moving (the transfers' own ~10 s).
const RESEND_MS := 2500
const ANSWER_MS := 10000
func _expire() -> void:
	var now: int = Clock.the().ticks_ms()
	for tx: String in _asks.keys():
		var a: Dictionary = _asks[tx]
		if a.has("staged"):
			continue
		if now - int(a.at) > STALE_MS or now - int(a.at) > ANSWER_MS:
			_asks.erase(tx)
			print("hexy proof: pay_fail why=no answer from %s in %d s" % [String(a.peer).left(8), ANSWER_MS / 1000])
			ended.emit(String(a.peer), String(a.name), "transfer expired")
		elif now - int(a.get("sent_at", a.at)) > RESEND_MS:
			a["sent_at"] = now
			_resend(tx, a)

func _payment_for(peer: String, hash: String) -> String:
	var void_id: String = ""
	for value: Variant in web.entries():
		var e: Dictionary = value
		if String(e.get("kind", "")) == "pay" and String(e.get("by", "")) == mesh.my_id() and String(e.get("to", "")) == peer and String(e.get("act", "")) == hash and not _held_payment(String(e.id)):
			if bool(web.status(String(e.id)).get("moves", false)):
				return String(e.id)
			if void_id == "":
				void_id = String(e.id)
	return void_id

func _stage_path() -> String:
	return String(store.path) + ".staged"

func _save_staged() -> bool:
	if _stage_fault:
		return false
	return SafeWrite.write_json(_stage_path(), _staged)

func _offer_path() -> String:
	return String(store.path) + ".offered"

func _send(peer: String, msg: Dictionary) -> bool:
	if bool(mesh.send_wallet(peer, msg)):
		sent += 1
		return true
	return false

static func _hash(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()
