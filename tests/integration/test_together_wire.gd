extends SceneTree
## OWN TEST (ws): the acts together wired, slice 1 -- the holder
## (scripts/integration/together.gd), the four acts (actions.gd act_start /
## act_join / act_leave / act_stop, here through a stand-in ring), the join drop
## and the said lines (screen_model.gd, model/connect.gd tick).
## Three phones, each a holder on a stand-in mesh that passes the others' wallet
## messages (the air), one room clock handed in to all three (the same instant
## on every phone), each with a ScreenModel fed its tick:
##   - a start with no room clock is refused with the session's reason;
##     song and shot with the seam's reason
##   - a start: the two others hold the offer; one joins by its drop, one folds it
##   - the countdown said once each, "go" at the same room instant on the joined
##     phones; the buzz asked only while the act runs; stop by the starter; the
##     results of both; one journal entry each, corner 8
##   - a second act: the ally joins by itself (no drop, one said line), the
##     other is offered again; leave on one, the starter goes on alone
##   - a message from a phone not in the room, a forged one and a replayed one
##     change nothing; the `together` key at each stage

const Together = preload("res://scripts/integration/together.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
const Beat = preload("res://scripts/logic/mesh/beat.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

var failed: bool = false


## The air: every wallet message queued, delivered on flush to the linked phone it names.
class Air:
	extends RefCounted
	var meshes: Dictionary = {}
	var queue: Array = []
	var log: Array = []

	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if meshes.has(row.to):
				meshes[row.to].wallet_heard.emit(row.from, row.msg)


## The stand-in mesh: the facade's names the holder reads, nothing else.
class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var key: CryptoKey = null
	var id: String = ""
	var air: Air = null
	var clock: Dictionary = {"ready": false, "instant_ms": null}
	var who: Array = []
	var links: Dictionary = {}

	func room_time() -> Dictionary:
		return clock.duplicate()

	func gathering() -> Dictionary:
		return {"gathered": who.size() > 1, "who": who.duplicate(), "count": who.size()}

	func is_linked(peer: String) -> bool:
		return links.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not links.has(to):
			return false
		air.queue.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		air.log.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		return true


## The host the holder asks: cadence, steps, journal, corner.
class Host:
	extends RefCounted
	var cadence: Variant = 100.0
	var steps: Array = []
	var entries: Array = []
	var corners: int = 0

	func together_cadence() -> Variant:
		return cadence

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return steps.duplicate()

	func together_journal(entry: Dictionary) -> Dictionary:
		entries.append(entry.duplicate(true))
		return {"ok": true}

	func together_happened() -> void:
		corners += 1


## The ring the screen model talks to: the four acts, as actions.gd routes them.
class Ring:
	extends RefCounted
	var together = null

	func act(id: String, args: Dictionary) -> Dictionary:
		match id:
			"act_start": return together.start(String(args.get("kind", "")))
			"act_join": return together.join(String(args.get("by", "")))
			"act_leave": return together.leave()
			"act_stop": return together.stop()
		return {"ok": false, "reason": "not built: " + id}


var air: Air = Air.new()
var phones: Array = []   # {mesh, host, hold, model, said: Array, seen: Dictionary, buzz: Array}
var names: Array = ["a", "b", "c"]


func _initialize() -> void:
	var dir: String = Keys.isolate("ws_together")
	for i in range(3):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new()
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var ph: Dictionary = {"mesh": mesh, "host": host, "hold": hold, "said": [], "seen": {}, "buzz": []}
		hold.buzz = func(ms: int) -> bool:
			ph.buzz.append([mesh.clock.get("instant_ms"), ms])
			return true
		check(hold.tick(0) is Dictionary, "[%s] the holder is built at the first tick with a key" % names[i])
		mesh.id = String(hold.session.my_id())
		air.meshes[mesh.id] = mesh
		var ring := Ring.new()
		ring.together = hold
		var m = ScreenModel.new()
		m.ring = ring
		ph["model"] = m
		ph["ring"] = ring
		phones.append(ph)
	for ph: Dictionary in phones:
		for other: Dictionary in phones:
			if other != ph:
				ph.mesh.links[other.mesh.id] = true
		ph.mesh.who = phones.map(func(p: Dictionary) -> String: return p.mesh.id)
	var nobody = Together.new(Wire.new(), dir.path_join("x.allies.json"), Host.new())
	check(nobody.tick(0) == null, "a holder with no key: the key `together` is null")
	_test_refusals()
	_test_first_act()
	_test_second_act()
	_test_outsiders()
	for ph: Dictionary in phones:
		ph.hold.close()
	quit(1 if failed else 0)


func _id(i: int) -> String:
	return String(phones[i].mesh.id)


## One beat of all three phones at room instant `t` (null: the clock is not ready).
func _step(t: Variant) -> Array:
	var out: Array = []
	air.flush()
	for i in range(3):
		var ph: Dictionary = phones[i]
		ph.mesh.clock = {"ready": t != null, "instant_ms": t}
	for i in range(3):
		var ph: Dictionary = phones[i]
		var tg: Variant = ph.hold.tick(0)
		out.append(tg)
		var tk: Dictionary = Fakes.nothing()
		var peers: Array = []
		for j in range(3):
			if j != i:
				peers.append({"id": _id(j), "name": "hexy-" + names[j], "band": "here", "wedge": null, "hops": 1, "direct": true, "linked": true, "via": "", "skills": []})
		tk.merge({"mesh": {"state": "on", "why": null, "allow": false}, "together": tg, "together_seams": ph.hold.seams(),
			"room_time": ph.mesh.room_time(), "peers": peers, "nodes": [{"id": _id(i), "me": true}]}, true)
		ph.model.update(tk, int(t) if t != null else 0)
		for d: Dictionary in ph.model.stream_view(int(t) if t != null else 0):
			if String(d.id).begins_with("said:") and not ph.seen.has(String(d.id)):
				ph.seen[String(d.id)] = true
				ph.said.append(String(d.text))
	air.flush()
	return out


func _drop(i: int) -> Dictionary:
	for d: Dictionary in phones[i].model.stream_view(0):
		if String(d.get("kind", "")) == "together":
			return d
	return {}


func _test_refusals() -> void:
	var tg: Array = _step(null)
	check(tg[0].phase == "idle" and tg[0].offer == null and tg[0].why == null, "idle: no act, no offer, no reason")
	var r: Dictionary = phones[0].hold.start("rhythm")
	check(not r.ok and r.reason == ActSession.REASON_CLOCK, "a start with no room clock is refused with the session's reason (%s)" % r.reason)
	check(_step(null)[0].why == ActSession.REASON_CLOCK, "the reason is the key's why")
	for kind: String in ["song", "shot"]:
		r = phones[0].ring.act("act_start", {"kind": kind})
		check(not r.ok and r.reason == "not built", "%s refuses with its seam's reason" % kind)
	phones[0].host.cadence = null
	_step(90000)
	r = phones[0].hold.start("rhythm")
	check(not r.ok and r.reason == Together.NO_CADENCE, "no cadence: no tempo is made up")
	phones[0].host.cadence = 20.0
	r = phones[0].hold.start("rhythm")
	check(not r.ok and r.reason.contains("outside"), "a cadence outside 30 to 120 a minute is refused")
	phones[0].host.cadence = 100.0
	check(air.log.is_empty(), "nothing was sent by a refusal")


func _test_first_act() -> void:
	_step(100000)
	var r: Dictionary = phones[0].ring.act("act_start", {"kind": "rhythm"})
	check(r.ok, "a starts a rhythm with the room's members (%s)" % r.reason)
	var tg: Array = _step(100000)
	check(tg[0].phase == "counting" and tg[0].kind == "rhythm" and tg[0].by == _id(0) and tg[0].count == 5, "a counts down from 5")
	check(tg[1].phase == "offered" and tg[2].phase == "offered" and tg[1].offer is Dictionary and String(tg[1].offer.by) == _id(0),
		"b and c hold the offer")
	var db: Dictionary = _drop(1)
	var dc: Dictionary = _drop(2)
	check(not db.is_empty() and db.buttons == ["join"] and bool(db.fold) and not dc.is_empty(), "one drop each, one accept, a fold")
	phones[1].model.drop_pressed(db.id, "join", 100100)
	phones[2].model.drop_folded(dc.id, 100100)
	tg = _step(100200)
	check(tg[1].phase == "counting" and (tg[0].roster as Array).has(_id(1)) and not (tg[0].roster as Array).has(_id(2)),
		"b joined by its drop; the roster holds a and b")
	check(_drop(1).is_empty() and _drop(2).is_empty() and tg[2].phase == "offered", "the drops are gone; c folded it and stays offered")
	var allies: Dictionary = SafeWriteScript_read(phones[1].hold.allies_path)
	check(allies.ok and (allies.value as Array) == [_id(0)], "b keeps a as an ally in its own file")
	var go_at: Array = [null, null, null]
	var t: int = 100250
	while t <= 112200:
		tg = _step(t)
		for i in range(3):
			if tg[i].go and go_at[i] == null:
				go_at[i] = t
		t += 250
	var at: int = 105000
	check(go_at[0] == at and go_at[1] == at and go_at[2] == null, "go at the same room instant on the joined phones, none on c (%s)" % str(go_at))
	for i in [0, 1]:
		var said: Array = phones[i].said
		var nums: Array = said.filter(func(s: String) -> bool: return s in ["5", "4", "3", "2", "1", "go"])
		check(nums == ["5", "4", "3", "2", "1", "go"], "[%s] the countdown said once each, then go (%s)" % [names[i], str(nums)])
	check(phones[2].said.filter(func(s: String) -> bool: return s in ["1", "go"]).is_empty(), "c says no countdown")
	var period: int = 600
	for i in [0, 1]:
		var buzz: Array = phones[i].buzz
		var on_beat: bool = not buzz.is_empty()
		for b: Array in buzz:
			on_beat = on_beat and int(b[0]) >= at and (int(b[0]) - at) % period < 250
		check(on_beat and absi(buzz.size() - Beat.instants(period, at, at, 112200).size()) <= 1, "[%s] one buzz per beat, only while the act runs (%d)" % [names[i], buzz.size()])
	check(phones[2].buzz.is_empty(), "c never buzzes")
	# b's steps fall on the beat; a's phone has none.
	phones[1].host.steps = Beat.instants(period, at, at, 112700)
	r = phones[0].ring.act("act_stop", {})
	check(r.ok, "the starter stops it for all")
	var n0: int = phones[0].buzz.size()
	for tt in [112400, 112800, 113000, 113250]:
		tg = _step(tt)
	check(tg[0].phase == "ended" and tg[1].phase == "ended", "ended on both")
	check(phones[0].buzz.size() <= n0 + 1, "no buzz after the end")
	var res: Dictionary = tg[0].results
	check(res.size() == 2 and res.has(_id(0)) and res.has(_id(1)) and tg[1].results == res,
		"the results of both, the same on both phones (%s)" % str(res))
	check(res[_id(0)].on_beat == false and res[_id(1)].on_beat == true, "a judged off the beat with no steps; b on it")
	for i in [0, 1]:
		var e: Array = phones[i].host.entries
		check(e.size() == 1 and String(e[0].act) == "together rhythm" and e[0].feeds == false and not e[0].has("frame")
			and phones[i].host.corners == 1, "[%s] one journal entry of the act, corner 8" % names[i])
	check(phones[2].host.entries.is_empty(), "c, never joined, writes nothing")
	check(phones[0].said.any(func(s: String) -> bool: return s.contains("on") and s.contains("hexy-b")), "the result is a said line (%s)" % str(phones[0].said.slice(-2)))


func _test_second_act() -> void:
	var t: int = 130000
	_step(t)
	var b_said: int = phones[1].said.size()
	var r: Dictionary = phones[0].hold.start("rhythm")
	check(r.ok, "a second rhythm (%s)" % r.reason)
	var tg: Array = _step(t)
	tg = _step(t + 100)
	check(tg[1].phase == "counting" and tg[1].offer == null and _drop(1).is_empty(), "b, a's ally, joined by itself: no drop")
	var joined_lines: Array = phones[1].said.slice(b_said).filter(func(s: String) -> bool: return s.begins_with("rhythm · "))
	check(joined_lines.size() == 1, "one said line for the act joined by itself (%s)" % str(phones[1].said.slice(b_said)))
	check(tg[2].phase == "offered" and not _drop(2).is_empty(), "c is offered the new act again")
	t += 100
	while t < 137000:
		tg = _step(t)
		t += 250
	var nb: int = phones[1].buzz.size()
	r = phones[1].ring.act("act_leave", {})
	check(r.ok, "b leaves")
	tg = _step(t)
	check(tg[1].phase == "left" and tg[0].phase == "running" and not (tg[0].roster as Array).has(_id(1)), "leave ends it for b only")
	var na: int = phones[0].buzz.size()
	while t < 140000:
		tg = _step(t)
		t += 250
	check(phones[1].buzz.size() == nb and phones[0].buzz.size() > na, "b buzzes no more; a goes on")
	phones[0].ring.act("act_stop", {})
	for k in range(4):
		tg = _step(t + 250 * k)
	check(tg[0].phase == "ended" and (tg[0].results as Dictionary).keys() == [_id(0)], "a's result alone")
	check(phones[0].host.entries.size() == 2 and phones[1].host.entries.size() == 1, "a writes its second entry; b, who left, none")


func _test_outsiders() -> void:
	var t: int = 160000
	_step(t)
	var c: Dictionary = phones[2]
	var before: Array = c.hold.session.held_keys()
	# A phone not in the room (key 3), not linked: its start changes nothing.
	var stranger = ActSession.new(Keys.key(3))
	var s: Dictionary = stranger.start("rhythm", {"ready": true, "instant_ms": t}, [_id(2)], {"period_ms": 600})
	check(s.ok, "the stranger's own start is made")
	for row: Dictionary in s.send:
		c.mesh.wallet_heard.emit(stranger.my_id(), row.msg)
	check(c.hold.session.held_keys() == before and _step(t)[2].phase == "idle", "a message of an act from a phone not in the room changes nothing")
	# A real start from a, replayed and forged.
	phones[0].hold.start("rhythm")
	var start_msg: Dictionary = {}
	for row: Dictionary in air.log:
		if String(row.msg.get("m", "")) == "act_start" and row.to == _id(2):
			start_msg = row.msg
	_step(t)
	var held: Array = c.hold.session.held_keys()
	c.mesh.wallet_heard.emit(_id(0), start_msg)
	check(c.hold.session.held_keys() == held, "a replayed start changes nothing")
	var forged: Dictionary = start_msg.duplicate(true)
	forged["at"] = int(forged["at"]) + 1000
	c.mesh.wallet_heard.emit(_id(0), forged)
	check(c.hold.session.held_keys() == held and str(_step(t + 10)[2].offer.at) == str(start_msg.at), "a forged start changes nothing")
	c.mesh.wallet_heard.emit(_id(1), start_msg)
	check(c.hold.session.held_keys() == held, "a start carried by another phone than its signer changes nothing")


static func SafeWriteScript_read(path: String) -> Dictionary:
	return preload("res://scripts/logic/journal/safe_write.gd").read_json(path)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
