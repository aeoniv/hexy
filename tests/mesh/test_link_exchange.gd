extends SceneTree

const WalletExchange := preload("res://scripts/logic/mesh/wallet_exchange.gd")
const SkillExchange := preload("res://scripts/logic/mesh/skill_exchange.gd")
const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Store := preload("res://scripts/logic/journal/skill_store.gd")
const Relations := preload("res://scripts/logic/journal/skill_relations.gd")
const RecordGate := preload("res://scripts/logic/journal/skill_record.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const Air := preload("res://tests/mesh/support/air.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
const MeshScript := preload("res://scripts/logic/mesh/mesh.gd")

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
var failed_labels: Array[String] = []
var _restored: Array = []
var _restore_calls: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		failed_labels.append(label)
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
	_late_teacher(dir)
	_review(dir)
	_failed_start_retry(dir)
	_air_mesh(dir)
	Clock.use(null)
	Keys.release(dir)
	for label: String in failed_labels:
		print("DETAIL: ", label)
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
	var runs_before: int = a.exchange_run
	for i in 3:
		var burst: Dictionary = Tangle.make_entry("mint", a.me, "", i + 1, 9000,
			"burst-%d" % i, 1790000010000 + i, [parent, ""], pk, "A")
		Tangle.sign_entry(burst, key)
		check(bool(a.append(burst).get("ok", false)), "wallet accepts burst entry %d" % i)
		parent = String(burst.id)
	check(xa._out.has(b.me) and xa._again.has(b.me),
		"entries added during an active run queue one follow-up")
	(pair.wire as Wire).flush(10000)
	check(b.ids() == a.ids() and a.exchange_run == runs_before + 2,
		"burst reaches the linked peer in two bounded runs")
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
	xd.hear(a.me, {"m": "sum", "run": 1, "p": 0, "ids": [String(valid.id)]})
	xd.hear(a.me, {"m": "give", "run": 1, "p": 0, "b": 0, "entries": [malformed, orphan, valid]})
	check(d.has(String(valid.id)) and not d.has(String(orphan.id)) and reasons.size() == 2,
		"bad signature and unknown parent are refused alone; good entry merges")


func _restore(rec: Dictionary) -> Dictionary:
	_restore_calls += 1
	_restored.append(rec.duplicate(true))
	return {"ok": true}


func _forget(rec: Dictionary) -> void:
	_restored.erase(rec)


func _restore_partial(rec: Dictionary) -> Dictionary:
	_restored.append(rec)
	return {"ok": false, "reason": "second column failed"}

func _late_teacher(dir: String) -> void:
	var teacher := Tangle.new("late-T", Keys.key(3))
	var learner := Tangle.new("late-L", Keys.key(4), dir.path_join("late_wallet.json"))
	var pair: Dictionary = _pair(teacher, learner)
	var teacher_store := Store.new(dir.path_join("late_teacher.json"))
	var learner_store := Store.new(dir.path_join("late_learner.json"))
	teacher_store.add({"id": "old", "name": "shape", "senses": ["body"], "channels": 6,
		"steps": 1, "columns": [{"skill_id": "old#0"}]})
	var teach := SkillExchange.new(pair.a, teacher, teacher_store, Callable(self, "_restore"))
	var learn := SkillExchange.new(pair.b, learner, learner_store,
		Callable(self, "_restore"), Callable(self, "_forget"))
	var old_bytes: PackedByteArray = teach._record_bytes("shape")
	var mint: Dictionary = Tangle.make_entry("mint", learner.me, "", 1, 1000, "late", 1790000000000,
		["", ""], Tangle.public_of(Keys.key(4)), "late-L")
	Tangle.sign_entry(mint, Keys.key(4))
	learner.append(mint)
	teacher_store.remove("old")
	teacher_store.add({"id": "new", "name": "shape", "senses": ["body"], "channels": 6,
		"steps": 1, "columns": [{"skill_id": "new#0"}]})
	learn._finish(teacher.me, "late-attempt", {"peer": teacher.me, "name": "shape",
		"bytes": old_bytes.size(), "hash": SkillExchange._hash(old_bytes), "parts": [old_bytes]})
	check(String(learner_store.by_name("shape").get("origin_id", "")) == "old"
		and learner.balance(learner.me) == 0,
		"complete staged record finishes after teacher replaces the skill")
	var unaffordable: Dictionary = JSON.parse_string(old_bytes.get_string_from_utf8()) as Dictionary
	unaffordable["name"] = "no-coin"
	var no_coin_bytes: PackedByteArray = JSON.stringify(unaffordable).to_utf8_buffer()
	learn._finish(teacher.me, "no-coin-attempt", {"peer": teacher.me, "name": "no-coin",
		"bytes": no_coin_bytes.size(), "hash": SkillExchange._hash(no_coin_bytes), "parts": [no_coin_bytes]})
	check(learner_store.by_name("no-coin").is_empty() and not learn._staged.has("no-coin-attempt")
		and learner.balance(learner.me) == 0,
		"unpayable staged record is dropped without moving a coin")
	var rebuilt := Store.new(dir.path_join("late_learner.json"))
	check(rebuilt.load_records() and String(rebuilt.by_name("shape").get("origin_id", "")) == "old",
		"received record survives store reconstruction from disk")
	var second_mint: Dictionary = Tangle.make_entry("mint", learner.me, "", 2, 1000, "late-two", 1790000000001,
		[String(mint.id), ""], Tangle.public_of(Keys.key(4)), "late-L")
	Tangle.sign_entry(second_mint, Keys.key(4))
	learner.append(second_mint)
	(pair.wire as Wire).queue.clear()
	var replacement: Dictionary = learn.request(teacher.me, "shape")
	check(bool(replacement.get("ok", false)) and learn.free_name("shape") == "shape 2" and learner.balance(learner.me) == 1,
		"(build 728) a same-name skill is asked for, never refused for its name: it would be kept as shape 2")
	learn._asks.erase(String(replacement.get("tx", "")))
	(pair.wire as Wire).queue.clear()
	var third := Tangle.new("late-C", Keys.key(5))
	var third_store := Store.new(dir.path_join("late_third.json"))
	var b_rel := Relations.new(dir.path_join("late_b_rel.json"))
	var c_rel := Relations.new(dir.path_join("late_c_rel.json"))
	var onward: Dictionary = _pair(learner, third)
	var b_teach := SkillExchange.new(onward.a, learner, learner_store,
		Callable(self, "_restore"), Callable(self, "_forget"), b_rel)
	var c_learn := SkillExchange.new(onward.b, third, third_store,
		Callable(self, "_restore"), Callable(self, "_forget"), c_rel)
	var third_mint: Dictionary = Tangle.make_entry("mint", third.me, "", 1, 1000, "third", 1790000000002,
		["", ""], Tangle.public_of(Keys.key(5)), "late-C")
	Tangle.sign_entry(third_mint, Keys.key(5))
	third.append(third_mint)
	var onward_bytes: PackedByteArray = b_teach._record_bytes("shape")
	c_learn._finish(learner.me, "onward-attempt", {"peer": learner.me, "name": "shape",
		"bytes": onward_bytes.size(), "hash": SkillExchange._hash(onward_bytes), "parts": [onward_bytes]})
	var bwallet := WalletExchange.new(onward.a, learner)
	var cwallet := WalletExchange.new(onward.b, third)
	cwallet.begin(learner.me)
	(onward.wire as Wire).flush(1000)
	var learned_again: Dictionary = third_store.by_name("shape")
	var credited: bool = c_learn.recognised(String(learned_again.get("id", "")))
	(onward.wire as Wire).flush(1000)
	check(credited and int(b_rel.counts(third.me).taught) == 1,
		"paid re-teacher earns recognition despite having learned the skill")
	teacher_store.add({"id": "pack-skill", "name": "pack", "senses": ["body"], "channels": 6,
		"steps": 1, "columns": [{"skill_id": "pack-skill#0"}]})
	var incompatible_learn := SkillExchange.new(pair.b, learner, learner_store,
		Callable(self, "_restore"), Callable(self, "_forget"), null,
		func(_rec: Dictionary) -> bool: return false)
	var before_pack: int = learner.balance(learner.me)
	var pack_ask: Dictionary = incompatible_learn.request(teacher.me, "pack")
	(pair.wire as Wire).flush(1000)
	check(bool(pack_ask.get("ok", false)) and learner.balance(learner.me) == before_pack
		and learner_store.by_name("pack").is_empty(),
		"incompatible full record never charges the learner")


## The run counter's save fails once at the link; storage recovers; no new
## entry and no reconnect. The mesh's own beat (Mesh.pump) starts the kept run.
func _failed_start_retry(dir: String) -> void:
	var air := Air.new()
	air.auto = false
	var meshes: Array = []
	for k: int in [6, 7]:
		var m = MeshScript.new()
		m.link = air.link()
		m.key = Keys.key(k)
		m.link_after_ms = 3000
		meshes.append(m)
	var learner_path: String = dir.path_join("retry_wallet.json")
	var learner := Tangle.new("retry learner", Keys.key(6), learner_path)
	var teacher := Tangle.new("retry teacher", Keys.key(7))
	check(bool(learner.mint({"kind": "sensed", "addon": "test", "line": 1},
		{"frame": "local_day", "day": 9000}).get("ok", false)), "retry learner mints a saved coin")
	check(bool(learner.pay(teacher.me, "paid skill", [teacher.me]).get("ok", false)),
		"payment is saved before the exchange start fails")
	var started: bool = bool(meshes[0].start("retry learner", "").ok) and bool(meshes[1].start("retry teacher", "").ok)
	check(started and meshes[0].my_id() == learner.me and meshes[1].my_id() == teacher.me,
		"two facades start under their wallets' keys")
	if started:
		var outgoing := WalletExchange.new(meshes[0], learner)
		var incoming := WalletExchange.new(meshes[1], teacher)
		var links: Array = [0]
		meshes[0].linked.connect(func(_id: String) -> void: links[0] += 1)
		var entries: int = learner.ids().size()
		var payment: String = String(learner.order().back())
		learner.path = dir  # An existing directory refuses the run-counter save.
		var at: int = 50_000
		var beats: int = 0
		while beats < 10 and not outgoing._start_pending.has(teacher.me):
			_beat(air, meshes, at)
			at += 1000
			beats += 1
		check(outgoing._start_pending.has(teacher.me) and learner.exchange_run == 0 and not outgoing._out.has(teacher.me),
			"the link's run is kept when its counter cannot be saved")
		learner.path = learner_path  # Storage is back; nothing else happens.
		for _i in 3:
			_beat(air, meshes, at)
			at += 1000
		check(outgoing._start_pending.has(teacher.me) and learner.exchange_run == 0 and not teacher.has(payment),
			"the next beats do not start it again before RETRY_MS has passed")
		for _i in 12:
			_beat(air, meshes, at)
			at += 1000
		check(teacher.has(payment) and teacher.balance(teacher.me) == 1,
			"the payment reaches the teacher on the mesh's own beat")
		check(learner.exchange_run == 1 and outgoing._start_pending.is_empty() and not outgoing._out.has(teacher.me),
			"one run, once")
		check(links[0] == 1 and learner.ids().size() == entries,
			"with no new entry and no reconnect in between")
		var heard: int = incoming.sent
		for _i in 8:
			_beat(air, meshes, at)
			at += 1000
		check(learner.exchange_run == 1 and incoming.sent == heard,
			"later beats start nothing more")
	for m in meshes:
		m.stop()
	_failed_start_bounds(dir)


## Bounds, driven by the beat itself: RETRY_MS apart, RETRY_MAX times, one run.
func _failed_start_bounds(dir: String) -> void:
	var learner_path: String = dir.path_join("bound_wallet.json")
	var learner := Tangle.new("bound learner", Keys.key(4), learner_path)
	var teacher := Tangle.new("bound teacher", Keys.key(3))
	check(bool(learner.mint({"kind": "sensed", "addon": "test", "line": 1},
		{"frame": "local_day", "day": 9001}).get("ok", false)), "bound learner mints a saved coin")
	var pair: Dictionary = _pair(learner, teacher)
	var outgoing := WalletExchange.new(pair.a, learner)
	var incoming := WalletExchange.new(pair.b, teacher)
	learner.path = dir
	outgoing.begin(teacher.me)
	var wire := pair.wire as Wire
	var gave_up: int = -1
	for t: int in range(0, 2 * WalletExchange.RETRY_MAX * WalletExchange.RETRY_MS, 1000):
		outgoing.tick(t)
		if gave_up < 0 and not outgoing._start_pending.has(teacher.me):
			gave_up = t
	check(gave_up == WalletExchange.RETRY_MAX * WalletExchange.RETRY_MS and learner.exchange_run == 0
		and wire.queue.is_empty(), "a start that cannot be saved is let go after RETRY_MAX tries, RETRY_MS apart (%d)" % gave_up)
	learner.path = learner_path
	outgoing.tick(3_000_000)
	check(outgoing._start_pending.is_empty() and learner.exchange_run == 0 and wire.queue.is_empty(),
		"and a later beat does not start it for ever")
	outgoing.begin(teacher.me)
	check(learner.exchange_run == 1 and wire.queue.size() == 1,
		"a new link or entry asks afresh")
	learner.path = dir
	outgoing.begin(teacher.me)
	check(outgoing._again.has(teacher.me) and outgoing._start_pending.is_empty() and wire.queue.size() == 1,
		"a begin while a run is going queues one follow-up, never a second run")
	for t: int in range(4_000_000, 4_030_000, 1000):
		outgoing.tick(t)
	check(learner.exchange_run == 1 and wire.queue.size() == 1 and incoming.sent == 0,
		"beats while it runs start nothing more")


func _beat(air: Object, meshes: Array, at: int) -> void:
	for m in meshes:
		m.pump(at, null)
	air.flush()
	Clock.the().advance_ms(1000)


func _review(dir: String) -> void:
	var wa := Tangle.new("review-A", Keys.key(3))
	var wb := Tangle.new("review-B", Keys.key(4))
	var pair: Dictionary = _pair(wa, wb)
	var xa := WalletExchange.new(pair.a, wa)
	var xb := WalletExchange.new(pair.b, wb)
	xb.hear(wa.me, {"m": "sum", "run": 1, "p": 0, "ids": []})
	(xb._in[wa.me] as Dictionary).batch = 2
	xb.hear(wa.me, {"m": "sum", "run": 1, "p": 0, "ids": []})
	check(int((xb._in[wa.me] as Dictionary).batch) == 2,
		"duplicate summary preserves acknowledged batch progress")
	xb.hear(wa.me, {"m": "sum", "run": 2, "p": 0, "ids": []})
	xb.hear(wa.me, {"m": "sum", "run": 1, "p": 0, "ids": []})
	check(int((xb._in[wa.me] as Dictionary).run) == 2,
		"stale wallet run cannot reset a newer exchange")
	xb.hear(wa.me, {"m": "sum", "run": 1, "p": 0, "ids": []})
	check(int((xb._in[wa.me] as Dictionary).run) == 2 and xb._highest_run.size() == 1,
		"unseen delayed older run is rejected with bounded history")
	for run in range(3, 1003):
		xb.hear(wa.me, {"m": "sum", "run": run, "p": 0, "ids": []})
	check(xb._highest_run.size() == 1 and int(xb._highest_run[wa.me]) == 1002,
		"a thousand wallet runs retain only one counter per peer")
	var run_path: String = dir.path_join("run_wallet.json")
	var run_web := Tangle.new("run", Keys.key(3), run_path)
	var run_pair: Dictionary = _pair(run_web, wb)
	var first_run := WalletExchange.new(run_pair.a, run_web)
	first_run.begin(wb.me)
	var first_counter: int = run_web.exchange_run
	run_web = Tangle.new("run", Keys.key(3), run_path)
	var run_loaded: Dictionary = run_web.load_web()
	var second_run := WalletExchange.new(run_pair.a, run_web)
	second_run.begin(wb.me)
	check(bool(run_loaded.ok) and run_web.exchange_run > first_counter,
		"wallet run counter survives reconstruction from disk")
	var seen_path: String = dir.path_join("seen_wallet.json")
	var seen_web := Tangle.new("seen", Keys.key(4), seen_path)
	var seen_pair: Dictionary = _pair(wa, seen_web)
	var seen_exchange := WalletExchange.new(seen_pair.b, seen_web)
	seen_exchange.hear(wa.me, {"m": "sum", "run": 2, "p": 0, "ids": []})
	seen_web = Tangle.new("seen", Keys.key(4), seen_path)
	var seen_loaded: Dictionary = seen_web.load_web()
	var seen_after := WalletExchange.new(seen_pair.b, seen_web)
	seen_after.hear(wa.me, {"m": "sum", "run": 1, "p": 0, "ids": []})
	check(bool(seen_loaded.ok) and int(seen_after._highest_run.get(wa.me, 0)) == 2
		and seen_after._in.is_empty(), "receiver rejects older run after wallet reload")
	seen_after.hear(wa.me, {"m": "sum", "run": 2, "p": 0, "ids": []})
	check(int((seen_after._in.get(wa.me, {}) as Dictionary).get("run", 0)) == 2,
		"receiver resumes the current run after wallet reload")
	var pk: String = Tangle.public_of(Keys.key(3))
	var valid: Dictionary = Tangle.make_entry("mint", wa.me, "", 1, 1000, "walk", 1790000000000,
		["", ""], pk, "review-A")
	Tangle.sign_entry(valid, Keys.key(3))
	var failed := Tangle.new("bad-disk", Keys.key(4), dir)
	var bad_pair: Dictionary = _pair(wa, failed)
	var receiver := WalletExchange.new(bad_pair.b, failed)
	receiver.hear(wa.me, {"m": "sum", "run": 1, "p": 0, "ids": [String(valid.id)]})
	(bad_pair.wire as Wire).queue.clear()
	receiver.hear(wa.me, {"m": "give", "run": 1, "p": 0, "b": 0, "entries": [valid]})
	check(not failed.has(String(valid.id)) and (bad_pair.wire as Wire).queue.is_empty(),
		"unsaved wallet batch is neither advanced nor acknowledged")
	var broken: Dictionary = valid.duplicate(true)
	broken["sg"] = "bad"
	receiver.hear(wa.me, {"m": "give", "run": 1, "p": 0, "b": 0, "entries": [broken, valid]})
	check(not failed.has(String(valid.id)) and (bad_pair.wire as Wire).queue.is_empty(),
		"a refused entry cannot conceal an unsaved valid batch")
	var huge: Dictionary = Tangle.make_entry("mint", wa.me, "", 2, 1000, "x".repeat(30000), 1790000000001,
		["", ""], pk, "review-A")
	Tangle.sign_entry(huge, Keys.key(3))
	check(not bool(wa.append(huge).ok) and Tangle.shape_error(huge).contains("mesh"),
		"oversized signed wallet entry is refused at intake with a reason")
	check(not bool(wb.merge([huge]).ok), "oversized entry cannot enter a merged wallet")
	check(not bool(wb._add_own("mint", "", 5, 1000, "z".repeat(30000)).ok),
		"oversized locally signed entry is refused before it enters the wallet")
	var invalid: Dictionary = {"senses": ["body"], "channels": 6, "steps": 1, "columns": [null]}
	check(RecordGate.check(invalid) != "",
		"malformed column is refused before dictionary use")
	invalid.columns = [{"skill_id": "bad#0", "kc_index": null}]
	check(RecordGate.check(invalid) != "", "null KC index is refused before brain restore")
	invalid.columns = [{"skill_id": "bad#0", "proto_scale": null}]
	check(RecordGate.check(invalid) != "", "null prototype scale is refused before brain restore")
	invalid.columns = [{"skill_id": "bad#0", "kc_weight": ["x"]}]
	check(RecordGate.check(invalid) != "", "nonnumeric KC weight is refused before brain restore")
	var brain: Dictionary = {"engine": "ffbrain-mb/1", "pack_hash": "here", "seed": 7,
		"channels": 6, "samples": 2, "kc_count": 10}
	var taught: Dictionary = {"columns": [{"version": "hexy/mb-skill/3", "engine": "ffbrain-mb/1",
		"pack_hash": "elsewhere", "seed": 7, "channels": 6, "samples": 2, "kc_count": 10}]}
	check(RecordGate.check_brain(taught, brain).contains("pack_hash"),
		"record taught on another brain pack is refused before payment")
	(taught.columns[0] as Dictionary)["pack_hash"] = "here"
	check(RecordGate.check_brain(taught, brain) == "", "matching brain contract passes the prepayment gate")
	var mint: Dictionary = valid.duplicate(true)
	mint["by"] = wb.me
	mint["pk"] = Tangle.public_of(Keys.key(4))
	mint["id"] = ""
	mint["sg"] = ""
	Tangle.sign_entry(mint, Keys.key(4))
	wb.append(mint)
	var row: Dictionary = {"id": "review-skill", "name": "review", "senses": ["body"], "channels": 6,
		"steps": 1, "columns": [{"skill_id": "review-skill#0", "weights": "x"}]}
	var store := Store.new(dir.path_join("review_skill.json"))
	store.add(row)
	var exchange := SkillExchange.new(pair.b, wb, store, Callable(self, "_restore"), Callable(self, "_forget"))
	var incompatible: Dictionary = row.duplicate(true)
	incompatible["name"] = "incompatible"
	incompatible["from_peer"] = wa.me
	var incompatible_bytes: PackedByteArray = JSON.stringify(incompatible).to_utf8_buffer()
	var before_coin: int = wb.balance(wb.me)
	var incompatible_exchange := SkillExchange.new(pair.b, wb, store,
		Callable(self, "_restore"), Callable(self, "_forget"), null,
		func(_rec: Dictionary) -> bool: return false)
	incompatible_exchange._finish(wa.me, "incompatible-attempt", {"name": "incompatible",
		"bytes": incompatible_bytes.size(), "hash": SkillExchange._hash(incompatible_bytes),
		"parts": [incompatible_bytes]})
	check(wb.balance(wb.me) == before_coin and store.by_name("incompatible").is_empty(),
		"incompatible brain pack is refused before payment")
	var payment: Dictionary = wb.pay(wa.me, "review-hash", [wa.me])
	(store.by_name("review") as Dictionary)["payment_id"] = String(payment.get("id", ""))
	var competing: Dictionary = Tangle.make_entry("pay", wb.me, wa.me, 0, 0, "other", 2,
		[String(mint.id), ""], Tangle.public_of(Keys.key(4)), "review-B")
	Tangle.sign_entry(competing, Keys.key(4))
	wb.append(competing)
	check(not bool(exchange.row_state(store.by_name("review")).available)
		and not bool(store.by_name("review").get("available", true)),
		"later void payment dims the saved skill without deleting it")
	var replenished: Dictionary = Tangle.make_entry("mint", wb.me, "", 3, 1000, "again", 1,
		["", ""], Tangle.public_of(Keys.key(4)), "review-B")
	Tangle.sign_entry(replenished, Keys.key(4))
	wb.append(replenished)
	check(bool(exchange.row_state(store.by_name("review")).available)
		and bool(store.by_name("review").get("available", false)),
		"counted payment makes the saved skill whole again")
	var extra: Dictionary = Tangle.make_entry("mint", wb.me, "", 4, 1000, "partial", 3,
		["", ""], Tangle.public_of(Keys.key(4)), "review-B")
	Tangle.sign_entry(extra, Keys.key(4))
	wb.append(extra)
	var partial_record: Dictionary = {"id": "partial-source", "name": "partial", "from_peer": wa.me,
		"senses": ["body"], "channels": 6, "steps": 2,
		"columns": [{"skill_id": "partial-source#0"}, {"skill_id": "partial-source#1"}]}
	var partial_bytes: PackedByteArray = JSON.stringify(partial_record).to_utf8_buffer()
	var partial_hash: String = SkillExchange._hash(partial_bytes)
	var partial_pay: Dictionary = wb.pay(wa.me, partial_hash, [wa.me])
	var partial_store := Store.new(dir.path_join("partial.json"))
	var partial_exchange := SkillExchange.new(pair.b, wb, partial_store,
		Callable(self, "_restore_partial"), Callable(self, "_forget"))
	var before_partial: int = _restored.size()
	partial_exchange._finish(wa.me, "partial-attempt", {"name": "partial", "bytes": partial_bytes.size(),
		"hash": partial_hash, "parts": [partial_bytes], "payment": String(partial_pay.get("id", ""))})
	check(_restored.size() == before_partial and partial_store.by_name("partial").is_empty(),
		"failed second-column restore undoes the first column")
	wb.path = dir.path_join("review_wallet.json")
	wb.save()
	var failed_path: String = dir.path_join("failed_skill")
	DirAccess.make_dir_absolute(failed_path)
	var failed_store := Store.new(failed_path)
	var save_exchange := SkillExchange.new(pair.b, wb, failed_store,
		Callable(self, "_restore"), Callable(self, "_forget"))
	save_exchange._finish(wa.me, "save-attempt", {"name": "partial", "bytes": partial_bytes.size(),
		"hash": partial_hash, "parts": [partial_bytes], "payment": String(partial_pay.get("id", ""))})
	check(failed_store.by_name("partial").is_empty() and _restored.size() == before_partial
		and bool(wb.status(String(partial_pay.id)).get("moves", false)),
		"failed skill write leaves no unpaid row and keeps the payment retryable")
	var reloaded_wallet := Tangle.new("review-B", Keys.key(4), wb.path)
	var reloaded_ok: Dictionary = reloaded_wallet.load_web()
	var reloaded_store := Store.new(failed_path)
	var stage_path: String = failed_path + ".staged"
	check(FileAccess.file_exists(stage_path) and DirAccess.rename_absolute(stage_path,
		stage_path + ".bak") == OK, "paid stage survives the primary-to-backup move")
	var resumed := SkillExchange.new(pair.b, reloaded_wallet, reloaded_store,
		Callable(self, "_restore"), Callable(self, "_forget"))
	check(resumed._staged.has("save-attempt") and not resumed._stage_fault,
		"missing primary reloads the paid stage from backup")
	reloaded_store.path = dir.path_join("recovered_skill.json")
	var old_teacher: Peer = (pair.b as Peer).other
	(pair.b as Peer).other = null
	resumed.retry("save-attempt")
	(pair.b as Peer).other = old_teacher
	check(bool(reloaded_ok.ok) and String(reloaded_store.by_name("partial").get("payment_id", "")) == String(partial_pay.id),
		"staged record completes after wallet and store rebuild with teacher disconnected")
	var broken_store := Store.new(dir.path_join("broken_stage.json"))
	var broken_path: String = broken_store.path + ".staged"
	var broken_file := FileAccess.open(broken_path, FileAccess.WRITE)
	broken_file.store_string("{broken")
	broken_file.close()
	var broken_exchange := SkillExchange.new(pair.b, reloaded_wallet, broken_store,
		Callable(self, "_restore"), Callable(self, "_forget"))
	check(broken_exchange._stage_fault and not broken_exchange._save_staged()
		and FileAccess.get_file_as_string(broken_path) == "{broken",
		"unreadable stage retains recovery state instead of writing an empty stage")
	var wa_exchange := WalletExchange.new(pair.a, wa)
	var wb_exchange := WalletExchange.new(pair.b, wb)
	(pair.wire as Wire).queue.clear()
	wb_exchange.begin(wa.me)
	(pair.wire as Wire).flush(1000)
	check(wa.has(String(partial_pay.id)) and bool(wa.status(String(partial_pay.id)).get("moves", false)),
		"ordinary wallet exchange delivers payment and its ancestors")
	var teacher_store := Store.new(dir.path_join("review_teacher.json"))
	var teacher_exchange := SkillExchange.new(pair.a, wa, teacher_store,
		Callable(self, "_restore"), Callable(self, "_forget"))
	var budget_mint: Dictionary = Tangle.make_entry("mint", wb.me, "", 5, 1000, "budget", 1790000000003,
		["", ""], Tangle.public_of(Keys.key(4)), "review-B")
	Tangle.sign_entry(budget_mint, Keys.key(4))
	wb.append(budget_mint)
	var current: Dictionary = exchange.request(wa.me, "missing")
	var second: Dictionary = exchange.request(wa.me, "missing")
	check(bool(current.get("ok", false)) and bool(second.get("ok", false)) and String(current.tx) != String(second.tx),
		"repeated skill attempts have distinct identities")
	var relaunched := SkillExchange.new(pair.b, wb, store, Callable(self, "_restore"),
		Callable(self, "_forget"))
	var after_restart: Dictionary = relaunched.request(wa.me, "missing")
	check(bool(after_restart.get("ok", false)) and String(after_restart.tx) != String(current.tx),
		"attempt nonce does not repeat at the same clock tick after restart")
	relaunched.hear(wa.me, {"m": "skill_meta", "tx": String(current.tx), "hash": "a".repeat(64),
		"count": 1, "bytes": 10})
	check(String((relaunched._asks[String(after_restart.tx)] as Dictionary).get("hash", "")) == "",
		"old attempt metadata cannot enter a restarted request")
	var third: Dictionary = exchange.request(wa.me, "missing")
	var fourth: Dictionary = exchange.request(wa.me, "missing")
	var fifth: Dictionary = exchange.request(wa.me, "missing")
	check(bool(third.get("ok", false)) and bool(fourth.get("ok", false)) and not bool(fifth.get("ok", false)),
		"per-peer open transfer limit bounds memory")
	var current_state: Dictionary = exchange._asks[String(current.tx)]
	current_state.hash = "a".repeat(64)
	current_state.count = 1
	current_state.bytes = 10
	exchange.hear(wa.me, {"m": "skill_meta", "tx": String(current.tx), "hash": "b".repeat(64),
		"count": 1, "bytes": 10})
	check(String(current_state.hash) == "a".repeat(64) and int(current_state.bytes) == 10,
		"late metadata cannot mix a new record version into an attempt")
	current_state.count = 0
	current_state.hash = ""
	current_state.bytes = 0
	(pair.wire as Wire).queue.clear()
	exchange.retry(String(current.tx))
	(pair.wire as Wire).flush(1)
	(pair.wire as Wire).queue.clear()  # teacher's first refusal is lost
	exchange.retry(String(current.tx))
	(pair.wire as Wire).flush(100)
	check(not exchange._asks.has(String(current.tx)),
		"lost terminal refusal is recovered by a repeated ask")
	Clock.the().advance_ms(SkillExchange.STALE_MS + 1)
	check(bool(exchange.request(wa.me, "missing").get("ok", false)),
		"stale transfer budget is released by the injected clock")
	exchange._asks.clear()
	exchange._asks["one"] = {"peer": "peer-one", "bytes": 950000, "at": Clock.the().ticks_ms()}
	exchange._asks["two"] = {"peer": "peer-two", "bytes": 950000, "at": Clock.the().ticks_ms()}
	check(not exchange._room("peer-three", 200000), "global transfer byte budget is enforced")
	exchange._asks.erase("two")
	check(not exchange._room("peer-one", 100000), "per-peer transfer byte budget is enforced")


func _skill(dir: String) -> void:
	var teacher_path: String = dir.path_join("teacher_wallet.json")
	var learner_path: String = dir.path_join("learner_wallet.json")
	var teacher := Tangle.new("T", Keys.key(3), teacher_path)
	var learner := Tangle.new("L", Keys.key(4), learner_path)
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
	(pair.wire as Wire).flush(2)
	check((pair.wire as Wire).queue.size() > 0 and lstore.by_name("wave").is_empty(),
		"a cut before the record arrives saves no skill")
	check(String((((pair.wire as Wire).queue[0] as Dictionary).msg as Dictionary).get("m", "")) == "skill_piece_ask"
		and learner.balance(learner.me) == 1,
		"the learner asks for pieces before payment")
	(pair.wire as Wire).queue.clear()  # lose one piece while the link stays up
	(pair.a as Peer).wallet_heard.disconnect(Callable(t, "hear"))
	(pair.b as Peer).wallet_heard.disconnect(Callable(l, "hear"))
	teacher = Tangle.new("T", Keys.key(3), teacher_path)
	learner = Tangle.new("L", Keys.key(4), learner_path)
	var teacher_loaded: Dictionary = teacher.load_web()
	var learner_loaded: Dictionary = learner.load_web()
	tstore = Store.new(dir.path_join("teacher.json"))
	lstore = Store.new(dir.path_join("learner.json"))
	check(bool(teacher_loaded.ok) and bool(learner_loaded.ok) and tstore.load_records()
		and lstore.load_records() and learner.balance(learner.me) == 1,
		"restart rebuilds wallet and store from disk before any payment")
	t = SkillExchange.new(pair.a, teacher, tstore, Callable(self, "_restore"), Callable(self, "_forget"), tr)
	l = SkillExchange.new(pair.b, learner, lstore, Callable(self, "_restore"), Callable(self, "_forget"), lr)
	var teacher_wallet := WalletExchange.new(pair.a, teacher)
	var learner_wallet := WalletExchange.new(pair.b, learner)
	(pair.a as Peer).linked.emit(learner.me)
	(pair.b as Peer).linked.emit(teacher.me)
	(pair.wire as Wire).flush(1000)
	asked = l.request(teacher.me, "wave")
	check(bool(asked.get("ok", false)) and learner.balance(learner.me) == 1,
		"an unpaid record request resumes after both exchanges restart")
	l.retry(String(asked.tx))
	(pair.wire as Wire).flush(1000)
	(pair.wire as Wire).flush(1000)
	check(learner.balance(learner.me) == 0 and teacher.balance(teacher.me) == 1,
		"payment on an open link reaches the teacher without a manual wallet run")
	check(l._asks.is_empty(), "completed record releases its transfer budget")
	var received: Dictionary = lstore.by_name("wave")
	var payment_id: String = String(received.get("payment_id", ""))
	check(payment_id != "" and String(learner.get_entry(payment_id).get("act", "")) ==
		SkillExchange._hash(JSON.stringify(t._record("wave")).to_utf8_buffer()),
		"payment names the complete record hash and teacher")
	check(bool(l.row_state(received).available), "a saved skill exposes counted payment availability")
	check(_restored.size() == 1 and String(_restored[0].get("from_id", "")) == teacher.me,
		"whole record is restored with its source")
	check(not lstore.by_name("wave").has("need") and not lstore.by_name("wave").has("line"),
		"received legacy tags are absent")
	check((pair.wire as Wire).queue.is_empty(), "skill journey has a clear end")
	check((pair.wire as Wire).delivered < 100,
		"the cut and resumed skill journey is bounded (%d messages)" % (pair.wire as Wire).delivered)
	var before: int = teacher.ids().size()
	l.retry(String(asked.tx))
	(pair.wire as Wire).flush(100)
	check(teacher.ids().size() == before and learner.ids().size() == before,
		"retry after completion cannot pay again")
	check(tstore.remove("one"), "teacher can delete the taught skill after payment")
	check(l.recognised(String(lstore.by_name("wave").id)) and not l.recognised(String(lstore.by_name("wave").id)),
		"learner recognition counts once")
	check(bool(tstore.add({"id": "replacement", "name": "wave", "senses": ["body"],
		"channels": 6, "steps": 1, "columns": [{"skill_id": "replacement#0"}]}).get("ok", false)),
		"teacher can replace the skill before recognition arrives")
	(pair.a as Peer).wallet_heard.disconnect(Callable(t, "hear"))
	t = SkillExchange.new(pair.a, teacher, tstore, Callable(self, "_restore"), Callable(), tr)
	check(String(t._offered.get(String(learner.get_entry(payment_id).get("act", "")), "")) == "one",
		"teacher restart retains the paid record identity after replacement")
	(pair.wire as Wire).queue.clear()  # the first recognition is lost
	l.retry_peer(teacher.me)
	(pair.wire as Wire).flush(1)  # teacher counts it, but the acknowledgment is lost
	(pair.wire as Wire).queue.clear()
	l.retry_peer(teacher.me)
	(pair.wire as Wire).flush(100)
	check(int(lr.counts(teacher.me).learned) == 1 and int(tr.counts(learner.me).taught) == 1,
		"recognition after deletion and replacement counts once")
	check(lr.acknowledged(teacher.me, String(received.origin_id)), "recognition acknowledgment is saved")
	var reloaded := Relations.new(dir.path_join("teacher_relations.json"))
	check(reloaded.load_records() and int(reloaded.counts(learner.me).taught) == 1,
		"recognition count survives a relaunch")
	var taught_key: String = "taught:%s:%s" % [learner.me, String(received.origin_id)]
	tr._seen.erase(taught_key)
	var relation_path: String = tr.path
	tr.path = dir
	(pair.wire as Wire).queue.clear()
	t._recognition(learner.me, {"m": "skill_recognised", "skill_id": String(received.origin_id),
		"payment": payment_id})
	check((pair.wire as Wire).queue.is_empty() and not tr.has_recognition(learner.me,
		String(received.origin_id), "taught"),
		"failed teacher count write leaves recognition unacknowledged")
	tr.path = relation_path
	t._recognition(learner.me, {"m": "skill_recognised", "skill_id": String(received.origin_id),
		"payment": payment_id})
	(pair.wire as Wire).queue.clear()
	(pair.a as Peer).wallet_heard.disconnect(Callable(t, "hear"))
	(pair.b as Peer).wallet_heard.disconnect(Callable(l, "hear"))
	var t_after := SkillExchange.new(pair.a, teacher, tstore, Callable(self, "_restore"), Callable(self, "_forget"), tr)
	var l_after := SkillExchange.new(pair.b, learner, lstore, Callable(self, "_restore"), Callable(self, "_forget"), lr)
	var again: Dictionary = l_after.request(teacher.me, "wave")
	(pair.wire as Wire).flush(100)
	check(lstore.records.size() == 1 and teacher.balance(teacher.me) == 1,
		"received skill cannot be bought again: the same skill (its origin) is refused before any coin moves")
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
		var teach := SkillExchange.new(pa, wa, ts, Callable(self, "_restore"), Callable(self, "_forget"))
		var learn := SkillExchange.new(pb, wb, ls, Callable(self, "_restore"), Callable(self, "_forget"))
		teach.refresh_names()
		var asked: Dictionary = learn.request(a.fabric_id(), "nod")
		air.flush(-1, 200)
		xb.begin(a.fabric_id())
		air.flush(-1, 200)
		check(bool(asked.get("ok", false)) and not ls.by_name("nod").is_empty()
			and wa.balance(a.fabric_id()) == 2 and wb.balance(b.fabric_id()) == 0,
			"the multipart skill and one coin cross the signed one-hop mesh hook")
		check(air.delivered < 100, "the signed multipart journey is bounded (%d air deliveries)" % air.delivered)
	a.stop()
	b.stop()
	a.free()
	b.free()
