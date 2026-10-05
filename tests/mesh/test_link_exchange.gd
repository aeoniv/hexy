extends SceneTree

const WalletExchange := preload("res://scripts/logic/mesh/wallet_exchange.gd")
const SkillExchange := preload("res://scripts/logic/mesh/skill_exchange.gd")
const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Store := preload("res://scripts/logic/journal/skill_store.gd")
const Relations := preload("res://scripts/logic/journal/skill_relations.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const Air := preload("res://tests/mesh/support/air.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")

class Wire:
	extends RefCounted
	var queue: Array = []
	var largest: int = 0
	var delivered: int = 0
	func flush(limit: int = 10000) -> void:
		var n: int = 0
		while not queue.is_empty() and n < limit:
			var item: Dictionary = queue.pop_front()
			(item.to as Peer).wallet_heard.emit(String(item.src), item.msg)
			delivered += 1
			n += 1

class Peer:
	extends RefCounted
	signal linked(id: String)
	signal wallet_heard(id: String, msg: Dictionary)
	var id: String
	var other: Peer
	var wire: Wire
	var names: Array = []
	func _init(p_id: String, p_wire: Wire) -> void:
		id = p_id
		wire = p_wire
	func my_id() -> String:
		return id
	func is_linked(who: String) -> bool:
		return other != null and who == other.id
	func set_skills(p_names: Array) -> void:
		names = p_names.duplicate()
	func send_wallet(who: String, msg: Dictionary) -> bool:
		if not is_linked(who):
			return false
		var size: int = JSON.stringify(msg).to_utf8_buffer().size()
		wire.largest = maxi(wire.largest, size)
		wire.queue.append({"to": other, "src": id, "msg": JSON.parse_string(JSON.stringify(msg))})
		return true

class SkillPeer:
	extends RefCounted
	signal linked(id: String)
	signal wallet_heard(id: String, msg: Dictionary)
	var wmn: Wmn
	func _init(p_wmn: Wmn) -> void:
		wmn = p_wmn
		wmn.linked.connect(func(id: String) -> void: linked.emit(id))
		wmn.wallet_heard.connect(func(id: String, msg: Dictionary) -> void: wallet_heard.emit(id, msg))
	func my_id() -> String:
		return wmn.fabric_id()
	func is_linked(who: String) -> bool:
		return wmn.fabric.direct_ids().has(who)
	func set_skills(names: Array) -> void:
		wmn.set_own_skills(names)
	func send_wallet(who: String, msg: Dictionary) -> bool:
		return wmn.send_wallet(who, msg)

var passes: int = 0
var failures: int = 0
var _restored: Array = []
var _restore_calls: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	var dir: String = Keys.isolate("b10x_exchange")
	check(dir != "", "isolated test files")
	if dir == "":
		quit(1)
		return
	var clock: Clock = Clock.fake(0, 1790000000000, 0)
	Clock.use(clock)
	_wallet()
	_skill(dir)
	_air_mesh(dir)
	Clock.use(null)
	Keys.release(dir)
	print("checks: %d passed, %d failed" % [passes, failures])
	quit(0 if failures == 0 else 1)


func _pair(wa: Tangle, wb: Tangle) -> Dictionary:
	var wire := Wire.new()
	var a := Peer.new(wa.me, wire)
	var b := Peer.new(wb.me, wire)
	a.other = b
	b.other = a
	return {"wire": wire, "a": a, "b": b}


func _wallet() -> void:
	var key: CryptoKey = Keys.key(0)
	var a := Tangle.new("A", key)
	var b := Tangle.new("B", Keys.key(1))
	var raw: Array = []
	var parent: String = ""
	var pk: String = Tangle.public_of(key)
	for i in 5000:
		var e: Dictionary = Tangle.make_entry("mint", a.me, "", i % 6 + 1,
			int(i / 6) + 1000, "act-%d" % i, 1790000000000 + i,
			[parent, ""], pk, "A")
		Tangle.sign_entry(e, key)
		raw.append(e)
		parent = String(e.id)
	var made: Dictionary = a.merge(raw)
	check((made.added as Array).size() == 5000, "5,000 signed entries made")
	var pair: Dictionary = _pair(a, b)
	var xa := WalletExchange.new(pair.a, a)
	var xb := WalletExchange.new(pair.b, b)
	(pair.a as Peer).linked.emit(b.me)
	(pair.b as Peer).linked.emit(a.me)
	(pair.wire as Wire).flush(10000)
	check(b.ids() == a.ids() and b.balances() == a.balances(), "5,000 entries and balances converge")
	check((pair.wire as Wire).queue.is_empty() and (pair.wire as Wire).delivered < 500,
		"exchange ends in fewer than 500 messages (%d)" % (pair.wire as Wire).delivered)
	check((pair.wire as Wire).largest < 30000, "every payload is below the mesh ceiling (%d bytes)" % (pair.wire as Wire).largest)
	var before: int = (pair.wire as Wire).delivered
	(pair.a as Peer).linked.emit(b.me)
	(pair.b as Peer).linked.emit(a.me)
	(pair.wire as Wire).flush(10000)
	check(b.ids() == a.ids() and (pair.wire as Wire).delivered - before < 60,
		"the second run is idempotent (%d messages)" % ((pair.wire as Wire).delivered - before))
	var c := Tangle.new("C", Keys.key(2))
	var later: Dictionary = _pair(a, c)
	var xc := WalletExchange.new(later.b, c)
	var ya := WalletExchange.new(later.a, a)
	(later.a as Peer).linked.emit(c.me)
	(later.b as Peer).linked.emit(a.me)
	(later.wire as Wire).flush(40)
	(later.wire as Wire).queue.clear()  # the link cuts with messages in flight
	(later.a as Peer).linked.emit(c.me)
	(later.b as Peer).linked.emit(a.me)
	(later.wire as Wire).flush(10000)
	check(c.ids() == a.ids() and c.balances() == a.balances(), "a third Hexy linking later resumes and agrees")
	check((later.wire as Wire).delivered < 550,
		"the cut and resumed wallet finishes in fewer than 550 messages (%d)" % (later.wire as Wire).delivered)
	check(xa.sent > 0 and xb.sent > 0 and xc.sent > 0 and ya.sent > 0, "both ends use the one-hop hook")
	var d := Tangle.new("D", Keys.key(5))
	var malformed: Dictionary = raw[0].duplicate(true)
	malformed["sg"] = "A" + String(malformed.sg).substr(1)
	var orphan: Dictionary = Tangle.make_entry("mint", a.me, "", 1, 2000, "orphan", 1790000010000,
		["a".repeat(64), ""], pk, "A")
	Tangle.sign_entry(orphan, key)
	var valid: Dictionary = Tangle.make_entry("mint", a.me, "", 2, 2000, "valid", 1790000010001,
		["", ""], pk, "A")
	Tangle.sign_entry(valid, key)
	var small: Dictionary = _pair(a, d)
	var xd := WalletExchange.new(small.b, d)
	var reasons: Array = []
	xd.refused.connect(func(_peer: String, why: Array) -> void: reasons.append_array(why))
	xd.hear(a.me, {"m": "sum", "p": 0, "ids": [String(valid.id)]})
	xd.hear(a.me, {"m": "give", "p": 0, "b": 0, "entries": [malformed, orphan, valid]})
	check(d.has(String(valid.id)) and not d.has(String(orphan.id)) and reasons.size() == 2,
		"bad signature and unknown parent are refused alone; good entry merges")


func _restore(rec: Dictionary) -> Dictionary:
	_restore_calls += 1
	_restored.append(rec.duplicate(true))
	return {"ok": true}


func _forget(rec: Dictionary) -> void:
	_restored.erase(rec)


func _skill(dir: String) -> void:
	var teacher := Tangle.new("T", Keys.key(3))
	var learner := Tangle.new("L", Keys.key(4))
	var tstore := Store.new(dir.path_join("teacher.json"))
	var lstore := Store.new(dir.path_join("learner.json"))
	var tr := Relations.new(dir.path_join("teacher_relations.json"))
	var lr := Relations.new(dir.path_join("learner_relations.json"))
	var row: Dictionary = {"id": "one", "name": "wave", "need": "old", "line": 2,
		"senses": ["body"], "channels": 6, "steps": 1, "samples": 2,
		"step_seconds": [1], "columns": [{"skill_id": "one#0", "weights": "x".repeat(40000)}]}
	check(bool(tstore.add(row).ok) and not tstore.by_name("wave").has("need"), "saved rows shed line and need")
	check(JSON.stringify(tstore.by_name("wave")).to_utf8_buffer().size() > 32768,
		"the taught record is larger than one mesh message")
	var pair: Dictionary = _pair(teacher, learner)
	var t := SkillExchange.new(pair.a, teacher, tstore, Callable(self, "_restore"), Callable(), tr)
	var l := SkillExchange.new(pair.b, learner, lstore, Callable(self, "_restore"), Callable(self, "_forget"), lr)
	t.refresh_names()
	check((pair.a as Peer).names == ["wave"], "teacher offers the saved name")
	var zero: Dictionary = l.request(teacher.me, "wave")
	check(not bool(zero.ok) and (pair.wire as Wire).queue.is_empty(), "no coin refuses before a message moves")
	var mint: Dictionary = Tangle.make_entry("mint", learner.me, "", 1, 1000, "walk", 1790000000000,
		["", ""], Tangle.public_of(Keys.key(4)), "L")
	Tangle.sign_entry(mint, Keys.key(4))
	learner.append(mint)
	teacher.append(mint)
	var asked: Dictionary = l.request(teacher.me, "wave")
	check(bool(asked.ok), "one coin permits a request")
	(pair.wire as Wire).flush(3)
	check((pair.wire as Wire).queue.size() > 0 and teacher.balance(teacher.me) == 0,
		"a cut before the record arrives moves no coin")
	check(String((((pair.wire as Wire).queue[0] as Dictionary).msg as Dictionary).get("m", "")) == "skill_piece",
		"the first record piece is on the wire")
	(pair.wire as Wire).queue.clear()  # lose one piece while the link stays up
	l.retry(String(asked.tx))
	var spins: int = 0
	while not (pair.wire as Wire).queue.is_empty() and spins < 100:
		var next: Dictionary = (pair.wire as Wire).queue[0]
		if String((next.msg as Dictionary).get("m", "")) == "skill_paid":
			break
		(pair.wire as Wire).flush(1)
		spins += 1
	check(not (pair.wire as Wire).queue.is_empty() and teacher.balance(teacher.me) == 0
		and learner.balance(learner.me) == 0, "a cut after local payment awaits the teacher")
	(pair.wire as Wire).queue.clear()
	l.retry(String(asked.tx))
	(pair.wire as Wire).flush(1000)
	check(learner.balance(learner.me) == 0 and teacher.balance(teacher.me) == 1,
		"one coin reaches the teacher on both webs")
	check(_restored.size() == 1 and String(_restored[0].get("from_id", "")) == teacher.me,
		"whole record is restored with its source")
	check(not lstore.by_name("wave").has("need") and not lstore.by_name("wave").has("line"),
		"received legacy tags are absent")
	check((pair.wire as Wire).queue.is_empty(), "skill journey has a clear end")
	check((pair.wire as Wire).delivered < 50,
		"the cut and resumed skill journey is bounded (%d messages)" % (pair.wire as Wire).delivered)
	var before: int = teacher.ids().size()
	l.retry(String(asked.tx))
	(pair.wire as Wire).flush(100)
	check(teacher.ids().size() == before and learner.ids().size() == before,
		"retry after completion cannot pay again")
	check(l.recognised(String(lstore.by_name("wave").id)) and not l.recognised(String(lstore.by_name("wave").id)),
		"learner recognition counts once")
	(pair.wire as Wire).flush(100)
	check(int(lr.counts(teacher.me).learned) == 1 and int(tr.counts(learner.me).taught) == 1,
		"both peers count the recognised skill")
	var reloaded := Relations.new(dir.path_join("teacher_relations.json"))
	check(reloaded.load_records() and int(reloaded.counts(learner.me).taught) == 1,
		"recognition count survives a relaunch")
	# The full record has a correct hash, but its author differs from the signed sender.
	var alien: Dictionary = Store._without_tags(row)
	alien["from_peer"] = "someone-else"
	var bytes: PackedByteArray = JSON.stringify(alien).to_utf8_buffer()
	var held: int = _restored.size()
	var restore_calls: int = _restore_calls
	var balance: int = learner.balance(learner.me)
	l._finish(teacher.me, "alien", {"name": "wave", "bytes": bytes.size(),
		"hash": SkillExchange._hash(bytes), "parts": [bytes]})
	check(_restore_calls == restore_calls and _restored.size() == held and learner.balance(learner.me) == balance,
		"a signed sender who is not the record's author is refused before restore and payment")
	alien["from_peer"] = teacher.me
	bytes = JSON.stringify(alien).to_utf8_buffer()
	l._finish(teacher.me, "corrupt", {"name": "wave", "bytes": bytes.size(),
		"hash": "0".repeat(64), "parts": [bytes]})
	check(_restore_calls == restore_calls and _restored.size() == held and learner.balance(learner.me) == balance,
		"a whole record with a wrong SHA-256 moves nothing")
	var old_path: String = dir.path_join("old.json")
	var file := FileAccess.open(old_path, FileAccess.WRITE)
	file.store_string(JSON.stringify([row]))
	file.close()
	var old := Store.new(old_path)
	check(old.load_records() and not old.by_name("wave").has("need") and not old.by_name("wave").has("line"),
		"an old saved row loads without its tags")
	var rewritten: Variant = JSON.parse_string(FileAccess.get_file_as_string(old_path))
	check(rewritten is Array and not (rewritten[0] as Dictionary).has("need") and not (rewritten[0] as Dictionary).has("line"),
		"the old file is written back once without the tags")
	var first_text: String = FileAccess.get_file_as_string(old_path)
	check(old.load_records() and FileAccess.get_file_as_string(old_path) == first_text,
		"a second load does not rewrite the migrated file")


func _air_mesh(dir: String) -> void:
	var air := Air.new()
	air.auto = false
	var a: Wmn = WmnScript.new()
	var b: Wmn = WmnScript.new()
	a.link = air.link()
	b.link = air.link()
	a.key = Keys.key(6)
	b.key = Keys.key(7)
	a.keep_ledger = false
	b.keep_ledger = false
	a.bio_pulse = false
	b.bio_pulse = false
	root.add_child(a)
	root.add_child(b)
	var started: bool = a.start("A") == OK and b.start("B") == OK
	air.flush()
	check(started and a.fabric.direct_ids().has(b.fabric_id()) and b.fabric.direct_ids().has(a.fabric_id()),
		"two signed Wmn phones link over the mesh air stand-in")
	if started:
		var wa := Tangle.new("A", Keys.key(6))
		var wb := Tangle.new("B", Keys.key(7))
		var mint: Dictionary = Tangle.make_entry("mint", wa.me, "", 1, 1000, "walk", 1790000000000,
			["", ""], Tangle.public_of(Keys.key(6)), "A")
		Tangle.sign_entry(mint, Keys.key(6))
		wa.append(mint)
		var xa := WalletExchange.new(a, wa)
		var xb := WalletExchange.new(b, wb)
		xa.begin(b.fabric_id())
		xb.begin(a.fabric_id())
		air.flush(-1, 200)
		check(wb.ids() == wa.ids() and wb.balances() == wa.balances(),
			"the wallet messages cross the signed one-hop mesh hook")
		var learner_mint: Dictionary = Tangle.make_entry("mint", wb.me, "", 1, 1000, "walk", 1790000000001,
			["", ""], Tangle.public_of(Keys.key(7)), "B")
		Tangle.sign_entry(learner_mint, Keys.key(7))
		wa.append(learner_mint)
		wb.append(learner_mint)
		var ts := Store.new(dir.path_join("air_teacher.json"))
		var ls := Store.new(dir.path_join("air_learner.json"))
		ts.add({"id": "air-skill", "name": "nod", "senses": ["body"], "channels": 6,
			"steps": 1, "columns": [{"skill_id": "air-skill#0", "weights": "y".repeat(40000)}]})
		var pa := SkillPeer.new(a)
		var pb := SkillPeer.new(b)
		var teach := SkillExchange.new(pa, wa, ts, Callable(self, "_restore"))
		var learn := SkillExchange.new(pb, wb, ls, Callable(self, "_restore"))
		teach.refresh_names()
		var asked: Dictionary = learn.request(a.fabric_id(), "nod")
		air.flush(-1, 200)
		check(bool(asked.get("ok", false)) and not ls.by_name("nod").is_empty()
			and wa.balance(a.fabric_id()) == 2 and wb.balance(b.fabric_id()) == 0,
			"the multipart skill and one coin cross the signed one-hop mesh hook")
		check(air.delivered < 100, "the signed multipart journey is bounded (%d air deliveries)" % air.delivered)
	a.stop()
	b.stop()
	a.free()
	b.free()
